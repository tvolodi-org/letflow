"""T-3316: the read timeout of a step (`timeout_s`).

A route that holds its answer before it answers it (the provisioner route 3, `POST /admin/v1/tenants`, holds a
create up to LETFLOW_PROVISIONER_CREATE_WAIT_SECONDS before its 202) cannot be read with the default 30 s: the
runner has to be able to wait longer for THAT step and for no other. `timeout_s` on a step is that wait, a number
of 1..120 s; the default of a step without it stays 30 s.

The server of the test answers its one slow path after 35 s: a step with `timeout_s: 60` reads that answer, the
same step without it gives up at the default 30 s.

Run: python3 -B -m unittest -v scripts/uat/tests/test_step_timeout.py   (from the repository root)
"""

import importlib.util
import io
import json
import sys
import tempfile
import threading
import time
import unittest
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import runner  # noqa: E402
from fakes import FakeServerCase  # noqa: E402

SLOW_PATH = "/api/v1/slow"
ANSWER_DELAY_S = 35.0  # the server holds its answer longer than the default read timeout (30 s)


class Slow(BaseHTTPRequestHandler):
    """GET /api/v1/slow: the answer comes after `delay` seconds (the server holds it). Every other path is
    answered at once."""

    delay = ANSWER_DELAY_S

    def do_GET(self):  # noqa: N802
        try:
            if self.path == "/health":
                return self.reply({"status": "ok", "sha": "abc123"})
            if self.path.split("?")[0] == SLOW_PATH:
                time.sleep(type(self).delay)
                return self.reply({"status": "accepted", "tenant_id": "t1"})
            return self.reply({"items": [], "count": 0})
        except (BrokenPipeError, ConnectionResetError):
            pass  # the client gave up (its read timeout): the answer has nowhere to go

    def reply(self, doc):
        data = json.dumps(doc).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


def slow_step(**keys):
    """A step that reads the slow path of the server."""
    step = {"id": "s1", "actor": "admin", "do": {"api": "GET", "path": SLOW_PATH},
            "expect": {"status": 200, "json": {"$.status": "accepted"}}}
    step.update(keys)
    return step


class TimeoutSpy:
    """The timeout of every urlopen call of the runner, with the address of the call."""

    def __init__(self):
        self.calls = []
        self._real = None

    def __enter__(self):
        real = urllib.request.urlopen

        def spy(request, timeout=None, *args, **kwargs):
            self.calls.append((getattr(request, "full_url", ""), timeout))
            return real(request, timeout=timeout, *args, **kwargs)

        self._real = urllib.request.urlopen
        urllib.request.urlopen = spy
        return self

    def __exit__(self, *exc):
        urllib.request.urlopen = self._real
        return False

    def timeouts_of(self, path):
        return [t for url, t in self.calls if path in url]


class SlowAnswer(FakeServerCase):
    """The runner plays a step whose answer comes late.

    The two cases play at the same moment against the same server: the step that waits 60 s reads the answer
    of the server (35 s), the same step without a timeout gives up at the default (30 s). Together they cost
    the 35 s of the server and not 35 + 30 s: the suite of the UAT tooling runs in ONE System.cmd
    (test/scripts/uat_tooling_test.exs) and its wall clock is a CI cost.
    """

    def setUp(self):
        super().setUp()
        handler = type("H", (Slow,), {"delay": ANSWER_DELAY_S})
        self.slow = ThreadingHTTPServer(("127.0.0.1", 0), handler)
        threading.Thread(target=self.slow.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True).start()
        self.addCleanup(self.slow.server_close)
        self.addCleanup(self.slow.shutdown)
        self.slow_url = f"http://127.0.0.1:{self.slow.server_address[1]}"
        self.actors = {"admin": {"user": "admin-user", "tenant": "bpm-default", "base_url": self.slow_url}}

    def run_in(self, run_dir, *steps):
        out = io.StringIO()
        process = {"id": "SLOW", "steps": list(steps), "residue_check": False}
        r = runner.Runner(process, base_url=self.base, tenant="qoimeks-qa2", actors=self.actors,
                          run_dir=run_dir, inputs={}, poll_interval=0.01, out=out)
        return r.run()

    def row_of(self, run_dir, step_id="s1"):
        lines = [json.loads(x) for x in (run_dir / "run.jsonl").read_text(encoding="utf-8").splitlines()]
        return next(x for x in lines if x["phase"] == "step" and x["step"] == step_id)

    def test_the_step_timeout_reads_the_late_answer_and_the_default_gives_up_on_it(self):
        # the server answers after 35 s. The step with `timeout_s: 60` reads that answer; the same step
        # without a timeout gives up at the default (30 s) before it comes.
        with_dir = Path(self.tmp.name) / "run-with"
        without_dir = Path(self.tmp.name) / "run-without"
        codes = {}

        def play(name, run_dir, *steps):
            codes[name] = self.run_in(run_dir, *steps)

        threads = [
            threading.Thread(target=play, args=("with", with_dir, slow_step(timeout_s=60))),
            threading.Thread(target=play, args=("without", without_dir, slow_step())),
        ]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join()

        with self.subTest(case="a step that waits longer reads the late answer"):
            self.assertEqual(0, codes["with"])
            self.assertEqual("pass", self.row_of(with_dir)["verdict"])
        with self.subTest(case="without a timeout the default gives up on the late answer"):
            self.assertEqual(1, codes["without"])
            row = self.row_of(without_dir)
            self.assertEqual("error", row["verdict"])
            self.assertIn("timed out", row["error"])


