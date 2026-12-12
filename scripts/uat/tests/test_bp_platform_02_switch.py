"""Tests of BP-PLATFORM-02-self-service-signup against both states of the sign-up switch (T-3349): with
LETFLOW_SIGNUP_ENABLED off (the state of QA, public sign-up stays off) every /api/signup route answers the app's
standard 404, the OFF check runs and the ON steps are skipped; with it on the ON steps run. The HTTP call is faked,
the runner is the real one. No network, no model.

Run: python3 -B -m unittest -v scripts/uat/tests/test_bp_platform_02_switch.py   (from the repository root)
"""

import io
import json
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import runner  # noqa: E402

FILE = HERE.parents[2] / "test" / "uat" / "processes" / "BP-PLATFORM-02-self-service-signup.json"
NOT_FOUND = (404, {"type": "about:blank", "title": "Not Found", "status": 404})
# the steps that need no mail trap (S5 reads the trap, so the fake HTTP call cannot answer it)
HTTP_STEPS = ("S1", "S1a", "S1b", "S2", "S3", "S4", "S11")


def app_off(method, path, body):
    return NOT_FOUND


def app_on(method, path, body):
    if path == "/api/signup/config":
        return 200, {"enabled": True, "languages": ["kk", "ru", "en"], "terms_version": "v1"}
    if body.get("terms_accepted") is False or "@" not in body["email"] or body.get("slug") == "admin":
        return 422, {"error": "invalid_request"}
    return 202, {"status": "check_your_mail"}


def proxy_404(method, path, body):
    return 404, "<html>404 Not Found</html>"


class Switch(unittest.TestCase):
    def play(self, app, only=None):
        sent = []

        def fake(method, url, headers, body, timeout=None):
            path = url.split("http://qa.invalid", 1)[1]
            sent.append((method, path))
            status, answer = app(method, path, body or {})
            if isinstance(answer, str):
                return status, None, answer  # not JSON: no parsed body
            return status, answer, json.dumps(answer)

        original = runner.http_call
        runner.http_call = fake
        self.addCleanup(setattr, runner, "http_call", original)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        process = json.loads(FILE.read_text())
        r = runner.Runner(process, base_url="http://qa.invalid", tenant="bpm-default", actors={}, run_dir=Path(tmp.name),
                          inputs={"verify_token": "x"}, out=io.StringIO())
        verdicts = {}
        for step in process["steps"]:
            if only and step["id"] not in only:
                continue
            r.run_step(step, "step")
        for line in (Path(r.run_dir) / "run.jsonl").read_text().splitlines():
            row = json.loads(line)
            if row.get("phase") == "step":
                verdicts[row["step"]] = row["verdict"]
        return verdicts, sent

    def test_switched_off_is_checked_and_the_rest_is_not_run(self):
        verdicts, sent = self.play(app_off)
        self.assertEqual(
            {"S1": "pass", "S1a": "skipped", "S1b": "pass", "S2": "skipped", "S3": "skipped", "S4": "skipped",
             "S5": "skipped", "S6": "blocked", "S7": "blocked", "S8": "blocked", "S9": "blocked", "S9a": "blocked",
             "S10": "blocked", "S11": "skipped"}, verdicts)
        self.assertEqual([("GET", "/api/signup/config"), ("POST", "/api/signup")], sent)

    def test_switched_on_runs_the_on_steps_and_not_the_off_check(self):
        verdicts, sent = self.play(app_on, only=HTTP_STEPS)
        self.assertEqual(
            {"S1": "pass", "S1a": "pass", "S1b": "skipped", "S2": "pass", "S3": "pass", "S4": "pass", "S11": "pass"},
            verdicts)

    def test_a_404_that_is_not_the_apps_own_is_red(self):
        verdicts, _ = self.play(proxy_404, only=("S1", "S1b"))
        self.assertEqual("fail", verdicts["S1b"])

    def test_the_off_probe_can_never_create_a_request(self):
        step = next(s for s in json.loads(FILE.read_text())["steps"] if s["id"] == "S1b")
        self.assertIs(False, step["do"]["body"]["terms_accepted"])
        self.assertEqual(["signup_on"], step["skip_if"])


if __name__ == "__main__":
    unittest.main()
