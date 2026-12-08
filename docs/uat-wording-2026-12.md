# Wording: "UAT" and "API scenario test" (8 Dec 2026, T-4275)

Owner definition (typed, PM 8 Dec 2026): API tests, however useful, are not UAT. UAT means VISUAL tests through the
browser, with filling and clicking all required fields on the screen.

Rule used in the guides: where a page said "UAT" and meant the API runner, the process files (`test/uat/processes/*.json`),
the smoke or the nightly run, it now says "API scenario test(s)". Where it means a browser spec, it says "browser UAT".
"UAT assumption, to be confirmed by the process owner" keeps its words: it is a business-decision label, not a test.
No file, path, id, command or capability name was renamed. No gate behaviour was changed. This is a wording change only.

## Pages changed

- `docs/runbooks/ci-merge-queue.md`, `docs/runbooks/capacity-limits.md`, `docs/runbooks/production-readiness.md`:
  "UAT runner" became "API scenario test runner".
- `docs/guides/test_developer_guide.md`: directive T-2 now says "integration-level and API scenario tests".
- `docs/testing/uat-mail-trap.md`: the title and first lines name API scenario tests and browser UAT.
- `docs/bp/hr/controls.md`, `docs/bp/hr/README.md`: wording; README also carries the new requirement
  "Requirement: browser UAT for every HR screen".
- `docs/design-system/owner-review-checklist.md`: new section "Definition of done for owner-facing screens
  (next to item 24)" carries the same browser UAT sentence. No BA/design guide with a "Definition of done" heading
  exists in the product (`grep -rli "definition of done" docs` found none), so the product checklist is used.

## Not changed here, and why

- The generated pages `docs/bp/<area>.md` print the line `- UAT: scripted -- the runner scenario above runs this process.`
  (for example `docs/bp/assets.md:67`). They are produced by `scripts/bp/bp_doc.py`, which this task may not edit, and
  `bp_doc.py --check all` fails a hand-edited page. The label should become "API scenario test:" in the generator
  (a task for the product's scripts). The same holds for the JSON text fields that say "UAT" for the runner
  (for example `docs/bp/master.json:1617`): changing them needs a regenerated page, so they wait for that task.
- Historical records (`docs/uat/ba-decisions/*`, `docs/uat/uat-sweep-*`, backlog `*.uat.md` pages, migration notes) are
  a dated record and keep their words.

## Table: places in the engine, the project config and the project scripts where "uat" is in a label a person reads

Paths are relative to the team repository (`/home/tvolodi/dev/ai-dala/letflow-team`), revision a5049ef4 of its main.
Nothing here was edited.

| file:line | text | what it really runs | proposed label |
|---|---|---|---|
| engine/cli.py:2557 | `help="the deterministic UAT runner (D-167): run a process or a chain, file what failed, write the verdict table"` | the API runner `scripts/uat/runner.py`, no browser | "the deterministic API scenario runner" |
| engine/cli.py:1946 | `print(f"uat: {kind} {target} on tenant {tenant}")` | an API scenario or chain run | `api-scenarios: ...` |
| engine/cli.py:2040 | `print(f"uat: verdict {verdict} written to ...` | the verdict table of an API run | `api-scenarios: verdict ...` |
| engine/cli.py:1887 | `print(f"uat: {e}")` (also 1917, 1926, 1939, 1962, 1967, 1968, 1995, 2000, 2023, 2044, 2048) | messages of the same API run | prefix `api-scenarios:` |
| engine/smoke_cache.py:336 | `"uat_smoke FAIL: cached red of this build."` | the smoke: API scenarios on QA, no browser | `api-smoke FAIL:` |
| project/scripts/uat_smoke.sh:554 | `echo "uat_smoke outcome: $1"` | smoke outcome line (API scenarios) | `api-smoke outcome:` |
| project/scripts/uat_smoke.sh:524 | `"uat_smoke FAIL: $2 Failing run dir: $1."` | same | `api-smoke FAIL:` |
| project/scripts/uat_smoke.sh:559 | `"uat_smoke cause: $4"` | cause line of the API smoke | `api-smoke cause:` |
| project/scripts/uat_smoke.sh:423 | `"uat_smoke verdict: $1 \| nightly only (creates a realm) ..."` | verdict line per API scenario | `api-smoke verdict:` |
| project/team.toml:1020 | `patterns = ["uat_smoke outcome: PARKED", "uat_smoke cause: park"]` | the engine reads these two texts; a label change must change both sides together | follows the label above |
| project/team.toml:614 | `[[capabilities.uat_smoke]]` (gate name in the control view) | `uat_smoke.sh`: runner smoke, pilot scenarios and changed scenarios, API only | `api_smoke` (capability name; PM decides, it is read by the engine) |
| project/team.toml:571 | `[[capabilities.uat_preflight]]` | QA readiness and tenant lock before an API run | `api_preflight` |
| project/team.toml:567 | comment `The UAT regression run (D-168/D-171, the uat_run workflow)` | the API scenario run | "API scenario regression run" |
| project/team.toml:595 | `[capabilities.uat_static]` | `uat_static_check.py`: static check of YAML scenario files, runs nothing | `scenario_static` |
| project/team.toml:385 | `[uat_browser]` and its comment "the browser leg of the UAT smoke" (378) | the browser leg, not wired into the smoke or the nightly | KEEP: this is the real browser UAT; say "browser UAT leg" |
| project/workflows/uat_run.toml:1 | `description = "A UAT regression run of one business process or one chain ..."` | the API runner over a process or a chain | "An API scenario test run of ..." |
| project/workflows/uat_design.toml:1 | `description = "Design UAT scenarios for a requirement or scope ..."` | the BA writes YAML scenario files; they are the script of a walk, run later | keep "UAT scenarios" only if the walk is in a browser; else "scenario files" |
| project/scripts/uat.sh:15 | `task title must be 'UAT <group>' (got: ...)` | seeds and preflights the scenario group for an acceptance run | the task title format stays (it is parsed); message may say "acceptance run title" |
| project/scripts/uat_nightly.py:61 | `PROCESS_REL = "test/uat/processes"` | the folder of the API scenario files | path stays; name in messages: "API scenario files" |

Open for the PM: the capability names and the printed prefixes are parsed by the engine (`team.toml:1020`, the
`ready_probe`, the smoke cache), so any rename is a lab task with tests in `tests/test_engine.py`; this page proposes
labels only.