class TimeoutValue(FakeServerCase):
    """The value of `timeout_s`: what the runner does with it and what it refuses."""

    def run_it(self, *steps):
        out = io.StringIO()
        process = {"id": "SLOW", "steps": list(steps), "residue_check": False}
        r = runner.Runner(process, base_url=self.base, tenant="qoimeks-qa2", actors={"admin": "admin-user"},
                          run_dir=self.run_dir, inputs={}, poll_interval=0.01, out=out)
        return r.run()

    def test_the_default_of_a_step_is_the_read_timeout_of_the_runner(self):
        self.assertEqual(30, runner.HTTP_TIMEOUT_S)
        self.assertEqual(30, runner.step_timeout_s({}))
        self.assertEqual(30, runner.step_timeout_s({"id": "s1"}))

    def test_the_timeout_of_the_step_reaches_the_socket(self):
        with TimeoutSpy() as spy:
            self.run_it(slow_step(timeout_s=45))
        self.assertIn(45, spy.timeouts_of(SLOW_PATH))

    def test_a_step_without_a_timeout_uses_the_default_on_the_socket(self):
        with TimeoutSpy() as spy:
            self.run_it(slow_step())
        self.assertIn(30, spy.timeouts_of(SLOW_PATH))

    def test_a_timeout_above_the_cap_is_refused(self):
        with self.assertRaises(runner.ConfigError) as caught:
            runner.validate_step(slow_step(timeout_s=200), "s1")
        self.assertIn("timeout_s", str(caught.exception))

    def test_a_timeout_of_zero_or_a_text_is_refused(self):
        for value in (0, -1, "60", True, None):
            with self.assertRaises(runner.ConfigError):
                runner.validate_step(slow_step(timeout_s=value), "s1")

    def test_a_timeout_that_is_not_a_finite_number_is_refused(self):
        # a JSON file can carry a 400-digit number (or 1e400, or NaN): the file is refused and the runner
        # does not crash on it. The checkers catch only ConfigError, so an exception of their own would
        # break them with a traceback instead of a problem line.
        for value in (10 ** 400, -10 ** 400, float("inf"), float("nan")):
            with self.subTest(value=repr(value)[:40]):
                with self.assertRaises(runner.ConfigError):
                    runner.step_timeout_s(slow_step(timeout_s=value))
                with self.assertRaises(runner.ConfigError):
                    runner.validate_step(slow_step(timeout_s=value), "s1")

    def test_the_static_check_refuses_a_timeout_that_is_not_a_finite_number(self):
        import check_processes

        problems = []
        process = {"id": "SLOW", "steps": [slow_step(timeout_s=10 ** 400)]}
        check_processes.check_process(process, "SLOW", roles=None, routes=None, available=set(), strict=False,
                                      problems=problems)
        self.assertTrue(any("timeout_s" in p for p in problems), problems)

    def test_a_timeout_inside_the_range_is_accepted(self):
        for value in (1, 30, 60, 120, 90.5):
            runner.validate_step(slow_step(timeout_s=value), "s1")
            self.assertEqual(value, runner.step_timeout_s(slow_step(timeout_s=value)))

    def test_the_static_check_refuses_a_timeout_above_the_cap(self):
        import check_processes

        problems = []
        process = {"id": "SLOW", "steps": [slow_step(timeout_s=200)]}
        check_processes.check_process(process, "SLOW", roles=None, routes=None, available=set(), strict=False,
                                      problems=problems)
        self.assertTrue(any("timeout_s" in p for p in problems), problems)

    def test_the_static_check_accepts_a_timeout_inside_the_range(self):
        import check_processes

        problems = []
        process = {"id": "SLOW", "steps": [slow_step(timeout_s=60)]}
        check_processes.check_process(process, "SLOW", roles=None, routes=None, available=set(), strict=False,
                                      problems=problems)
        self.assertEqual([], [p for p in problems if "timeout_s" in p])


