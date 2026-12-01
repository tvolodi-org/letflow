"""tenant_retention (T-3203): retire the throwaway tenants a runner left on QA, through the product's own process.

Every throwaway tenant costs tables and catalog memory on the QA database (35,970 tables for about 55 tenants was
the QA crash of 28 Nov). A scenario's cleanup only knows its own tenant, so older ones pile up. This module is the
`tenant_retention` step kind of the runner (a cleanup step of a platform scenario, as the platform administrator):

    "do": {"tenant_retention": {"days": 1, "max_per_run": 20, "dry_run": false, "active_first": true}}

It lists the tenant registry (GET /api/v1/tenants), keeps the CANDIDATES (a slug on the allow-list, not on any
exclusion, older than `days` by `inserted_at`), and for at most `max_per_run` of them starts the seeded
process platform.tenant_lifecycle (T-2972: platform-admin started, destructive, audited): `suspend` when the tenant
is still active, then `purge` with the slug as confirmation. Never SQL. The product's own retention rule
(LETFLOW_PROVISIONER_RETENTION_DAYS) decides the purge: an ERROR instance ("not eligible yet") is reported as a
FAILED outcome (the setting is not applied on this host, so the rest of the batch would be refused too) and the
batch stops there. `dry_run` lists the candidates and starts nothing.

Order (T-3496): oldest first; `active_first` (default false) takes the ACTIVE candidates before all others.

Allow-list (a tenant matching none is never touched): `uat-tmp-<uuid>` exactly (36 characters, T-3496), plus the
slugs of test/uat/sweeps/tenant-retention-extra.json (empty: a reviewed per-tenant entry, added only after the PM's
word). Any other `uat-tmp-*` name is no candidate: the run reports it as "skipped: not a uuid name". Exclusions
(each has a test): the fixed fixture tenant `uat-tmp-fixture` and `uat-tmp-admin`, the fixture
tenants of the config (qoimeks-qa2, sss-rehearsal, sss-rehearsal2, bpm-default), `owner-*`, every retired tenant of
test/uat/retired-tenants.json, a tenant whose registry row says `tenant_type` other than `test`, the tenant of the
acting administrator, and every run that is not on a QA host (or loopback for the tests).

## The rules that keep the retention from sticking (T-3482)

The retention ran 45 times on QA and purged nothing: 900 refusals, a green step. Four rules, each with a test:

* **A purged tenant is no candidate.** The purge renames the tenant (`display_name` "purged",
  `lib/letflow/tenant_purge.ex`); a purge of it again only fills the batch of the run with a tenant that is
  already gone, and the younger tenants are never reached.
* **Every attempt starts the process with a fresh request id.** The id is part of the platform call key (the
  definition's own doc: "fresh per start"), so a fixed id per tenant and action makes the second start meet the
  first call's key: the engine answers `platform_call_key_in_use`, the router has no mapping for it (a 500), and
  the tenant is never retired.
* **A start the platform refuses is a failure, not a "left".** A refusal is not a tenant the next run may try: it
  is the run that could not do its work, and the step says so.
* **A run that purged nothing while it refused or left five or more tenants fails the step**, with the counts in
  the message. A batch of 20 refusals is not a pass.

## The hour budget of a host (T-3502)

`max_per_run` caps ONE run. It did not cap the HOST: the T-3496 smoke played BP-PLATFORM-25 twice (03:22Z and
03:31Z) and purged 5 + 5 tenants of QA, ten tenants in nine minutes. The retention keeps a small state file per
day (under the runner state directory, written atomically: a temporary file and a replace) with the tenants it
purged for the host in the last 60 minutes, and it purges no more than `max_per_run` of them in that hour, whatever
the number of runs. A run that finds the budget used says `hour budget used: N of M`, purges nothing and is NOT a
failure: it is no refused and no left tenant, and the step stays green. The state is per host (two QA hosts never
share it) and per day (the entries that leave the window are dropped). A dry run spends nothing, and a purge that
FAILED spends nothing either: only a purged tenant counts.

The total of the hour is the `max_per_run` of the step, so for the shipped step of BP-PLATFORM-25 it is 20: two runs
in a row purge 20 tenants in the hour in all (20 + 0 when the first run has enough candidates, 12 + 8 when the work
is split over the two runs).
"""

