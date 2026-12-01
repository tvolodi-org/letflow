"""T-3482: the cleanup of a run that never finished runs again at the next smoke start.

A run that died or a cleanup step that failed (a 503 of the admission gate) leaves a tenant behind: the run dir
holds the cleanup list, but nothing replayed it, so the tenant stayed active for ever. Every run now replays the
pending cleanups of its run-dir root before its own steps.

Two rules keep the replay away from a run that is still running (the rework of 30 Nov 2026):
a run marks its own run dir while it runs (`.run.lock`), and the records of a replay go to `replay.jsonl`
beside the log of the run, never into the log the engine judges.

A stub QA on 127.0.0.1, no network, no model.

Run: python3 -B -m unittest -v scripts/uat/tests/test_pending_cleanup.py   (from the repository root)
"""

import contextlib
import io
import json
import os
import stat
import sys
import tempfile
import threading
import time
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
    live_dir = None  # the run dir of the run that is running: its live marker is looked for here
    markers = []  # the state of the live marker at the time of every request

    def handle_any(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        path = self.path.split("?")[0]
        if type(self).live_dir is not None:
            type(self).markers.append((Path(type(self).live_dir) / runner.LIVE_MARKER).exists())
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
        Stub.live_dir = None
        Stub.markers = []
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

    def next_run(self, name="smoke-new"):
        out = io.StringIO()
        r = runner.Runner(PROCESS, base_url=self.base, tenant="bpm-default",
                          actors={"admin": {"user": "admin-user", "tenant": "bpm-default"}},
                          run_dir=self.root / name, out=out, poll_interval=0.01)
        return r.run(check_stable=False), r, out

    def mark_live(self, run_dir, age_s=0):
        """The marker of a run in flight (T-3482): the owner of the run holds it while it runs. A crashed run's
        marker is stale."""
        marker = Path(run_dir) / runner.LIVE_MARKER
        marker.write_text("")
        if age_s:
            old = time.time() - age_s
            os.utime(marker, (old, old))
        return marker

    def records(self, run_dir, name="run.jsonl"):
        path = Path(run_dir) / name
        if not path.exists():
            return []
        return [json.loads(x) for x in path.read_text().splitlines() if x.strip()]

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

    def test_the_records_of_the_replay_do_not_land_in_the_judged_log_of_the_foreign_run(self):
        """The engine judges a run by its run.jsonl (every fail/error record of it): a replay of another run
        writes into `replay.jsonl` beside it, never into it."""
        run_dir = self.earlier_run()
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        judged = [r for r in self.records(run_dir) if r.get("phase") == "cleanup"]
        self.assertEqual(judged, [])
        replayed = [r for r in self.records(run_dir, "replay.jsonl") if r.get("phase") == "cleanup"]
        self.assertEqual([r["phase"] for r in replayed], ["cleanup"])

    def test_a_failing_replay_does_not_redden_the_foreign_run(self):
        """A replay that fails (404: the resource is not there) is the replay's own fault, not the verdict of the
        run it cleans up."""
        run_dir = self.earlier_run()
        Stub.deactivate_status = 503
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertIn("STILL UNFINISHED", out.getvalue())
        self.assertEqual([r for r in self.records(run_dir) if r.get("verdict") in ("fail", "error")], [])

    def with_a_failed_retention_step(self):
        """A run dir whose retention step failed (T-3496): it is the one cleanup step that has not passed."""
        run_dir = self.earlier_run()
        entries = json.loads((run_dir / "cleanup.json").read_text())
        entries[0]["cleanup"] = [{"id": "c11", "actor": "admin", "do": {"tenant_retention": {"max_per_run": 5}},
                                  "expect": {"status": 200}}]
        (run_dir / "cleanup.json").write_text(json.dumps(entries))
        (run_dir / "run.jsonl").write_text(json.dumps({"phase": "cleanup", "step": "c11", "verdict": "error"}) + "\n")
        return run_dir

    def assert_retention_skipped(self, run_dir, log):
        last = [r for r in self.records(run_dir, log) if r.get("step") == "c11"][-1]
        self.assertEqual((last["verdict"], last["error"]), ("skipped", "a retention step is never replayed"))
        self.assertTrue(json.loads((run_dir / "cleanup.json").read_text())[0]["done"])

    def test_the_next_run_never_replays_a_retention_step(self):
        run_dir = self.with_a_failed_retention_step()
        with mock.patch("tenant_retention.execute", return_value={"lines": []}) as execute:
            code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        execute.assert_not_called()
        self.assert_retention_skipped(run_dir, "replay.jsonl")

    def test_the_cleanup_command_never_replays_a_retention_step(self):
        run_dir = self.with_a_failed_retention_step()
        r = runner.Runner([{"id": "cleanup", "steps": []}], base_url=self.base, tenant="bpm-default",
                          actors={"admin": {"user": "admin-user", "tenant": "bpm-default"}}, run_dir=run_dir,
                          out=io.StringIO(), poll_interval=0.01)
        with mock.patch("tenant_retention.execute", return_value={"lines": []}) as execute:
            r.replay_cleanup()
        execute.assert_not_called()
        self.assert_retention_skipped(run_dir, "run.jsonl")

    def test_a_run_that_is_in_flight_is_not_replayed(self):
        """A run that is running now is not a dead run: its cleanup belongs to the run that is running it."""
        run_dir = self.earlier_run()
        self.mark_live(run_dir)
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual(self.deactivations(), [])
        self.assertIn("the run is alive or died recently", out.getvalue())

    def test_the_cleanup_command_refuses_a_run_that_is_in_flight(self):
        """`runner.py cleanup <run dir>` is the operator's own request, but it must not touch a running run:
        the resources of that run are still coming."""
        run_dir = self.earlier_run()
        self.mark_live(run_dir)
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            code = runner.main(["cleanup", str(run_dir)])
        self.assertEqual(code, 2, err.getvalue())
        self.assertIn("is alive or died recently", err.getvalue())
        self.assertEqual(self.deactivations(), [])

    def test_a_crashed_run_whose_marker_is_stale_is_replayed(self):
        """The marker of a crashed run goes stale: the cleanup of that run is replayed again."""
        run_dir = self.earlier_run()
        self.mark_live(run_dir, age_s=7200)
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual(len(self.deactivations()), 1)
        self.assertIn("the cleanup ran again", out.getvalue())

    def test_the_run_holds_its_own_live_marker_while_it_runs(self):
        """The owner of a run marks its own run dir for the whole run and takes the marker away at the end."""
        Stub.live_dir = self.root / "smoke-new"
        code, runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertTrue(Stub.markers, "the run made no request")
        self.assertTrue(all(Stub.markers), "the live marker was not held while the run was running")
        self.assertFalse((runner_obj.run_dir / runner.LIVE_MARKER).exists(),
                         "the live marker of the finished run was left behind")

    def test_a_cleanup_with_nothing_left_to_run_leaves_the_pending_list(self):
        """Every cleanup step of the earlier run already passed: the run dir is written back and leaves the
        pending list, so no later smoke replays it again."""
        run_dir = self.earlier_run()
        with open(run_dir / "run.jsonl", "w", encoding="utf-8") as fh:
            fh.write(json.dumps({"phase": "cleanup", "step": "c3", "verdict": "pass", "process": "BP-OLD"}) + "\n")
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual(self.deactivations(), [])
        entry = json.loads((run_dir / "cleanup.json").read_text())[0]
        self.assertTrue(entry["done"], "the cleanup.json of the run dir was not written back")

    def test_a_step_a_replay_already_did_is_not_done_again(self):
        """The steps a replay did are read from the log of the replay: only the one that failed runs again."""
        run_dir = self.earlier_run()
        steps = json.loads((run_dir / "cleanup.json").read_text())[0]["cleanup"]
        steps.insert(0, {"id": "c1", "actor": "admin", "requires": ["slug"],
                         "do": {"api": "GET", "path": "/api/v1/definitions"}, "expect": {"status": 200}})
        (run_dir / "cleanup.json").write_text(json.dumps([{
            "process": "BP-OLD", "done": False, "cleaned": True,
            "ctx": {"tenant": "bpm-default", "slug": SLUG}, "cleanup": steps}]))
        Stub.deactivate_status = 503
        code, _runner_obj, out = self.next_run()
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual(len(self.deactivations()), 1)
        Stub.seen = []
        code, _runner_obj, out = self.next_run(name="smoke-new-2")
        self.assertEqual(code, 0, out.getvalue())
        self.assertEqual([c for c in Stub.seen if c[1].endswith("/definitions")], [],
                         "a step the replay had already done ran again")
        self.assertEqual(len(self.deactivations()), 1)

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
