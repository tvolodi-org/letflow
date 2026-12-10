"""Tests of the BP-STOCK-07 scenario file (T-4139): the issue of an opening completes its own submit task."""
import json
import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[3]
FILE = ROOT / "test" / "uat" / "processes" / "BP-STOCK-07.json"


class BpStock07Tests(unittest.TestCase):
    def setUp(self):
        self.steps = {s["id"]: s for s in json.loads(FILE.read_text())["steps"]}

    def test_no_step_waits_for_a_submit_task(self):
        """REQ-726: Posting.complete_submit completes `submit` at the issue, so a wait for it times out
        (T-4131 smoke: 'no pending submit task ... in 30 s'); the first pending task is the approval."""
        for sid, step in self.steps.items():
            wait = step["do"].get("wait_task") or {}
            self.assertNotEqual(wait.get("step"), "submit", sid)

    def test_s4_reads_the_issued_document(self):
        do = self.steps["s4"]["do"]
        self.assertEqual(do["api"], "GET")
        self.assertEqual(self.steps["s4"]["expect"]["json"], {"state": "issued"})


if __name__ == "__main__":
    unittest.main()
