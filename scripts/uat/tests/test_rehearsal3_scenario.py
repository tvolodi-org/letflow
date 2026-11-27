"""The scenario BP-QOIMEKS-REHEARSAL-03 (T-2857, T-2979) is well formed: every step passes the runner's own validation,
the tenant is created by route 3 with its realm, the first administrator signs in, and only the steps that need an
opening document are blocked_by (with the owner).

Run: python3 -B -m unittest -v scripts/uat/tests/test_rehearsal3_scenario.py   (from the repository root)
"""
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "scripts" / "uat"))
import runner  # noqa: E402

DOC = json.loads((ROOT / "test/uat/processes/BP-QOIMEKS-REHEARSAL-03.json").read_text())
STEPS = {s["id"]: s for s in DOC["steps"]}


class Rehearsal3(unittest.TestCase):
    def test_r1_every_step_validates(self):
        for step in DOC["steps"] + DOC["cleanup"]:
            runner.validate_step(step, DOC["id"])

    def test_r2_only_the_document_steps_are_blocked(self):
        blocked = [s["id"] for s in DOC["steps"] if "blocked_by" in s]
        self.assertEqual(blocked, ["i1", "b1", "b2", "b3"])
        for sid in blocked:
            self.assertIn("owner", STEPS[sid]["blocked_by"])
        self.assertEqual([s["id"] for s in DOC["cleanup"]], ["c1"])

    def test_r3_registration_sends_no_realm_and_polls_to_active(self):
        self.assertNotIn("idp_realm_id", STEPS["r1"]["do"]["body"])
        self.assertIn("poll", STEPS["r3"])
        self.assertEqual(STEPS["r3"]["save"]["realm1"], "$.idp_realm_id")

    def test_r4_signin_then_every_tenant_call_uses_the_new_admin(self):
        order = [s["id"] for s in DOC["steps"]]
        self.assertLess(order.index("r4"), order.index("m1"))
        self.assertIn("first_signin", STEPS["r4"]["do"])
        for sid in order[order.index("m1"):]:
            s = STEPS[sid]
            if "client1_tool" not in s["do"]:
                self.assertEqual(s.get("bearer"), "new_admin", sid)

    def test_r5_runbook_order_and_tools(self):
        order = [s["id"] for s in DOC["steps"]]
        self.assertLess(order.index("m5"), order.index("k1"))
        self.assertLess(order.index("l2"), order.index("k3"))
        tools = [s["do"]["client1_tool"]["tool"] for s in DOC["steps"] if "client1_tool" in s["do"]]
        self.assertEqual(tools, ["headers", "balances_compare", "masters_compare"])


if __name__ == "__main__":
    unittest.main()
