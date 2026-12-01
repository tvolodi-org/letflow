"""Tests of the tenant retention step (T-3203): a fake tenant registry and a fake platform.tenant_lifecycle process.
Young tenant kept, old matching tenant purged through the process, every excluded tenant kept, dry run purges nothing,
a batch cap, a lock, a not-eligible purge is a loud FAILED line. No network, no model.

T-3482 adds the rules that keep the retention from sticking: a purged tenant is no candidate, every attempt starts
the process with a fresh request id, a refused start is a failure (not a "left"), and a run that purged nothing
while it refused or left five or more tenants fails the step with the counts in the message.

T-3496: `active_first` (ACTIVE first, then oldest first), only uat-tmp-<uuid> names. T-3502: the shipped step
purges 20 per run, and the hour budget of the host caps the purges of all the runs of the last 60 minutes.

Run: python3 -B -m unittest -v scripts/uat/tests/test_tenant_retention.py   (from the repository root)
"""

import io
import json
import sys
import tempfile
import unittest
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
import runner  # noqa: E402
import tenant_retention as tr  # noqa: E402

NOW = datetime(2026, 11, 28, 12, 0, tzinfo=timezone.utc)
BASE = "http://127.0.0.1:1"


def T(name):
    """A runner tenant slug, uat-tmp-<uuid>, stable per name."""
    return f"uat-tmp-{uuid.uuid5(uuid.NAMESPACE_DNS, name)}"


def ago(days):
    return (NOW - timedelta(days=days)).strftime("%Y-%m-%dT%H:%M:%SZ")


class FakePlatform:
    """The registry and the lifecycle process. `not_eligible` slugs end their purge in ERROR (retention rule)."""

    def __init__(self, tenants, not_eligible=()):
        self.tenants = {t["slug"]: dict(t) for t in tenants}
        self.not_eligible = set(not_eligible)
        self.instances = {}
        self.started = []  # (slug, action)
        self.request_ids = []  # the request id of every start (T-3482: fresh per attempt)

    def __call__(self, method, path, body=None):
        if method == "GET" and path.startswith("/api/v1/tenants"):
            return 200, {"items": list(self.tenants.values()), "next_cursor": None}, ""
        if method == "POST" and path == "/api/v1/instances":
            v = body["initial_variables"]
            self.started.append((v["slug"], v["action"]))
            self.request_ids.append(v["request_id"])
            assert body["definition_name"] == "platform.tenant_lifecycle" and v["confirm"] == v["slug"]
            iid = f"i{len(self.started)}"
            tenant, state = self.tenants[v["slug"]], "COMPLETED"
            if v["action"] == "suspend":
                tenant["status"] = "inactive"
            elif v["slug"] in self.not_eligible or tenant["status"] != "inactive":
                state = "ERROR"
            else:
                del self.tenants[v["slug"]]
            self.instances[iid] = state
            return 201, {"instance_id": iid}, ""
        if method == "GET" and path.startswith("/api/v1/instances/"):
            return 200, {"status": self.instances[path.rsplit("/", 1)[1]]}, ""
        raise AssertionError((method, path))


def row(slug, age, status="active", **extra):
    return dict({"slug": slug, "status": status, "tenant_type": "test", "inserted_at": ago(age)}, **extra)


