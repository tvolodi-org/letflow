"""Tests of T-2979, what the Client 1 load needs from the runner: page_through with another size parameter, over a POST
route and with its own file names; for_each over a saved upload response; a body file the run generated; wait_task with
the step's session; a first_signin session renewed on 401; route 3 sent to the actor's own host; and the extract of the
loaded balances.

Run: python3 -B -m unittest -v scripts/uat/tests/test_load_steps.py   (from the repository root)
"""
import io
import json
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import check_processes  # noqa: E402
import client1_workbook  # noqa: E402
import runner  # noqa: E402

IDS = ["11111111-1111-4111-8111-111111111111", "22222222-2222-4222-8222-222222222222"]


class Server(BaseHTTPRequestHandler):
    seen = []
    expired = set()
    link_status = 201

    def handle_any(self):
        size = int(self.headers.get("Content-Length") or 0)
        data = self.rfile.read(size) if size else b""
        auth = self.headers.get("Authorization")
        type(self).seen.append((self.command, self.path, auth, data))
        status, doc = 200, {"ok": True}
        if self.path == "/token":
            doc = {"access_token": "ACCESS-2", "refresh_token": "REFRESH-2"}
        elif auth == "Bearer invalid-uat-token" or (auth and auth.split(" ", 1)[1] in type(self).expired):
            status, doc = 401, {"error": "unauthorized"}
        elif self.path.startswith("/api/v1/rows"):
            more = "cursor=" not in self.path
            doc = {"rows": [{"id": len(type(self).seen)}], "next_cursor": "c 2" if more else None}
        elif self.path.startswith("/api/v1/export"):
            more = b"cursor" not in data
            doc = {"records": [{"record_id": "r"}], "next_cursor": "c2" if more else None}
        elif self.path == "/api/v1/links":
            status = type(self).link_status
        elif self.path.startswith("/api/v1/tasks/inbox"):
            doc = {"items": [{"id": "task-1", "status": "pending", "node_id": "approve", "instance_id": "inst-1"}]}
        elif self.path == "/api/v1/instances/inst-1":
            doc = {"variables": {"document_id": "doc-1"}}
        out = json.dumps(doc).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    do_GET = do_POST = do_PUT = do_DELETE = handle_any  # noqa: N815

    def log_message(self, *a):
        pass


class Base(unittest.TestCase):
    def setUp(self):
        Server.seen, Server.expired, Server.link_status = [], set(), 201
        self.srv = ThreadingHTTPServer(("127.0.0.1", 0), Server)
        threading.Thread(target=self.srv.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True).start()
        self.addCleanup(self.srv.server_close)
        self.addCleanup(self.srv.shutdown)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.url = f"http://127.0.0.1:{self.srv.server_address[1]}"

    def make(self, actors=None, base_url=None):
        r = runner.Runner({"id": "BP-T", "title": "t", "steps": [{}]}, base_url=base_url or self.url, tenant="t1",
                          actors=actors or {"admin": "adm"}, run_dir=self.root / "run", poll_interval=0.01,
                          out=io.StringIO(), body_dir=self.root / "uat", residue_check=False)
        (self.root / "run").mkdir(exist_ok=True)
        r.secrets["new_admin"] = "ACCESS-1"
        r.secret_values.add("ACCESS-1")
        return r

    def run_step(self, r, do, **kw):
        step = {"id": "s", "actor": "anonymous", "bearer": "new_admin", "do": do, "expect": {"status": 200}}
        step.update(kw)
        runner.validate_step(step, "BP-T")
        ok = r.run_step(step, "step")
        line = json.loads((self.root / "run" / "run.jsonl").read_text().splitlines()[-1])
        return ok, line


