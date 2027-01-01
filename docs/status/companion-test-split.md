# Source/companion test split: the tag rule, the runners, the CI modes (REQ-805)

This is a design note for stages 2 and 4 of `docs/uat/ba-decisions/T-1599.md` (owner decision
D-115 of 2026-11-10): it decides the `:companion` tag rule per test family, how a test is marked
in each of the three runners, the two CI modes, the canary tests and the order of the tagging
PRs. It tags nothing. No test, no helper, no setting, no CI job, no script and no exclusion is
added by it, and no file other than this one changes. Every count in it is re-measured with the
command it quotes, at the revision named in the Inputs section; the reader counts are measured
with the method the Inputs section states.

## Inputs

The revision the counts below were measured at: `origin/main` at
`be9f0a1c6` (2027-01-01), the revision this branch carries (the merge commit `c86301f42` is the
merge that brought it in). The note was first measured at `30f50396e` and the counts were
re-read at every head the trunk took since; the block below is the output at `be9f0a1c6`. The
counts are the counts of the tree of that commit; this note is the only file the branch adds to
it, and a note is not a test file, so it moves no count.

The trunk has moved on since that revision: `8bea20424`, `630840035` and `096e16890`
(2027-01-01) add two test files and change eleven others, and none of the thirteen names a
companion path, so the executable-test-file total is 3233 at the head and every family count,
the union (472), the docs-only count (299) and every per-file call below are the same as at
`be9f0a1c6`.

The command that produces the counts, read-only, `git grep` over tracked files only:

```
bash scripts/companion/test_inventory.sh
```

Its full output at `be9f0a1c6`:

```
test inventory (git grep, tracked files only)
roots: test/ web/tests/ web/src/ apps/mobile/test/   executable test files: 3231

family                  files        test/   web/tests/     web/src/ apps/mobile/test/
docs                      425          352           27           33           13
handoffs                  31           31            0            0            0
claude                      5            5            0            0            0
requirements_yaml          30           25            1            4            0
decisions                  36           34            2            0            0
runbooks                  49           49            0            0            0
uat_fixtures               39           20           18            1            0
UNION (distinct)          472
docs-only (no other)      299
```

Every count used below comes from that output or from a `--files <family>` run of the same
script (`bash scripts/companion/test_inventory.sh --files docs` prints the 425 files of the
`docs` family, one path per line; `--list` prints every family). The inventory note
`docs/status/companion-test-inventory.md` was measured on 2026-11-11 and its counts have moved;
one line per differing count:

| Count | Inventory note (2026-11-11) | This note (2027-01-01) |
|---|---:|---:|
| executable test files | 2063 | 3231 (3233 at `096e16890`) |
| docs | 254 | 425 |
| docs in `test/` | 214 | 352 |
| docs in `web/tests/` | 22 | 27 |
| docs in `web/src/` | 12 | 33 |
| docs in `apps/mobile/test/` | 6 | 13 |
| handoffs | 27 | 31 |
| claude | 5 | 5 (unchanged) |
| requirements_yaml | 29 | 30 |
| decisions | 19 | 36 |
| runbooks | 42 | 49 |
| uat_fixtures | 34 | 39 |
| union (distinct) | 295 | 472 |
| docs and no other family | 156 | 299 |

The growth is mostly the web tree (`web/src` tests grew, and every one of them that names a
`docs/` path is counted), not new readers: the number of files that actually READ a companion
path is measured separately below and is two orders of magnitude smaller than the number of
files that merely name one.

How the readers were counted, so a reader can re-run it: a file "reads" a path of a family when
the path - or a segment of it, as in `Path.join(["docs", "runbooks", "x.md"])` - is bound to a
name on a code line (not in a comment and not inside a `@moduledoc`/`@doc` block) and a
file-reading call (`File.read`, `File.ls`, `readFileSync`, `Directory.list`,
`YamlElixir.read_from_file`, ...) takes that name, wherever the read sits in the file: the
binding may be hundreds of lines above the read, and the name may be the source of a pipe
(`@runbook |> File.read!()`). A path that is the argument of a read call counts too, and so
does a path that a helper or a script under test reads (the status-history helper opens the
index; the seed script reads the scenario directory it is given). Three cases are NOT
a read, and each of them is named in the per-file table below: a path that appears only as text
in the file's own fixture, a path that appears only in a failure message, and an existence check
(`File.exists?/1`, `File.regular?/1`) - the content is not read. Per family, on the same
revision:

| Family | Files naming it | Files that read one | ExUnit | vitest | flutter |
|---|---:|---:|---:|---:|---:|
| docs | 425 | 62 | 58 | 4 | 0 |
| handoffs | 31 | 1 | 1 | 0 | 0 |
| claude | 5 | 1 | 1 | 0 | 0 |
| requirements_yaml | 30 | 6 | 6 | 0 | 0 |
| decisions | 36 | 0 | 0 | 0 | 0 |
| runbooks | 49 | 40 | 40 | 0 | 0 |
| uat_fixtures | 39 | 15 | 15 | 0 | 0 |

The `handoffs` row has exactly one reader: the test of the lint that reads `handoffs/`
(`mix letflow.lint_handoffs`, retired with `handoffs/`, T-1599 6.2) - that test goes with the
lint. The `decisions` row has none: the files that name a decision record name it in prose. The
`uat_fixtures` row has 15 readers and all 15 of them are tagged; they are named one by one in
the section "The 15 files that read a UAT fixture" below, because 14 of them name no doc path of
`BACKEND_PATHS_RE` and are therefore out of the scope of the per-file table.

A reader is not always a tagged file. Two cases are not, and both are named in the per-file table
below. The `runbooks` row: 40 files read a runbook and 39 of them are tagged. The 40th
(`test/letflow/login_directory/no_secret_in_repo_test.exs`) reads every runbook because
`docs/runbooks/` is one of the roots of its secret scan, and its subject is the scan, not the
runbook, so it stays a source test. The other 9 files of that family name a runbook without
reading one and stay source as well: 10 of the 49 stay source, 39 are tagged. The `docs` row:
`test/letflow/platform_processes/definition_v6_test.exs` reads `docs/bp/platform.json` and stays
a source test, because the business-process map stays in the public tree (the subtree table
below).

## Tag rule per family

The rule of thumb is the inventory note's, kept unchanged: a test is `@tag :companion` (runs
only where the companion checkout is present, excluded from the source-only gate) when it reads
the family path as an input and its subject is that content. A test that only mentions the path
in a comment or a message, or whose subject is a lint that takes the path as a parameter, stays
a source test.