class Retention(unittest.TestCase):
    def setUp(self):
        self.locks = tempfile.mkdtemp()
        self.state = tempfile.mkdtemp()
        self.out = []

    def go(self, fake, spec=None, retired=None, own="bpm-default", extra=()):
        return tr.execute(fake, spec if spec is not None else {}, own, BASE, retired or {"qoimeks-qa": ""}, now=NOW,
                          lock_root=self.locks, extra=list(extra), sleep=lambda s: None, out=self.out.append,
                          state_root=self.state)

    def test_young_tenant_is_kept(self):
        fake = FakePlatform([row(T("young"), 0.5)])
        result = self.go(fake)
        self.assertEqual((result["purged"], fake.started), (0, []))
        self.assertIn(T("young"), fake.tenants)

    def test_old_matching_tenant_is_purged_through_the_process(self):
        fake = FakePlatform([row(T("old"), 5), row(T("ab12"), 20, status="inactive")])
        result = self.go(fake)
        self.assertEqual(result["purged"], 2)
        self.assertEqual(fake.tenants, {})
        # the active one is suspended first, the inactive one is purged directly
        self.assertEqual(fake.started, [(T("ab12"), "purge"), (T("old"), "suspend"), (T("old"), "purge")])
        self.assertIn("2 purged", self.out[-1])

    def test_every_exclusion_is_kept(self):
        kept = [row("uat-tmp-fixture", 90), row("uat-tmp-admin", 90), row("owner-demo", 90), row("owner-uat-tmp-x", 90),
                row("qoimeks-qa2", 90), row("sss-rehearsal2", 90), row("bpm-default", 90), row("qoimeks-qa", 90),
                row("qoimeks-client1-qa", 90), row("acme", 90), row(T("real"), 90, tenant_type="production"),
                row(T("nodate"), 90, inserted_at="garbage")]
        for t in kept:
            with self.subTest(slug=t["slug"]):
                fake = FakePlatform([t])
                self.go(fake, retired={"qoimeks-qa": "", "qoimeks-client1-qa": ""})
                self.assertEqual(fake.started, [])
                self.assertIn(t["slug"], fake.tenants)

    def test_acting_tenant_is_kept(self):
        fake = FakePlatform([row(T("me"), 90)])
        self.go(fake, own=T("me"))
        self.assertEqual(fake.started, [])

    def test_dry_run_lists_and_purges_nothing(self):
        fake = FakePlatform([row(T("old"), 5)])
        result = self.go(fake, {"dry_run": True})
        self.assertEqual((result["purged"], result["candidates"], fake.started), (0, 1, []))
        self.assertTrue(any(line.startswith(T("old") + ": candidate") for line in self.out))

    def test_batch_is_bounded_oldest_first(self):
        fake = FakePlatform([row(T(f"t{i}"), 10 + i, status="inactive") for i in range(5)])
        result = self.go(fake, {"max_per_run": 2})
        self.assertEqual(result["purged"], 2)
        self.assertEqual([s for s, _ in fake.started], [T("t4"), T("t3")])
        self.assertEqual(len(fake.tenants), 3)

    def test_a_held_lock_skips_the_tenant(self):
        fake = FakePlatform([row(T("a"), 9, status="inactive"), row(T("b"), 8, status="inactive")])
        lock = tr.Lock(T("a"), self.locks)
        self.assertTrue(lock.acquire())
        self.go(fake)
        self.assertEqual(fake.started, [(T("b"), "purge")])
        self.assertIn(T("a"), fake.tenants)
        lock.release()
        self.assertTrue(tr.Lock(T("a"), self.locks).acquire())  # released locks are free; unrelated locks are freed after a run

    def test_not_eligible_purge_is_kept(self):
        fake = FakePlatform([row(T("wait"), 9, status="inactive")], not_eligible=[T("wait")])
        result = self.go(fake)
        self.assertEqual((result["purged"], result["failed"]), (0, 1))
        self.assertIn(T("wait"), fake.tenants)

    def test_deactivated_non_runner_tenant_is_excluded_by_name_even_at_retention_0(self):
        fake = FakePlatform([row("acme-test", 90, status="inactive"), row("req384-x", 90, status="inactive")])
        self.go(fake)
        self.assertEqual(fake.started, [])
        self.assertEqual(set(fake.tenants), {"acme-test", "req384-x"})

    def test_active_old_runner_tenant_is_deactivated_then_purged_in_order(self):
        fake = FakePlatform([row(T("act"), 3)])
        result = self.go(fake)
        self.assertEqual(fake.started, [(T("act"), "suspend"), (T("act"), "purge")])
        self.assertEqual((result["purged"], result["failed"], fake.tenants), (1, 0, {}))

    def test_active_runner_tenant_younger_than_a_day_is_untouched(self):
        fake = FakePlatform([row(T("new"), 0.9)])
        self.go(fake)
        self.assertEqual(fake.started, [])
        self.assertEqual(fake.tenants[T("new")]["status"], "active")

    def test_purge_is_never_started_when_deactivate_fails(self):
        fake = FakePlatform([row(T("stuck"), 3)])
        real_post = fake.__call__

        def failing(method, path, body=None):
            r = real_post(method, path, body)
            if method == "POST" and body["initial_variables"]["action"] == "suspend":
                fake.instances[r[1]["instance_id"]] = "ERROR"
            return r
        result = self.go(failing)
        self.assertEqual(fake.started, [(T("stuck"), "suspend")])
        self.assertEqual(result["left"], 1)

    def test_not_eligible_is_a_loud_named_failure_and_not_retried(self):
        fake = FakePlatform([row(T("a"), 9, status="inactive"), row(T("b"), 8, status="inactive")],
                            not_eligible=[T("a"), T("b")])
        result = self.go(fake)
        self.assertEqual((result["failed"], result["purged"]), (1, 0))
        self.assertEqual(fake.started, [(T("a"), "purge")])
        failed = [l for l in self.out if l.startswith("FAILED")]
        self.assertEqual(len(failed), 1)
        self.assertIn(T("a"), failed[0])
        self.assertIn("LETFLOW_PROVISIONER_RETENTION_DAYS", failed[0])

    def test_extra_allow_entry_is_taken_but_only_when_listed(self):
        fake = FakePlatform([row("leftover-one", 9, status="inactive"), row("leftover-two", 9, status="inactive")])
        self.go(fake, extra=["leftover-one"])
        self.assertEqual(fake.started, [("leftover-one", "purge")])

    def test_shipped_extra_list_is_empty(self):
        self.assertEqual(tr.load_extra(), [])

    def test_host_guard_and_spec_are_refused_before_any_request(self):
        fake = FakePlatform([row(T("old"), 9)])
        with self.assertRaises(ValueError):
            tr.execute(fake, {}, "bpm-default", "https://letflow.example.com", {}, now=NOW, extra=[],
                        state_root=self.state)
        with self.assertRaises(ValueError):
            tr.execute(fake, {"days": 0}, "bpm-default", BASE, {}, now=NOW, extra=[], state_root=self.state)
        with self.assertRaises(ValueError):
            tr.execute(fake, {"max_per_run": 99}, "bpm-default", BASE, {}, now=NOW, extra=[], state_root=self.state)
        self.assertEqual(fake.started, [])

    def test_shipped_scenario_step_is_valid(self):
        doc = json.loads((HERE.parents[2] / "test" / "uat" / "processes" / "BP-PLATFORM-25-designer.json").read_text())
        step = next(s for s in doc["cleanup"] if s["id"] == "c11")
        self.assertIsNone(tr.spec_problem(step["do"]["tenant_retention"]))
        self.assertIn("tenant_retention", runner.DO_KINDS)
        self.assertEqual((tr.DEFAULT_DAYS, tr.DEFAULT_MAX_PER_RUN), (1, 20))

    def test_the_shipped_step_purges_twenty_active_first(self):
        """T-3502 (PM go of 1 Dec): the shipped step purges for real, 20 per run, ACTIVE tenants first."""
        doc = json.loads((HERE.parents[2] / "test" / "uat" / "processes" / "BP-PLATFORM-25-designer.json").read_text())
        step = next(s for s in doc["cleanup"] if s["id"] == "c11")
        self.assertEqual(step["do"]["tenant_retention"],
                         {"days": 1, "max_per_run": 20, "dry_run": False, "active_first": True})

    def test_a_batch_of_20_is_allowed_and_26_is_not(self):
        self.assertIsNone(tr.spec_problem({"max_per_run": 25}))
        self.assertIsNotNone(tr.spec_problem({"max_per_run": 26}))


