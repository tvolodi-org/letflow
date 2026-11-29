"""T-3383: realms.txt of the run directory names EVERY realm a run made, for the reaper of infra.

The shipped cleanup steps of the scenarios are run against a stub tenant registry, by the run itself and by the
replay of an aborted run (`runner.py cleanup <run dir>`). A tenant without a realm and a refused creation write
nothing.

Run: python3 -B -m unittest -v scripts/uat/tests/test_realms_txt.py   (from the repository root)
"""

import contextlib
import io
import json
import os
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

PROCESSES = HERE.parents[2] / "test" / "uat" / "processes"
PROOF_ID = "0123abcd-4567-89ef-0123-456789abcdef"
OTHER_ID = "fedcba98-7654-3210-fedc-ba9876543210"
PROOF_REALM = "t-0123abcd456789ef0123"
OTHER_REALM = "t-fedcba9876543210fedc"


class Registry(BaseHTTPRequestHandler):
    tenants = {}  # slug -> the tenant the deactivate answers with; a slug that is not here was never created

    def do_GET(self):  # noqa: N802
        self.reply(200, {"status": "ok", "sha": "abc123", "items": []})

    def do_POST(self):  # noqa: N802
        self.rfile.read(int(self.headers.get("Content-Length") or 0))
        parts = self.path.strip("/").split("/")
        if self.path == "/api/v1/onboarding":
            return self.reply(409, {"error": "conflict"})
        tenant = type(self).tenants.get(parts[-2])
        if tenant is None:
            return self.reply(404, {"error": "not_found"})
        if parts[-1] == "purge":
            return self.reply(200, {"tenant_id": tenant["id"], "status": "deleted"})
        return self.reply(200, dict(tenant, slug=parts[-2], status="inactive"))

    def reply(self, status, doc):
        data = json.dumps(doc).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *args):
        pass


def shipped_cleanup(name, *ids):
    doc = json.loads((PROCESSES / f"{name}.json").read_text(encoding="utf-8"))
    steps = [s for s in doc["cleanup"] if s["id"] in ids]
    assert [s["id"] for s in steps] == list(ids), f"{name}: cleanup steps {ids}"
    return steps


