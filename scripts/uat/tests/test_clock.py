"""Tests of the clock of the UAT tooling tests (T-4889): the helper that gives a test and the code under
test the same instant, and the guard that no test of the tree reads the wall clock at import.

Run: python3 -I -B -m unittest -v scripts/uat/tests/test_clock.py   (from the repository root)
"""

import ast
import os
import sys
import unittest
from datetime import timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE))
import runner  # noqa: E402
from clock import (CLOCK_ENV, DEFAULT_INSTANT, FrozenDatetime, frozen_clock,  # noqa: E402
                   parse, patch_tool_clocks, run_instant)

# the methods that read the wall clock
CLOCK_CALLS = {"now", "today", "utcnow", "time", "strftime", "gmtime", "localtime"}


def names_of(node):
    """The names of an attribute chain: `datetime.datetime.now` -> ["datetime", "datetime"]."""
    out = []
    while isinstance(node, ast.Attribute):
        out.append(node.attr)
        node = node.value
    if isinstance(node, ast.Name):
        out.append(node.id)
    return out


def module_level_clock_reads(path: Path):
    """The module-level assignments of a file that read the wall clock: [(line, text), ...].

    A value that is read at import is a value the file carries for the whole run: the code under test reads
    the clock again at the point of use, and the two can disagree (T-4889)."""
    tree = ast.parse(path.read_text(encoding="utf-8"), filename=str(path))
    hits = []
    for node in tree.body:
        value = node.value if isinstance(node, ast.Assign) else (
            node.value if isinstance(node, ast.AnnAssign) else None)
        if value is None:
            continue
        for call in ast.walk(value):
            if not isinstance(call, ast.Call) or not isinstance(call.func, ast.Attribute):
                continue
            if call.func.attr not in CLOCK_CALLS:
                continue
            if any("date" in name.lower() or "time" in name.lower() for name in names_of(call.func.value)):
                hits.append((node.lineno, ast.unparse(node).splitlines()[0]))
    return hits


class TheFrozenClock(unittest.TestCase):
    """The helper: the tooling reads the frozen instant, and the wall clock is back after the block."""

    def test_the_tooling_reads_the_frozen_instant(self):
        with frozen_clock("2026-12-20T23:59:59Z") as clock:
            self.assertEqual(runner.datetime.now(timezone.utc), clock.now())
            self.assertEqual(runner.datetime.now(timezone.utc).strftime("%Y%m%d"), "20261220")
            self.assertEqual(runner.datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                             "2026-12-20T23:59:59Z")

    def test_the_block_releases_the_clock(self):
        """After the block the clock of the run is back: the instant of the environment, or the wall clock."""
        with frozen_clock("2026-12-20T23:59:59Z") as clock:
            pass
        after = runner.datetime.now(timezone.utc)
        if os.environ.get(CLOCK_ENV):
            self.assertEqual(after, parse(os.environ[CLOCK_ENV]))
        else:
            self.assertNotEqual(after, clock.now())

    def test_the_clock_can_move_to_another_instant(self):
        with frozen_clock("2026-12-20T23:59:59Z") as clock:
            clock.move_to("2026-12-21T00:00:01Z")
            self.assertEqual(runner.datetime.now(timezone.utc).strftime("%Y%m%d"), "20261221")
            self.assertEqual(clock.today(), "20261221")
            self.assertEqual(clock.stamp(), "2026-12-21T00:00:01Z")
            self.assertEqual(clock.stamp(1), "2026-12-20T00:00:01Z")

    def test_the_seed_and_the_call_read_the_same_day(self):
        """The day the test seeds a name with is the day the runner derives its prefix from."""
        with frozen_clock("2026-12-20T23:59:59Z") as clock:
            seed = f"uat-tmp-{clock.today()}"
            self.assertEqual(runner.PLATFORM_TENANT_PREFIX + clock.today(), "uat-tmp-20261220")
            self.assertTrue(seed.startswith(runner.PLATFORM_TENANT_PREFIX + clock.today()))

    def test_an_instant_without_a_time_is_the_first_minute_of_its_day(self):
        self.assertEqual(parse("2026-12-21").strftime("%Y-%m-%dT%H:%M:%SZ"), "2026-12-21T00:00:00Z")
        self.assertEqual(parse("2026-12-21T00:00:01Z").strftime("%Y-%m-%dT%H:%M:%SZ"), "2026-12-21T00:00:01Z")

    def test_the_run_instant_is_the_one_of_the_environment(self):
        self.assertEqual(run_instant(), os.environ.get(CLOCK_ENV) or DEFAULT_INSTANT)

    def test_the_patch_of_the_tool_modules_survives_the_block(self):
        """The patch stays (the modules keep the frozen class); the instant is what the block releases."""
        with frozen_clock("2026-12-20T23:59:59Z"):
            pass
        self.assertIs(runner.datetime, FrozenDatetime)
        patch_tool_clocks()


class NoWallClockAtImport(unittest.TestCase):
    """The guard of the class (T-4889): no test of the tree reads the wall clock at import.

    A value read at import is a value the file carries for the whole run, and the code under test reads the
    clock again at the point of use: the two disagree when the run crosses midnight."""

    def test_no_test_module_reads_the_wall_clock_at_import(self):
        offenders = []
        for path in sorted(HERE.glob("*.py")):
            for line, text in module_level_clock_reads(path):
                offenders.append(f"{path.name}:{line}: {text}")
        self.assertEqual(offenders, [], "a test module reads the wall clock at import:\n" + "\n".join(offenders))


if __name__ == "__main__":
    unittest.main()