class RetentionStuckRules(unittest.TestCase):
    """T-3482: the rules that keep the retention from sticking (a purged tenant, a fixed request id, a refused
    start that was counted as a "left", and a run that purged nothing and was green anyway)."""

    def setUp(self):
        self.locks = tempfile.mkdtemp()
        self.state = tempfile.mkdtemp()
        self.out = []

    def go(self, fake, spec=None):
        return tr.execute(fake, spec if spec is not None else {}, "bpm-default", BASE, {"qoimeks-qa": ""}, now=NOW,
                          lock_root=self.locks, extra=[], sleep=lambda s: None, out=self.out.append,
                          state_root=self.state)

    @staticmethod
    def refusing(fake, status=500):
        """A platform that refuses to start the process (the admission gate, the stuck call key)."""
        def call(method, path, body=None):
            if method == "POST" and path == "/api/v1/instances":
                return status, {"error": "internal_error"}, ""
            return fake(method, path, body)
        return call

    def test_a_purged_tenant_is_never_a_candidate(self):
        fake = FakePlatform([row(T("gone"), 9, status="inactive", display_name="purged"),
                             row(T("here"), 9, status="inactive")])
        result = self.go(fake)
        self.assertEqual(fake.started, [(T("here"), "purge")])
        self.assertEqual(result["candidates"], 1)
        self.assertIn(T("gone"), fake.tenants)

    def test_the_request_id_is_new_for_every_attempt(self):
        fake = FakePlatform([row(T("stuck"), 9, status="inactive")], not_eligible=[T("stuck")])
        self.go(fake)  # the purge is refused as not eligible: the tenant stays
        self.go(fake)  # the next run tries the same tenant again
        self.assertEqual(len(fake.request_ids), 2)
        self.assertNotEqual(fake.request_ids[0], fake.request_ids[1])

    def test_a_refused_start_is_a_failure_and_not_a_left(self):
        fake = FakePlatform([row(T("refused"), 9, status="inactive")])
        result = self.go(self.refusing(fake))
        self.assertEqual((result["purged"], result["left"], result["refused"]), (0, 0, 1))
        self.assertTrue([l for l in self.out if l.startswith("FAILED")], self.out)

    def test_a_refused_start_does_not_stop_the_batch(self):
        fake = FakePlatform([row(T("a"), 9, status="inactive"), row(T("b"), 8, status="inactive")])
        result = self.go(self.refusing(fake))
        self.assertEqual(result["refused"], 2)
        self.assertEqual(result["failed"], 0)

    def test_a_run_without_progress_fails_with_the_counts(self):
        fake = FakePlatform([row(T(f"t{i}"), 9 + i, status="inactive") for i in range(6)])
        result = self.go(self.refusing(fake))
        self.assertEqual(result["purged"], 0)
        self.assertEqual(result["refused"], 6)
        self.assertIn("no progress", result["no_progress"])
        self.assertIn("6", result["no_progress"])

    def test_four_refused_tenants_are_below_the_threshold(self):
        self.assertEqual(tr.NO_PROGRESS_THRESHOLD, 5)
        fake = FakePlatform([row(T(f"t{i}"), 9 + i, status="inactive") for i in range(4)])
        result = self.go(self.refusing(fake))
        self.assertEqual(result["purged"], 0)
        self.assertEqual(result["no_progress"], "")  # four refused tenants are below the threshold

    def test_a_dry_run_never_fails_for_no_progress(self):
        fake = FakePlatform([row(T(f"t{i}"), 9 + i, status="inactive") for i in range(6)])
        result = self.go(self.refusing(fake), {"dry_run": True})
        self.assertEqual(result["no_progress"], "")
        self.assertEqual(fake.started, [])

    def test_the_live_fixture_tenants_are_excluded_by_name(self):
        for slug in ("uat-tmp-fixture", "uat-tmp-admin", "sss-rehearsal", "sss-rehearsal2"):
            with self.subTest(slug=slug):
                fake = FakePlatform([row(slug, 90)])
                self.go(fake)
                self.assertEqual(fake.started, [])
                self.assertEqual(tr.exclusion(row(slug, 90), {}, "bpm-default", []), "fixture tenant")