| Family | Files | Tag rule | Stays a source test when | Per-file read needed |
|---|---:|---|---|---|
| handoffs | 31 | Narrowed from the inventory note's "Tag all", which was provisional and says so itself ("the path may be a fixture string, not an input"): tag the one file that reads a handoff path - the test of the lint that is retired with `handoffs/`. The other 30 stay source. | only the lint's own test reads a handoff path, and it goes with the lint that is retired with `handoffs/`; every other file of the family stays source today | yes (1 file reads a handoff registry) |
| claude | 5 | Narrowed from the inventory note's "Tag all except the path-rule tests": tag the one file that reads an agent role file. The other four stay source as files of this family - two of them, `test/letflow/ci_backend_path_filter_test.exs` and `test/letflow/risk_tier/risk_tier_test.exs`, are path-rule tests whose subject is a filter that lists `.claude/` patterns among many, so they stay source and get a literal fixture, and `test/letflow/simulation/runner_template_and_outcomes_test.exs` names the role file in a moduledoc, which the reader measurement of the Inputs section shows is not a read. The fifth, `test/mix/tasks/letflow_check_uat_scenario_schema_test.exs`, names the role file in a moduledoc too, but it reads a UAT fixture (the live roster and the live scenario files), so it is tagged by the UAT-fixture PR (row 6) and this row does not carry it. | the file names `.claude/` as one pattern among many in a path-rule test, or names it in prose and reads no companion path | yes (1 file reads a role file) |
| requirements_yaml | 30 | Tag when the test opens `docs/requirements.yaml`; keep when the literal is only an id or a message. Kept from the inventory note, unchanged. The register lints that read it (`mix letflow.check_requirements_registration`, `letflow.check_req_id_collision`, `letflow.check_deferral_staleness`) move with it; where they run after the move is not decided here. `letflow.check_issue_refs` is not one of them: it reads `docs/issues/`, so it belongs to the `docs` family, not to this one. | the file mentions a `REQ-nnn` id, not the file | yes (6 files read it) |
| decisions | 36 | Tag when a test greps a decision record's text; keep when it only cites a record number in a moduledoc or a comment. Kept from the inventory note, unchanged. | always, today: no test reads a record | no |
| runbooks | 49 | Narrowed from the inventory note's "Tag all": tag the 39 files that read a runbook and whose subject is the runbook - they match its exact lines (CRLF sensitive) and they are pure documentation checks. 40 files read a runbook; the 40th, `test/letflow/login_directory/no_secret_in_repo_test.exs`, reads them all as one root of its secret scan and its subject is the scan, not the runbook, so it stays source. The other 9 stay source as well: they name a runbook in a failure message, in a fixture or in an existence check, without reading one. 10 of the 49 stay source, 39 are tagged. | the file names a runbook but reads no runbook, or reads one without the runbook being its subject (the secret scan) | yes (40 files read one; 39 of them are tagged) |
| uat_fixtures | 39 | Tag when the test loads files from `test/fixtures/uat` or `docs/uat`; the UAT scenario schema lint and the simulation runner tests follow the fixtures. Kept from the inventory note, unchanged. All 15 readers are tagged, and each of them is named with its read in the section "The 15 files that read a UAT fixture" below. | the file names a fixture path but reads its own copy | yes (15 files read one) |
| docs | 425 | Two steps, kept from the inventory note. (1) The files that also hit a narrower family take that family's rule. (2) The 299 files that hit no other family are classified by subtree (the table below). The generic `docs/` match is the noisiest and is never tagged wholesale. Changed from the inventory note: its rule (2) named seven subtrees (`docs/issues`, `docs/status`, `docs/guides`, `docs/anti-patterns`, `docs/agents`, `docs/roles`, `docs/migration`) as "read companion content: tag" wholesale, and this note narrows that to "tag the files that actually read a document", because the reader measurement of the Inputs section shows that most files of those subtrees only cite the path in prose and the rule of thumb says a mention is not a read. The five subtrees the inventory note left to a per-file call stay per-file calls, and the table below gives the call for every subtree. | always, unless the subtree rule below says tag | yes (62 files read one) |

### Which table governs

The per-file call table below governs. Where a family rule and a per-file row could be read
differently, the per-file row wins; the family rule is the rule the per-file row applies, and
the order-of-the-PRs table counts the per-file calls, not the family rules. A family rule that
no per-file row contradicts is the rule for the files of that family that the per-file table
does not name.

A per-file row names one carrier: the PR of the narrowest family, so a file that reads several
companion documents is tagged once and only once. `test/letflow/docs/name_citations_test.exs` reads
a guide, the roles page, an agent instruction and a runbook; the narrowest of those families is
the runbook, so row 2 of the order table carries it and no other row tags it. The one row of the
order table that the per-file table mostly cannot back is the UAT-fixture row: of the 15 files
that read a UAT fixture, 14 name no DOC path of `BACKEND_PATHS_RE` - the `test/` part of that
filter does match a fixture path such as
`test/fixtures/uat/scenarios/assets/assets-opening-3-one-person-four-eyes-off.yaml`, but the
per-file table is built from the doc-path part of the filter alone, and a file that names only a
fixture path is out of its scope - and are therefore named in their own section below; the 15th,
`test/mix/tasks/letflow_check_uat_scenario_schema_test.exs`, names `.claude/agents/uat-runner.md`
and has its row in the table. The UAT row of the order table is counted from the reader
measurement of the Inputs section, and every one of the 15 readers is named with its read below.

### A file that matches several families

The narrowest family decides, and the families that compete are the ones the file READS: a family
the file only names in prose carries nothing, so it does not compete for the carrier. A file that
reads both `docs/runbooks/x.md` and
`docs/requirements.yaml` is a runbook test (the runbook is its subject), not a register test.
When two narrow families match, the one whose pattern is the more specific literal wins
(`handoffs/` over `docs/`, `migration/decisions/` over `docs/`); when both are equally
specific, the order of the `FAMILIES` list in `scripts/companion/test_inventory.sh` decides
(`docs`, `handoffs`, `claude`, `requirements_yaml`, `decisions`, `runbooks`, `uat_fixtures`).
The rule is total and does not need a judgement call, which is what the "a test tagged wrongly
skips silently" risk of T-1599 stage 2 asks for.

### The 299 files that name only `docs/`

Counted per subtree from `bash scripts/companion/test_inventory.sh --files docs` and the
docs-only set (the `docs` family minus every other family). The subtrees overlap (a file may
name two), so the rows do not add up to 299.

