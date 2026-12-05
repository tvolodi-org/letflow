"""Tests of the browser step (T-3827, M-4): a module screen opened in a browser, checked for named elements and texts.
Fakes only: a fake driver for the runner, a fake Playwright for the bundled driver. No browser is started, no QA call.

Run: python3 -I -B scripts/uat/tests/test_browser_step.py   (from the repository root)
"""

import json
import sys
import unittest
from contextlib import contextmanager
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import runner  # noqa: E402
import browser_driver  # noqa: E402
from fakes import FakeServerCase  # noqa: E402


class FakeBrowser:
    def __init__(self, page=None, fail=None):
        self.calls = []
        self.page = page or {"elements": ["order-list"], "text": "Work orders", "final_path": "/admin/maintenance/orders"}
        self.fail = fail

    def __call__(self, url, token):
        self.calls.append((url, token))
        if self.fail:
            raise runner.RunnerError(f"browser refused: {self.fail}")
        return self.page


def doc(**spec):
    spec.setdefault("screen", "maintenance_orders")
    return {"id": "BR", "steps": [{"id": "s1", "actor": "admin", "do": {"browser": spec}, "expect": {"status": 200}}]}


class BrowserStep(FakeServerCase):
    def go(self, process, browser):
        code, _ = self.run_process(process, inputs={}, browser=browser)
        return code, [x for x in self.lines() if x.get("step") == "s1"][-1]

    def test_step_runs_and_opens_the_screen_with_the_token(self):
        b = FakeBrowser()
        code, line = self.go(doc(elements=["order-list"], texts=["Work orders"]), b)
        self.assertEqual((0, "pass"), (code, line["verdict"]))
        self.assertEqual(self.base + "/admin/maintenance/orders", b.calls[0][0])
        self.assertIn("TOKEN_adm_", b.calls[0][1])
        self.assertNotIn(b.calls[0][1], (self.run_dir / "run.jsonl").read_text())

    def test_order_page_takes_the_id(self):
        b = FakeBrowser()
        code, _ = self.go(doc(screen="maintenance_order", id="o-1"), b)
        self.assertEqual(0, code)
        self.assertTrue(b.calls[0][0].endswith("/admin/maintenance/orders/o-1"))

    def test_refusals_are_typed_before_any_browser_call(self):
        for process, reason in [(doc(screen="nope"), "screen_unknown"),
                                (doc(screen="maintenance_order"), "id_missing"),
                                (doc(screen="maintenance_order", id="../x"), "id_missing")]:
            with self.subTest(reason=reason):
                b = FakeBrowser()
                code, line = self.go(process, b)
                self.assertEqual(1, code)
                self.assertIn(reason, line["error"])
                self.assertEqual([], b.calls)

    def test_anonymous_actor_has_no_token(self):
        process = doc()
        process["steps"][0]["actor"] = runner.ANONYMOUS_ACTOR
        code, line = self.go(process, FakeBrowser())
        self.assertEqual(1, code)
        self.assertIn("no_token", line["error"])

    def test_missing_element_and_text(self):
        code, line = self.go(doc(elements=["order-form"]), FakeBrowser())
        self.assertEqual(1, code)
        self.assertIn("element_missing: order-form", line["error"])
        code, line = self.go(doc(texts=["My work orders"]), FakeBrowser())
        self.assertEqual(1, code)
        self.assertIn("text_missing: My work orders", line["error"])

    def test_sign_in_page_is_auth_refused(self):
        page = {"elements": [], "text": "", "final_path": "/login"}
        code, line = self.go(doc(), FakeBrowser(page=page))
        self.assertEqual(1, code)
        self.assertIn("auth_refused", line["error"])

    def test_driver_errors_are_typed(self):
        for fail in ("driver_failed (fake)", "timeout"):
            with self.subTest(fail=fail):
                code, line = self.go(doc(), FakeBrowser(fail=fail))
                self.assertEqual(1, code)
                self.assertIn(fail, line["error"])

    def test_default_driver_missing_playwright_is_driver_missing(self):
        # The bundled driver answers {"error": "playwright_missing"} and exit 3 on a host without the package.
        with mock.patch.object(runner.subprocess, "run") as run:
            run.return_value = mock.Mock(returncode=3, stdout=json.dumps({"error": "playwright_missing"}))
            with self.assertRaises(runner.RunnerError) as c:
                runner.Runner._browser_command("https://qa.example/admin/maintenance/orders", "T")
        self.assertIn("driver_missing", str(c.exception))
        self.assertTrue(str(run.call_args[0][0][3]).endswith("browser_driver.py"))

    def test_phone_device_is_passed_to_the_browser(self):
        class DeviceBrowser(FakeBrowser):
            def __call__(self, url, token, device=None):
                self.device = device
                return super().__call__(url, token)
        b = DeviceBrowser(page={"elements": ["my-orders"], "text": "My work orders", "final_path": "/maintenance/my-orders"})
        code, line = self.go(doc(screen="maintenance_my_orders", device="phone", elements=["my-orders"]), b)
        self.assertEqual((0, "pass", "phone"), (code, line["verdict"], b.device))
        self.assertTrue(b.calls[0][0].endswith("/maintenance/my-orders"))

    def test_default_command_sets_the_device_env(self):
        with mock.patch.object(runner.subprocess, "run") as run:
            run.return_value = mock.Mock(returncode=0, stdout=json.dumps({"elements": []}))
            runner.Runner._browser_command("https://qa.example/maintenance/my-orders", "T", device="phone")
        self.assertEqual("phone", run.call_args[1]["env"]["BPM_BROWSER_DEVICE"])

    def test_validation_refuses_an_unknown_device(self):
        with self.assertRaises(runner.ConfigError):
            runner.validate_step({"id": "s", "actor": "a", "do": {"browser": {"screen": "maintenance_my_orders", "device": "tablet"}}}, "t")
        runner.validate_step({"id": "s", "actor": "a", "do": {"browser": {"screen": "maintenance_my_orders", "device": "phone"}}}, "t")

    def test_validation_refuses_a_bad_spec(self):
        with self.assertRaises(runner.ConfigError):
            runner.validate_step({"id": "s", "do": {"browser": {"screen": "x"}}}, "t")


