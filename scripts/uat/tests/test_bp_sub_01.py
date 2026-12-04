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

    def test_chain_registers_it(self):
        self.assertIn("BP-SUB-01", json.loads(CHAIN.read_text())["processes"])


if __name__ == "__main__":
    unittest.main()
