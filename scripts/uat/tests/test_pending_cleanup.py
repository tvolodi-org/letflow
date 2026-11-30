"""T-3482: the cleanup of a run that never finished runs again at the next smoke start.

A run that died or a cleanup step that failed (a 503 of the admission gate) leaves a tenant behind: the run dir
holds the cleanup list, but nothing replayed it, so the tenant stayed active for ever. Every run now replays the
pending cleanups of its run-dir root before its own steps. A stub QA on 127.0.0.1, no network, no model.

Run: python3 -B -m unittest -v scripts/uat/tests/test_pending_cleanup.py   (from the repository root)
"""

import io
import json
import os
import stat
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import runner  # noqa: E402

SLUG = "uat-tmp-left-behind"
SESSION = "SESSION-TOKEN-CANARY-3482"

PROCESS = {
    "id": "BP-PENDING", "title": "the next run",
    "steps": [{"id": "s1", "actor": "admin", "do": {"api": "GET", "path": "/api/v1/things"},
               "expect": {"status": 200}}],
    "cleanup": [],
}


class Stub(BaseHTTPRequestHandler):
    seen = []  # (method, path)
    deactivate_status = 200

    def handle_any(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        path = self.path.split("?")[0]
        if path == "/health":
            status, doc = 200, {"status": "ok", "sha": "abc123"}
        else:
            type(self).seen.append((self.command, path))
            if path.endswith("/deactivate"):
                status = type(self).deactivate_status
                doc = {} if status == 200 else {"error": "internal_error"}
            else:
                status, doc = 200, {"rows": [], "items": [], "next_cursor": None}
        out = json.dumps(doc).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    do_GET = do_POST = do_DELETE = handle_any  # noqa: N815

    def log_message(self, *a):
        pass


class PendingCleanup(unittest.TestCase):
    def setUp(self):
        Stub.seen = []
        Stub.deactivate_status = 200
        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), Stub)
        threading.Thread(target=self.srv.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True).start()
        self.addCleanup(self.srv.server_close)
        self.addCleanup(self.srv.shutdown)
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        root = Path(self.tmp.name)
        scripts = root / "team" / "project" / "scripts"
        scripts.mkdir(parents=True)
        (scripts / "uat_creds.sh").write_text(f"#!/usr/bin/env bash\nprintf 'Token: {SESSION}\\n'\n")
        (scripts / "uat_creds.sh").chmod((scripts / "uat_creds.sh").stat().st_mode | stat.S_IXUSR)
        env = mock.patch.dict(os.environ, {"TEAM_ROOT": str(root / "team"), "no_proxy": "*"})
        env.start()
        self.addCleanup(env.stop)
        self.base = f"http://127.0.0.1:{self.srv.server_address[1]}"
        self.root = root / "uat-runs"
        self.root.mkdir()

    def earlier_run(self, done=False):
        """A run dir whose cleanup never finished (the deactivate got a 503)."""
        run_dir = self.root / "smoke-old"
        run_dir.mkdir()
        (run_dir / "meta.json").write_text(json.dumps({
            "run_id": "old", "label": "BP-OLD", "tenant": "bpm-default", "base_url": self.base,
            "health_url": self.base + "/health", "old_base_url": None,
            "actors": {"admin": {"user": "admin-user", "tenant": "bpm-default", "base_url": self.base}},
            "started": "2026-11-27T03:30:01Z", "processes": ["BP-OLD"]}))
        (run_dir / "cleanup.json").write_text(json.dumps([{
            "process": "BP-OLD", "done": done, "cleaned": True,
            "ctx": {"tenant": "bpm-default", "slug": SLUG},
            "cleanup": [{"id": "c3", "actor": "admin", "requires": ["slug"],
                         "do": {"api": "POST", "path": "/api/v1/tenants/${slug}/deactivate", "body": {}},
                         "expect": {"status": 200}}]}]))
        return run_dir

    def earlier_run_with_a_log(self):
        """A run dir whose cleanup ran and stopped at a failed step: the steps before it passed, the ones after it
        were skipped, and the failed one (the deactivate) is the only one that has to run again."""
        run_dir = self.earlier_run()
        steps = json.loads((run_dir / "cleanup.json").read_text())[0]["cleanup"]
        steps.insert(0, {"id": "c1", "actor": "admin", "requires": ["never_created"],
                          "do": {"api": "GET", "path": "/api/v1/definitions"}, "expect": {"status": 200}})
        steps.append({"id": "c7", "actor": "admin", "requires": ["slug"],
                      "do": {"api": "DELETE", "path": "/api/v1/outbound-destinations?channel=email"},
                      "expect": {"status": 204}})
        (run_dir / "cleanup.json").write_text(json.dumps([{
            "process": "BP-OLD", "done": False, "cleaned": True,
            "ctx": {"tenant": "bpm-default", "slug": SLUG}, "cleanup": steps}]))
        with open(run_dir / "run.jsonl", "w", encoding="utf-8") as fh:
            for step, verdict in (("c1", "skipped"), ("c3", "fail"), ("c7", "pass")):
                fh.write(json.dumps({"phase": "cleanup", "step": step, "verdict": verdict, "process": "BP-OLD"}) + "\n")
        return run_dir

    def next_run(self):
        out = io.StringIO()
        r = runner.Runner(PROCESS, base_url=self.base, tenant="bpm-default",
                          actors={"admin": {"user": "admin-user", "tenant": "bpm-default"}},
                          run_dir=self.root / "smoke-new", out=out, poll_interval=0.01)
        return r.run(check_stable=False), r, out

    def deactivations(self):
        return [c for c in Stub.seen if c[1].endswith("/deactivate")]

    def test_the_unfinished_cleanup_of_an_earlier_run_runs_again(self):
        run_dir = self.earlier_run()
        code, runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual(self.deactivations(), [("POST", f"/api/v1/tenants/{SLUG}/deactivate")])
        entry = json.loads((run_dir / "cleanup.json").read_text())[0]
        self.assertTrue(entry["done"])
        self.assertIn("the cleanup ran again", out.getvalue())

    def test_a_finished_cleanup_is_not_replayed(self):
        self.earlier_run(done=True)
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual(self.deactivations(), [])

    def test_the_records_of_the_replay_go_into_the_run_dir_they_belong_to(self):
        run_dir = self.earlier_run()
        _code, runner_obj, _out = self.next_run()
        old = [json.loads(x) for x in (run_dir / "run.jsonl").read_text().splitlines()] \
            if (run_dir / "run.jsonl").exists() else []
        new = [json.loads(x) for x in (runner_obj.run_dir / "run.jsonl").read_text().splitlines()]
        self.assertEqual([r["phase"] for r in old if r.get("phase") == "cleanup"], ["cleanup"])
        self.assertEqual([r["step"] for r in new if r.get("phase") == "cleanup"], [])
        self.assertEqual(runner_obj.pending_cleanups and True, True)

    def test_the_verdict_of_the_new_run_is_its_own(self):
        self.earlier_run()
        Stub.deactivate_status = 503
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())  # the replay of another run is not a step of this one
        self.assertIn("STILL UNFINISHED", out.getvalue())

    def test_another_run_holding_the_lock_skips_the_replay(self):
        run_dir = self.earlier_run()
        (run_dir / ".replay.lock").write_text("")
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual(self.deactivations(), [])
        self.assertIn("another run is replaying it", out.getvalue())

    def test_only_the_steps_that_never_finished_run_again(self):
        """The steps that passed and the ones that were skipped are left alone: a replay that ran them again
        would undo a finished cleanup."""
        run_dir = self.earlier_run_with_a_log()
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual(self.deactivations(), [("POST", f"/api/v1/tenants/{SLUG}/deactivate")])
        self.assertEqual([c for c in Stub.seen if c[1].endswith("/outbound-destinations")], [])
        self.assertEqual([c for c in Stub.seen if c[1].endswith("/definitions")], [])
        entry = json.loads((run_dir / "cleanup.json").read_text())[0]
        self.assertTrue(entry["done"])

    def test_a_masked_address_of_the_run_is_derived_from_its_tenant(self):
        """A run dir written before the runner kept the addresses holds `https://***`: the address of the tenant
        is then derived by the runner's own rule (the base url template), or the cleanup cannot run at all."""
        run_dir = self.earlier_run()
        meta = json.loads((run_dir / "meta.json").read_text())
        meta["base_url"] = "https://***"
        meta["actors"]["admin"]["base_url"] = "https://***"
        (run_dir / "meta.json").write_text(json.dumps(meta))
        template = f"http://127.0.0.1:{self.srv.server_address[1]}/{{tenant}}"
        with mock.patch.dict(os.environ, {"UAT_BASE_URL_TEMPLATE": template}):
            code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertIn("the address of the run was masked", out.getvalue())
        self.assertEqual(len(self.deactivations()), 1)

    def test_a_run_dir_without_a_base_url_and_without_a_tenant_is_reported_and_not_crashed(self):
        run_dir = self.earlier_run()
        meta = json.loads((run_dir / "meta.json").read_text())
        meta["base_url"] = ""
        meta["tenant"] = ""
        (run_dir / "meta.json").write_text(json.dumps(meta))
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertIn("names no base url", out.getvalue())


if __name__ == "__main__":
    unittest.main()
