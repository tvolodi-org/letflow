"""Tests of the first_signin step: the first administrator of a tenant made during the run signs in for the first
time (temporary password from the mail trap, forced password change at the identity provider, token of the new
realm). A fake trap and a fake realm, no network beyond them.

Class table (path, trigger, effect, replay, logged/stored):
  path                      trigger                      effect                                replay                     logged / stored
  mail trap search          step first_signin            picks the mail by recipient+subject   polls until within_s       recipient masked, mail id only
  mail body                 the picked mail              temporary password cut out of it      never stored               registered secret, never written
  idp auth page + form      temporary password           sign-in form, then password-change    cookies in memory          nothing but the typed reason
  idp password change       password made in memory      code in a redirect (PKCE)             a replay mints a new one   registered secret
  idp profile page          UPDATE/VERIFY_PROFILE        fixed names + the recipient           answered once              page kind only
  page kinds                any sign-in                  sign-in, password-new, profile, none  per step                   record["pages"], no value
  realms.txt                step with record_realm       t-<20 hex> of the tenant id           one line per realm         a realm name, nothing else
  idp token endpoint        code + verifier              access token of the new realm         kept in self.secrets       registered secret, "bearer" only
  failure in the middle     missing mail / policy / ...  RunnerError "first_signin refused: x" step fails, run goes on   typed reason, no secret

Run: python3 -B -m unittest -v scripts/uat/tests/test_first_signin.py   (from the repository root)
"""

import io
import json
import os
import re
import sys
import tempfile
import threading
import unittest
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest import mock

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import runner  # noqa: E402
from fakes import FakeServerCase, FakeTrapCase  # noqa: E402

RECIPIENT = "first.admin@new-tenant.example"
SUBJECT = "Your account"
TEMP = "TempCanary-7Q2xZ"
NEW = "NewCanary-9K4wV!"
TOKEN = "eyJhbGciOiJub25lIn0.TOKENCANARY.sig"
CODE = "CODECANARY123"
REALM = "new-tenant"


# the real mail of the product (Letflow.Signup.Messages.first_credential "en"): its intro also says
# "temporary password"
REAL_MAIL = ("Your workspace account has been created. Use this temporary password to sign in:\n\n"
             f"User name: {RECIPIENT}\nTemporary password: {TEMP}\n\n"
             "You must change the password at first sign-in. A second message with your workspace link will follow.")


class FakeRealm:
    """A realm whose first administrator must change the temporary password. Faults: policy, reject_temp.
    profile: "after" / "before" shows the update-profile page after / instead of first the password page,
    "stuck" never accepts it; no_action: the sign-in answers with the code at once."""

    def __init__(self):
        self.policy_min = 8
        self.reject_temp = False
        self.password = None
        self.profile = None
        self.profile_form = None
        self.no_action = False
        self.seen = []