class ActiveFirst(unittest.TestCase):
    """T-3496: the explicit order `active_first`: ACTIVE candidates before inactive ones, then oldest first."""

    PROTECTED = ("uat-tmp-fixture", "uat-tmp-admin", "sss-rehearsal", "sss-rehearsal2", "bpm-default",
                 "qoimeks-qa2", "owner-demo", "acme", "gate-one")

    def setUp(self):
        self.locks = tempfile.mkdtemp()
        self.state = tempfile.mkdtemp()
        self.out = []

    def go(self, fake, spec, now=NOW):
        return tr.execute(fake, spec, "bpm-default", BASE, {"qoimeks-qa": ""}, now=now, lock_root=self.locks,
                          extra=[], sleep=lambda s: None, out=self.out.append, state_root=self.state)

    @staticmethod
    def population():
        """16 ACTIVE and 326 INACTIVE candidates, every inactive one OLDER than every active one (a higher number
        is older). The protected tenants are ACTIVE and older than everything."""
        active = [row(T(f"act{i}"), 2 + i * 0.01) for i in range(16)]
        inactive = [row(T(f"ina{i}"), 10 + i * 0.01, status="inactive") for i in range(326)]
        protected = [row(slug, 300) for slug in ActiveFirst.PROTECTED]
        return FakePlatform(inactive + protected + active)

    @staticmethod
    def purged_slugs(fake, since=0):
        return [slug for slug, action in fake.started[since:] if action == "purge"]

    def test_four_runs_take_the_active_tenants_first_then_the_oldest_inactive(self):
        fake = self.population()
        spec = {"days": 1, "max_per_run": 5, "dry_run": False, "active_first": True}
        act = [T(f"act{i}") for i in range(15, -1, -1)]  # oldest first
        ina = [T(f"ina{i}") for i in range(325, -1, -1)]
        expected = [act[0:5], act[5:10], act[10:15], act[15:] + ina[0:4]]
        left_active = [11, 6, 1, 0]
        total = 342
        for run, want in enumerate(expected):
            with self.subTest(run=run + 1):
                before = len(fake.started)
                # the runs are an hour apart: the hour budget of the host (T-3502) is free again for each of them
                result = self.go(fake, spec, now=NOW + timedelta(minutes=61 * run))
                self.assertEqual(self.purged_slugs(fake, before), want)
                self.assertEqual((result["purged"], result["left"], result["failed"], result["refused"]), (5, 0, 0, 0))
                self.assertEqual((result["candidates"], result["active_left"]), (total, left_active[run]))
                self.assertIn(f"tenant retention: {left_active[run]} active candidate(s) left", self.out)
                total -= 5
        touched = {slug for slug, _ in fake.started}
        self.assertFalse(touched & set(self.PROTECTED), touched)
        self.assertTrue(set(self.PROTECTED) <= set(fake.tenants))

    def test_the_shipped_step_takes_the_eleven_active_candidates_first_then_nine_inactive(self):
        """T-3502 (PM go of 1 Dec): the shipped step purges 20 per run, the ACTIVE candidates first. Run 1 of 1 Dec
        purged 5 of 342 candidates (11 ACTIVE left); the next run takes those 11 ACTIVE ones and 9 inactive ones."""
        doc = json.loads((HERE.parents[2] / "test" / "uat" / "processes" / "BP-PLATFORM-25-designer.json").read_text())
        spec = next(s for s in doc["cleanup"] if s["id"] == "c11")["do"]["tenant_retention"]
        active = [row(T(f"act{i}"), 2 + i * 0.01) for i in range(11)]
        inactive = [row(T(f"ina{i}"), 10 + i * 0.01, status="inactive") for i in range(326)]
        fake = FakePlatform(inactive + active)
        result = self.go(fake, spec)
        want = [T(f"act{i}") for i in range(10, -1, -1)] + [T(f"ina{i}") for i in range(325, 316, -1)]
        self.assertEqual(self.purged_slugs(fake), want)
        self.assertEqual((result["purged"], result["left"], result["failed"], result["refused"]), (20, 0, 0, 0))
        self.assertEqual((result["candidates"], result["active_left"]), (337, 0))

    def test_without_the_key_the_order_is_oldest_first_as_before(self):
        for index, spec in enumerate(({"max_per_run": 5}, {"max_per_run": 5, "active_first": False})):
            with self.subTest(spec=spec):
                fake = self.population()
                self.go(fake, spec, now=NOW + timedelta(minutes=61 * index))
                self.assertEqual(self.purged_slugs(fake), [T(f"ina{i}") for i in range(325, 320, -1)])

    def test_the_order_is_explicit_in_the_candidate_list(self):
        old_off, new_on, old_on, odd = T("old-off"), T("new-on"), T("old-on"), T("odd")
        rows = [row(old_off, 9, status="inactive"), row(new_on, 2), row(old_on, 3), row(odd, 20, status="suspended")]
        names = lambda **kw: [c[0] for c in tr.candidates(rows, NOW, 1, {}, "bpm-default", **kw)[0]]
        self.assertEqual(names(), [odd, old_off, old_on, new_on])
        self.assertEqual(names(active_first=True), [old_on, new_on, odd, old_off])

    def test_the_protected_tenants_are_never_candidates_in_either_order(self):
        rows = [row(slug, 300) for slug in self.PROTECTED]
        for active_first in (False, True):
            self.assertEqual(tr.candidates(rows, NOW, 1, {}, "bpm-default", active_first=active_first)[0], [])

    def test_only_a_uuid_name_is_a_candidate_and_the_others_are_reported(self):
        odd = ["uat-tmp-old", f"{T('x')}-b", T("x")[:-1], "uat-tmp-" + "a" * 36, T("x").upper().replace("UAT-TMP-", "uat-tmp-")]
        fake = FakePlatform([row(slug, 9) for slug in odd + ["uat-20261101-ab12", "uat-tmp-fixture"]])
        for dry in (True, False):
            result = self.go(fake, {"dry_run": dry, "active_first": True})
            self.assertEqual((result["candidates"], fake.started), (0, []))
        for slug in odd:
            self.assertIn(f"{slug}: skipped: not a uuid name", self.out)
        self.assertEqual(sum("not a uuid name" in line for line in self.out), 2 * len(odd))

    def test_a_reviewed_extra_name_needs_no_uuid(self):
        fake = FakePlatform([row("uat-tmp-reviewed", 9, status="inactive")])
        tr.execute(fake, {}, "bpm-default", BASE, {}, now=NOW, lock_root=self.locks, extra=["uat-tmp-reviewed"],
                   sleep=lambda s: None, out=self.out.append, state_root=self.state)
        self.assertEqual(fake.started, [("uat-tmp-reviewed", "purge")])

    def test_the_key_is_checked(self):
        self.assertIsNone(tr.spec_problem({"active_first": False}))
        for bad in (1, "true", None):
            self.assertIn("active_first", tr.spec_problem({"active_first": bad}))


