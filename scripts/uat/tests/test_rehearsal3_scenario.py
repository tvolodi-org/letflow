"""The scenario BP-QOIMEKS-REHEARSAL-03 (T-2857, T-2979) is well formed: every step passes the runner's own validation,
route 3 is called with the provisioner credential at a pace the edge allows, the first administrator signs in before any
tenant call and every tenant call carries that session, nothing is blocked, and the order is the runbook's.

The scenario is PLAYED, by the real runner against the real router, in
test/letflow/platform_processes/rehearsal3_scenario_proof_test.exs.

Run: python3 -B -m unittest -v scripts/uat/tests/test_rehearsal3_scenario.py   (from the repository root)
"""
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "uat"))
import runner  # noqa: E402

DOC = json.loads((ROOT / "test/uat/processes/BP-QOIMEKS-REHEARSAL-03.json").read_text(encoding="utf-8"))
STEPS = {s["id"]: s for s in DOC["steps"]}
ORDER = [s["id"] for s in DOC["steps"]]
ALL = DOC["steps"] + DOC["cleanup"]
ROUTE3 = [s for s in ALL if s.get("platform_route")]


class Rehearsal3(unittest.TestCase):
    def test_r1_every_step_validates_and_none_is_blocked(self):
        for step in ALL:
            runner.validate_step(step, DOC["id"])
        self.assertEqual([s["id"] for s in ALL if "blocked_by" in s], [])
        self.assertEqual(len({s["id"] for s in ALL}), len(ALL))

    def test_r2_route_3_creates_without_a_realm_on_the_platform_host(self):
        first = STEPS["r1"]
        self.assertEqual((first["do"]["api"], first["do"]["path"]), ("POST", "/admin/v1/tenants"))
        self.assertEqual(set(first["do"]["body"]),
                         {"tenant_id", "name", "language", "tier", "owner_email", "hostname"})
        self.assertEqual(first["expect"]["status"], [201, 202])
        self.assertEqual(DOC["dry_run"]["actors"]["admin"]["base_url"], "https://qa.bizdala.com")
        self.assertFalse([s["id"] for s in ALL if "/api/v1/onboarding" in json.dumps(s["do"])])

    def test_r3_every_route_3_call_is_flagged_credentialed_and_paced(self):
        self.assertEqual([s["id"] for s in ROUTE3], ["r1", "r2", "z1", "z2"])
        for s in ALL:
            path = s["do"].get("path", "")
            self.assertEqual(path.startswith("/admin/v1/"), s in ROUTE3, s["id"])
        for s in ROUTE3:
            self.assertEqual(s["bearer_env"], "UAT_QA_PROVISIONER_CREDENTIAL", s["id"])
            self.assertEqual(s["actor"], "admin", s["id"])
            self.assertEqual(set(s["do"]) & {"repeat", "page_through", "parallel", "for_each"}, set(), s["id"])
            self.assertIn("429", s["says"], s["id"])
            if "poll" in s:
                self.assertGreaterEqual(s["poll"]["interval_s"], 1, s["id"])

    def test_r4_signin_then_every_tenant_call_uses_the_new_admin(self):
        self.assertEqual(ORDER[:5], ["r1", "r2", "r3", "r4", "r5"])
        sign_in = STEPS["r4"]["do"]["first_signin"]
        self.assertEqual(sign_in["realm"], "${realm1}")
        self.assertEqual(sign_in["recipient"], STEPS["r1"]["do"]["body"]["owner_email"])
        self.assertEqual(sign_in["redirect_uri"], "https://" + STEPS["r1"]["do"]["body"]["hostname"] + "/")
        for sid in ORDER[4:]:
            s = STEPS[sid]
            self.assertEqual((s["actor"], s["bearer"]), ("anonymous", "new_admin"), sid)

    def test_r5_the_runbook_order(self):
        def before(a, b):
            self.assertLess(ORDER.index(a), ORDER.index(b), f"{a} before {b}")

        for n in range(1, 7):  # check-only first, then the load of the same file
            self.assertIn("dry_run=true", STEPS[f"k{n}"]["do"]["upload"]["path"])
            self.assertIn("atomic=true", STEPS[f"l{n}"]["do"]["upload"]["path"])
            self.assertEqual(STEPS[f"k{n}"]["do"]["upload"]["file"], STEPS[f"l{n}"]["do"]["upload"]["file"])
            before(f"k{n}", f"l{n}")
        before("l6", "n1")
        before("n1", "h1")
        before("d6", "a1")  # the negative header only after allow_negative
        before("a1", "d7")
        for n in range(1, 8):
            before("d7", f"c{n}")
            before(f"c{n}", f"p{n}")
            before("p7", f"i{n}")
            before(f"i{n}", f"t{n}")
            before(f"t{n}", f"q{n}")
        before("q6", "i7")  # the negative document last
        before("q7", "b1")
        before("e3", "b2")  # the compare maps ids with the export
        tools = [s["do"]["client1_tool"]["tool"] for s in DOC["steps"] if "client1_tool" in s["do"]]
        self.assertEqual(tools, ["headers", "balances_compare", "masters_compare"])

    def test_r6_the_tenant_is_retired_through_the_product(self):
        # T-3336, T-3345: z1 and z2 retire this run's tenant by the id the run chose (the one r1 sends), so they
        # need nothing from the answer of r1 and accept "no such tenant". The third cleanup step z0, which retired
        # the leftover of an earlier run, is gone: the tenant it named was purged on 29 November 2026 (T-3311).
        cleanup = {s["id"]: s for s in DOC["cleanup"]}
        self.assertEqual([s["id"] for s in DOC["cleanup"]], ["z1", "z2"])
        self.assertEqual(STEPS["r1"]["do"]["body"]["tenant_id"], "${uuid1}")
        paths = {"z1": "/admin/v1/tenants/${uuid1}", "z2": "/admin/v1/tenants/${uuid1}"}
        for sid, s in cleanup.items():
            self.assertEqual(s["do"], {"api": "DELETE", "path": paths[sid]}, sid)
            self.assertNotIn("requires", s, sid)
            self.assertIn(404, s["expect"]["status"], sid)
        for sid in ("z1",):
            self.assertEqual(cleanup[sid]["record_realm"], {"tenant_id": "$.tenant_id"}, sid)

if __name__ == "__main__":
    unittest.main()