from __future__ import annotations

import hashlib
import json
import os
import re
import tempfile
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from urllib.parse import urlsplit

DEFAULT_DAYS = 1
DEFAULT_MAX_PER_RUN = 20
HARD_MAX_PER_RUN = 25
RETENTION_SETTING = "LETFLOW_PROVISIONER_RETENTION_DAYS"
POLL_S = 60  # one lifecycle instance is polled for at most this long
LOCK_STALE_S = 1800
NO_PROGRESS_THRESHOLD = 5  # five or more refused/left tenants and nothing purged: the step fails (T-3482)
BUDGET_WINDOW_MIN = 60  # the hour budget of a host (T-3502)
BUDGET_DIR = "tenant-retention"
DEFAULT_STATE_ROOT = Path(tempfile.gettempdir()) / "letflow-uat"  # without a runner state directory (T-3502)
ALLOW_RE = re.compile(r"uat-tmp-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")  # uat-tmp-<uuid> only (T-3496)
NOT_UUID = "not a uuid name"
EXCLUDED_SLUGS = ("uat-tmp-fixture", "uat-tmp-admin", "qoimeks-qa2", "sss-rehearsal", "sss-rehearsal2", "bpm-default",
                  "qoimeks-qa", "qoimeks-client1-qa")
EXCLUDED_PREFIXES = ("owner-",)
QA_HOSTS = (re.compile(r"^https://qa\.bizdala\.com/?$"), re.compile(r"^https://[a-z0-9-]+\.letflow\.qa\.bizdala\.com/?$"),
            re.compile(r"^http://(127\.0\.0\.1|localhost)(:\d+)?/?$"))
EXTRA_FILE = Path(__file__).resolve().parents[2] / "test" / "uat" / "sweeps" / "tenant-retention-extra.json"
SPEC_KEYS = {"days", "max_per_run", "dry_run", "active_first"}


def spec_problem(spec):
    """-> an error text, or None. Shared by the config check and the step."""
    if not isinstance(spec, dict) or set(spec) - SPEC_KEYS:
        return "tenant_retention is {days?, max_per_run?, dry_run?, active_first?}"
    days, cap, dry = spec.get("days", DEFAULT_DAYS), spec.get("max_per_run", DEFAULT_MAX_PER_RUN), spec.get("dry_run", False)
    if isinstance(days, bool) or not isinstance(days, int) or not 1 <= days <= 365:
        return "tenant_retention days is a whole number of 1 to 365"
    if isinstance(cap, bool) or not isinstance(cap, int) or not 1 <= cap <= HARD_MAX_PER_RUN:
        return f"tenant_retention max_per_run is a whole number of 1 to {HARD_MAX_PER_RUN}"
    if not isinstance(dry, bool):
        return "tenant_retention dry_run is true or false"
    if not isinstance(spec.get("active_first", False), bool):
        return "tenant_retention active_first is true or false"
    return None


def load_extra(path=None):
    """The reviewed extra allow-list: {"extra_allow": ["slug", ...]}. A missing file is an empty list."""
    path = Path(path or EXTRA_FILE)
    if not path.is_file():
        return []
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
        slugs = doc["extra_allow"]
    except (OSError, ValueError, KeyError, TypeError) as err:
        raise ValueError(f"cannot read {path}: {err}") from None
    if not isinstance(slugs, list) or not all(isinstance(s, str) and re.fullmatch(r"[a-z0-9][a-z0-9-]{1,62}", s) for s in slugs):
        raise ValueError(f"{path}: extra_allow is a list of tenant slugs")
    return slugs


