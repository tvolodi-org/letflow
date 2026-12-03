"""Tests of the browser step (T-3827, M-4): a module screen opened in a browser, checked for named elements and
texts. A fake driver stands in for the browser; no network beyond the fake QA, no run against QA.

Run: python3 -B -m unittest -v scripts/uat/tests/test_browser_step.py   (from the repository root)
"""

import os
import sys
import unittest
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import runner  # noqa: E402
from fakes import FakeServerCase  # noqa: E402


class FakeBrowser:
    def __init__(self, elements=("order-list",), text="Work orders", fail=False):
        self.calls = []
        self.page = {"elements": list(elements), "text": text}
        self.fail = fail

    def __call__(self, url, token):
        self.calls.append((url, token))
        if self.fail:
            raise runner.RunnerError("browser refused: driver_failed (fake)")
        return self.page


def doc(**spec):
    spec.setdefault("screen", "maintenance_orders")
    return {"id": "BR", "steps": [{"id": "s1", "actor": "admin", "do": {"browser": spec}, "expect": {"status": 200}}]}


class BrowserStep(FakeServerCase):
    def go(self, process, browser):
        code, r = self.run_process(process, inputs={}, browser=browser)
        return code, [x for x in self.lines() if x.get("step") == "s1"][-1]

    def test_step_runs_and_opens_the_screen_with_the_token(self):
        b = FakeBrowser()
        code, line = self.go(doc(elements=["order-list"], texts=["Work orders"]), b)
        self.assertEqual(0, code)
        self.assertEqual("pass", line["verdict"])
        self.assertEqual(self.base + "/admin/maintenance/orders", b.calls[0][0])
        self.assertIn("TOKEN_adm_", b.calls[0][1])
        self.assertNotIn(b.calls[0][1], (self.run_dir / "run.jsonl").read_text())

    def test_order_page_takes_the_id(self):
        b = FakeBrowser()
        code, _ = self.go(doc(screen="maintenance_order", id="o-1"), b)
        self.assertEqual(0, code)
        self.assertTrue(b.calls[0][0].endswith("/admin/maintenance/orders/o-1"))

    def test_refusals_are_typed(self):
        cases = [(doc(screen="nope"), "screen_unknown"),
                 (doc(screen="maintenance_order"), "id_missing"),
                 (doc(screen="maintenance_order", id="../x"), "id_missing")]
        for process, reason in cases:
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

    def test_driver_failure_is_an_error_line(self):
        code, line = self.go(doc(), FakeBrowser(fail=True))
        self.assertEqual(1, code)
        self.assertIn("driver_failed", line["error"])

    def test_default_driver_refuses_without_a_command(self):
        with mock.patch.dict(os.environ, {}, clear=False):
            os.environ.pop("BPM_BROWSER_CMD", None)
            code, line = self.go(doc(), None)
        self.assertEqual(1, code)
        self.assertIn("no_browser_command", line["error"])

    def test_default_driver_reads_json_from_the_command(self):
        cmd = f"{sys.executable} -c \"import json;print(json.dumps({{'elements':['order-list'],'text':'x'}}))\""
        with mock.patch.dict(os.environ, {"BPM_BROWSER_CMD": cmd}):
            code, line = self.go(doc(elements=["order-list"]), None)
        self.assertEqual(0, code)

    def test_validation_refuses_a_bad_spec(self):
        step = {"id": "s", "do": {"browser": {"screen": "x"}}}
        with self.assertRaises(runner.ConfigError):
            runner.validate_step(step, "t")


if __name__ == "__main__":
    unittest.main()