class RetentionStep(unittest.TestCase):
    """The step of the runner (T-3482): a refused start and a run without progress fail the STEP, so the smoke
    that plays it is red instead of green."""

    def setUp(self):
        self.out = io.StringIO()

    def runner(self, fake):
        # the run dir under a directory of its own: the hour budget of the host lives under the parent of the run
        # dir (T-3502), so every test of this file has a state of its own
        r = runner.Runner([{"id": "p", "steps": []}], base_url=BASE, tenant="bpm-default",
                          actors={"admin": {"user": "admin-user", "tenant": "bpm-default"}},
                          run_dir=Path(tempfile.mkdtemp()) / "run", out=self.out)
        r.request = lambda role, method, path, body=None, http_as=None: fake(method, path, body)
        return r

    def test_a_refused_start_fails_the_step(self):
        fake = FakePlatform([row(T("refused"), 9, status="inactive")])
        with self.assertRaises(runner.RunnerError) as caught:
            self.runner(RetentionStuckRules.refusing(fake))._tenant_retention("admin", {"days": 1}, None, {})
        self.assertIn("FAILED", str(caught.exception))

    def test_a_run_without_progress_fails_the_step(self):
        fake = FakePlatform([row(T(f"t{i}"), 9 + i, status="inactive") for i in range(6)])
        with self.assertRaises(runner.RunnerError) as caught:
            self.runner(RetentionStuckRules.refusing(fake))._tenant_retention("admin", {"days": 1}, None, {})
        self.assertIn("no progress", str(caught.exception))
        self.assertIn("6", str(caught.exception))

    def test_a_healthy_run_passes_the_step(self):
        fake = FakePlatform([row(T("old"), 9, status="inactive")])
        status, result, _ = self.runner(fake)._tenant_retention("admin", {"days": 1}, None, {})
        self.assertEqual((status, result["purged"]), (200, 1))

    def test_a_run_with_the_hour_budget_used_passes_the_step(self):
        """T-3502: the hour budget of the host is not a failure of the step: the run purges nothing and is green."""
        fake = FakePlatform([row(T("old"), 9, status="inactive")])
        r = self.runner(fake)
        status, result, _ = r._tenant_retention("admin", {"days": 1, "max_per_run": 1}, None, {})
        self.assertEqual((status, result["purged"]), (200, 1))
        status, result, _ = r._tenant_retention("admin", {"days": 1, "max_per_run": 1}, None, {})
        self.assertEqual((status, result["purged"]), (200, 0))
        self.assertTrue(result["hour_budget_refused"])
        self.assertEqual((result["left"], result["failed"], result["refused"]), (0, 0, 0))