def realm_handler(state):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def send(self, status, body="", location=None, ctype="text/html"):
            data = body.encode()
            self.send_response(status)
            if location:
                self.send_header("Location", location)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)

        def do_GET(self):
            base = f"/realms/{REALM}/protocol/openid-connect"
            parts = urllib.parse.urlsplit(self.path)
            if parts.path == base + "/auth":
                state.seen.append(urllib.parse.parse_qs(parts.query))
                return self.send(200, f'<form action="{base}/login?s=1&amp;t=2" method="post"></form>')
            self.send(404)

        def do_POST(self):
            base = f"/realms/{REALM}/protocol/openid-connect"
            length = int(self.headers.get("Content-Length") or 0)
            form = {k: v[0] for k, v in urllib.parse.parse_qs(self.rfile.read(length).decode()).items()}
            path = urllib.parse.urlsplit(self.path).path
            change_page = f'<form action="{base}/change"><input name="password-new"></form>'
            profile_page = (f'<form id="kc-update-profile-form" action="{base}/profile">'
                            '<input type="text" name="firstName"><input type="text" name="lastName">'
                            '<input type="text" name="email"></form>')
            done = f"https://app.example/?code={CODE}&state=x"
            if path == base + "/login":
                if state.reject_temp or form.get("password") != TEMP:
                    return self.send(200, '<form action="%s/login"><p>Invalid password</p></form>' % base)
                if state.no_action:
                    return self.send(302, location=done)
                return self.send(200, profile_page if state.profile == "before" else change_page)
            if path == base + "/profile":
                state.profile_form = form
                if state.profile == "stuck":
                    return self.send(200, profile_page)
                if state.profile == "before":
                    return self.send(200, change_page)
                return self.send(302, location=done)
            if path == base + "/change":
                new = form.get("password-new")
                if new != form.get("password-confirm") or len(new or "") < state.policy_min:
                    return self.send(200, f'<form action="{base}/change"><input name="password-new">too short</form>')
                state.password = new
                if state.profile in ("after", "stuck"):
                    return self.send(200, profile_page)
                return self.send(302, location=done)
            if path == base + "/token":
                if form.get("code") == CODE and form.get("code_verifier"):
                    return self.send(200, json.dumps({"access_token": TOKEN}), ctype="application/json")
                return self.send(400, "{}", ctype="application/json")
            self.send(404)

    return Handler