class CatalogRefuses(unittest.TestCase):
    """The catalog names the scenario files, so it refuses a scenario with a bad `timeout_s` too."""

    @staticmethod
    def catalog():
        spec = importlib.util.spec_from_file_location("check_catalog", HERE.parent / "check_catalog.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod

    def entry(self, scenario):
        return {"id": "BP-SLOW-01", "area": "slow", "title": "A slow answer", "description": "d",
                "actors": [{"role": "admin", "permission": "read"}], "preconditions": [], "inputs": [],
                "outputs": [], "refusals": [], "tasks": [{"actor": "admin"}], "scenario": scenario,
                "status": "partial"}

    def scenario_file(self, root, timeout_s):
        path = root / "test/uat/processes/SLOW.json"
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps({"id": "SLOW", "steps": [slow_step(timeout_s=timeout_s)]}), encoding="utf-8")
        return "test/uat/processes/SLOW.json"

    def test_the_catalog_refuses_a_scenario_with_a_timeout_above_the_cap(self):
        cc = self.catalog()
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            scenario = self.scenario_file(root, 200)
            errors = []
            cc.validate_entry(root, "slow.json", "slow", self.entry(scenario), errors)
            self.assertTrue(any("timeout_s" in e for e in errors), errors)

    def test_the_catalog_accepts_a_scenario_with_a_timeout_inside_the_range(self):
        cc = self.catalog()
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            scenario = self.scenario_file(root, 75)
            errors = []
            cc.validate_entry(root, "slow.json", "slow", self.entry(scenario), errors)
            self.assertEqual([], [e for e in errors if "timeout_s" in e])

    def test_the_catalog_refuses_a_scenario_with_a_timeout_that_is_not_a_finite_number(self):
        cc = self.catalog()
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            scenario = self.scenario_file(root, 10 ** 400)
            errors = []
            cc.validate_entry(root, "slow.json", "slow", self.entry(scenario), errors)
            self.assertTrue(any("timeout_s" in e for e in errors), errors)


class PollKeepsItsBounds(FakeServerCase):

    def test_the_poll_window_is_not_changed_by_the_timeout_of_the_step(self):
        # the expect can never hold (the fake answers 404), so the poll reads until its own window is over:
        # with a timeout_s of 120 s the step still gives up at within_s, not at the timeout of the step
        doc = {"id": "s1", "actor": "admin", "do": {"api": "GET", "path": "/api/v1/instances/i1"},
               "expect": {"status": 200}, "poll": {"within_s": 0.3, "interval_s": 0.01}, "timeout_s": 120}
        runner.validate_step(doc, "s1")
        self.assertEqual(120, runner.step_timeout_s(doc))
        out = io.StringIO()
        process = {"id": "POLL", "steps": [doc], "residue_check": False}
        r = runner.Runner(process, base_url=self.base, tenant="qoimeks-qa2", actors={"admin": "admin-user"},
                          run_dir=self.run_dir, inputs={}, poll_interval=0.01, out=out)
        started = time.monotonic()
        code = r.run()
        elapsed = time.monotonic() - started
        row = next(x for x in self.lines() if x["phase"] == "step" and x["step"] == "s1")
        self.assertEqual(1, code)
        self.assertEqual("fail", row["verdict"])
        self.assertGreater(row["polls"], 1)
        # the window of the poll (0.3 s), not the timeout of the step (120 s)
        self.assertLess(elapsed, 30)


if __name__ == "__main__":
    unittest.main()