class Paging(Base):
    def test_t1_another_size_parameter(self):
        r = self.make()
        ok, line = self.run_step(r, {"page_through": {"path": "/api/v1/rows", "items": "rows", "size_param": "limit",
                                                      "page_size": 200, "save_as": "balances"}})
        self.assertTrue(ok, line)
        self.assertEqual([s[1] for s in Server.seen],
                         ["/api/v1/rows?limit=200", "/api/v1/rows?limit=200&cursor=c%202"])
        self.assertEqual(sorted(p.name for p in (self.root / "run/pages/balances").iterdir()),
                         ["page-001.json", "page-002.json"])

    def test_t2_a_post_route_pages_through_its_body(self):
        r = self.make()
        ok, line = self.run_step(r, {"page_through": {"api": "POST", "path": "/api/v1/export", "body": {},
                                                      "items": "records", "page_size": 200, "save_as": "export",
                                                      "file_prefix": "location_node"}})
        self.assertTrue(ok, line)
        self.assertEqual([(s[0], s[1], json.loads(s[3])) for s in Server.seen],
                         [("POST", "/api/v1/export", {"page_size": 200}),
                          ("POST", "/api/v1/export", {"page_size": 200, "cursor": "c2"})])
        self.assertEqual({s[2] for s in Server.seen}, {"Bearer ACCESS-1"})
        self.assertEqual(sorted(p.name for p in (self.root / "run/pages/export").iterdir()),
                         ["location_node-001.json", "location_node-002.json"])

    def test_t3_a_body_without_post_is_refused(self):
        with self.assertRaises(runner.ConfigError):
            runner.validate_step({"id": "s", "actor": "a", "do": {"page_through": {"path": "/api/v1/x", "body": {}}}},
                                 "BP-T")


class ForEach(Base):
    DO = {"for_each": {"responses": ["01-locations-01"], "api": "POST", "path": "/api/v1/links",
                       "body": {"location_id": "${item}", "idempotency_key": "k-${item}"}, "accept": [201]}}

    def saved(self, rows):
        d = self.root / "run" / "responses"
        d.mkdir(parents=True, exist_ok=True)
        (d / "01-locations-01.json").write_text(json.dumps({"results": rows}))

    def test_e1_one_call_per_row_with_the_session(self):
        r = self.make()
        self.saved([{"record_id": i} for i in IDS])
        ok, line = self.run_step(r, self.DO, expect={"status": 200, "json": {"$.calls": 2}})
        self.assertTrue(ok, line)
        self.assertEqual([json.loads(s[3]) for s in Server.seen],
                         [{"location_id": i, "idempotency_key": "k-" + i} for i in IDS])
        self.assertEqual({s[2] for s in Server.seen}, {"Bearer ACCESS-1"})
        self.assertNotIn("item", r.ctx)

    def test_e2_the_first_other_answer_ends_the_step(self):
        r = self.make()
        self.saved([{"record_id": i} for i in IDS])
        Server.link_status = 422
        ok, line = self.run_step(r, self.DO)
        self.assertFalse(ok)
        self.assertIn("item 1 of 2 answered 422", line["error"])
        self.assertEqual(len(Server.seen), 1)

    def test_e3_a_missing_response_or_id_is_an_error_without_a_call(self):
        r = self.make()
        ok, line = self.run_step(r, self.DO)
        self.assertIn("no usable saved response", line["error"])
        self.saved([{"record_id": None}])
        ok, line = self.run_step(r, self.DO)
        self.assertIn("without a record id", line["error"])
        self.saved([])
        ok, line = self.run_step(r, self.DO)
        self.assertIn("0 items", line["error"])
        self.assertEqual(Server.seen, [])

    def test_e4_the_checker_knows_item_and_the_route(self):
        step = {"id": "s", "do": self.DO}
        self.assertNotIn("item", check_processes.step_refs(step))
        self.assertEqual(check_processes.calls_of(step), [("POST", "/api/v1/links")])


