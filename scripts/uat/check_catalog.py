#!/usr/bin/env python3
"""check_catalog.py [area ...|all] -- checks the business-process map (D-168/D-169) and its COVERAGE.

The map is docs/bp/<area>.json (a JSON list of process entries, schema: docs/bp/README.md) plus
docs/bp/orphans-<area>.md (the inventory items no process uses, one table row each).

Checks (every problem is one line `ERROR <file>: <what>`):
  * the JSON is valid and every entry has the required fields with the right types;
  * ids are unique across all catalog files and have the form BP-<AREA>-nn for the area of the file;
  * status is implemented | partial | planned (planned needs a `requirement`; the other two need tasks with code_refs);
  * every code_ref resolves: `path:line` -- the file exists under the root and the line is within its length;
    `path::NAME` -- the file exists and NAME is the name or an alias of exactly one inventory item of that file;
  * every `scenario` path exists, or is null, and the `timeout_s` of every step of that scenario is a number of
    1 to 120 seconds (T-3316: the read timeout of the step's own request);
  * the optional `executed_by` of every entry: `direct` (the default) or `definition:<process_key>`; any
    other form is an error, and a `definition:` value must name a process key;
  * COVERAGE: every item of `bp_inventory.py <area>` is referenced by at least one process task (code_refs /
    route / forms / functions, see docs/bp/README.md "How coverage is counted") OR is listed in the area's
    orphan file; the percentage per area is printed, and the exit code is 1 below 100%.
  * the orphan file: each row has function, file:line, what it does, history, why it exists, proposed action;
    file:line resolves and falls inside an inventory item (a stale row is an error); the action is one of
    `give a process`, `keep as a platform function`, `remove`.

Areas: with no argument, every area that has a catalog or orphan file; `all` = every area (an area with no
file then has 0% coverage and fails); or a list of area names. An area with an empty inventory has no items to
cover (100%).

The report counts, per area and for all areas together, how many processes are `direct` (a hard-coded route or
function) and how many are `definition:` (the process runs as a BPM definition of the engine). The owner's rule
D-175: a new business process is a definition, so the counts show how far the map has come.

Exit code: 0 all fine, 1 an error or coverage below 100%, 2 usage. Standard library only; `--root DIR` points
at another checkout; `--json` prints the result as JSON.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import re
import sys
from pathlib import Path

# JSON support files under docs/bp/ that are not area catalogs (docs/bp/README.md).
NON_AREA_FILES = frozenset({
    "public-routes.json",
    "dead-code.json",
    "dead-code-allow.json",
    "dead-code-baseline.json",
})

HERE = Path(__file__).resolve().parent
DEFAULT_ROOT = HERE.parents[1]
STATUSES = ("implemented", "partial", "planned")
ACTIONS = ("give a process", "keep as a platform function", "remove")
ORPHAN_COLUMNS = ("function", "file:line", "what it does", "history", "why it exists", "proposed action")
ENTRY_FIELDS = (
    "id", "area", "title", "description", "actors", "preconditions", "tasks", "inputs", "outputs",
    "refusals", "scenario", "status",
)
TASK_FIELDS = ("actor", "forms", "functions", "route", "code_refs", "result")
REF_RE = re.compile(r"^(.+):(\d+)$")
# The other form of a code_ref: the NAME of an inventory item of the file. It does not move when lines move.
NAME_REF_RE = re.compile(r"^(.+?)::(.+)$")

# The optional `executed_by` of an entry (D-175): who runs the process.
#   `direct`            -- a hard-coded route or function (the default of every existing entry);
#   `definition:<key>`  -- a BPM definition of the engine, named by its process key.
# A missing field means `direct`: the existing maps are not rewritten by this tool.
EXECUTED_BY_DIRECT = "direct"
EXECUTED_BY_DEFINITION = "definition:"
# A proof experiment (not a process the engine runs, e.g. the definition-drives-execution proof): counted apart.
EXECUTED_BY_NA = "n/a"
# A process key: the name of a definition (`stock_receipt`, `platform.register_tenant`). The
# engine accepts any name of 1..255 characters; the tool refuses the shapes that could not
# name a definition at all (spaces, a leading dot, an empty key).
PROCESS_KEY_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_.\-]*$")
MAX_PROCESS_KEY = 255


def load_inventory_module():
    spec = importlib.util.spec_from_file_location("bp_inventory", HERE / "bp_inventory.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["bp_inventory"] = mod
    spec.loader.exec_module(mod)
    return mod


def load_runner_module():
    """The UAT runner (the file that plays a scenario): it owns the rule of the step keys."""
    spec = importlib.util.spec_from_file_location("uat_runner", HERE / "runner.py")
    mod = importlib.util.module_from_spec(spec)
    sys.modules["uat_runner"] = mod
    spec.loader.exec_module(mod)
    return mod


INV = load_inventory_module()
RUNNER = load_runner_module()


def scenario_timeout_problems(path: Path, where: str) -> list[str]:
    """The `timeout_s` of every step of a scenario file must be a number of 1..120 s (T-3316).

    The rule lives in the runner (the file that plays the scenario) and the static check of the process files
    (scripts/uat/check_processes.py) asks the runner for it, so the three never disagree about one file. The
    catalog asks too: it is what names the scenario files. A file that does not parse is not this check's
    problem: the runner refuses it (exit 2) and check_processes.py names the line."""
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return []
    if not isinstance(doc, dict):
        return []
    problems = []
    for group, steps in (("step", doc.get("steps") or []), ("cleanup", doc.get("cleanup") or [])):
        if not isinstance(steps, list):
            continue
        for step in steps:
            if not isinstance(step, dict) or "timeout_s" not in step:
                continue
            try:
                RUNNER.step_timeout_s(step)
            except RUNNER.ConfigError as err:
                problems.append(f"ERROR {where}: {group} {step.get('id', '?')}: {err}")
    return problems


def norm_route(route: str) -> str:
    """`post /api/v1/x/:Id/` -> `POST /api/v1/x/:`: verb upper-case, path parameters unnamed, no trailing slash."""
    parts = route.strip().split(None, 1)
    if len(parts) != 2:
        return route.strip()
    path = re.sub(r":\w+", ":", parts[1].strip()).rstrip("/") or "/"
    return f"{parts[0].upper()} {path}"


def line_count(path: Path) -> int:
    return len(path.read_text(encoding="utf-8", errors="replace").splitlines())


_ITEMS_CACHE: dict[Path, list[dict]] = {}


def inventory_items(root: Path) -> list[dict]:
    """The items of every area of the tree, read once per root (only a `path::NAME` ref needs them)."""
    if root not in _ITEMS_CACHE:
        _ITEMS_CACHE[root] = INV.inventory(root, "all")
    return _ITEMS_CACHE[root]


def named_items(items: list[dict], path: str, name: str) -> list[dict]:
    """The distinct items of `path` that carry `name` as their name or as an alias."""
    hits = {it["id"]: it for it in items
            if it["path"] == path and (it["name"] == name or name in it.get("aliases", []))}
    return list(hits.values())


def check_ref(root: Path, ref: str, allow_name: bool = True, allow_file: bool = False) -> str | None:
    """None when `path:line` (or, if allowed, `path::NAME` or the bare file path) resolves, else the reason."""
    if allow_file and isinstance(ref, str) and ref and ":" not in ref and not ref.startswith("/") and " " not in ref:
        full = (root / ref).resolve()
        try:
            full.relative_to(root)
        except ValueError:
            return f"code_ref {ref!r} leaves the repository"
        return None if full.is_file() else f"code_ref {ref!r}: file does not exist"
    named = NAME_REF_RE.match(ref) if allow_name and isinstance(ref, str) else None
    m = named or (REF_RE.match(ref) if isinstance(ref, str) else None)
    if not m or (not named and "::" in ref):
        return f"code_ref {ref!r} is not path:line" + (" or path::NAME" if allow_name else "")
    path = m.group(1)
    full = (root / path).resolve()
    try:
        full.relative_to(root)
    except ValueError:
        return f"code_ref {ref!r} leaves the repository"
    if not full.is_file():
        return f"code_ref {ref!r}: file does not exist"
    if named:
        hits = named_items(inventory_items(root), path, m.group(2))
        if not hits:
            return f"code_ref {ref!r} names no inventory item of {path}"
        if len(hits) > 1:
            listed = ", ".join(f"{it['name']} (line {it['line']})" for it in hits)
            return f"code_ref {ref!r} names {len(hits)} inventory items of {path}: {listed}"
        return None
    line = int(m.group(2))
    if line < 1 or line > line_count(full):
        return f"code_ref {ref!r}: line outside the file ({line_count(full)} lines)"
    return None


def is_str_list(v) -> bool:
    return isinstance(v, list) and all(isinstance(x, str) for x in v)


def parse_executed_by(entry: dict) -> tuple[str | None, str | None, str | None]:
    """The `executed_by` of an entry: (value, kind, problem).

    The field is optional: a missing one means `direct` (D-175 -- the existing entries are
    direct until they are migrated). `kind` is `direct`, `definition` or None when the value
    is not one of the two allowed forms; then `problem` says why.
    """
    if "executed_by" not in entry:
        return EXECUTED_BY_DIRECT, "direct", None
    raw = entry["executed_by"]
    if not isinstance(raw, str):
        return None, None, "executed_by must be a text"
    value = raw.strip()
    if value == EXECUTED_BY_DIRECT:
        return value, "direct", None
    if value == EXECUTED_BY_NA:
        return value, "n/a", None
    if value.startswith(EXECUTED_BY_DEFINITION):
        key = value[len(EXECUTED_BY_DEFINITION):]
        if not key:
            return value, None, "executed_by 'definition:' must name a process key"
        if len(key) > MAX_PROCESS_KEY or not PROCESS_KEY_RE.fullmatch(key):
            return value, None, (
                f"executed_by {value!r} must name a process key "
                "(letters, digits, '_', '-', '.', at most 255 characters)"
            )
        return value, "definition", None
    return value, None, (
        f"executed_by {value!r} must be {EXECUTED_BY_DIRECT!r}, {EXECUTED_BY_NA!r} or 'definition:<process_key>'"
    )


def executed_by_counts(entries: list[dict]) -> dict[str, int]:
    """How many entries are `direct` and how many are `definition:` (a wrong form counts as neither)."""
    counts = {"direct": 0, "definition": 0, "n/a": 0}
    for entry in entries:
        _value, kind, _problem = parse_executed_by(entry)
        if kind in counts:
            counts[kind] += 1
    return counts


def validate_entry(root: Path, fname: str, area: str, e, errors: list[str]) -> None:
    if not isinstance(e, dict):
        errors.append(f"ERROR {fname}: an entry is not an object")
        return
    eid = e.get("id", "?")
    where = f"{fname} {eid}"
    for f in ENTRY_FIELDS:
        if f not in e:
            errors.append(f"ERROR {where}: missing field {f!r}")
    if "id" in e:
        want = f"BP-{area.upper()}-"
        if not (isinstance(eid, str) and re.fullmatch(re.escape(want) + r"\d{2,}", eid)):
            errors.append(f"ERROR {where}: id must be {want}nn")
    if e.get("area") != area:
        errors.append(f"ERROR {where}: area is {e.get('area')!r}, the file is for {area!r}")
    for f in ("title", "description"):
        if f in e and not (isinstance(e[f], str) and e[f].strip()):
            errors.append(f"ERROR {where}: {f} must be a non-empty text")
    for f in ("preconditions", "inputs", "outputs", "refusals"):
        if f in e and not is_str_list(e[f]):
            errors.append(f"ERROR {where}: {f} must be a list of texts")
    actors = e.get("actors")
    if "actors" in e:
        if not (isinstance(actors, list) and actors and all(
                isinstance(a, dict) and isinstance(a.get("role"), str) and isinstance(a.get("permission"), str)
                for a in actors)):
            errors.append(f"ERROR {where}: actors must be a non-empty list of {{role, permission}}")
    status = e.get("status")
    if "status" in e and status not in STATUSES:
        errors.append(f"ERROR {where}: status {status!r} is not one of {', '.join(STATUSES)}")
    if status == "planned" and not (isinstance(e.get("requirement"), str) and e["requirement"].strip()):
        errors.append(f"ERROR {where}: a planned process names its `requirement`")
    _executed_by, _kind, problem = parse_executed_by(e)
    if problem:
        errors.append(f"ERROR {where}: {problem}")
    scenario = e.get("scenario", None)
    if "scenario" in e and scenario is not None:
        if not isinstance(scenario, str) or not (root / scenario).is_file():
            errors.append(f"ERROR {where}: scenario {scenario!r} does not exist (use null when there is none)")
        else:
            errors += scenario_timeout_problems(root / scenario, where)
    tasks = e.get("tasks")
    if "tasks" in e:
        if not isinstance(tasks, list):
            errors.append(f"ERROR {where}: tasks must be a list")
            return
        if status in ("implemented", "partial") and not tasks:
            errors.append(f"ERROR {where}: an {status} process has at least one task")
        for i, t in enumerate(tasks, 1):
            tw = f"{where} task {i}"
            if not isinstance(t, dict):
                errors.append(f"ERROR {tw}: not an object")
                continue
            for f in TASK_FIELDS:
                if f not in t:
                    errors.append(f"ERROR {tw}: missing field {f!r}")
            if "actor" in t and not (isinstance(t["actor"], str) and t["actor"].strip()):
                errors.append(f"ERROR {tw}: actor must be a non-empty text")
            for f in ("forms", "functions", "code_refs"):
                if f in t and not is_str_list(t[f]):
                    errors.append(f"ERROR {tw}: {f} must be a list of texts")
            r = t.get("route")
            if "route" in t and not (r is None or isinstance(r, str) or is_str_list(r)):
                errors.append(f"ERROR {tw}: route must be a text, a list of texts or null")
            if "result" in t and not (isinstance(t["result"], str) and t["result"].strip()):
                errors.append(f"ERROR {tw}: result must be a non-empty text")
            refs = t.get("code_refs") if is_str_list(t.get("code_refs")) else []
            if status in ("implemented", "partial") and "code_refs" in t and not refs:
                errors.append(f"ERROR {tw}: an {status} process names code_refs (file:line)")
            for ref in refs:
                problem = check_ref(root, ref, allow_file=True)
                if problem:
                    errors.append(f"ERROR {tw}: {problem}")


def load_catalog(root: Path, area: str, errors: list[str]) -> list[dict]:
    path = root / "docs/bp" / f"{area}.json"
    if not path.is_file():
        return []
    fname = f"docs/bp/{area}.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except ValueError as exc:
        errors.append(f"ERROR {fname}: invalid JSON ({exc})")
        return []
    if not isinstance(data, list):
        errors.append(f"ERROR {fname}: the file must be a JSON list of entries")
        return []
    for e in data:
        validate_entry(root, fname, area, e, errors)
    return [e for e in data if isinstance(e, dict)]


def parse_orphans(root: Path, area: str, errors: list[str]) -> list[dict]:
    path = root / "docs/bp" / f"orphans-{area}.md"
    if not path.is_file():
        return []
    fname = f"docs/bp/orphans-{area}.md"
    rows = []
    header = None
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if not line.startswith("|"):
            continue
        cells = [c.strip() for c in line.strip("|").split("|")]
        if all(re.fullmatch(r":?-{2,}:?", c) for c in cells if c):
            continue
        if header is None:
            header = [c.lower() for c in cells]
            if tuple(header) != ORPHAN_COLUMNS:
                errors.append(f"ERROR {fname}: the table header must be | {' | '.join(ORPHAN_COLUMNS)} |")
                return []
            continue
        if len(cells) != len(ORPHAN_COLUMNS):
            errors.append(f"ERROR {fname}: a row has {len(cells)} cells, expected {len(ORPHAN_COLUMNS)}: {line[:60]}")
            continue
        row = dict(zip(ORPHAN_COLUMNS, cells))
        for col, val in row.items():
            if not val:
                errors.append(f"ERROR {fname}: orphan {row['function'] or '?'}: column {col!r} is empty")
        if row["proposed action"] and row["proposed action"].lower() not in ACTIONS:
            errors.append(
                f"ERROR {fname}: orphan {row['function']}: proposed action must be one of {', '.join(ACTIONS)}"
            )
        ref = row["file:line"].strip("` ")
        named = NAME_REF_RE.match(ref)
        if not named and ":" not in ref:
            errors.append(f"ERROR {fname}: orphan {row['function']}: {ref!r} must be path::NAME (or path:line)")
            continue
        problem = check_ref(root, ref, allow_name=True)
        if problem:
            errors.append(f"ERROR {fname}: orphan {row['function']}: {problem}")
            continue
        if named:
            row["_path"] = named.group(1)
            row["_line"] = named_items(inventory_items(root), named.group(1), named.group(2))[0]["line"]
        else:
            m = REF_RE.match(ref)
            row["_path"], row["_line"] = m.group(1), int(m.group(2))
        rows.append(row)
    return rows


def covers(item: dict, entries: list[dict]) -> bool:
    names = {item["name"], *item.get("aliases", [])}
    route = norm_route(item["name"]) if item["kind"] == "route" else None
    for e in entries:
        for t in e.get("tasks", []) if isinstance(e.get("tasks"), list) else []:
            if not isinstance(t, dict):
                continue
            for ref in t.get("code_refs") or []:
                if not isinstance(ref, str):
                    continue
                named = NAME_REF_RE.match(ref)
                if named:
                    # an ambiguous or unknown name is refused by check_ref; here it only has to match
                    if named.group(1) == item["path"] and named.group(2) in names:
                        return True
                    continue
                m = REF_RE.match(ref)
                if m and m.group(1) == item["path"] and item["line"] <= int(m.group(2)) <= item["end"]:
                    return True
            routes = t.get("route")
            routes = [routes] if isinstance(routes, str) else (routes or [])
            if route and any(isinstance(r, str) and norm_route(r) == route for r in routes):
                return True
            for field in ("forms", "functions"):
                if any(isinstance(x, str) and x in names for x in t.get(field) or []):
                    return True
    return False


def orphan_covers(item: dict, orphans: list[dict]) -> bool:
    return any(o["_path"] == item["path"] and item["line"] <= o["_line"] <= item["end"] for o in orphans)


def check_area(root: Path, area: str, entries: list[dict], orphans: list[dict], errors: list[str]) -> dict:
    inv = INV.inventory(root, area)
    covered, missing = 0, []
    for it in inv:
        if covers(it, entries) or orphan_covers(it, orphans):
            covered += 1
        else:
            missing.append(it)
    for o in orphans:
        if not any(it["path"] == o["_path"] and it["line"] <= o["_line"] <= it["end"] for it in inv):
            errors.append(
                f"ERROR docs/bp/orphans-{area}.md: orphan {o['function']} ({o['file:line']}) matches no "
                f"inventory item of area {area} (stale row?)"
            )
    pct = 100.0 if not inv else 100.0 * covered / len(inv)
    return {"area": area, "items": len(inv), "covered": covered, "percent": round(pct, 1),
            "missing": [{"id": m["id"], "path": m["path"], "line": m["line"], "name": m["name"]} for m in missing]}


# The release-candidate chains. rc-sss is one file; the security registry is one fragment per area
# (rc-sec-<area>.json, T-3330), so that two area tasks never edit the same file. The fragments are found in the
# tree, not listed here: a new area adds its own file and nothing shared.
SSS_CHAIN = "rc-sss"
SEC_FRAGMENT_PREFIX = "rc-sec-"
SPLIT_CHAIN = "rc-sec"  # the former single security registry: refused
SEC_AREA_RE = re.compile(r"^SEC-(.+?)-\d+(?:-|$)")


def sec_fragment_of(stem: str) -> str:
    """The fragment a SEC process file belongs to (SEC-TENANT-ADMIN-01-x -> rc-sec-tenant-admin)."""
    m = SEC_AREA_RE.match(stem)
    return SEC_FRAGMENT_PREFIX + (m.group(1).lower() if m else "<area>")


def check_chain_coverage(root: Path, errors: list[str]) -> None:
    """Every test/uat/processes/SEC-*.json is listed exactly once in the release-candidate chains.

    The chains are rc-sss.json and the per-area fragments rc-sec-<area>.json; a fragment's id is its file name
    and it lists only the SEC-<AREA>-nn processes of its area. An entry is a string or an object with a `process`
    key; it names a file by its id or by the id plus `-<slug>` (the same resolution the chain runner uses). A
    chain entry that names no process file fails too, and so does the former single file rc-sec.json.
    """
    proc_dir = root / "test/uat/processes"
    chain_dir = root / "test/uat/chains"
    sec = sorted(f.stem for f in proc_dir.glob("SEC-*.json")) if proc_dir.is_dir() else []
    chains = [SSS_CHAIN] if (chain_dir / f"{SSS_CHAIN}.json").is_file() else []
    chains += sorted(f.stem for f in chain_dir.glob(f"{SEC_FRAGMENT_PREFIX}*.json"))
    if (chain_dir / f"{SPLIT_CHAIN}.json").is_file():
        errors.append(
            f"ERROR test/uat/chains/{SPLIT_CHAIN}.json: this registry was split by area; move its entries to "
            f"{SEC_FRAGMENT_PREFIX}<area>.json and delete the file"
        )
    elif not sec and not chains:
        return
    all_stems = sorted(f.stem for f in proc_dir.glob("*.json")) if proc_dir.is_dir() else []
    listed: dict[str, list[str]] = {s: [] for s in sec}
    for chain in chains:
        path = chain_dir / f"{chain}.json"
        try:
            doc = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, ValueError) as exc:
            errors.append(f"ERROR test/uat/chains/{chain}.json: unreadable ({exc})")
            continue
        fragment = chain.startswith(SEC_FRAGMENT_PREFIX)
        if fragment and (not isinstance(doc, dict) or doc.get("id") != chain):
            errors.append(f"ERROR test/uat/chains/{chain}.json: the id of a fragment must be its file name, {chain}")
        entries = doc.get("processes") if isinstance(doc, dict) else None
        for e in entries if isinstance(entries, list) else []:
            name = e if isinstance(e, str) else (e.get("process") if isinstance(e, dict) else None)
            if not isinstance(name, str):
                errors.append(f"ERROR test/uat/chains/{chain}.json: entry {e!r} names no process")
                continue
            hits = [s for s in all_stems if s == name or s.startswith(name + "-")]
            if not hits:
                errors.append(f"ERROR test/uat/chains/{chain}.json: entry {name} names no file in test/uat/processes")
            for s in hits:
                if fragment and sec_fragment_of(s) != chain:
                    where = f" (it belongs in {sec_fragment_of(s)}.json)" if s in listed else ""
                    errors.append(
                        f"ERROR test/uat/chains/{chain}.json: entry {name} is not a security process of this area{where}"
                    )
                if s in listed:
                    listed[s].append(chain)
    for s, found in listed.items():
        if not found:
            errors.append(
                f"ERROR test/uat/processes/{s}.json: listed in no release-candidate chain; add it to "
                f"test/uat/chains/{sec_fragment_of(s)}.json (exactly one entry required)"
            )
        elif len(found) > 1:
            errors.append(
                f"ERROR test/uat/processes/{s}.json: listed more than once ({', '.join(found)}); exactly one entry required"
            )


# T-3773 (P-07): the platform chain. Every BP-PLATFORM-* process file is played by rc-platform, so a file that is in
# no entry of it (a lost registration) fails a check. The two files below are in no chain today (found when the rule
# was written): they are named here with the reason, never skipped silently; remove a name when its file is listed.
PLATFORM_CHAIN = "rc-platform"
PLATFORM_PREFIX = "BP-PLATFORM-"
PLATFORM_CHAIN_EXEMPT = {
    "BP-PLATFORM-02-self-service-signup": "not registered when rc-platform was written (D-173); owner of the area decides",
    "BP-PLATFORM-12-handle-problem-report": "not registered when rc-platform was written (D-173); owner of the area decides",
}


def check_platform_chain(root: Path, errors: list[str]) -> None:
    """Every test/uat/processes/BP-PLATFORM-*.json is named by an entry of test/uat/chains/rc-platform.json."""
    proc_dir = root / "test/uat/processes"
    path = root / f"test/uat/chains/{PLATFORM_CHAIN}.json"
    stems = sorted(f.stem for f in proc_dir.glob(PLATFORM_PREFIX + "*.json")) if proc_dir.is_dir() else []
    if not stems and not path.is_file():
        return
    try:
        doc = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError) as exc:
        errors.append(f"ERROR test/uat/chains/{PLATFORM_CHAIN}.json: unreadable ({exc})")
        return
    entries = doc.get("processes") if isinstance(doc, dict) else None
    names = [e if isinstance(e, str) else e.get("process") for e in entries or [] if isinstance(e, (str, dict))]
    names = [n for n in names if isinstance(n, str)]
    for s in stems:
        if s not in PLATFORM_CHAIN_EXEMPT and not any(s == n or s.startswith(n + "-") for n in names):
            errors.append(
                f"ERROR test/uat/processes/{s}.json: listed in no entry of test/uat/chains/{PLATFORM_CHAIN}.json; "
                f"add it there (a platform process the release-candidate run never plays)"
            )


LINE_CITATION_RE = re.compile(
    r"(?<![A-Za-z0-9_./:-])(?P<path>[A-Za-z0-9_.][A-Za-z0-9_./-]*\.[A-Za-z][A-Za-z0-9]{0,9}):(?P<line>\d+)(?![\dA-Za-z_])")
# the doc trees the product_citations check reads: docs/**, the agent role pages, the markdown pages of the root
LINE_CITATION_TREES = ("docs", ".claude/agents")
LINE_CITATION_SKIP = ("docs/issues/",)


def is_catalog_input(rel: str) -> bool:
    """The inputs this check parses itself (T-4748): `docs/bp/<area>.json` code_refs and the `docs/bp/orphans-*.md`
    rows. It resolves their `path:line` form (and `path::NAME`) with its own errors, and the map coverage check
    refuses a NEW line form in a converted area, so the prose refusal does not read them."""
    if not rel.startswith("docs/bp/") or "/" in rel[len("docs/bp/"):]:
        return False
    name = rel[len("docs/bp/"):]
    return (name.endswith(".json") and name[:-5] in INV.AREA_NAMES) or (name.startswith("orphans-") and name.endswith(".md"))


def line_citation_errors(root: Path) -> list[str]:
    """A `path:LINE` code citation in a doc page (T-4703): refused everywhere, not only in a converted map area.

    A line moves with every edit above it, so the page breaks on the next change of the file. Write
    `path::NAME` where the sentence claims a symbol (the full path and the name of the item), or the
    file path alone where it claims none."""
    errors: list[str] = []
    files: list[Path] = [p for p in root.glob("*.md")]
    for tree in LINE_CITATION_TREES:
        base = root / tree
        if base.is_dir():
            files += list(base.rglob("*.md")) + (list(base.rglob("*.json")) if tree == "docs" else [])
    for f in sorted(files):
        rel = f.relative_to(root).as_posix()
        if rel.startswith(LINE_CITATION_SKIP) or is_catalog_input(rel):
            continue
        try:
            text = f.read_text(encoding="utf-8")
        except (OSError, UnicodeDecodeError):
            continue
        for i, line in enumerate(text.splitlines(), 1):
            for m in LINE_CITATION_RE.finditer(line):
                if "/" not in m.group("path") and m.group("path").lower().rsplit(".", 1)[-1] in ("com", "org", "net", "io"):
                    continue
                errors.append(f"ERROR {rel}:{i}: {m.group(0)} is a path:LINE citation; write path::NAME "
                              f"(the full path and the name of the item) or the file path alone")
    return errors


# T-4794 (D-286, module independence follow-up 4): a CORE file does not name a module in a permission list, a route
# table or a menu list; a module declares those in its own folder (priv/modules/<id>/access.json, its manifest).
# Core = every lib/**/*.ex outside lib/letflow/modules/<id>/ and every web/src/components/layout file (the menu).
MODULE_DECLARED_MSG = "a module is declared in its own folder"
CORE_LIB_DIR = "lib"
MODULE_LIB_PREFIX = "lib/letflow/modules/"
MENU_LIST_DIR = "web/src/components/layout"
# Hits the trunk still carries when the guard was added (2026-12-19): file -> the EXACT stripped source lines that may
# still name a module. A NEW line (even of the same module, in the same file) is not on the list and fails.
# Each is a core LIST that needs a slice of its own (module-declared grants, a menu :icon in the manifest).
MODULE_ALLOW: dict[str, set[str]] = {
    # 2026-12-19: baseline of the trunk; each line needs a slice of its own (module-declared grants, route, menu :icon)
    "lib/letflow/api/authorization.ex": {
        '@core_grantable %{STOREKEEPER: [:AssetsRead, :AssetsPost]}',
        'def endpoint_policy_key("PUT", "/number-sequences/:key/counter"), do: :HrAccess',
    },
    # 2026-12-19: baseline of the trunk; each line needs a slice of its own (module-declared grants, route, menu :icon)
    "lib/letflow/api/tenant_grants.ex": {
        '@assets_store {"assets", "storekeeper_grants", :list, [:AssetsRead, :AssetsPost]}',
        'def default_storekeeper, do: ["AssetsRead", "AssetsPost"]',
    },
    # 2026-12-19: baseline of the trunk; each line needs a slice of its own (module-declared grants, route, menu :icon)
    "lib/letflow/entities/module_read_gate.ex": {
        '@gated [{"assets", :AssetsRead}]',
    },
    # 2026-12-19: baseline of the trunk; each line needs a slice of its own (module-declared grants, route, menu :icon)
    "lib/letflow/router.ex": {
        'forward("/maintenance/v1", to: Letflow.Routers.MaintenanceV1)',
        'forward("/maintenance/v1/owner-list", to: Letflow.Routers.MaintenanceOwnerListV1)',
    },
    # 2026-12-19: baseline of the trunk; each line needs a slice of its own (module-declared grants, route, menu :icon)
    "lib/letflow/routers/number_sequences.ex": {
        'authz_put "/:key/counter", :HrAccess, scope: :tenant_wide do',
    },
    # 2026-12-19: baseline of the trunk; each line needs a slice of its own (module-declared grants, route, menu :icon)
    "lib/letflow/routers/shared_stock_access.ex": {
        'get "/codes/lookup" do',
    },
    # 2026-12-19: baseline of the trunk; each line needs a slice of its own (module-declared grants, route, menu :icon)
    "lib/letflow/shared_stock_access.ex": {
        'when permission in [:StockPost, :StockReverse],',
    },
    # 2026-12-19: baseline of the trunk; each line needs a slice of its own (module-declared grants, route, menu :icon)
    "web/src/components/layout/navIcons.tsx": {
        "'/assets': Package,",
        "'/stock': Boxes,",
        "'/stock/journal': History,",
    },
}


def module_ids(root: Path) -> list[str]:
    """The ids of the installed modules: the folders of the catalog (lib/letflow/modules/<id>/, priv/modules/<id>/)."""
    ids: set[str] = set()
    for rel in ("lib/letflow/modules", "priv/modules"):
        base = root / rel
        if base.is_dir():
            ids |= {d.name for d in base.iterdir() if d.is_dir() and not d.name.startswith((".", "_"))}
    return sorted(ids)


def module_permissions(root: Path) -> dict[str, str]:
    """permission name -> module id, from every priv/modules/<id>/access.json."""
    out: dict[str, str] = {}
    for f in sorted((root / "priv/modules").glob("*/access.json")):
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            continue
        for perm in data.get("permissions", []) if isinstance(data, dict) else []:
            if isinstance(perm, dict) and isinstance(perm.get("name"), str):
                out[perm["name"]] = f.parent.name
    return out


def is_comment_line(line: str) -> bool:
    return line.strip().startswith(("#", "//", "*", "/*", "@doc", "@moduledoc"))


def code_lines(lines: list[str]):
    """(number, line) of every line that is code: comments and the body of a @doc/@moduledoc heredoc are skipped."""
    in_doc = False
    for i, line in enumerate(lines, 1):
        st = line.strip()
        if in_doc:
            if '"""' in st:
                in_doc = False
            continue
        if st.startswith(("@doc", "@moduledoc", "@typedoc")) and st.count('"""') == 1:
            in_doc = True
            continue
        if is_comment_line(line):
            continue
        yield i, line