class RealmsTxt(unittest.TestCase):
    def setUp(self):
        self.registry = type("R", (Registry,), {"tenants": {}})
        server = ThreadingHTTPServer(("127.0.0.1", 0), self.registry)
        threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True).start()
        self.addCleanup(server.server_close)
        self.addCleanup(server.shutdown)
        self.base = f"http://127.0.0.1:{server.server_address[1]}"
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        scripts = root / "team" / "project" / "scripts"
        scripts.mkdir(parents=True)
        (scripts / "uat_creds.sh").write_text("#!/usr/bin/env bash\nprintf 'Token: stub-session\\n'\n")
        env = mock.patch.dict(os.environ, {"TEAM_ROOT": str(root / "team"), "no_proxy": "*"})
        env.start()
        self.addCleanup(env.stop)
        self.run_dir = root / "run"
        self.realms = self.run_dir / "realms.txt"

    def tenant(self, slug, tenant_id, realm):
        self.registry.tenants[slug] = {"id": tenant_id, "idp_realm_id": realm}

    def runner_for(self, process, inputs):
        actors = {"admin": {"user": "adm", "tenant": "bpm-default", "base_url": self.base}}
        return runner.Runner(process, base_url=self.base, tenant="bpm-default", actors=actors, run_dir=self.run_dir,
                             inputs=inputs, poll_interval=0.01, out=io.StringIO(), residue_check=False)

    def run_cleanup(self, name, ids, inputs, steps=()):
        process = {"id": "R", "steps": list(steps), "cleanup": shipped_cleanup(name, *ids)}
        for step in process["cleanup"]:
            runner.validate_step(step, step["id"])
        return self.runner_for(process, inputs).run()

    def log(self):
        return (self.run_dir / "run.jsonl").read_text()

    def test_two_created_tenants_write_two_lines(self):
        self.tenant("uat-tmp-aaaa", PROOF_ID, PROOF_REALM)
        self.tenant("uat-tmp-cccc", OTHER_ID, OTHER_REALM)
        code = self.run_cleanup("BP-PLATFORM-01-register-tenant", ("c3", "c3p", "c5", "c5p"),
                                {"slug1": "uat-tmp-aaaa", "slug3": "uat-tmp-cccc"})
        self.assertEqual(0, code, self.log())
        # newest cleanup step first is not promised: the file is a set of names, one per line
        self.assertEqual([PROOF_REALM, OTHER_REALM], self.realms.read_text().splitlines())

    def test_the_replay_of_an_aborted_run_writes_them_too(self):
        self.tenant("uat-tmp-aaaa", PROOF_ID, PROOF_REALM)
        self.tenant("uat-tmp-cccc", OTHER_ID, OTHER_REALM)
        process = {"id": "R", "steps": [{"id": "s1", "actor": "admin", "do": {"api": "GET", "path": "/x"},
                                         "expect": {"status": 200}}],
                   "cleanup": shipped_cleanup("BP-PLATFORM-01-register-tenant", "c3", "c5")}
        r = self.runner_for(process, {"slug1": "uat-tmp-aaaa", "slug3": "uat-tmp-cccc"})
        self.run_dir.mkdir(parents=True)
        r.save_context()
        r.save_meta("now")
        self.assertTrue(r.preflight()[0])
        r._save_safety_expectations()
        self.assertTrue(r.run_process(process))  # the run died here: its cleanup never ran
        self.assertFalse(self.realms.exists())
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            runner.main(["cleanup", str(self.run_dir), "--poll-interval", "0.01"])
        self.assertTrue(self.realms.exists(), out.getvalue() + err.getvalue())
        self.assertEqual([PROOF_REALM, OTHER_REALM], self.realms.read_text().splitlines())

    def test_a_refused_creation_writes_no_file(self):
        refused = {"id": "F6", "actor": "admin", "do": {"api": "POST", "path": "/api/v1/onboarding", "body": {}},
                   "expect": {"status": 202}, "save": {"slug3": "$.slug"}}
        self.run_cleanup("BP-PLATFORM-01-register-tenant", ("c5",), {}, steps=[refused])
        self.assertIn('"skipped"', self.log())
        self.assertFalse(self.realms.exists())

    def test_a_tenant_the_registry_does_not_have_writes_no_file(self):
        self.run_cleanup("BP-PLATFORM-01-register-tenant", ("c3", "c4", "c5", "c6"),
                         {f"slug{n}": f"uat-tmp-none{n}" for n in (1, 3, 4)} | {"slug2": "uat-tmp-none2"})
        self.assertFalse(self.realms.exists())

    def test_a_tenant_without_a_made_realm_writes_no_file(self):
        # E1, F6 and G3 run a graph that makes no realm: the tenant answers null, or the realm it was given
        self.tenant("uat-tmp-bbbb", PROOF_ID, None)
        self.tenant("uat-tmp-cccc", OTHER_ID, None)
        self.tenant("uat-tmp-dddd", OTHER_ID, "bpm-default")  # not a realm the provisioner made
        code = self.run_cleanup("BP-PLATFORM-01-register-tenant", ("c4", "c5", "c6"),
                                {"slug2": "uat-tmp-bbbb", "slug3": "uat-tmp-cccc", "slug4": "uat-tmp-dddd"})
        self.assertEqual(0, code, self.log())
        self.assertFalse(self.realms.exists())

    def test_every_tenant_of_the_platform_leg_with_a_made_realm_is_recorded(self):
        for n, slug in enumerate(("uat-tmp-bbbb", "uat-tmp-cccc", "uat-tmp-dddd")):
            self.tenant(slug, OTHER_ID, f"t-{n:020x}")
        self.run_cleanup("BP-PLATFORM-01-register-tenant", ("c4", "c5", "c6"),
                         {"slug2": "uat-tmp-bbbb", "slug3": "uat-tmp-cccc", "slug4": "uat-tmp-dddd"})
        self.assertEqual({f"t-{n:020x}" for n in range(3)}, set(self.realms.read_text().splitlines()))

    def test_the_route_with_a_first_administrator_records_also_an_unbound_realm(self):
        # the process makes the realm before it binds it: a failed bind leaves a realm and a null id
        self.tenant("uat-tmp-aaaa", PROOF_ID, None)
        self.tenant("uat-tmp-cccc", OTHER_ID, None)
        self.run_cleanup("BP-PLATFORM-26-no-bypass", ("c1", "c2"),
                         {"slug1": "uat-tmp-aaaa", "slug2": "uat-tmp-cccc"})
        self.assertEqual([PROOF_REALM], self.realms.read_text().splitlines())

    def test_the_sign_up_and_lifecycle_cleanups_record_their_realm(self):
        signup = {"id": "R", "steps": [], "cleanup": shipped_cleanup("BP-PLATFORM-02-self-service-signup", "c1")}
        r = self.runner_for(signup, {})
        self.tenant(f"uat-tmp-{r.run_id}", PROOF_ID, None)  # the sign-up makes a realm: recorded also unbound
        r.run()
        self.tenant("uat-tmp-cccc", OTHER_ID, OTHER_REALM)
        self.run_cleanup("BP-PLATFORM-02-tenant-lifecycle-process", ("c1",), {"slug1": "uat-tmp-cccc"})
        self.assertEqual([PROOF_REALM, OTHER_REALM], self.realms.read_text().splitlines())

    def test_every_scenario_cleanup_that_retires_a_tenant_of_the_run_records_its_realm(self):
        missing = []
        for path in sorted(PROCESSES.glob("*.json")):
            for step in json.loads(path.read_text(encoding="utf-8")).get("cleanup") or []:
                do = step.get("do") or {}
                target = str(do.get("path") or "")
                # the run's own tenants only (a variable in the path): the permanent fixture tenant is never reaped
                if do.get("api") == "POST" and target.startswith("/api/v1/tenants/") \
                        and target.endswith("/deactivate") and "${" in target and "record_realm" not in step:
                    missing.append(f"{path.stem} {step['id']}")
        self.assertEqual([], missing)


class RecordRealmSpec(unittest.TestCase):
    def step(self, conf):
        return {"id": "c", "actor": "admin", "do": {"api": "POST", "path": "/t"}, "expect": {"status": 200},
                "record_realm": conf}

    def test_the_two_forms_are_accepted_and_nothing_else(self):
        for conf in ({"tenant_id": "$.id"}, {"realm": "$.idp_realm_id"}):
            runner.validate_step(self.step(conf), "c")
        for conf in ({}, {"realm": "idp_realm_id"}, {"slug": "$.slug"},
                     {"tenant_id": "$.id", "realm": "$.idp_realm_id"}):
            with self.assertRaises(runner.ConfigError, msg=conf):
                runner.validate_step(self.step(conf), "c")

    def test_only_a_made_realm_name_reaches_the_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            r = runner.Runner({"id": "R", "steps": []}, base_url="http://127.0.0.1:1", tenant="bpm-default",
                              actors={}, run_dir=Path(tmp), out=io.StringIO())
            for value in ("***", "master", "bpm-default", None, 7, PROOF_REALM + "\nx"):
                r._record_realm({"realm": "$.idp_realm_id"}, {"idp_realm_id": value}, {})
            self.assertFalse((Path(tmp) / "realms.txt").exists())


if __name__ == "__main__":
    unittest.main()