def host_problem(base_url):
    if not any(r.match(base_url or "") for r in QA_HOSTS):
        return f"base url {base_url!r} is not a QA host: refused"
    return None


def parse_ts(text):
    try:
        ts = datetime.fromisoformat(str(text).replace("Z", "+00:00"))
    except ValueError:
        return None
    return ts if ts.tzinfo else ts.replace(tzinfo=timezone.utc)


def purged_row(row):
    """Is this registry row a tenant the product purged? The purge renames the tenant (`display_name` "purged",
    `lib/letflow/tenant_purge.ex`), and the slug stays: a purge of it again is a purge of nothing (T-3482)."""
    for key in ("display_name", "name"):
        value = row.get(key)
        if isinstance(value, str) and value.strip().lower() == "purged":
            return True
    return False


def exclusion(row, retired, own_tenant, extra):
    """-> why this registry row is never touched, or None when it may be (it is a candidate before the age test)."""
    slug = row.get("slug")
    if not isinstance(slug, str):
        return "no slug"
    if slug in EXCLUDED_SLUGS:
        return "fixture tenant"
    if slug.startswith(EXCLUDED_PREFIXES):
        return "owner tenant"
    if slug in retired:
        return "retired tenant"
    if slug == own_tenant:
        return "the tenant of the acting administrator"
    if row.get("tenant_type") not in (None, "test"):
        return f"tenant_type {row.get('tenant_type')}"
    if purged_row(row):
        return "purged tenant"
    if not (ALLOW_RE.fullmatch(slug) or slug in extra):
        return NOT_UUID if slug.startswith("uat-tmp-") else "not on the allow-list"
    return None


def candidates(rows, now, days, retired, own_tenant, extra=(), active_first=False):
    """-> ([(slug, status, inserted_at)] in the order taken, kept: {slug: reason}). `active_first` (T-3496) is a
    sort key of its own before the age: ACTIVE candidates first, each group oldest first."""
    cutoff = now - timedelta(days=days)
    out, kept = [], {}
    for row in rows:
        if not isinstance(row, dict):
            continue
        why = exclusion(row, retired, own_tenant, extra)
        if why:
            kept[str(row.get("slug"))] = why
            continue
        ts = parse_ts(row.get("inserted_at"))
        if ts is None:
            kept[row["slug"]] = "no readable inserted_at"
        elif ts > cutoff:
            kept[row["slug"]] = "younger than the retention"
        else:
            out.append((row["slug"], str(row.get("status") or ""), ts))
    out.sort(key=lambda c: (active_first and c[1] != "active", c[2], c[0]))
    return out, kept


class Lock:
    """One lock file per tenant, so two runs do not purge the same tenant. A lock older than LOCK_STALE_S is a
    crashed run's and is taken over."""

    def __init__(self, slug, root=None):
        self.path = Path(root or Path(tempfile.gettempdir()) / "uat-tenant-retention-locks") / f"{slug}.lock"
        self.held = False

    def acquire(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        for _ in range(2):
            try:
                os.close(os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600))
                self.held = True
                return True
            except FileExistsError:
                try:
                    if time.time() - self.path.stat().st_mtime < LOCK_STALE_S:
                        return False
                    self.path.unlink()
                except FileNotFoundError:
                    pass
        return False

    def release(self):
        if self.held:
            self.held = False
            try:
                self.path.unlink()
            except FileNotFoundError:
                pass


def host_key(base_url):
    """The key of the host in the hour budget state (T-3502): two QA hosts never share a file. The key is the
    NETLOC (the host and its port), so the same host with and without a trailing slash is one host."""
    netloc = urlsplit(base_url or "").netloc.lower()
    safe = re.sub(r"[^a-z0-9]+", "-", netloc).strip("-")[:40] or "host"
    return f"{safe}-{hashlib.sha256(netloc.encode('utf-8')).hexdigest()[:8]}"


