"""Tests of the pilot scenario list reader and the verdict line (T-2823). No network.

Run: python3 -B -m unittest -v scripts/uat/tests/test_pilot_list.py   (from the repository root)
"""
import sys
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import pilot_list  # noqa: E402

ROOT = HERE.parents[2]


def tree(listing, files=()):
    d = Path(tempfile.mkdtemp())
    (d / "test/uat/processes").mkdir(parents=True)
    if listing is not None:
        (d / "test/uat/pilot-scenarios.txt").write_text(listing)
    for f in files:
        (d / "test/uat/processes" / f).write_text("{}")
    return d


class ReadList(unittest.TestCase):
    def test_the_shipped_list_names_sub_01_02_25_04_process_01_02_24_designer_34_and_every_listed_file_exists(self):
        got = pilot_list.read_list(ROOT)
        self.assertEqual(
            ["BP-SUB-01", "BP-SUB-02", "BP-PLATFORM-25", "BP-PLATFORM-04-script-policy-process",
             "BP-PLATFORM-01", "BP-PLATFORM-02", "BP-PLATFORM-24", "BP-DESIGNER-34"],
            [g[0] for g in got],
        )
        for i in (0, 1, 2, 3, 4, 6, 7):
            self.assertIsNotNone(got[i][1], got[i][0])
        self.assertIsNone(got[5][1])

    def test_composites_head_the_list_and_their_declared_waits_fit_the_largest_leg_budget(self):
        # T-2850. Numbers come from the team repository, project/scripts/uat_smoke.sh (UAT_SMOKE_BUDGET 900,
        # UAT_SMOKE_SUMMARY_RESERVE 60, run_timeout 590, scenario_margin 300) and engine/smoke_scenarios.py
        # declared_wait_seconds, which sums the wait_task bounds of steps AND cleanup (default 30 s).
        # A leg is played only when need = max(590, waits + 300) <= budget left; a leg never has more than
        # 900 - 60 = 840 s, and the budget shrinks as legs (and lock waits) run, so the ids must stand at the head.
        import json
        names = {"BP-SUB-01": "BP-SUB-01-receive-with-inspection.json", "BP-SUB-02": "BP-SUB-02-fixed-asset-acquisition.json"}
        listed = [g[0] for g in pilot_list.read_list(ROOT)]
        self.assertEqual(["BP-SUB-01", "BP-SUB-02"], listed[:2])
        for sid, fname in names.items():
            doc = json.loads((ROOT / "test/uat/processes" / fname).read_text())
            waits = [s["do"]["wait_task"].get("within_s", 30)
                     for s in doc.get("steps", []) + doc.get("cleanup", []) if "wait_task" in s.get("do", {})]
            self.assertLessEqual(max(590, sum(waits) + 300), 840, sid)

    def test_planned_has_no_file_and_does_not_need_one(self):
        d = tree("# c\nBP-X-01 planned\n")
        self.assertEqual([("BP-X-01", None)], pilot_list.read_list(d))

    def test_a_listed_id_without_a_file_fails(self):
        with self.assertRaises(pilot_list.ListError):
            pilot_list.read_list(tree("BP-X-01\n"))

    def test_missing_list_and_bad_line_fail(self):
        with self.assertRaises(pilot_list.ListError):
            pilot_list.read_list(tree(None))
        with self.assertRaises(pilot_list.ListError):
            pilot_list.read_list(tree("BP-X-01 maybe\n"))

    def test_file_found_by_id_prefix(self):
        d = tree("BP-X-01\n", ["BP-X-01-name.json"])
        self.assertEqual("BP-X-01-name.json", pilot_list.read_list(d)[0][1].name)

    def test_the_file_the_id_names_wins_over_a_file_of_the_same_prefix(self):
        # T-3026: the list may name a scenario by its own id (the name of its file). The smoke's
        # reader (`ls "<id>-*.json" "<id>.json"`) and the nightly's resolve_id take the exact file
        # first; this reader must take the same one, or the three readers of the list drift.
        d = tree("BP-X-01\n", ["BP-X-01.json", "BP-X-01-name.json"])
        self.assertEqual("BP-X-01.json", pilot_list.read_list(d)[0][1].name)


class Verdict(unittest.TestCase):
    def test_not_run_passes_by_default_and_says_so(self):
        v, line = pilot_list.verdict_line("S", 10, 0, 28)
        self.assertEqual("PASS", v)
        self.assertIn("PASS (28 steps NOT RUN", line)
        self.assertIn("not run: 28", line)

    def test_require_zero_blocked_turns_not_run_into_fail(self):
        self.assertEqual("FAIL", pilot_list.verdict_line("S", 10, 0, 1, True)[0])
        self.assertEqual("PASS", pilot_list.verdict_line("S", 10, 0, 0, True)[0])

    def test_a_failed_step_fails_and_planned_never_fails(self):
        self.assertEqual("FAIL", pilot_list.verdict_line("S", 1, 1, 0)[0])
        v, line = pilot_list.verdict_line("S", 0, 0, 0, True, planned=True)
        self.assertEqual(("PASS", "S: not run: planned"), (v, line))

    def test_cli_exit_codes(self):
        self.assertEqual(1, pilot_list.main(["x", "verdict", "S", "1", "0", "2", "--require-zero-blocked"]))
        self.assertEqual(0, pilot_list.main(["x", "verdict", "S", "1", "0", "2"]))
        self.assertEqual(2, pilot_list.main(["x", "list", str(tree("BP-X-01\n"))]))


if __name__ == "__main__":
    unittest.main()