class FirstSignin(FakeServerCase, FakeTrapCase):
    def setUp(self):
        super().setUp()
        self.trap_url = self.start_trap()
        self.realm = FakeRealm()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), realm_handler(self.realm))
        threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.01}, daemon=True).start()
        self.addCleanup(lambda: (self.server.shutdown(), self.server.server_close()))
        env = mock.patch.dict(os.environ, {"BPM_IDP_BASE_URL": f"http://127.0.0.1:{self.server.server_address[1]}"})
        env.start()
        self.addCleanup(env.stop)
        self.trap.add(SUBJECT, RECIPIENT, body=f"Welcome.\nTemporary password: {TEMP}\nPlease sign in.")

    def doc(self, **spec):
        body = {"realm": REALM, "recipient": RECIPIENT, "subject": SUBJECT, "within_s": 1, "interval_s": 0.05,
                "redirect_uri": "https://app.example/"}
        body.update(spec)
        return {"id": "FS", "steps": [{"id": "s1", "actor": runner.ANONYMOUS_ACTOR, "do": {"first_signin": body},
                                       "expect": {"status": 200}}]}

    def run_it(self, doc, factory=lambda: NEW):
        r = runner.Runner(doc, base_url=self.base, tenant="qoimeks-qa2", actors={}, run_dir=self.run_dir,
                          poll_interval=0.01, out=io.StringIO(), mail_trap_url=self.trap_url,
                          password_factory=factory)
        return r.run(), r

    def written(self):
        return "\n".join(p.read_text(encoding="utf-8", errors="replace")
                         for p in sorted(self.run_dir.rglob("*")) if p.is_file())

    def assert_no_secret(self, r):
        text = self.written() + r.out.getvalue()
        for canary in (TEMP, NEW, TOKEN, "TOKENCANARY", CODE, RECIPIENT):
            self.assertNotIn(canary, text)

    def test_whole_flow_gives_a_token_and_writes_no_secret(self):
        code, r = self.run_it(self.doc())
        self.assertEqual(0, code)
        self.assertEqual(TOKEN, r.secrets["new_admin"])
        self.assertEqual(NEW, self.realm.password)  # the realm got the password the runner made
        self.assertEqual(["S256"], self.realm.seen[0]["code_challenge_method"])
        self.assert_no_secret(r)
        # the canary sweep covers every file of the run dir, the summary and the jsonl
        names = {p.name for p in self.run_dir.rglob("*") if p.is_file()}
        self.assertIn("run.jsonl", names)

    def test_default_password_is_made_in_memory_and_differs_per_run(self):
        _, r1 = self.run_it(self.doc(), factory=None)
        first = self.realm.password
        self.assertGreaterEqual(len(first), 16)
        self.assertNotIn(first, self.written())
        self.realm.password = None
        self.trap.add(SUBJECT, RECIPIENT, body=f"Temporary password: {TEMP}")
        _, r2 = self.run_it(self.doc(), factory=None)
        self.assertNotEqual(first, self.realm.password)

    def test_mail_missing_is_a_typed_refusal_without_secret(self):
        self.trap.messages.clear()
        code, r = self.run_it(self.doc(within_s=0.1))
        self.assertEqual(1, code)
        self.assertIn("timeout: no mail", self.written())
        self.assert_no_secret(r)
        self.assertNotIn("new_admin", r.secrets)

    def test_mail_without_a_password_is_refused(self):
        self.trap.messages[0]["Text"] = "Welcome, nothing else"
        code, r = self.run_it(self.doc())
        self.assertEqual(1, code)
        self.assertIn("first_signin refused: mail_without_temporary_password", self.written())
        self.assert_no_secret(r)

    def test_password_policy_refusal_is_typed_and_leaves_no_secret(self):
        self.realm.policy_min = 64
        code, r = self.run_it(self.doc())
        self.assertEqual(1, code)
        self.assertIn("first_signin refused: password_policy_refused", self.written())
        self.assert_no_secret(r)
        self.assertNotIn("new_admin", r.secrets)

    def test_temporary_password_rejected_is_typed(self):
        self.realm.reject_temp = True
        code, r = self.run_it(self.doc())
        self.assertEqual(1, code)
        self.assertIn("first_signin refused: temporary_password_rejected", self.written())
        self.assert_no_secret(r)

    def test_idp_unreachable_is_typed(self):
        with mock.patch.dict(os.environ, {"BPM_IDP_BASE_URL": "http://127.0.0.1:9"}):
            code, r = self.run_it(self.doc())
        self.assertEqual(1, code)
        self.assertIn("first_signin refused: idp_unreachable", self.written())
        self.assert_no_secret(r)

    def test_plain_http_idp_is_refused_off_loopback(self):
        with mock.patch.dict(os.environ, {"BPM_IDP_BASE_URL": "http://idp.example"}):
            code, r = self.run_it(self.doc())
        self.assertEqual(1, code)
        self.assertIn("first_signin refused: idp_not_https", self.written())

    def pages(self):
        return next(x for x in self.lines() if x.get("step") == "s1" and x.get("phase") == "step").get("pages")

    def test_the_real_credential_mail_gives_the_password_and_not_a_word_of_its_intro(self):
        self.trap.messages[0]["Text"] = REAL_MAIL
        code, r = self.run_it(self.doc())
        self.assertEqual(0, code, self.written())
        self.assertEqual(NEW, self.realm.password)
        self.assertIn(TEMP, r.secret_values)
        self.assertNotIn("to", r.secret_values)

    def test_the_page_kinds_are_logged_without_values(self):
        code, r = self.run_it(self.doc())
        self.assertEqual(0, code)
        self.assertEqual(["sign-in", "password-new"], self.pages())

    def test_a_sign_in_that_asks_for_nothing_logs_none(self):
        self.realm.no_action = True
        code, r = self.run_it(self.doc())
        self.assertEqual(0, code)
        self.assertEqual(["sign-in", "none"], self.pages())

    def test_the_profile_page_after_the_password_change_is_answered(self):
        self.realm.profile = "after"
        code, r = self.run_it(self.doc())
        self.assertEqual(0, code, self.written())
        self.assertEqual(["sign-in", "password-new", "profile"], self.pages())
        self.assertEqual({"firstName": "UAT", "lastName": "Administrator", "email": RECIPIENT},
                         self.realm.profile_form)
        self.assert_no_secret(r)

    def test_the_profile_page_before_the_password_change_is_answered(self):
        self.realm.profile = "before"
        code, r = self.run_it(self.doc())
        self.assertEqual(0, code, self.written())
        self.assertEqual(["sign-in", "profile", "password-new"], self.pages())

    def test_a_profile_page_that_comes_back_is_a_typed_refusal_with_the_pages(self):
        self.realm.profile = "stuck"
        code, r = self.run_it(self.doc())
        self.assertEqual(1, code)
        self.assertIn("first_signin refused: profile_update_refused", self.written())
        self.assertEqual(["sign-in", "password-new", "profile"], self.pages())
        self.assert_no_secret(r)

    def realm_step(self, status=200, body=None):
        body = {"id": "0123ABCD-4567-89ef-0123-456789abcdef", "idp_realm_id": None} if body is None else body
        real = runner.http_call

        def fake_call(method, url, headers, sent, timeout=30):
            if not url.endswith("/deactivate"):
                return real(method, url, headers, sent, timeout)
            return status, body, json.dumps(body)

        step = {"id": "c3", "actor": runner.ANONYMOUS_ACTOR, "do": {"api": "POST", "path": "/t/deactivate"},
                "expect": {"status": 200}, "record_realm": {"tenant_id": "$.id"}}
        runner.validate_step(step, "c3")
        with mock.patch.object(runner, "http_call", fake_call):
            return self.run_it({"id": "R", "steps": [step, dict(step, id="c3b")]})

    def test_record_realm_writes_the_derived_name_once(self):
        code, r = self.realm_step()
        self.assertEqual(0, code, self.written())
        self.assertEqual("t-0123abcd456789ef0123\n", (self.run_dir / "realms.txt").read_text())

    def test_record_realm_writes_also_when_the_step_fails(self):
        code, r = self.realm_step(status=500)
        self.assertEqual(1, code)
        self.assertEqual("t-0123abcd456789ef0123\n", (self.run_dir / "realms.txt").read_text())

    def test_record_realm_writes_nothing_without_a_tenant_id(self):
        for body in ({"error": "not_found"}, {"id": "not a uuid; SECRET"}, {"id": 7}):
            self.realm_step(body=body)
        self.assertFalse((self.run_dir / "realms.txt").exists())

    def test_record_realm_is_validated(self):
        base = {"id": "X", "actor": "a", "do": {"api": "POST", "path": "/x"}}
        for bad in ("$.id", {}, {"tenant_id": "id"}, {"tenant_id": "$.id", "extra": 1}):
            with self.assertRaises(runner.ConfigError):
                runner.validate_step({**base, "record_realm": bad}, "X")
        with self.assertRaises(runner.ConfigError):
            runner.validate_step({"id": "X", "actor": "a", "record_realm": {"tenant_id": "$.id"},
                                  "do": {"wait_mail": {"recipient": "a@b", "subject": "s"}}}, "X")

    def test_validation_refuses_a_literal_password_and_a_missing_realm(self):
        for bad in ({"password": "x"}, {"new_password": "x"}):
            with self.assertRaises(runner.ConfigError):
                runner.validate_step(self.doc(**bad)["steps"][0], "s1")
        step = self.doc()["steps"][0]
        del step["do"]["first_signin"]["realm"]
        with self.assertRaises(runner.ConfigError):
            runner.validate_step(step, "s1")

    def test_a_later_step_uses_the_token_as_bearer(self):
        seen = []
        real = runner.http_call

        def fake_call(method, url, headers, body, timeout=30):
            if not url.endswith("/api/v1/me"):
                return real(method, url, headers, body, timeout)
            seen.append(headers.get("Authorization"))
            return 200, {"ok": True}, "{}"

        doc = self.doc()
        doc["steps"].append({"id": "s2", "actor": runner.ANONYMOUS_ACTOR, "bearer": "new_admin",
                             "do": {"api": "GET", "path": "/api/v1/me"}, "expect": {"status": 200}})
        with mock.patch.object(runner, "http_call", fake_call):
            code, r = self.run_it(doc)
        self.assertEqual(0, code)
        self.assertEqual(["Bearer " + TOKEN], seen)
        self.assert_no_secret(r)


if __name__ == "__main__":
    unittest.main()