| `docs/` subtree | Files naming it | Of which read one | Tag call |
|---|---:|---:|---|
| `docs/guides/` | 92 | 1 | tag only the reader of this subtree (`web/src/components/layout/__tests__/navGuardParity.test.tsx`); the other 91 stay source (a prose citation of the guide). `test/letflow/docs/name_citations_test.exs` reads the guides as well, but it is not one of these 92: it also reads a runbook, so the narrowest family makes it a runbook test and the runbook PR carries it (row 2) |
| `docs/issues/` | 26 | 2 | tag the files that read the issue records (`test/mix/tasks/letflow.audit_issue_closures_test.exs`, `test/mix/tasks/letflow_check_issue_refs_test.exs`); the rest stay source |
| `docs/status/` | 8 | 1 | tag the reader (`test/docs/requirement_status_invariants_test.exs`, which opens the index through the status-history helper); the rest stay source |
| `docs/migration/` | 6 | 0 | tag when the file reads a decision record (none today); the rest stay source |
| `docs/agents/` | 5 | 0 | stays source (a citation): none of these five reads an agent instruction. The file that reads one (`test/letflow/docs/name_citations_test.exs`) is not one of them - it also reads a runbook, so the narrowest family makes it a runbook test and the runbook PR carries it (row 2) |
| `docs/bp/` | 58 | 1 | stays source: the business-process map stays in the public tree (the product's own tooling reads it), so `test/letflow/platform_processes/definition_v6_test.exs` keeps reading it in the checkout |
| `docs/design/` | 14 | 1 | tag when the file reads a design page (`web/src/components/diagram/__tests__/processDesignerNote.test.ts`); the rest stay source |
| `docs/security-probes/` | 15 | 2 | stays source with a literal fixture: the probe must keep running where the tree has no companion, so the class statement it asserts is copied into a fixture beside it (the two readers are `test/letflow/security_probe/g02_writer_start_inventory_test.exs` and `test/letflow/security_probe/g09_migration_impact_test.exs`) |
| `docs/frontend/` | 7 | 0 | stays source (a citation): the file that names the vocabulary page (`web/tests/unit/xUiWidgetVocabulary.test.tsx`) names it in a comment and reads nothing |
| `docs/assets/` | 4 | 1 | tag the reader (`test/letflow/modules/assets/form_count_inv8_test.exs`); the rest stay source |
| `docs/testing/` | 4 | 0 | stays source (a citation) |
| `docs/mobile/` | 2 | 0 | stays source (a citation in a Dart comment) |
| `docs/open-source/` | 1 | 1 | stays source with a literal fixture: the OSS-1 report IS on `main` (`docs/open-source/audit-report.md` is listed on `origin/main`) and it is companion material - T-1599 section 9 says of it "Contains no values, but lists where non-public content is: companion only" - so stage 5 moves it out of the tree and the audit script keeps a fixture copy of the report text |
| `docs/anti-patterns.md` | 13 | 0 | stays source (a citation, and the product's own allowlist already names it as "asserted on an in-memory description; never opened") |
| `docs/roles.md` | 5 | 3 | tag the readers; the rest stay source |
| `docs/platform-steps.md` | 1 | 0 | stays source: the file that reads the page (`test/letflow/qa_platform_step_runner_env_test.exs`) also reads two runbooks, so it is a runbook test and the runbook PR carries it |
| the other `docs/` pages (61 files, 10 of them mobile false positives: a Dart variable named `_docs` or a comment) | 61 | 3 | tag the readers (`test/letflow/security_advisories_test.exs`, `web/src/__tests__/designerGuide.test.ts`, `web/src/__tests__/glossary-ui.test.ts`); the rest stay source |

The 13 `apps/mobile/test/` files of the `docs` family are false positives of the `docs/` pattern:
9 of them name a Dart variable `_docs` (a URL prefix, as in
`apps/mobile/test/features/stock/document_post_test.dart`) and 4 cite a docs page in a comment
(`docs/mobile/architecture.md`, `docs/glossary-ui.md` and `docs/anti-patterns.md`).
No mobile test reads a companion path, so no mobile test is tagged (see the runner section).

### The files that name a path of `BACKEND_PATHS_RE`

`scripts/ci_changed_paths.sh` names about 25 doc paths as inputs of the backend gate
(`docs/requirements.yaml`, `docs/issues/`, `docs/status/requirement_status*.yaml`, `docs/roles.md`,
`docs/guides/`, `docs/agents/instructions/security-invariants.md`, `docs/security-probes/`,
`docs/migration/decisions/0061|0073|0082-*.md`, `docs/frontend/x-ui-widget-vocabulary.md`,
`docs/assets/*.md`, `docs/design/four-eyes-switch.md`, `docs/runbooks/`, `docs/agents/shared/`,
`docs/agents/ORCHESTRATOR.md`, `docs/agents/protocols/GIT_MERGE.md`, `docs/platform-steps.md`,
`docs/bp/platform.json`, `docs/open-source/audit-report.md`, `handoffs/registry.json`,
`.claude/agents/uat-runner.md`). A test that names one of those paths keeps the backend gate
running on it, which is why the paths are in the filter at all; `test/letflow/ci_backend_path_filter_test.exs`
(layer 3) is the guard that says so, and its `@not_read_allowlist` is where a path that is only
quoted as text goes.

The list below is every test file that names one of those paths AND falls in a family of the
table above: 242 files. The command that produced it (the doc-path part of `BACKEND_PATHS_RE`
against the same test specs the inventory script uses):

```
git grep -lIE -e 'docs/open-source/audit-report\.md|\.claude/agents/uat-runner\.md|docs/requirements\.yaml|docs/issues/[^/ ]+\.yaml|docs/status/requirement_status[^/ ]*\.yaml|docs/status/work_board_cutover\.yaml|docs/roles\.md|docs/guides/|docs/agents/instructions/security-invariants\.md|docs/security-advisories\.md|docs/security-probes/|docs/migration/decisions/(0061-engine-lock-order-platform-invariant|0073-domain-neutral-ledger-primitive|0082-cross-module-posting-lines)\.md|docs/frontend/x-ui-widget-vocabulary\.md|docs/assets/(stock-workflow-documents|asset-register|asset-xlsx|kz-forms-mapping)\.md|docs/design/four-eyes-switch\.md|docs/migration/stage-7-simulation-uat-parity\.md|docs/runbooks/|docs/agents/shared/HANDOFF_PROTOCOL\.md|docs/agents/ORCHESTRATOR\.md|docs/agents/protocols/GIT_MERGE\.md|docs/platform-steps\.md|docs/bp/platform\.json|handoffs/registry\.json|handoffs/[^ ]*step[^ ]*' -- ':(glob)test/**/*_test.exs' ':(glob)web/tests/**/*.test.ts' ':(glob)web/tests/**/*.test.tsx' ':(glob)web/tests/**/*.spec.ts' ':(glob)web/src/**/*.test.ts' ':(glob)web/src/**/*.test.tsx' ':(glob)apps/mobile/test/**/*_test.dart'
```

The call of each file: `tag` (the file becomes a `@moduletag :companion` test that reads the
companion through `Letflow.LetflowCase.companion_path/1`, with the `alias Letflow.LetflowCase`
the canary test uses), `stays source` (the file changes nothing), or
`stays source with a literal fixture` (the file keeps asserting on the text, and the text it
needs is copied into a fixture under `test/fixtures/`, so the assertion survives the move).

| Test file | Backend path it names | Call | Reason |
|---|---|---|---|
| `test/docs/requirement_status_invariants_test.exs` | docs/status/requirement_status*.yaml | tag | the test reads the status index through the status-history helper; the index becomes companion material, so the test follows it |
| `test/letflow/admission_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/android_release_build_test.exs` | docs/runbooks/mobile-android-release.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/api/authorization_enforcement_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/api/error_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/api/roles_matrix_parity_test.exs` | docs/roles.md | tag | the test asserts the role matrix in `docs/roles.md`; that file becomes companion material (T-1599 4.3), so the test follows it |
| `test/letflow/audit_capture_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/audit_dispositions_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/audit_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/ci_backend_path_filter_test.exs` | .claude/agents/uat-runner.md, docs/agents/shared/HANDOFF_PROTOCOL.md, docs/design/four-eyes-switch.md, docs/frontend/x-ui-widget-vocabulary.md, docs/issues/*.yaml, docs/migration/stage-7-simulation-uat-parity.md, docs/open-source/audit-report.md, docs/platform-steps.md, docs/requirements.yaml, docs/roles.md, docs/runbooks/**, docs/security-advisories.md, docs/status/requirement_status*.yaml, docs/status/work_board_cutover.yaml, handoffs/**/step*, handoffs/registry.json | stays source with a literal fixture | the allow-list of paths that are only quoted as text is the subject of the test; the paths it names leave the tree, so the list is copied into a fixture beside the test |
| `test/letflow/ci_docs_only_test.exs` | docs/requirements.yaml, docs/roles.md, docs/runbooks/**, docs/guides/** | stays source | the paths are fixture strings the test feeds to the script; no document is read, so the test stays a source test |
| `test/letflow/ci_select_tests_test.exs` | docs/requirements.yaml, docs/roles.md | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/export_import_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/migrations_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/pack_update_migration_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/promotion_assertion_rerun_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/promotion_conflict_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/promotion_plan_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/promotion_review_migration_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/promotion_review_store_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/promotion_review_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/promotion_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/rollback_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/schemas_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/search_paginated_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/search_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/semantic_validation_activation_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/semantic_validation_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/snapshot_store_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/solution_pack_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/definitions/store_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/dlq_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/docs/name_citations_test.exs` | docs/guides/adding-an-application-module.md, docs/guides/**, docs/roles.md, docs/runbooks/wms-foundation.md, docs/agents/instructions/security-invariants.md | tag | the test reads four companion documents: every guide (`Path.wildcard/2` over `docs/guides/`), `docs/roles.md`, `docs/runbooks/wms-foundation.md` and `docs/agents/instructions/security-invariants.md`. The narrowest family decides, so the runbook PR carries it (row 2) and the guides slice does not count it |
| `test/letflow/docs/roles_on_flip_docs_test.exs` | docs/roles.md, docs/runbooks/scope-enforcement-on.md | tag | the test asserts a section of `docs/roles.md` and a runbook line; both are companion material, so the test follows both |
| `test/letflow/engine/lua/platform_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/migrations_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/platform_step_runner_test.exs` | docs/platform-steps.md | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/reconstruction_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/schemas_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/separation_of_duties_test.exs` | docs/design/four-eyes-switch.md | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/service_task_wiring_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/snapshot_writer_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/sub_process_hardening_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/task_assignee_type_backfill_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/timer_wiring_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine/transition_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine_cancel_instance_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine_complete_task_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine_concurrency_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine_form_expression_reevaluation_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine_pin_resolver_catalog_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine_sub_process_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/engine_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/definitions_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/iss0648_column_promotion_trigger_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/managed_types/stamp_opener_scan_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/query_aggregate_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/query_cursor_field_grants_test.exs` | docs/guides/**, docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/query_joins_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/query_self_join_test.exs` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/query_test.exs` | docs/guides/**, docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/record/projector_test.exs` | docs/guides/**, docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/records_test.exs` | docs/guides/**, docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/restrictions_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/entities/type_access_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store/migrations_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store/partition_maintenance_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store/platform_events_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store/registry_tenant_schema_missing_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store/registry_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store/retention_operations_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store/retention_policy_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store/schemas_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/event_store_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/help/platform_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/help_test.exs` | docs/guides/**, docs/requirements.yaml, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/identity/role_backfill_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/identity_migration_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/identity_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/instances/abandoned_start_sweep_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/iss0397_join_counters_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/iss0408_join_token_record_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/iss0974_join_dispatch_id_map_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/iss0979_audit_chain_lock_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/letflow_case_test.exs` | docs/requirements.yaml | tag | the test reads the requirement register; the register moves to the companion and the register lints move with it (where they run afterwards is not decided here) |
| `test/letflow/login_directory/key_rotation_test.exs` | docs/runbooks/login-directory-pepper-rotation.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/login_directory/no_secret_in_repo_test.exs` | docs/runbooks/** | stays source | `docs/runbooks/` is one of the roots of the secret scan; the subject is the scan, not the runbook, so the file stays a source test - the scan covers less once the runbooks move out of the tree (a stage-5 question) |
| `test/letflow/login_discovery/enablement_runbook_test.exs` | docs/runbooks/login-directory-enablement.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/migration_filenames_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/module_upgrade/boot_test.exs` | docs/runbooks/module-write-handlers-manifest-hash.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/module_upgrade/fleet_test.exs` | docs/runbooks/deploy-rules.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/assets/form_count_inv8_test.exs` | docs/assets/kz-forms-mapping.md | tag | the test reads the forms mapping document; it is companion material, so the test follows it |
| `test/letflow/modules/assets/runbook_test.exs` | docs/runbooks/wms-foundation.md, docs/roles.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/catalog_items/runbook_test.exs` | docs/runbooks/wms-foundation.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/codes/runbook_test.exs` | docs/runbooks/wms-foundation.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/exam/exam_edit_live_session_report_test.exs` | docs/runbooks/** | tag | the runbook is the subject: the test runs the report it names, so it becomes a companion test that reads the report through `companion_path/1` |
| `test/letflow/modules/exam/exam_sessions_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/modules/locations/runbook_test.exs` | docs/runbooks/wms-foundation.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/mes_core/registration_test.exs` | docs/roles.md | tag | the test asserts the role matrix in `docs/roles.md`; that file becomes companion material (T-1599 4.3), so the test follows it |
| `test/letflow/modules/org/runbook_test.exs` | docs/runbooks/wms-foundation.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/procurement/registration_test.exs` | docs/roles.md | tag | the test asserts the role matrix in `docs/roles.md`; that file becomes companion material (T-1599 4.3), so the test follows it |
| `test/letflow/modules/stock/count_freeze_test.exs` | docs/runbooks/stock-counts.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/stock/pack_bump_upgrade_test.exs` | docs/runbooks/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/modules/stock/runbook_test.exs` | docs/runbooks/wms-foundation.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/stock/stock_workbook_cancel_test.exs` | docs/runbooks/stock-workbook-import.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/stock/stock_workbook_import_test.exs` | docs/runbooks/stock-workbook-import.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/modules/stock/voice_audio_regression_test.exs` | docs/runbooks/stock-voice-regression.md | stays source | the path appears in a failure message only; no document is read, so the test stays a source test |
| `test/letflow/modules/stock/voice_regression_test.exs` | docs/runbooks/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/obs/alerts_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/ordering_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/pilot_rollout_runbook_test.exs` | docs/runbooks/pilot-rollout.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/platform/migration_rollout_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/platform_processes/definition_v6_test.exs` | docs/bp/platform.json | stays source | the BP map is the map the product's own tooling reads and it stays in the public tree; the test keeps reading it in the checkout |
| `test/letflow/plugs/admission_pipeline_test.exs` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/plugs/admission_test.exs` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/plugs/auth_pipeline_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/plugs/iss0778_platform_role_seeding_e2e_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/plugs/tenant_status_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/problem_reports_runbook_test.exs` | docs/runbooks/problem-report-handoff.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/production_readiness_runbook_test.exs` | docs/runbooks/production-readiness.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/production_tenant_onboarding_runbook_test.exs` | docs/runbooks/production-tenant-onboarding.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/pwa_client_kit_test.exs` | docs/runbooks/pwa-client-test/*, docs/runbooks/mobile-web-pwa-ready-check.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/pwa_web_hosting_test.exs` | docs/runbooks/mobile-web-pwa-hosting.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/qa_platform_step_runner_env_test.exs` | docs/platform-steps.md, docs/runbooks/qa-platform-step-runner.md, docs/runbooks/production-readiness.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/qoimeks_move_p7_runbook_test.exs` | docs/runbooks/qoimeks-move-p7.md, docs/runbooks/qoimeks-move-p7.ru.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/qoimeks_rehearsal_runbook_test.exs` | docs/runbooks/qoimeks-rehearsal.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/release/cached_plans_test.exs` | docs/runbooks/backup-restore.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/release/idempotency_squats_test.exs` | docs/runbooks/idempotency-key-squat-audit.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/release/platform_admin_token_runbook_test.exs` | docs/runbooks/platform-admin-token-reissue.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/release/tenant_onboarding_check_test.exs` | docs/runbooks/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/release_test.exs` | docs/runbooks/release-backfills.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/repository/activation_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/repository/attachment_links_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/repository/attachments_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/repository/entity_attachments_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/repository_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/req064_tenant_id_removal_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/risk_tier/risk_tier_test.exs` | docs/agents/ORCHESTRATOR.md, docs/agents/instructions/security-invariants.md, docs/agents/protocols/GIT_MERGE.md, docs/agents/shared/HANDOFF_PROTOCOL.md, docs/assets/asset-register.md, docs/assets/asset-xlsx.md, docs/assets/kz-forms-mapping.md, docs/assets/stock-workflow-documents.md, docs/bp/platform.json, docs/design/four-eyes-switch.md, docs/frontend/x-ui-widget-vocabulary.md, docs/guides/**, docs/issues/*.yaml, docs/migration/decisions/0061*.md, docs/migration/decisions/0073*.md, docs/migration/decisions/0082*.md, docs/migration/stage-7-simulation-uat-parity.md, docs/open-source/audit-report.md, docs/platform-steps.md, docs/requirements.yaml, docs/roles.md, docs/runbooks/**, docs/security-advisories.md, docs/security-probes/**, docs/status/requirement_status*.yaml, docs/status/work_board_cutover.yaml | stays source with a literal fixture | the paths the risk tier classifies are its data; the ones that leave the tree are copied into a fixture beside the test |
| `test/letflow/role_registry_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/router_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/admin_services_publish_retire_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/admin_services_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/dlq_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/entities_aggregate_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/entities_export_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/entities_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/identity_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/instances_test.exs` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/metrics_exposition_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/mobile_tenant_config_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/onboarding_administrator_fields_test.exs` | docs/runbooks/** | stays source | the runbook is checked for presence (`File.regular?/1`) and named in a step; no content is read, so the file stays a source test - the existence assertion moves to the companion path in stage 4 or 5 |
| `test/letflow/routers/promotions_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/req077_promotion_pipeline_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/req078_supporting_routes_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/req196_audit_route_test.exs` | docs/guides/**, docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/req212_attachments_routes_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/req317_record_attachments_routes_test.exs` | docs/guides/**, docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/req516_record_history_routes_test.exs` | docs/roles.md | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/shared_stock_access_address_test.exs` | docs/runbooks/auth-rate-limits.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/routers/solution_packs_update_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/tasks_test.exs` | docs/guides/**, docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/tenant_config_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/tenant_settings_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/tenants_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/routers/webhooks_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/sandbox_pool/fixture_loader_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/sandbox_pool_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/scheduler/poller_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/scheduler/record_deadline_sweep_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/scheduler_req188_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/scheduler_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/scope_enforcement/shadow_window_test.exs` | docs/roles.md | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/scope_enforcement_last_resort_sql_test.exs` | docs/runbooks/** | tag | the runbook is the subject: the test parses the SQL block quoted in it, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/scripts/seed_swiftroute_persona_actors_test.exs` | .claude/agents/uat-runner.md | tag | the test reads the agent role file; `.claude/` moves to the companion, so the test follows it |
| `test/letflow/secrets_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_advisories_test.exs` | docs/security-advisories.md | tag | the test reads the advisory register; that file becomes companion material, so the test follows it |
| `test/letflow/security_probe/g01_matrix_shard_0_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g01_matrix_shard_1_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g01_matrix_shard_2_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g01_matrix_shard_3_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g01_route_role_matrix_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g02_writer_start_inventory_test.exs` | docs/security-probes/G-02.md | stays source with a literal fixture | the security probe's own recipe document leaves the tree, but the probe must keep running in the public repo: the class statement the probe asserts is copied into a fixture beside the probe |
| `test/letflow/security_probe/g04_artifact_surfaces_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g04_canary_detector_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g04_http_surfaces_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g04_outbound_surfaces_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g09_migration_impact_test.exs` | docs/security-probes/** | stays source with a literal fixture | the probe's own class table leaves the tree, but the probe must keep running in the public repo: the class table it asserts on is copied into a fixture beside the probe |
| `test/letflow/security_probe/g12_advisory_gate_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g13_malformed_input_matrix_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/security_probe/g14_refusal_mapping_matrix_test.exs` | docs/security-probes/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/service_catalog_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/simulation/req206_swiftroute_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/simulation/req207_vortex_test.exs` | docs/requirements.yaml | tag | the test reads the requirement register; the register moves to the companion and the register lints move with it (where they run afterwards is not decided here) |
| `test/letflow/simulation/req208_meridian_test.exs` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/simulation/runner_template_and_outcomes_test.exs` | .claude/agents/uat-runner.md | stays source | the role file is named in a moduledoc; nothing is read, so the file stays a source test |
| `test/letflow/support/tenant_fixture_pool_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/tenant_provisioner/sweep_test.exs` | docs/runbooks/tenant-provisioner-credential.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/letflow/tenant_provisioning/backfill_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/tenant_provisioning/migration_replay_boot_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/tenant_provisioning/task_completed_backfill_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/tenant_provisioning_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/webhooks_delivery_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/letflow/webhooks_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/mix/tasks/letflow.audit_issue_closures_test.exs` | docs/issues/*.yaml | tag | the test reads the frozen issue records or the work-board cutover file; both are companion material, so the test follows them |
| `test/mix/tasks/letflow.lint_handoffs_test.exs` | handoffs/registry.json, handoffs/**/step* | tag | the lint that reads `handoffs/` is retired with `handoffs/`; its test goes with it |
| `test/mix/tasks/letflow_check_async_sandbox_reachability_test.exs` | docs/issues/*.yaml, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/mix/tasks/letflow_check_deferral_staleness_test.exs` | docs/requirements.yaml | tag | the test reads the requirement register; the register moves to the companion and the register lints move with it (where they run afterwards is not decided here) |
| `test/mix/tasks/letflow_check_issue_refs_test.exs` | docs/issues/*.yaml | tag | the test reads the frozen issue records; they become companion material, so the test follows them |
| `test/mix/tasks/letflow_check_req_id_collision_test.exs` | docs/requirements.yaml | tag | the test reads the requirement register; the register moves to the companion and the register lints move with it (where they run afterwards is not decided here) |
| `test/mix/tasks/letflow_check_requirements_registration_test.exs` | docs/requirements.yaml | tag | the test reads the requirement register; the register moves to the companion and the register lints move with it (where they run afterwards is not decided here) |
| `test/mix/tasks/letflow_check_uat_scenario_schema_test.exs` | .claude/agents/uat-runner.md | tag | the role file is named in a moduledoc and is not read, but the file reads a UAT fixture: the live roster (`@live_roster`) and the live scenario files (`@live_glob`) go through the schema lint, which opens them. The narrowest family it READS decides, so the UAT-fixture PR (row 6) carries it and the claude row does not |
| `test/mix/tasks/letflow_work_board_gates_test.exs` | docs/requirements.yaml, docs/issues/*.yaml, docs/status/work_board_cutover.yaml | tag | the test reads the frozen issue records or the work-board cutover file; both are companion material, so the test follows them |
| `test/scripts/backup_scripts_test.exs` | docs/runbooks/backup-restore.md | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/scripts/check_realm_roles_test.exs` | docs/runbooks/onboarding-new-tenant-realm.md, docs/runbooks/demo-realm/ | tag | the runbook is the subject: the test parses its lines, so it becomes a companion test that reads the runbook through `companion_path/1` |
| `test/scripts/demo_operator_inputs_test.exs` | docs/runbooks/** | tag | the runbooks are the subject: the test reads the operator inputs, the showroom and the platform files, so it becomes a companion test that reads them through `companion_path/1` |
| `test/scripts/demo_showroom_seed_test.exs` | docs/runbooks/** | tag | the runbook is the subject: the test reads the runbook it names, so it becomes a companion test that reads it through `companion_path/1` |
| `test/scripts/demo_upgrade_chain_test.exs` | docs/runbooks/** | tag | the runbook is the subject: the test reads the upgrade notes, so it becomes a companion test that reads them through `companion_path/1` |
| `test/scripts/demo_upgrade_check_test.exs` | docs/runbooks/** | tag | the runbook is the subject: the test reads the upgrade notes, so it becomes a companion test that reads them through `companion_path/1` |
| `test/scripts/oss_audit_test.exs` | docs/open-source/audit-report.md | stays source with a literal fixture | the OSS-1 report IS on `main` (`docs/open-source/audit-report.md` is listed on `origin/main`) and it is companion material (T-1599 section 9: "Contains no values, but lists where non-public content is: companion only"), so stage 5 moves it out of the tree and the audit script keeps a fixture copy of the report text |
| `test/support/bpm_default_realm_displacement_test.exs` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/support/service_catalog_reaper_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/support/status_history_test.exs` | docs/status/requirement_status*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/support/template_build_reaper_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/support/tenant_fixture_dispatch_test.exs` | docs/guides/**, handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/support/tenant_schema_reaper_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/support/tenant_slug_test.exs` | handoffs/**/step* | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `test/support/tenant_template_test.exs` | docs/guides/** | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/src/api/__tests__/identity.usersRoles.test.ts` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/src/components/instances/__tests__/InstancePinsPanel.test.tsx` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/src/components/layout/__tests__/navGuardParity.test.tsx` | docs/guides/tenant-admin/*.md | tag | the test asserts the text of a guide page; guides are companion material, so the test follows the guide |
| `web/src/pages/admin/platform-migrations/__tests__/PlatformMigrationConsolePage.test.tsx` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/src/pages/dashboard/__tests__/PlatformDashboardPage.test.tsx` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/src/pages/instances/__tests__/InstanceBoardPage.start-dialog-version-race.test.tsx` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/src/pages/promotions/__tests__/PromotionReviewListPage.test.tsx` | docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/tests/e2e/iss-0662-entity-crud-click-freeze.e2e.spec.ts` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/tests/e2e/iss-0664-entity-crud-pagination-deleted-rows.e2e.spec.ts` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/tests/e2e/iss-0737-definition-name-click-freeze.e2e.spec.ts` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/tests/e2e/iss-0739-instance-start-dialog-click-freeze.e2e.spec.ts` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/tests/e2e/pipelines/platform-login-routing-by-role.pipeline.e2e.spec.ts` | docs/issues/*.yaml, docs/requirements.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/tests/e2e/req362-visual-regression.e2e.spec.ts` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/tests/unit/iss-0706-e2e-health-precondition.test.ts` | docs/issues/*.yaml | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |
| `web/tests/unit/xUiWidgetVocabulary.test.tsx` | docs/frontend/x-ui-widget-vocabulary.md | stays source | the path is a citation in prose or a comment; nothing is read, so the file stays a source test |

### The 15 files that read a UAT fixture

The `uat_fixtures` family has 39 files and 15 of them read a UAT fixture. Fourteen of the 15
name no DOC path of `BACKEND_PATHS_RE`, so they are out of the scope of the per-file table above
and are named here instead; the 15th,
`test/mix/tasks/letflow_check_uat_scenario_schema_test.exs`, names `.claude/agents/uat-runner.md`
and has its row in that table as well. All 15 are tagged: the family rule tags a test that loads
files from `test/fixtures/uat` or `docs/uat`, and the subject of each of these tests is the
content it loads.

| Test file | What it reads | Call |
|---|---|---|
| `test/letflow/modules/assets/opening_four_eyes_scenario_test.exs` | `@path`, the one-person four-eyes scenario file, through `Mix.Tasks.Letflow.CheckUatScenarioSchema.check_file/1` (the lint opens it) | tag |
| `test/letflow/modules/assets/opening_import_scenarios_test.exs` | the two scenario files named by `@files` under `@dir`, through the same `check_file/1` | tag |
| `test/letflow/modules/stock/opening_four_eyes_scenario_test.exs` | `@path`, the one-person four-eyes scenario file, through the same `check_file/1` | tag |
| `test/letflow/scripts/meridian_kyc_screening_env_limitation_test.exs` | `@sidecar` and `@scenario` (`YamlElixir.read_from_file/1` and `File.read!/1`) | tag |
| `test/letflow/scripts/shipped_definitions_variable_schemas_test.exs` | the scenario files under `@scenarios` (`Path.wildcard/2` over them, then `YamlElixir.read_from_file/1` on each) | tag |
| `test/letflow/scripts/swiftroute_incident_qa_fixture_test.exs` | `@alias_file`, the process-definition alias (`YamlElixir.read_from_file/1`) | tag |
| `test/letflow/scripts/swiftroute_roster_accountant_test.exs` | `@actors_path`, the actor roster (`YamlElixir.read_from_file!/1`) | tag |
| `test/letflow/scripts/vortex_8d_subprocess_fixture_test.exs` | `@alias_path`, the process-definition alias (`YamlElixir.read_from_file/1`) | tag |
| `test/letflow/scripts/vortex_karl_entities_access_test.exs` | `@actors_path`, the actor roster (`YamlElixir.read_from_file!/1`) | tag |
| `test/letflow/scripts/vortex_roster_ceo_test.exs` | `@actors_path`, the actor roster (`YamlElixir.read_from_file!/1`) | tag |
| `test/mix/tasks/letflow_check_uat_scenario_schema_test.exs` | `@live_roster` and the files under `@live_glob`, through `Check.read_roster/1` and `Check.check_file/1` | tag |
| `test/scripts/seed_meridian_entities_test.exs` | `@scenario`, the scenario file (`File.read!/1`) | tag |
| `test/scripts/uat_pilot_m5_gap_sidecar_test.exs` | `@path`, the environment-limitation sidecar (`YamlElixir.read_from_file/1`) | tag |
| `test/scripts/uat_platform_skipped_sidecars_test.exs` | the sidecars under `@limits` and the platform scenarios under `@scenarios` (`YamlElixir.read_from_file/1` and `File.cp!/2`) | tag |
| `test/scripts/uat_seed_email_verified_for_group_test.exs` | `@real_scenarios`, the scenario directory, which the seed script under test reads (`for f in "$dir"/*.yaml`) | tag |

The other 24 files of the family name a UAT fixture without reading one, and none of them is
tagged: five are backend files that name a path in prose or in a list of their own
(`test/letflow/ci_heavy_paths_test.exs` and `test/letflow/risk_tier/risk_tier_test.exs` list a
fixture path among other paths, `test/letflow/routers/tasks_test.exs` names a UAT report in a
comment, `test/letflow/scripts/meridian_committee_distinct_voters_fixture_test.exs` names the
roster in a moduledoc and `test/letflow/simulation/req207_vortex_test.exs` names a scenario in a
moduledoc and in comments), and the other 19 are web files whose mention is in a comment or in
the header of the spec.

## How a test is marked in each runner

One mechanism per runner, and the file that holds it.

**ExUnit (`mix test`, the `scripts/test_parallel.sh` partitions and the subprocesses of
`lib/mix/tasks/letflow.check.test.ex`).** The tag is `:companion`, as in T-1599 section 6.2.
The exclusion is configured in `test/test_helper.exs`, in the single `ExUnit.start/1` call that
holds today's exclude list (`:keycloak`, `:wasm_hang`, `:lua_wallclock_race`,
`:ledger_throughput`, `:stock_document_volume`, `:pilot_volume`, `:new_reads_perf`,
`:voice_live`, `:voice_audio`): the stage-2 task adds `:companion` to that list when
`LETFLOW_COMPANION_DIR` is unset or blank, and leaves it out when the variable is set. Every
invocation shape of this repository loads that file (plain `mix test`, `mix test <path>`, each
partition of `scripts/test_parallel.sh`, and each subprocess that
`Mix.Tasks.Letflow.Check.Test` spawns), so one edit covers all of them; no runner script and no
mix task changes.

**vitest (`npm run test` and `npm run guards` in `web/package.json`).** The exclusion is what the
stage-2 task adds to `web/vitest.config.ts`, in the `test` block of the config: the file holds no
`exclude` list today (it holds `setupFiles`, `testTimeout` and `hookTimeout`), the config reads
`process.env.LETFLOW_COMPANION_DIR`, and when it is unset the `test.exclude` list gains the
companion test files. The list of those files is a constant in the same file, appended by each
tagging PR, so there is one place to look and one place to change. One thing the stage-2 task
settles before it relies on the config: `npm run test` names no file on the command line
(`vitest run --passWithNoTests --exclude "tests/e2e/**" --exclude "tests/guards/**"`), and
whether a `test.exclude` in the config survives those command-line `--exclude` flags is a
property of the installed vitest version (vitest 5 in `web/package.json`) that this note does
not settle; if the flags replace the config's list, the companion web tests would still run in
the source mode, and the exclusion has to go into the npm script instead. `npm run guards` names
its seven guard spec files explicitly; none of the seven reads a companion path today, so the
exclusion changes nothing there, and the stage-2 task must keep it that way (a guard that stops
running is worse than a guard that never existed).

**flutter test (`apps/mobile/test/`).** The 13 files of the `docs` family in this runner name no
companion path (9 of them name the Dart variable `_docs`, a URL prefix, and 4 cite a docs page
in a comment), so no mobile test is tagged and the runner needs no exclusion today. The
mechanism, for the first mobile test that
does read a companion path: the `companion` tag is declared in `apps/mobile/dart_test.yaml`
(planned, not yet on main; the file does not exist in the tree) with its skip reason, and the
test applies the tag itself, because a Dart test config cannot read an environment variable: the
test skips itself when `Platform.environment["LETFLOW_COMPANION_DIR"]` is unset. That file is
where the exclusion is configured.

The three mechanisms are independent: a file is tagged in exactly one runner, and a tagged file
in one runner does not affect the other two.

## The companion root and dual read

The helper and the variable are **already on `origin/main`**, which the requirement text of
REQ-805 (written before S1-prep B landed) did not know. The grep it asks for, run on
`bc245ed3e6949c3640548362b68aef4e99a2f8c2`, is not empty — it names two files:

```
git grep -l "LETFLOW_COMPANION" -- lib test scripts .github
test/letflow/letflow_case_test.exs
test/support/letflow_case.ex
```

What the two files hold, read with the file name left out (`git grep -h`, so that a line
number never enters this page):

```
git grep -h "LETFLOW_COMPANION" -- test/letflow/letflow_case_test.exs
  T-1599 stage 2, first slice: `LETFLOW_COMPANION_DIR` dual-read helper and its canary.
               LetflowCase.resolve(System.get_env("LETFLOW_COMPANION_DIR"))
```

```
git grep -h "LETFLOW_COMPANION" -- test/support/letflow_case.ex
  `LETFLOW_COMPANION_DIR` unset or blank: the companion root is the repository root, so tests
  @env "LETFLOW_COMPANION_DIR"
  @doc "Companion root: the in-tree repository root unless `LETFLOW_COMPANION_DIR` is set."
  @doc "True when `LETFLOW_COMPANION_DIR` is set to a non-blank value."
```

What is there today, and what the stage-2 task still owes:

* The module is `Letflow.LetflowCase`, in `test/support/letflow_case.ex`, next to
  `test/support/data_case.ex` in `test/support/` — the place a helper of the test suite belongs,
  because `mix.exs` compiles `test/support` into the test build (`elixirc_paths(:test)` is
  `["lib", "test/support"]`), so every test can call it without requiring it. It is not
  "(planned, not yet on main)": it landed with S1-prep B.
* Its functions are `resolve/1` (pure: a raw env value to an absolute root), `companion/0` (the
  effective root), `companion_set?/0`, `companion_path/1` (a relative path under the root) and
  `check/1` (the canary: `:ok` when the directory is readable and its marker file is readable
  and not empty, else `{:error, message}`).
* The dual read of T-1599 stage 2 is implemented: unset or blank `LETFLOW_COMPANION_DIR` means
  the repository root, so the tests read the in-tree files exactly as before; set means that
  directory, and there is **no fallback** — a file missing under a set directory is a failure,
  because a silent fallback to the in-tree copy would hide an unreadable companion.
* What a companion test does when neither exists: it **fails**, it does not skip. The reason is
  the one T-1599 stage 2 gives: a skip would turn an unreadable companion into a green run, and
  the merge queue would go on without the doc-reading tests ever running. The failure comes from
  `check/1`, and the message it produces names the path, not the variable — the stage-2 task
  still has to make the message name `LETFLOW_COMPANION_DIR`, which is what the stage-2 gate in
  T-1599 asks for.
* What the stage-2 task still owes besides the tagging: the test-side path of every tagged file
  goes through `companion_path/1` (the literal relative path stays in the call, so the CI
  docs-test selector keeps finding the file), the exclusion of the `:companion` tag in
  `test/test_helper.exs`, the CI modes, and the canaries below.

## CI modes

The two modes are named **companion mode** and **source mode**. They are a separate axis from
the `mode` output of the `changes` job in `.github/workflows/ci.yml`, which is `selective` or
`full` and decides WHICH test files a run executes; the mode here decides WHERE the companion
files come from and therefore WHETHER the companion tests run at all. A run can be selective and
in the companion mode at the same time.

| Event | Mode | Is the companion checked out? | Do the companion tests run? |
|---|---|---|---|
| pull_request from a branch of the same repository | companion mode | yes: `actions/checkout` with `repository` and the read-only deploy key into `.companion`, and `LETFLOW_COMPANION_DIR` exported | yes |
| pull_request from a fork | source mode | no: a fork's run gets no Actions secret, so there is no key to use | no: the `:companion` tests are excluded |
| merge_group | companion mode, always | yes | yes |
| push to main | companion mode | yes | yes |

* The required check names do not change: `Backend gate (mix letflow.check)` and
  `Frontend gate (npm run check)` stay exactly as they are, so the merge queue's required
  contexts and the ruleset need no edit.
* The source mode writes a visible job summary line saying that the companion tests were
  skipped and how many: one line in `$GITHUB_STEP_SUMMARY` naming the count of the
  companion-tagged files that were not run, taken from the same listing the inventory script
  produces. A reader of the job log must never have to guess whether the companion tests ran.
* In the companion mode a missing or unreadable companion **fails the job** and never falls
  back to the source mode: the canary (a) below fails the run, and no step of the job retries
  the run in the source mode. The merge queue always runs the companion mode, so a merge can
  never break a doc-reading test unseen.
* The docs-only path: the step "Run docs tests (docs-only change)" that REQ-805's own criterion 7
  names is **not in `.github/workflows/ci.yml` any more**; T-1599 section 6.3 says the same of the
  script it belongs to - the `scripts/ci_docs_only.sh` script and its job in
  `.github/workflows/ci.yml` become dead. What is there
  today is the `docs_only`
  output of the `changes` job, computed by `scripts/ci_docs_only.sh` (it is a diagnostic: it
  skips the isolated runtime tails), and the selection of the docs test files by
  `scripts/ci_select_tests.py`, which calls `scripts/ci_docs_only.sh files` for the superset.
  In the companion mode that selection runs as it does today, and the companion-tagged files
  among them read the companion. In the source mode the same selection runs with the
  companion-tagged files excluded, and the job summary says how many were skipped. The
  `scripts/ci_docs_only.sh` script itself changes in stage 5, together with the files it names;
  that edit is not decided here.

## Canary tests

Two canaries, plus a third check that belongs to stage 2 as well.

**(a) The companion is set but unreadable.** Mode: companion mode. Planned file:
`test/letflow/letflow_case_test.exs` — it is already on `main` (S1-prep B) and already carries
`@moduletag :companion`; its test "C1 the effective companion root is readable" asserts
`Letflow.LetflowCase.check(dir) == :ok`. What it asserts in the stage-2 version: with
`LETFLOW_COMPANION_DIR` set to a directory that is missing, unreadable or empty of its marker,
the run fails with a message naming the variable. The failure it catches: a companion mode that
silently ran the source tests, which is the failure T-1599 stage 2 names as its gate
("a canary test fails if the companion is set but unreadable"). The gap today: the message
`check/1` produces names the path, not the variable, so the stage-2 task has to add the
variable name to it.

**(b) At least one companion-tagged test ran.** Mode: companion mode. Planned file:
`scripts/companion/assert_companion_ran.sh` (planned, not yet on main), called from the backend
gate step after the suite. What it asserts: the run executed at least one test tagged
`:companion`, and fails the job otherwise. The failure it catches: an exclusion that swallowed
all of them — a companion mode that is green because it tested nothing. It is a step-level check
and not a test, because a test cannot observe which other tests ran: the alternative (a tagged
test writes a sentinel file that another test looks for) depends on the order of the run and
would be flaky, and the rules of this repository forbid an order-dependent test.

**(c) Every file a family's rule selects carries the tag.** This check **is** part of stage 2,
once per family and inside that family's PR, not one check at the end. Planned file:
`test/letflow/companion_tag_coverage_test.exs` (planned, not yet on main). What it asserts: for
the family it belongs to, the files the family's rule selects are the files that carry the tag
(or are on the per-file call list of this note), and a file that is selected but untagged fails.
The reason it belongs to stage 2 and not to the end: T-1599 names "a test tagged wrongly skips
silently" as the risk of the stage, and nothing else in the tree notices a file that was
forgotten — the companion mode would be green with a file missing from it. One check per family
keeps the blast radius of a mistake to one PR.

## Order of the tagging PRs

The largest number of test files per PR is **120**, the analyst's estimate (a tagging PR touches
one family, its tag and its tests; a larger PR mixes families and cannot be reviewed against one
rule). One family is above it — `docs`, 425 files — and is split into four slices below; the
other families are one PR each. Every row carries two numbers: how many files name the family or
the slice, and how many of them read a document. The first is the blast radius of the family,
because a file that only names a path still has to keep working when the path leaves the tree;
the second is the work of the row, and the row's own text says how many of them the PR tags -
a reader is not always tagged (the secret scan of row 2 and the business-process map of row 9
stay source). The slices overlap (a file may name two subtrees), so
their counts do not add up to 425.

| Order | Content | Families and file count | Depends on | Gate to proceed | Rollback |
|---|---|---|---|---|---|
| 1 | the exclusion and the two new canaries; the helper and its canary file are already on `main` (S1-prep B), and the canary file already carries `@moduletag :companion`, so the one file that is tagged today is the canary itself and this row tags no new file | 1 file is tagged today (`test/letflow/letflow_case_test.exs`, the canary); this row adds none | S1-prep B, already merged (`test/support/letflow_case.ex` and `test/letflow/letflow_case_test.exs`) | the backend gate green in both modes on one PR; the canary (a) fails when the variable is set and the directory is unreadable; the source mode's job summary names the skipped count | revert the PR |
| 2 | tag the runbook tests | `runbooks`: 49 files name a runbook, 40 read one; 39 are tagged (the 40th reader, the secret scan, stays source) and the other 10 stay source | row 1 | full CI green in both modes; the canary (b) sees at least one companion test in the companion mode | revert the PR |
| 3 | tag the register tests | `requirements_yaml`: 30 files name `docs/requirements.yaml`, 6 read it; the 6 are tagged | row 1 | as row 2 | revert the PR |
| 4 | tag the agent-instruction tests | `claude`: 5 files name `.claude/`, 1 reads one; the reader is tagged, the two path-rule tests stay source with a literal fixture, one of the two that name the role file in prose stays source (`test/letflow/simulation/runner_template_and_outcomes_test.exs`) and the other (`test/mix/tasks/letflow_check_uat_scenario_schema_test.exs`) is tagged by row 6, because it reads a UAT fixture | row 1 | as row 2 | revert the PR |
| 5 | tag the retired handoff lint's own test | `handoffs`: 31 files name `handoffs/`, 1 reads one; that test goes with the lint that is retired with `handoffs/`, the other 30 stay source | row 1 | as row 2 | revert the PR |
| 6 | tag the UAT-fixture tests | `uat_fixtures`: 39 files name a UAT fixture, 15 read one; the 15 are tagged, and every one of them is named with its read in the section "The 15 files that read a UAT fixture" above. This row is counted from the reader measurement, not from per-file calls: 14 of the 15 readers name no DOC path of `BACKEND_PATHS_RE`, so they are out of the scope of the per-file table, and the 15th (`test/mix/tasks/letflow_check_uat_scenario_schema_test.exs`) is in it | row 1 | as row 2 | revert the PR |
| 7 | the decision-record tests | `decisions`: 36 files name a decision record, 0 read one; no test is tagged today, so this row has no content - it is kept so that a test that starts to read a record is tagged | row 1 | as row 2 | revert the PR |
| 8 | the `docs` family, slice 1: the guides, the frontend, the mobile and the testing pages | `docs` (425 in the family), 105 files name this slice, 1 of them reads a guide; that one is tagged. `test/letflow/docs/name_citations_test.exs` reads the guides too, but it is not one of these 105 - it also reads a runbook, so row 2 carries it | rows 2 to 7 | as row 2 | revert the PR |
| 9 | the `docs` family, slice 2: the business-process map, the design pages, the security-probe documents, the open-source report | `docs`, 88 files name this slice, 5 of them read a document; the design page is tagged, the business-process map stays source and the other three stay source with a literal fixture | row 8 | as row 2 | revert the PR |
| 10 | the `docs` family, slice 3: the agent instructions, the migration pages, the issue and status records | `docs`, 45 files name this slice, 3 of them read a document; the 3 are tagged | row 9 | as row 2 | revert the PR |
| 11 | the `docs` family, slice 4: the roles page, the anti-patterns, the assets pages, the platform steps and the remaining pages | `docs`, 84 files name this slice, 7 of them read a document; the 7 are tagged | row 10 | as row 2 | revert the PR |
| 12 | the stage-4 check of T-1599: a CI run that hides the in-tree companion paths **in the checkout, not in git**, and must stay green in the companion mode | none (no test is tagged) | rows 8 to 11 | the companion mode is green with the in-tree paths hidden | revert the PR |

The hold rules of T-1599 section 10 apply to every row: no feature work in the same PR as a
stage, and a stage PR is not merged while a functional PR is in CI (the product's own merge
discipline). Each row of this table becomes its own later task; this note decides nothing about
the order of the queue.

## Not decided here

* The creation of the companion repository and its read-only deploy key: stage 1 of T-1599, owner
  question Q2. Nothing in this note assumes that the companion exists.
* The lab and engine changes of stage 3 (E1, E2: the engine's secondary-repo worktree and the
  gates that diff the companion). They belong to the lab repository, not to this one.
* The deletion of the in-tree files and the edit of `BACKEND_PATHS_RE` in `scripts/ci_changed_paths.sh`
  that goes with it: stage 5. The per-file calls in this note are the test-side calls; the
  filter-side decision of stage 5 may move a path out of the filter, and this note does not
  prejudge it.
* Where the register lints that read `docs/requirements.yaml`
  (`mix letflow.check_requirements_registration`, `letflow.check_req_id_collision`,
  `letflow.check_deferral_staleness`) run after the move: T-1599
  section 6.2 leaves them in the public static gate until stage 5 and then moves them into the
  companion's own lint. The tests of those lints are tagged by row 3 above; where the lint
  itself lives afterwards is the owner's decision and is not this note's.
  `mix letflow.check_issue_refs` is not one of them: it reads `docs/issues/`, so it belongs to
  the `docs` family, and its test is tagged by the slice that carries the issue records (row 10).
* The per-file calls the writer could not make, each with its reason:
  * The 180 rows of the table that the rule of thumb decides (the writer made no per-file
    judgement for them) are the 242 files of the table minus the 57 that read their document and
    are tagged and the 5 that read a document and get a literal fixture: they name no document in
    a way that reads one, so the rule of thumb (a mention is not a read) decides all of them at
    once, and a per-file call would be a judgement without a fact behind it.
  * The 13 mobile files of the `docs` family are false positives of the `docs/` pattern (9 of
    them name the Dart variable `_docs`, 4 cite a docs page in a comment); no mobile test reads a
    companion path, so no call.
  * `test/letflow/modules/stock/voice_audio_regression_test.exs` names a runbook only in a
    failure message; no document is read, so it stays a source test.
  * `test/letflow/ci_docs_only_test.exs` uses the doc paths as fixture strings it feeds to
    `scripts/ci_docs_only.sh`; no document is read, so it stays a source test.
  * `test/letflow/login_directory/no_secret_in_repo_test.exs` scans `docs/runbooks/` for a secret
    along with the other roots of its scan; its subject is the scan, not the runbook, so it stays
    a source test - but the scan covers less once the runbooks move out of the tree, which is a
    stage-5 question.
  * `test/letflow/routers/onboarding_administrator_fields_test.exs` asserts that the runbook file
    EXISTS (`File.regular?/1`) and that a step names it; it reads no content, so it stays a
    source test - but the existence assertion fails once the runbook leaves the tree, so the
    assertion has to move to the companion path in stage 4 or 5.
  * `docs/bp/platform.json` and `docs/guides/**` are named by `BACKEND_PATHS_RE`, so whether the
    path itself stays in the public tree is stage 5's decision. The test-side call is given
    (stays source for the BP map, tag for the guide reader), the path-side call is not.
  * A file that reads a companion path through a variable built at runtime (a path assembled
    from segments) is invisible to the grep that produced the table; the product's own guard
    `test/letflow/ci_backend_path_filter_test.exs` names the same limit for its own scan.

## Sources

Every file this note cites, and the check that it exists on `origin/main` at `be9f0a1c6` and
again at `1f12919fa` (the tip the branch carries) (`git cat-file -e origin/main:<path>` succeeds
for each of the 23 paths at both revisions):

| Path | What it holds here |
|---|---|
| `docs/uat/ba-decisions/T-1599.md` | the decision D-115 design: section 6.2 (the `:companion` tag, `LetflowCase.companion/0` - the record's own spelling; the module that landed on `main` is `Letflow.LetflowCase`), section 6.3 (the two CI modes, the merge queue always in full mode, the read-only deploy key), section 10 (the staged plan, the hold rules), section 4.3 (the grey zones, `docs/roles.md`) |
| `docs/status/companion-test-inventory.md` | the measurement this note builds on: the counts by family, the "Proposed `:companion` tag rule per family" table, the caveats |
| `docs/requirements.yaml` | the REQ-805 entry (the specification of this note) |
| `scripts/companion/test_inventory.sh` | the read-only inventory: the seven families, `--list`, `--files FAMILY` |
| `test/test_helper.exs` | the single `ExUnit.start/1` call that holds the exclude list every invocation shape loads |
| `test/support/letflow_case.ex` | `Letflow.LetflowCase`: `resolve/1`, `companion/0`, `companion_set?/0`, `companion_path/1`, `check/1` |
| `test/support/data_case.ex` | the neighbouring test-support module the helper sits next to |
| `test/letflow/letflow_case_test.exs` | the canary (a): `C1 the effective companion root is readable` and the failure cases |
| `test/letflow/ci_backend_path_filter_test.exs` | the guard that keeps `BACKEND_PATHS_RE` complete, and its `@not_read_allowlist` for paths that are only quoted as text |
| `scripts/ci_changed_paths.sh` | `BACKEND_PATHS_RE`, the doc-path part of it |
| `scripts/ci_docs_only.sh` | the docs-only decision (`docs_only` is `true` or `false`) and the docs test file list (`docs_tests`, `docs_select`) |
| `scripts/ci_select_tests.py` | the selective selection that calls `scripts/ci_docs_only.sh files` |
| `scripts/test_parallel.sh` | the N-way runner whose partitions each call `mix test` and load `test/test_helper.exs` |
| `lib/mix/tasks/letflow.check.test.ex` | `Mix.Tasks.Letflow.Check.Test`: the backend gate's test runner, whose subprocesses load `test/test_helper.exs` |
| `lib/mix/tasks/letflow.check_requirements_registration.ex` | the register lint that reads `docs/requirements.yaml` |
| `lib/mix/tasks/letflow.check_req_id_collision.ex` | the register lint that reads `docs/requirements.yaml` |
| `lib/mix/tasks/letflow.check_deferral_staleness.ex` | the register lint that reads `docs/requirements.yaml` |
| `lib/mix/tasks/letflow.check_issue_refs.ex` | the register lint that reads `docs/issues/` |
| `lib/mix/tasks/letflow.lint_handoffs.ex` | the lint that reads `handoffs/`, retired with it |
| `.github/workflows/ci.yml` | the `changes` job (`mode` = `selective` or `full`, `docs_only`), the job names `Backend gate (mix letflow.check)` and `Frontend gate (npm run check)` |
| `web/package.json` | the `test` and `guards` scripts of the web runner |
| `web/vitest.config.ts` | the vitest config: it holds `setupFiles`, `testTimeout` and `hookTimeout` today; the exclusion of the companion test files is what the stage-2 task adds to it |
| `apps/mobile/test/` | the flutter test root (13 files of the `docs` family, none of them a reader) |

Files and modules that do not exist on `origin/main` and are marked "(planned, not yet on main)"
in this note: `apps/mobile/dart_test.yaml` (the flutter tag declaration),
`scripts/companion/assert_companion_ran.sh` (the canary (b) step) and
`test/letflow/companion_tag_coverage_test.exs` (the canary (c) guard).

The functions and mix tasks this note names, each found by
`git grep -nE 'defp? <name>|defmodule <module>'` on `origin/main` in the file given above:
`resolve`, `companion`, `companion_set?`, `companion_path` and `check` in
`test/support/letflow_case.ex`; `ExUnit.start` in `test/test_helper.exs`;
`Mix.Tasks.Letflow.Check.Test` in `lib/mix/tasks/letflow.check.test.ex`; the shell functions
`docs_tests` and `docs_select` in `scripts/ci_docs_only.sh`; and the scan function `scan` in
`scripts/companion/test_inventory.sh`.