def budget_folder(state_root, base_url):
    """The folder of the hour budget state of one host: <state root>/tenant-retention/<host key>."""
    return Path(state_root) / BUDGET_DIR / host_key(base_url)


def _purge_entry(entry):
    """-> (timestamp, count) of one state entry, or (None, 0) when the entry is not readable."""
    if not isinstance(entry, dict):
        return None, 0
    ts = parse_ts(entry.get("at"))
    count = entry.get("count")
    if ts is None or isinstance(count, bool) or not isinstance(count, int) or count < 0:
        return None, 0
    return ts, count


def _state_files(folder, now):
    """The state files the window can reach: the day of the run and the day before it."""
    return [folder / f"{day.isoformat()}.json" for day in (now.date(), now.date() - timedelta(days=1))]


def read_budget(state_root, base_url, now):
    """-> the tenants the retention purged for this host in the last 60 minutes (T-3502)."""
    folder = budget_folder(state_root, base_url)
    since = now - timedelta(minutes=BUDGET_WINDOW_MIN)
    total = 0
    for path in _state_files(folder, now):
        if not path.is_file():
            continue
        try:
            doc = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        for entry in doc.get("purges") or []:
            ts, count = _purge_entry(entry)
            if ts is not None and since <= ts <= now:
                total += count
    return total


def _atomic_write(path, doc):
    """Write the file whole: a temporary file beside it and a replace, so a reader never sees half a state."""
    tmp = path.with_name(f"{path.name}.{os.getpid()}.{uuid.uuid4().hex[:8]}.tmp")
    try:
        tmp.write_text(json.dumps(doc, sort_keys=True) + "\n", encoding="utf-8")
        os.replace(tmp, path)
    finally:
        try:
            tmp.unlink()
        except FileNotFoundError:
            pass


def write_budget(state_root, base_url, now, purged):
    """Record the tenants this run purged (T-3502). The state file is written atomically (a temporary file and a
    replace), so a run that dies in the middle leaves the last state whole. The entries that left the window are
    dropped, and a day that can no longer hold one is removed."""
    if purged <= 0:
        return
    folder = budget_folder(state_root, base_url)
    folder.mkdir(parents=True, exist_ok=True)
    path = folder / f"{now.date().isoformat()}.json"
    entries = []
    if path.is_file():
        try:
            entries = json.loads(path.read_text(encoding="utf-8")).get("purges") or []
        except (OSError, ValueError):
            entries = []
    since = now - timedelta(minutes=BUDGET_WINDOW_MIN)
    kept = [{"at": ts.isoformat(), "count": count} for ts, count in (_purge_entry(e) for e in entries)
            if ts is not None and since <= ts <= now]
    kept.append({"at": now.isoformat(), "count": purged})
    _atomic_write(path, {"day": now.date().isoformat(), "purges": kept})
    yesterday = (now.date() - timedelta(days=1)).isoformat()
    for old in folder.glob("*.json"):
        if re.fullmatch(r"\d{4}-\d{2}-\d{2}", old.stem) and old.stem < yesterday:
            old.unlink(missing_ok=True)


def list_registry(request):
    rows, cursor = [], None
    for _ in range(50):
        status, body, _ = request("GET", "/api/v1/tenants" + (f"?cursor={cursor}" if cursor else ""))
        if status != 200 or not isinstance(body, dict):
            raise RuntimeError(f"the tenant registry answered {status}")
        rows += [r for r in body.get("items") or [] if isinstance(r, dict)]
        cursor = body.get("next_cursor")
        if not cursor:
            return rows
    raise RuntimeError("more than 50 pages of tenants: refused")


