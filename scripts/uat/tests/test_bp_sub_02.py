"""Tests of the BP-SUB-02 scenario file (T-2849): fixed asset acquisition on the composite assets_acquire.
No network, no model. The green run is the engine's smoke; these pins keep the file shaped as the design says.

Run: python3 -B -m unittest -v scripts/uat/tests/test_bp_sub_02.py   (from the repository root)
"""

import json
import sys
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import runner  # noqa: E402

ROOT = HERE.parents[2]
FILE = ROOT / "test" / "uat" / "processes" / "BP-SUB-02-fixed-asset-acquisition.json"
CHAIN = ROOT / "test" / "uat" / "chains" / "rc-bp-assets.json"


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

    def test_commission_is_flagged_acquisition(self):
        self.assertIs(self.steps["s2"]["do"]["body"]["acquisition"], True)

    def test_decision_is_a_second_person(self):
        self.assertEqual(self.steps["s6"]["actor"], "admin2")
        self.assertEqual(self.steps["s6"]["do"]["wait_task"]["step"], "decide")

    def test_public_start_is_refused(self):
        self.assertEqual(self.steps["s4"]["expect"]["status"], 404)

    def test_chain_registers_it(self):
        names = [p if isinstance(p, str) else p["process"] for p in json.loads(CHAIN.read_text())["processes"]]
        self.assertIn("BP-SUB-02", names)


if __name__ == "__main__":
    unittest.main()
