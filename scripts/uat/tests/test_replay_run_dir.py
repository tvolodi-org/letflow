"""T-3340: `runner.py cleanup <run dir>` replays an aborted run from the run dir alone.

The mask of the log (T-3311: the key `bearer_env` became `***_env`, a three-label host became `https://***`) must
never reach a file the replay reads. A secret value still reaches no file of the run dir. A stub QA, no network:
the host name of the stub is resolved to 127.0.0.1 by the test.

Run: python3 -B -m unittest -v scripts/uat/tests/test_replay_run_dir.py   (from the repository root)
"""

import contextlib
import io
import json
import os
import socket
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

CRED_ENV = "UAT_QA_PROVISIONER_CREDENTIAL"
CRED = "PROVISIONER-SECRET-CANARY-3340"
SESSION = "SESSION-TOKEN-CANARY-3340"
PASSWORD = "input-password-canary-3340"
# put together here so that no token-shaped literal stands in the file (the secret scan of the tree)
JWT = ".".join(("ey" + "JhbGciOiJub25lIn0", "ey" + "JzdWIiOiJjYW5hcnkifQ", "c2lnbmF0dXJl"))
LOOSE = "loose-bearer-canary-3340"
HOST = "qa.letflow.test"  # three labels: the shape the log mask reads as a token
TENANT_ID = "e98d60fa-0cf4-401b-b36f-a6fe63a00e91"
EMAIL = "first.admin@uat.letflow.internal"
PHONE_LIKE = "77012345678"


class Stub(BaseHTTPRequestHandler):
    seen = []  # (method, path, Host, Authorization)

    def handle_any(self):
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        if self.path == "/health":
            status, doc = 200, {"status": "ok", "sha": "abc123"}
        else:
            type(self).seen.append((self.command, self.path, self.headers.get("Host"),
                                    self.headers.get("Authorization")))
            if self.command == "DELETE":
                status, doc = 202, {"ok": True}
            else:
                status, doc = 200, {"items": []}
        out = json.dumps(doc).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(out)))
        self.end_headers()
        self.wfile.write(out)

    do_GET = do_POST = do_DELETE = handle_any  # noqa: N815

    def log_message(self, *a):
        pass


def delete(sid, path):
    return {"id": sid, "actor": "admin", "platform_route": True, "bearer_env": CRED_ENV,
            "do": {"api": "DELETE", "path": path}, "expect": {"status": 202}}


PROCESS = {
    "id": "BP-REPLAY", "title": "replay",
    "steps": [{"id": "r1", "actor": "admin", "do": {"api": "GET", "path": "/api/v1/things"},
               "expect": {"status": 200}}],
    "cleanup": [
        delete("c1", "/admin/v1/tenants/${tenant_id}"),
        delete("c2", "/admin/v1/people?email=${admin_email}&ref=${external_ref}&token=${this_token_id}"),
    ],
}


class ReplayFromTheRunDir(unittest.TestCase):
    def setUp(self):
        Stub.seen = []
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
        env = mock.patch.dict(os.environ, {CRED_ENV: CRED, "TEAM_ROOT": str(root / "team"), "no_proxy": "*"})
        env.start()
        self.addCleanup(env.stop)
        real = socket.getaddrinfo

        def resolve(host, *args, **kwargs):
            return real("127.0.0.1" if host == HOST else host, *args, **kwargs)

        dns = mock.patch.object(socket, "getaddrinfo", resolve)
        dns.start()
        self.addCleanup(dns.stop)
        self.netloc = f"{HOST}:{self.srv.server_address[1]}"
        self.base = f"http://{self.netloc}"
        self.run_dir = root / "run"

    def abort_after_the_steps(self):
        """A run that died after its steps: the baseline is recorded, the cleanup did not run."""
        actors = {"admin": {"user": "admin-user", "tenant": "bpm-default", "base_url": self.base}}
        inputs = {"tenant_id": TENANT_ID, "admin_email": EMAIL, "external_ref": PHONE_LIKE,
                  "this_token_id": "tok-17", "old_url": self.base + "/old", "password": PASSWORD,
                  "note": f"a Bearer {LOOSE} in prose", "leak": JWT}
        r = runner.Runner(PROCESS, base_url=self.base, tenant="bpm-default", actors=actors, run_dir=self.run_dir,
                          inputs=inputs, poll_interval=0.01, out=io.StringIO())
        self.run_dir.mkdir(parents=True)
        r.save_context()
        r.save_meta("now")
        self.assertTrue(r.preflight()[0])
        self.assertTrue(r.record_residue_baseline())
        r._save_safety_expectations()
        self.assertTrue(r.run_process(PROCESS))
        Stub.seen = []

    def load(self, name):
        return json.loads((self.run_dir / name).read_text())

    def assert_no_secret_in_any_file(self):
        for path in self.run_dir.rglob("*"):
            if path.is_file():
                text = path.read_text(errors="replace")
                for value in (CRED, SESSION, PASSWORD, JWT, LOOSE):
                    self.assertNotIn(value, text, f"{path.name} holds a secret")

    def test_the_files_the_replay_reads_keep_names_and_addresses(self):
        self.abort_after_the_steps()
        entry = self.load("cleanup.json")[0]
        self.assertEqual([s["bearer_env"] for s in entry["cleanup"]], [CRED_ENV, CRED_ENV])
        self.assertEqual(entry["cleanup"], PROCESS["cleanup"])
        for ctx in (entry["ctx"], self.load("context.json")):
            self.assertEqual(ctx["tenant_id"], TENANT_ID)
            self.assertEqual(ctx["admin_email"], EMAIL)
            self.assertEqual(ctx["external_ref"], PHONE_LIKE)
            self.assertEqual(ctx["this_token_id"], "tok-17")  # an id, not a token
            self.assertEqual(ctx["old_url"], self.base + "/old")
            self.assertEqual(ctx["password"], "***")
        self.assertEqual(self.load("meta.json")["actors"]["admin"]["base_url"], self.base)
        self.assertEqual(self.load("meta.json")["base_url"], self.base)
        self.assertEqual(self.load("platform_before.json")["bpm-default"]["actors"]["admin"]["base_url"], self.base)
        self.assert_no_secret_in_any_file()

    def test_the_replay_of_the_run_dir_alone_makes_the_recorded_calls(self):
        self.abort_after_the_steps()
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = runner.main(["cleanup", str(self.run_dir), "--poll-interval", "0.01"])
        self.assertEqual(code, 0, out.getvalue() + err.getvalue())
        deletes = [c for c in Stub.seen if c[0] == "DELETE"]
        self.assertEqual(deletes, [
            ("DELETE", f"/admin/v1/tenants/{TENANT_ID}", self.netloc, "Bearer " + CRED),
            ("DELETE", f"/admin/v1/people?email={EMAIL}&ref={PHONE_LIKE}&token=tok-17", self.netloc,
             "Bearer " + CRED),
        ])
        self.assertTrue(self.load("cleanup.json")[0]["done"])
        self.assertEqual(self.load("cleanup.json")[0]["cleanup"], PROCESS["cleanup"])
        self.assert_no_secret_in_any_file()


if __name__ == "__main__":
    unittest.main()