def run_action(request, slug, action, sleep=time.sleep, poll_s=POLL_S):
    """Start platform.tenant_lifecycle for one tenant and wait for its end. -> (state, detail).

    The request id is FRESH for every attempt (T-3482): it is part of the platform call key of the process (the
    definition's own doc: "fresh per start"), so a fixed id per tenant and action makes the second start of the
    same call meet the first call's key (the engine answers `platform_call_key_in_use`, the router has no mapping
    for it: a 500) and the tenant is never retired."""
    body = {"definition_name": "platform.tenant_lifecycle",
            "initial_variables": {"slug": slug, "action": action, "confirm": slug,
                                  "request_id": str(uuid.uuid4())}}
    status, answer, _ = request("POST", "/api/v1/instances", body)
    if status not in (200, 201) or not isinstance(answer, dict) or not answer.get("instance_id"):
        return "refused", f"start answered {status}"
    instance = str(answer["instance_id"])
    if not re.fullmatch(r"[A-Za-z0-9-]{1,64}", instance):
        return "refused", "instance id is not a plain id"
    deadline = time.monotonic() + poll_s
    while True:
        status, got, _ = request("GET", f"/api/v1/instances/{instance}")
        state = str(got.get("status")) if status == 200 and isinstance(got, dict) else f"read {status}"
        if state in ("COMPLETED", "ERROR", "CANCELLED", "TERMINATED"):
            return state, instance
        if time.monotonic() >= deadline:
            return "timeout", instance
        sleep(1)


def retire(request, slug, status, sleep=time.sleep, poll_s=POLL_S):
    """-> (outcome, line): outcome is 'purged', 'left', 'failed' or 'refused'. An ACTIVE tenant is deactivated (the
    lifecycle action `suspend`: status inactive, platform-admin, audited) FIRST; purge is never started on a tenant
    that is not known to be inactive. A purge the product refuses as not eligible (409: the retention days have not
    run out, so LETFLOW_PROVISIONER_RETENTION_DAYS is not applied on this host) is a loud FAILED outcome, tried once.
    A start the platform REFUSES is a 'refused' outcome (T-3482): the run could not do its work, and the step says
    so instead of counting it as a tenant the next run may try."""
    if status not in ("active", "inactive"):
        return "left", f"{slug}: LEFT, status {status or 'unknown'} is neither active nor inactive"
    if status == "active":
        state, detail = run_action(request, slug, "suspend", sleep, poll_s)
        if state == "refused":
            return "refused", f"FAILED {slug}: the platform refused to start the deactivate (suspend): {detail}"
        if state != "COMPLETED":
            return "left", f"{slug}: LEFT, deactivate (suspend) ended {state} ({detail}); purge not started"
    state, detail = run_action(request, slug, "purge", sleep, poll_s)
    if state == "COMPLETED":
        return "purged", f"{slug}: purged through tenant.purge (instance {detail})"
    if state == "refused":
        return "refused", f"FAILED {slug}: the platform refused to start the purge: {detail}"
    if state == "ERROR":
        return "failed", (f"FAILED {slug}: purge refused as not eligible (409 not_eligible, instance {detail}): "
                          f"the retention days have not run out; check that {RETENTION_SETTING} is applied on this host")
    return "left", f"{slug}: LEFT, purge ended {state} ({detail}); the next run tries again"


