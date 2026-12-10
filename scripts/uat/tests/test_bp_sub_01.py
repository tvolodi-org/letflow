"""Tests of the BP-SUB-01 scenario file (T-2848): receive with inspection on the composite stock_receive_inspect.
No network, no model. The green run is the engine's smoke; these pins keep the file shaped as the design says.

Run: python3 -B -m unittest -v scripts/uat/tests/test_bp_sub_01.py   (from the repository root)
"""

import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import runner  # noqa: E402

ROOT = HERE.parents[2]
FILE = ROOT / "test" / "uat" / "processes" / "BP-SUB-01-receive-with-inspection.json"
CHAIN = ROOT / "test" / "uat" / "chains" / "rc-stock-documents.json"


class Scenario(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text = FILE.read_text()
        cls.process = json.loads(cls.text)
        cls.steps = {s["id"]: s for s in cls.process["steps"]}

    def test_every_step_passes_the_runner_validation(self):
        for step in self.process["steps"] + self.process["cleanup"]:
            runner.validate_step(step, step["id"])

    def test_no_step_is_blocked(self):
        self.assertNotIn("blocked_by", self.text)

    def test_inspection_document_carries_the_damage(self):
        body = self.steps["b3"]["do"]["body"]
        self.assertEqual(self.steps["b3"]["do"]["path"], "/api/v1/modules/stock/inspections")
        self.assertEqual(body["lines"][0]["damaged_quantity"], "${damaged}")
        self.assertEqual(self.steps["a3"]["do"]["body"]["lines"][0]["damaged_quantity"], "0")

    def test_receipt_is_flagged_inspection(self):
        for sid in ("a1", "b1"):
            self.assertIs(self.steps[sid]["do"]["body"]["inspection"], True)

    def test_forged_completion_and_public_start_are_refused(self):
        self.assertEqual(self.steps["b5n"]["expect_refused"], {"status": 422, "code": "output_refused"})
        self.assertEqual(self.steps["s8"]["expect"]["status"], 404)

    def test_the_storekeeper_steps_name_the_reader_of_the_instance(self):
        """T-4131: a storekeeper has no InstancesRead, so the read that maps its task to the document
        is made by an actor that may read it; the inbox, the claim and the complete stay with the storekeeper."""
        actors = set(self.process["dry_run"]["actors"])
        for sid in ("a5", "b5n", "b5"):
            spec = self.steps[sid]["do"]["wait_task"]
            self.assertEqual(spec.get("read_instance_as"), "admin", sid)
            self.assertIn(spec["read_instance_as"], actors, sid)

    def test_the_balance_after_run_b_counts_run_a_too(self):
        """T-4139: run A is posted and not reversed before run B starts (a6 expects before + 5), so after B
        the balance is before + 5 + 3 = 48, not before + 3 (43)."""
        for sid in ("b9", "s9"):
            eq = self.steps[sid]["expect"]["json"]["$.rows[0].quantity"]["equals"]
            self.assertEqual(eq, "${balance_before + quantity + net}", sid)

    def test_cleanup_cancels_both_inspections(self):
        """Residue: an inspection left `issued` is residue; the cleanup cancels both."""
        cleanup = {s["id"]: s for s in self.process["cleanup"]}
        for sid, var in (("c0a", "a_insp"), ("c0b", "b_insp")):
            do = cleanup[sid]["do"]
            self.assertEqual(do["path"], "/api/v1/modules/stock/documents/${%s}/cancel" % var)
            self.assertEqual(cleanup[sid]["expect"]["json"]["state"], "cancelled")

    def test_chain_registers_it(self):
        self.assertIn("BP-SUB-01", json.loads(CHAIN.read_text())["processes"])


if __name__ == "__main__":
    unittest.main()