class HourBudget(unittest.TestCase):
    """T-3502: the hour budget of a host. `max_per_run` caps one run; the state file (under the runner state
    directory, one file per day, written atomically) caps the purges of ALL the runs of the last 60 minutes. The
    T-3496 smoke played BP-PLATFORM-25 twice (03:22Z and 03:31Z) and purged 5 + 5: the budget stops that.

    The total of the hour is the `max_per_run` of the step (20 for the shipped step of BP-PLATFORM-25): the guard
    only has to stop a double claim from doubling."""

    QA = "https://qa.bizdala.com"
    OTHER_QA = "https://other.letflow.qa.bizdala.com"

    def setUp(self):
        self.locks = tempfile.mkdtemp()
        self.state = tempfile.mkdtemp()
        self.out = []

    def go(self, fake, spec=None, now=NOW, base=BASE):
        return tr.execute(fake, spec if spec is not None else {}, "bpm-default", base, {"qoimeks-qa": ""}, now=now,
                          lock_root=self.locks, extra=[], sleep=lambda s: None, out=self.out.append,
                          state_root=self.state)

    @staticmethod
    def tenants(count=8, start=0):
        return [row(T(f"t{i}"), 9 + i, status="inactive") for i in range(start, start + count)]

    def test_two_runs_in_a_row_purge_five_and_then_nothing(self):
        fake = FakePlatform(self.tenants())
        first = self.go(fake, {"max_per_run": 5})
        self.assertEqual((first["purged"], first["hour_budget_refused"]), (5, False))
        second = self.go(fake, {"max_per_run": 5})
        self.assertEqual(second["purged"], 0)
        self.assertTrue(second["hour_budget_refused"])
        self.assertIn("hour budget used: 5 of 5", self.out)
        # a refused run is NOT a failure and NOT a left tenant
        self.assertEqual((second["left"], second["failed"], second["refused"]), (0, 0, 0))
        self.assertEqual(second["no_progress"], "")

    def test_the_budget_is_used_again_after_sixty_minutes(self):
        fake = FakePlatform(self.tenants())
        self.go(fake, {"max_per_run": 5})
        later = self.go(fake, {"max_per_run": 5}, now=NOW + timedelta(minutes=61))
        self.assertEqual(later["purged"], 3)  # the three tenants the first run did not reach
        self.assertFalse(later["hour_budget_refused"])

    def test_the_budget_is_still_used_one_minute_before_the_hour_is_over(self):
        fake = FakePlatform(self.tenants())
        self.go(fake, {"max_per_run": 5})
        later = self.go(fake, {"max_per_run": 5}, now=NOW + timedelta(minutes=59))
        self.assertEqual(later["purged"], 0)
        self.assertTrue(later["hour_budget_refused"])

    def test_a_dry_run_never_spends_the_budget(self):
        fake = FakePlatform(self.tenants())
        dry = self.go(fake, {"max_per_run": 5, "dry_run": True})
        self.assertEqual((dry["purged"], dry["hour_budget_used"], dry["hour_budget_refused"]), (0, 0, False))
        real = self.go(fake, {"max_per_run": 5})
        self.assertEqual(real["purged"], 5)  # the dry run spent nothing

    def test_a_failed_purge_spends_only_what_it_purged(self):
        fake = FakePlatform([row(T("ok"), 10, status="inactive"), row(T("bad"), 9, status="inactive")],
                            not_eligible=[T("bad")])
        first = self.go(fake, {"max_per_run": 5})
        self.assertEqual((first["purged"], first["failed"]), (1, 1))
        self.assertEqual(first["hour_budget_used"], 1)
        second = self.go(fake, {"max_per_run": 5})
        self.assertEqual((second["purged"], second["failed"]), (0, 1))
        self.assertEqual(second["hour_budget_used"], 1)  # the failure spent nothing

    def test_the_budget_crosses_midnight(self):
        """T-3502: the state is a file per day, and a window that crosses midnight is whole."""
        fake = FakePlatform(self.tenants())
        before = NOW.replace(hour=23, minute=50)
        self.go(fake, {"max_per_run": 5}, now=before)
        second = self.go(fake, {"max_per_run": 5}, now=before + timedelta(minutes=20))
        self.assertEqual(second["purged"], 0)
        self.assertTrue(second["hour_budget_refused"])

    def test_the_state_is_not_shared_across_qa_hosts(self):
        first = self.go(FakePlatform(self.tenants()), {"max_per_run": 5}, base=self.QA)
        other = self.go(FakePlatform(self.tenants()), {"max_per_run": 5}, base=self.OTHER_QA)
        self.assertEqual((first["purged"], other["purged"]), (5, 5))
        self.assertFalse(other["hour_budget_refused"])

    def test_the_same_host_with_a_trailing_slash_shares_the_budget(self):
        first = self.go(FakePlatform(self.tenants()), {"max_per_run": 5}, base=self.QA)
        same = self.go(FakePlatform(self.tenants()), {"max_per_run": 5}, base=self.QA + "/")
        self.assertEqual(first["purged"], 5)
        self.assertEqual(same["purged"], 0)
        self.assertTrue(same["hour_budget_refused"])

    def test_the_state_is_a_day_file_under_the_state_directory(self):
        self.go(FakePlatform(self.tenants()), {"max_per_run": 5})
        files = sorted(Path(self.state).rglob("*.json"))
        self.assertEqual(len(files), 1)
        self.assertIn(tr.BUDGET_DIR, files[0].parts)
        self.assertRegex(files[0].stem, r"^\d{4}-\d{2}-\d{2}$")
        self.assertEqual([p.name for p in Path(self.state).rglob("*.tmp")], [])  # no temporary file is left

    def test_the_shipped_step_keeps_its_twenty_per_run(self):
        """T-3502: the shipped step purges 20 per run, and the hour budget is the same 20 for the host."""
        doc = json.loads((HERE.parents[2] / "test" / "uat" / "processes" / "BP-PLATFORM-25-designer.json").read_text())
        spec = next(s for s in doc["cleanup"] if s["id"] == "c11")["do"]["tenant_retention"]
        fake = FakePlatform(self.tenants(25))
        first = self.go(fake, spec)
        self.assertEqual((first["purged"], first["hour_budget_cap"]), (20, 20))
        second = self.go(fake, spec)
        self.assertEqual((second["purged"], second["hour_budget_used"]), (0, 20))
        self.assertTrue(second["hour_budget_refused"])
        self.assertIn("hour budget used: 20 of 20", self.out)

    def test_two_runs_in_a_row_with_the_cap_twenty_purge_twenty_in_the_hour_in_all(self):
        """T-3502 (PM 1 Dec 09:4x): the release criterion of the operator. Two runs in a row with the cap of the
        shipped step (20) purge no more than 20 tenants in the hour IN ALL: 12 + 8 when the work is split over the
        two runs (the second run takes what is left of the hour) and 20 + 0 when the first run has enough
        candidates. A third run inside the same hour purges nothing."""
        doc = json.loads((HERE.parents[2] / "test" / "uat" / "processes" / "BP-PLATFORM-25-designer.json").read_text())
        spec = next(s for s in doc["cleanup"] if s["id"] == "c11")["do"]["tenant_retention"]
        self.assertEqual(spec["max_per_run"], 20)  # the cap of the shipped step
        # the first run finds 12 candidates only: it purges 12 and leaves room in the hour
        fake = FakePlatform(self.tenants(12))
        first = self.go(fake, spec)
        self.assertEqual((first["purged"], first["hour_budget_used"]), (12, 12))
        # 8 more throwaway tenants appear: the second run takes what is left of the hour (20 - 12)
        for t in self.tenants(8, start=12):
            fake.tenants[t["slug"]] = t
        second = self.go(fake, spec)
        self.assertEqual((second["purged"], second["hour_budget_used"]), (8, 20))
        self.assertFalse(second["hour_budget_refused"])
        # the hour is full: a third run purges nothing and says so (not a failure)
        third = self.go(fake, spec)
        self.assertEqual((third["purged"], third["hour_budget_used"]), (0, 20))
        self.assertTrue(third["hour_budget_refused"])
        self.assertIn("hour budget used: 20 of 20", self.out)
        self.assertEqual((third["left"], third["failed"], third["refused"]), (0, 0, 0))


if __name__ == "__main__":
    unittest.main()