def execute(request, spec, own_tenant, base_url, retired, now=None, lock_root=None, extra=None, sleep=time.sleep,
            poll_s=POLL_S, out=print, state_root=None):
    """The step. -> {"purged": n, "left": m, "failed": f, "refused": r, "candidates": k, "dry_run": bool,
    "no_progress": str, "active_left": a, "hour_budget_used": u, "hour_budget_cap": c,
    "hour_budget_refused": bool, "lines": [...]}. `active_left` counts the ACTIVE
    candidates of this run that it did not purge. Raises ValueError for a refused spec or host (before any request).

    A refused start is a 'refused' outcome and does NOT stop the batch (the counts matter); a purge the product
    refuses as not eligible is a 'failed' outcome and stops it (the setting is not applied, so the rest would be
    refused too). A run that purged nothing while it refused or left five or more tenants says so in
    `no_progress`: the step fails on it (T-3482). The hour budget of the host (T-3502) caps the purges of all the
    runs of the last 60 minutes: a run that finds it used purges nothing, says `hour budget used: N of M` and is
    NOT a failure (no 'failed', no 'left')."""
    problem = spec_problem(spec) or host_problem(base_url)
    if problem:
        raise ValueError(problem)
    days = spec.get("days", DEFAULT_DAYS)
    cap = spec.get("max_per_run", DEFAULT_MAX_PER_RUN)
    dry = spec.get("dry_run", False)
    extra = load_extra() if extra is None else extra
    now = now or datetime.now(timezone.utc)
    if now.tzinfo is None:
        now = now.replace(tzinfo=timezone.utc)
    state_root = Path(state_root) if state_root else DEFAULT_STATE_ROOT
    found, kept = candidates(list_registry(request), now, days, retired, own_tenant, extra,
                              active_first=spec.get("active_first", False))
    lines, purged, left, failed, refused, active_purged = [], 0, 0, 0, 0, 0
    used, budget_refused = read_budget(state_root, base_url, now), False

    def say(text):
        lines.append(text)
        out(text)

    say(f"tenant retention: {len(found)} candidate(s) older than {days} day(s)" + (" (dry run: nothing is purged)" if dry else ""))
    for slug in sorted(s for s, why in kept.items() if why == NOT_UUID):
        say(f"{slug}: skipped: {NOT_UUID}")
    for slug, status, ts in found:
        if dry:
            say(f"{slug}: candidate, {status or 'unknown status'}, created {ts.strftime('%Y-%m-%dT%H:%MZ')}")
    if not dry:
        allowance = cap - used
        if allowance <= 0:
            # T-3502: the hour budget of the host is used: nothing is purged, and the step is NOT red.
            budget_refused = True
            say(f"hour budget used: {used} of {cap}")
            say(f"tenant retention: nothing is purged in this run (the budget of {cap} tenant(s) per hour for this "
                "host is used; the next run does the work)")
            stop = ""
        else:
            stop = (f"retention stopped at {cap} tenant(s) per run: the rest stays for the next run"
                    if allowance == cap else
                    f"retention stopped at the hour budget: {used + allowance} of {cap} tenant(s) purged in the last "
                    "hour: the rest stays for the next run")
        taken = 0
        for slug, status, _ts in found:
            if taken >= allowance:
                if stop:
                    say(stop)
                break
            lock = Lock(slug, lock_root)
            if not lock.acquire():
                say(f"{slug}: skipped, another run holds it")
                continue
            taken += 1
            try:
                outcome, line = retire(request, slug, status, sleep, poll_s)
            finally:
                lock.release()
            say(line)
            purged += outcome == "purged"
            active_purged += outcome == "purged" and status == "active"
            left += outcome == "left"
            failed += outcome == "failed"
            refused += outcome == "refused"
            if outcome == "failed":
                say(f"retention stopped after the first not-eligible purge: the setting {RETENTION_SETTING} is not "
                    "applied, so the rest would be refused too (no retry)")
                break
        write_budget(state_root, base_url, now, purged)
    active_left = sum(status == "active" for _slug, status, _ts in found) - active_purged
    say(f"tenant retention: {active_left} active candidate(s) left")
    say(f"tenant retention: {purged} purged, {left} left, {failed} failed, {refused} refused, {len(found)} candidate(s)")
    stuck = failed + left + refused
    no_progress = ""
    if not dry and purged == 0 and stuck >= NO_PROGRESS_THRESHOLD:
        no_progress = (f"no progress: 0 purged and {stuck} refused/left tenant(s) (the threshold is "
                       f"{NO_PROGRESS_THRESHOLD}): the retention is stuck")
        say(f"FAILED retention: {no_progress}")
    return {"purged": purged, "left": left, "failed": failed, "refused": refused, "candidates": len(found),
            "dry_run": dry, "no_progress": no_progress, "active_left": active_left, "hour_budget_used": used + purged,
            "hour_budget_cap": cap, "hour_budget_refused": budget_refused, "lines": lines}