def module_independence_errors(root: Path, allow: dict[str, set[str]] | None = None) -> list[str]:
    """A core file naming a module in a permission list, a route table or a menu list is refused.

    Counts (code lines only; comments and docs are not read): (1) a permission name that a
    priv/modules/<id>/access.json declares, as an atom `:Name` or a quoted string, in a core lib file; (2) a quoted
    route path `/modules/<id>/...` or `/<id>/...` in a core lib file; (3) the same quoted path in a file of
    web/src/components/layout (the menu). Tests, docs, migrations, the module folders and generic code that reads
    the catalog are never read. `allow` maps a file to the exact stripped lines of the baseline."""
    allow = MODULE_ALLOW if allow is None else allow
    ids = module_ids(root)
    perms = module_permissions(root)
    if not ids:
        return []
    route_re = re.compile(r"[\"'`]/(?:modules/)?(?P<id>" + "|".join(re.escape(i) for i in ids) + r")(?:/|[\"'`])")
    perm_re = re.compile(r"(?::|[\"'])(?P<n>" + "|".join(re.escape(n) for n in perms) + r")(?![A-Za-z0-9_])") if perms else None
    jobs: list[tuple[str, bool]] = []  # (rel, is_menu)
    lib = root / CORE_LIB_DIR
    if lib.is_dir():
        for f in sorted(lib.rglob("*.ex")):
            rel = f.relative_to(root).as_posix()
            if not rel.startswith(MODULE_LIB_PREFIX):
                jobs.append((rel, False))
    menu_dir = root / MENU_LIST_DIR
    if menu_dir.is_dir():
        for f in sorted(menu_dir.glob("*.ts*")):
            rel = f.relative_to(root).as_posix()
            if ".test." not in rel:
                jobs.append((rel, True))
    errors: list[str] = []
    for rel, is_menu in jobs:
        try:
            lines = (root / rel).read_text(encoding="utf-8").splitlines()
        except (OSError, UnicodeDecodeError):
            continue
        ok = allow.get(rel, set())
        for i, line in code_lines(lines):
            if line.strip() in ok:
                continue
            hits = [(m.group("id"), m.group(0), "route table" if not is_menu else "menu list") for m in route_re.finditer(line)]
            if perm_re and not is_menu:
                hits += [(perms[m.group("n")], m.group(0), "permission list") for m in perm_re.finditer(line)]
            for mid, what, kind in hits:
                errors.append(f"ERROR {rel}:{i}: {what} names module {mid} in a core {kind}: {MODULE_DECLARED_MSG} "
                              f"(priv/modules/{mid}/access.json, the module manifest)")
    return errors


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("areas", nargs="*", help="area names, or `all` (default: areas that have a file)")
    ap.add_argument("--root", default=str(DEFAULT_ROOT))
    ap.add_argument("--json", action="store_true", help="print the result as JSON")
    ap.add_argument("--max-missing", type=int, default=20, help="uncovered items listed per area (default 20)")
    args = ap.parse_args(argv)
    root = Path(args.root).resolve()
    names = list(INV.AREA_NAMES)
    if args.areas == ["all"]:
        areas = names
    elif args.areas:
        bad = [a for a in args.areas if a not in names]
        if bad:
            print(f"check_catalog: unknown area {', '.join(bad)} (known: {', '.join(names)})", file=sys.stderr)
            return 2
        areas = args.areas
    else:
        areas = [a for a in names if (root / "docs/bp" / f"{a}.json").is_file()
                 or (root / "docs/bp" / f"orphans-{a}.md").is_file()]

    errors: list[str] = []
    results = []
    all_entries: dict[str, list[dict]] = {}
    for a in areas:
        all_entries[a] = load_catalog(root, a, errors)
    # A JSON file for a name that is neither an area nor a documented support file is an error.
    bp_dir = root / "docs/bp"
    if bp_dir.is_dir() and not args.areas:
        for f in sorted(bp_dir.glob("*.json")):
            if f.stem not in names and f.name not in NON_AREA_FILES:
                errors.append(f"ERROR docs/bp/{f.name}: not an area catalog (areas: {', '.join(names)})")
    ids: dict[str, str] = {}
    for a, entries in all_entries.items():
        for e in entries:
            eid = e.get("id")
            if isinstance(eid, str):
                if eid in ids:
                    errors.append(f"ERROR docs/bp/{a}.json: id {eid} is already used in {ids[eid]}")
                ids[eid] = f"docs/bp/{a}.json"
    check_chain_coverage(root, errors)
    if not args.areas:
        errors += line_citation_errors(root)
        errors += module_independence_errors(root)
    check_platform_chain(root, errors)
    every_entry = [e for es in all_entries.values() for e in es]
    for a in areas:
        orphans = parse_orphans(root, a, errors)
        result = check_area(root, a, every_entry, orphans, errors)
        result["executed_by"] = executed_by_counts(all_entries[a])
        results.append(result)
    totals = {"direct": 0, "definition": 0, "n/a": 0}
    for r in results:
        for kind in totals:
            totals[kind] += r["executed_by"][kind]

    failed = bool(errors) or any(r["percent"] < 100.0 for r in results) or not areas
    if args.json:
        print(json.dumps({"ok": not failed, "areas": results, "executed_by": totals, "errors": errors}, indent=1))
    else:
        if not areas:
            print("check_catalog: no catalog files under docs/bp/ (name an area, or `all`)")
        for r in results:
            print(f"COVERAGE {r['area']}: {r['covered']}/{r['items']} = {r['percent']:.1f}%")
            for m in r["missing"][: args.max_missing]:
                print(f"  uncovered {m['name']}  ({m['path']}:{m['line']})")
            if len(r["missing"]) > args.max_missing:
                print(f"  ... and {len(r['missing']) - args.max_missing} more (--max-missing)")
            print(
                f"EXECUTED BY {r['area']}: {r['executed_by']['direct']} direct, "
                f"{r['executed_by']['definition']} definition"
                + (f", {r['executed_by']['n/a']} n/a" if r["executed_by"]["n/a"] else "")
            )
        print(f"EXECUTED BY total: {totals['direct']} direct, {totals['definition']} definition"
              + (f", {totals['n/a']} n/a" if totals["n/a"] else ""))
        for line in errors:
            print(line)
        print("check_catalog: " + ("FAIL" if failed else "PASS"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