class Sessions(Base):
    def test_s0_invalid_bearer_is_sent_without_refresh(self):
        r = self.make()
        step = {"id": "s", "actor": "anonymous", "bearer_invalid": True,
                "do": {"api": "GET", "path": "/api/v1/rows"}, "expect": {"status": 401}}
        runner.validate_step(step, "BP-T")
        ok = r.run_step(step, "step")
        self.assertTrue(ok)
        self.assertEqual([call[2] for call in Server.seen], ["Bearer invalid-uat-token"])

    def test_s0_invalid_bearer_can_be_sent_to_an_explicit_host(self):
        r = self.make()
        r.ctx["probe_host"] = self.url
        step = {"id": "s", "actor": "anonymous", "bearer_invalid": True, "bearer_base": "probe_host",
                "do": {"api": "GET", "path": "/api/v1/rows"}, "expect_refused": {"status": 401}}
        runner.validate_step(step, "BP-T")
        self.assertTrue(r.run_step(step, "step"))
        self.assertEqual(len(Server.seen), 1)
        self.assertEqual(Server.seen[0][2], "Bearer invalid-uat-token")

    def test_s1_wait_task_uses_the_step_session_on_every_call(self):
        r = self.make()
        ok, line = self.run_step(r, {"wait_task": {"for_document": "doc-1", "step": "approve", "within_s": 1},
                                     "claim": True, "complete": {"body": {}}})
        self.assertTrue(ok, line)
        self.assertEqual([s[1].split("?")[0] for s in Server.seen],
                         ["/api/v1/tasks/inbox", "/api/v1/instances/inst-1", "/api/v1/tasks/task-1/claim",
                          "/api/v1/tasks/task-1/complete"])
        self.assertEqual({s[2] for s in Server.seen}, {"Bearer ACCESS-1"})

    def test_s2_an_expired_session_is_renewed_once_and_nothing_secret_is_written(self):
        r = self.make()
        r.refreshers["new_admin"] = {"url": self.url + "/token", "client_id": "letflow-web", "token": "REFRESH-1"}
        Server.expired = {"ACCESS-1"}
        ok, line = self.run_step(r, {"api": "GET", "path": "/api/v1/x"})
        self.assertTrue(ok, line)
        self.assertEqual([(s[1], s[2]) for s in Server.seen],
                         [("/api/v1/x", "Bearer ACCESS-1"), ("/token", None), ("/api/v1/x", "Bearer ACCESS-2")])
        self.assertIn(b"grant_type=refresh_token", Server.seen[1][3])
        self.assertEqual(r.refreshers["new_admin"]["token"], "REFRESH-2")
        written = b"".join(f.read_bytes() for f in (self.root / "run").rglob("*") if f.is_file())
        for secret in (b"ACCESS-", b"REFRESH-"):
            self.assertNotIn(secret, written)

    def test_s3_a_401_without_a_refresh_token_stands(self):
        r = self.make()
        Server.expired = {"ACCESS-1"}
        ok, line = self.run_step(r, {"api": "GET", "path": "/api/v1/x"})
        self.assertFalse(ok)
        self.assertEqual(line["status"], 401)
        self.assertEqual(len(Server.seen), 1)

    def test_s4_route_3_goes_to_the_actors_own_host(self):
        # the base url of the run answers nothing: only the actor's host is the test server
        r = self.make(actors={"admin": {"user": "adm", "tenant": "p", "base_url": self.url}},
                      base_url="http://127.0.0.1:9")
        r.secrets["env:UAT_QA_PROVISIONER_CREDENTIAL"] = "CRED"
        status, _, _ = r.request("admin", "GET", "/admin/v1/tenants/x", bearer="env:UAT_QA_PROVISIONER_CREDENTIAL")
        self.assertEqual(status, 200)
        self.assertEqual(Server.seen[0][1:3], ("/admin/v1/tenants/x", "Bearer CRED"))


class GeneratedBody(Base):
    def test_g1_a_body_the_run_generated_is_read_from_the_run_directory(self):
        r = self.make()
        d = self.root / "run" / "generated-fixtures" / "client1" / "headers"
        d.mkdir(parents=True)
        (d / "H.json").write_text('{"kind": "opening"}')
        ok, line = self.run_step(r, {"api": "POST", "path": "/api/v1/x",
                                     "body_file": "generated/client1/headers/H.json"})
        self.assertTrue(ok, line)
        self.assertEqual(json.loads(Server.seen[0][3]), {"kind": "opening"})

    def test_g2_a_link_out_of_the_generated_set_is_refused(self):
        r = self.make()
        d = self.root / "run" / "generated-fixtures" / "client1"
        d.mkdir(parents=True)
        (self.root / "outside.json").write_text("{}")
        (d / "H.json").symlink_to(self.root / "outside.json")
        ok, line = self.run_step(r, {"api": "POST", "path": "/api/v1/x", "body_file": "generated/client1/H.json"})
        self.assertFalse(ok)
        self.assertIn("body_file_path_invalid", line["error"])
        self.assertEqual(Server.seen, [])

    def test_g3_the_loaded_balances_leave_out_exactly_the_dropped_rows(self):
        out = self.root / "set"
        client1_workbook.build(out)
        full = (out / "csv/balances.csv").read_text(encoding="utf-8").splitlines()
        kept = (out / "csv/balances-loaded.csv").read_text(encoding="utf-8").splitlines()
        gone = [line for line in full if line not in kept]
        self.assertEqual(len(gone), 4)
        for line in gone:
            self.assertRegex(line, r'"\d+,\d+"')  # the comma decimals the converter refuses
        self.assertEqual(len(full) - len(kept), 4)


if __name__ == "__main__":
    unittest.main()
