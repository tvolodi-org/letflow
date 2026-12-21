"""The clock of the UAT tooling tests (T-4889).

The rolling nightly run of the tooling crosses 00:00 UTC every night, so a test that reads the wall clock at
import and a tool that reads it again at the point of use can disagree about the day: the seed of
`uat-tmp-20261220-6` and the prefix the runner derived, `uat-tmp-20261221`, and the run that straddled
midnight left the tenant behind (the nightly run 50697861534 of 20 Dec 2026, failed in the job
`UAT tooling tests`).

The helper gives the tests ONE instant. `frozen_clock(iso)` patches the `datetime` that the tooling reads,
so the test and the code under test see the same moment whatever the wall clock does:

    with frozen_clock("2026-12-20T23:59:59Z") as clock:
        slug = f"uat-tmp-{clock.today()}-6"   # the test and the runner read the same day

The whole run can be frozen with one variable, which is how the suite is run at both clock settings:

    LETFLOW_UAT_TEST_CLOCK=2026-12-20T23:59:59Z python3 -I -B -m unittest discover -s scripts/uat/tests
    LETFLOW_UAT_TEST_CLOCK=2026-12-21T00:00:01Z python3 -I -B -m unittest discover -s scripts/uat/tests

The tooling is not changed: the patch lives in the tests and the instant is released when the block ends.
"""

import contextlib
import importlib
import os
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
for _path in (str(HERE.parent), str(HERE)):
    if _path not in sys.path:
        sys.path.insert(0, _path)

# the tool modules that read the clock (`from datetime import datetime`): their `datetime` is patched
TOOL_MODULES = ("runner", "tenant_retention")

# the variable that freezes the clock of a whole run
CLOCK_ENV = "LETFLOW_UAT_TEST_CLOCK"

# the instant the tests use when the run names none
DEFAULT_INSTANT = "2026-12-21T00:00:01Z"

_REAL_DATETIME = datetime
_FROZEN = {"instant": None}


def parse(iso) -> datetime:
    """An ISO instant (UTC) as an aware datetime. A date alone means the midnight of that day."""
    text = str(iso).strip()
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    moment = datetime.fromisoformat(text)
    if moment.tzinfo is None:
        moment = moment.replace(tzinfo=timezone.utc)
    return moment.astimezone(timezone.utc)


def run_instant() -> str:
    """The instant of the run: the one of the environment, or the default of the tests."""
    return os.environ.get(CLOCK_ENV) or DEFAULT_INSTANT


class FrozenDatetime(_REAL_DATETIME):
    """The datetime the tooling reads while the clock is frozen: `now()` is the frozen instant."""

    @classmethod
    def now(cls, tz=None):
        instant = _FROZEN["instant"]
        if instant is None:
            return _REAL_DATETIME.now(tz)
        if tz is None:
            return cls.fromtimestamp(instant.timestamp(), timezone.utc).replace(tzinfo=None)
        return cls.fromtimestamp(instant.timestamp(), tz)


class Clock:
    """The frozen instant: what the test and the tooling read."""

    def __init__(self, instant):
        self.instant = instant

    def now(self) -> datetime:
        return self.instant

    def today(self) -> str:
        """The day of the frozen instant: `20261220`."""
        return self.instant.strftime("%Y%m%d")

    def stamp(self, days: int = 0) -> str:
        """An ISO instant `days` before the frozen one: `2026-12-20T23:59:59Z`."""
        return (self.instant - timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%SZ")

    def move_to(self, iso) -> datetime:
        """Move the frozen instant (the wall clock of a run that crosses midnight)."""
        self.instant = parse(iso)
        _FROZEN["instant"] = self.instant
        return self.instant


def patch_tool_clocks(modules=TOOL_MODULES):
    """Let the tool modules read the frozen clock. The patch stays; the instant is released with the block."""
    for name in modules:
        try:
            module = sys.modules.get(name) or importlib.import_module(name)
        except ImportError:
            continue
        if getattr(module, "datetime", None) is _REAL_DATETIME:
            module.datetime = FrozenDatetime


def patch_stdlib_datetime():
    """Let every module that reads `from datetime import datetime` AFTER this call read the frozen clock.

    The tool modules are patched by name; this one is the whole process, for the modules that are imported
    later (a test module of the tree, for instance)."""
    import datetime as stdlib

    if getattr(stdlib, "datetime", None) is _REAL_DATETIME:
        stdlib.datetime = FrozenDatetime


@contextlib.contextmanager
def frozen_clock(iso, modules=TOOL_MODULES, stdlib: bool = False):
    """Freeze the clock the tooling reads at `iso` for the block; the clock is released on the way out."""
    previous = _FROZEN["instant"]
    _FROZEN["instant"] = parse(iso)
    patch_tool_clocks(modules)
    if stdlib:
        patch_stdlib_datetime()
    clock = Clock(_FROZEN["instant"])
    try:
        yield clock
    finally:
        _FROZEN["instant"] = previous


def freeze_for_case(case, iso, modules=TOOL_MODULES):
    """Freeze the clock for a test case: the cleanup of the case releases it."""
    manager = frozen_clock(iso, modules)
    clock = manager.__enter__()
    case.addCleanup(manager.__exit__, None, None, None)
    return clock


# the whole run at the instant of the environment
if os.environ.get(CLOCK_ENV):
    _FROZEN["instant"] = parse(os.environ[CLOCK_ENV])
    patch_tool_clocks()
    patch_stdlib_datetime()