def fake_playwright(testids=(), text="", final_url="", goto_error=None, launch_error=None):
    """A Mock with the shape of playwright.sync_api used by the driver: chromium.launch -> browser -> context -> page."""
    pw = mock.MagicMock()
    page = mock.MagicMock()
    page.url = final_url
    page.eval_on_selector_all.return_value = list(testids)
    page.inner_text.return_value = text
    page.goto.side_effect = goto_error
    if launch_error:
        pw.chromium.launch.side_effect = launch_error
    pw.chromium.launch.return_value.new_context.return_value.new_page.return_value = page
    return pw, page


def fake_factory(pw):
    @contextmanager
    def start():
        yield pw
    return start


class BundledDriver(unittest.TestCase):
    URL = "https://qa.example/admin/maintenance/orders"
    TOKEN = "TOKEN_drv_123"

    def open(self, pw):
        return browser_driver.open_screen(self.URL, self.TOKEN, factory=fake_factory(pw))

    def test_opens_the_screen_with_the_session_and_reads_the_page(self):
        pw, page = fake_playwright(["order-list", "order-new"], "Work orders", self.URL)
        out = self.open(pw)
        self.assertEqual({"elements": ["order-list", "order-new"], "text": "Work orders",
                          "final_path": "/admin/maintenance/orders"}, out)
        page.goto.assert_called_once_with(self.URL, wait_until="domcontentloaded", timeout=browser_driver.NAV_TIMEOUT_MS)
        context = pw.chromium.launch.return_value.new_context.return_value
        script = context.add_init_script.call_args[0][0]
        self.assertIn("sessionStorage.setItem('__e2e_session'", script)
        self.assertIn(json.dumps(json.dumps({"token": self.TOKEN, "display_name": "UAT actor"})), script)
        pw.chromium.launch.return_value.close.assert_called_once()
        self.assertNotIn(self.TOKEN, json.dumps(out))

    def test_phone_opens_a_390_px_touch_context(self):
        pw, _ = fake_playwright(["my-orders"], "My work orders", self.URL)
        browser_driver.open_screen(self.URL, self.TOKEN, factory=fake_factory(pw), device="phone")
        kwargs = pw.chromium.launch.return_value.new_context.call_args[1]
        self.assertEqual(390, kwargs["viewport"]["width"])
        self.assertTrue(kwargs["is_mobile"] and kwargs["has_touch"])
        pw2, _ = fake_playwright()
        self.open(pw2)
        self.assertEqual({}, pw2.chromium.launch.return_value.new_context.call_args[1])
        with self.assertRaisesRegex(browser_driver.DriverError, "device_unknown"):
            browser_driver.open_screen(self.URL, self.TOKEN, factory=fake_factory(pw), device="tv")

    def test_refusals_without_a_token_or_with_a_bad_url(self):
        with self.assertRaisesRegex(browser_driver.DriverError, "no_token"):
            browser_driver.open_screen(self.URL, "", factory=fake_factory(fake_playwright()[0]))
        with self.assertRaisesRegex(browser_driver.DriverError, "bad_url"):
            browser_driver.open_screen("file:///etc/passwd", self.TOKEN, factory=fake_factory(fake_playwright()[0]))

    def test_navigation_timeout_and_failure_are_typed(self):
        class TimeoutError(Exception):  # the name Playwright gives its timeout
            pass
        for err, reason in [(TimeoutError("slow"), "timeout"), (RuntimeError("net::ERR"), "navigation_failed")]:
            with self.subTest(reason=reason):
                with self.assertRaisesRegex(browser_driver.DriverError, reason):
                    self.open(fake_playwright(goto_error=err)[0])

    def test_launch_failure_is_browser_failed(self):
        with self.assertRaisesRegex(browser_driver.DriverError, "browser_failed"):
            self.open(fake_playwright(launch_error=OSError("no chromium"))[0])

    def test_missing_package_is_playwright_missing(self):
        with mock.patch.dict(sys.modules, {"playwright": None, "playwright.sync_api": None}):
            with self.assertRaisesRegex(browser_driver.DriverError, "playwright_missing"):
                browser_driver.open_screen(self.URL, self.TOKEN)


if __name__ == "__main__":
    unittest.main()
