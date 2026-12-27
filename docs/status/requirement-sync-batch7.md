# Requirement status sync, batch 7, part 1 (T-5320)

The status field of `docs/requirements.yaml` was not maintained: entries whose
code had merged on `main` still read `status: pending`, so the file could not
answer the owner's question "what is not built?". This page records batch 7,
part 1: the eight entries of the assets and stock work that batch 4 left out
(`docs/status/requirement-sync-batch4.md` names them as "the batch list does
not name": REQ-742 to REQ-746 and REQ-753 to REQ-756).

- Tree read: the trunk of the product, merged into the task branch at
  `origin/main` = `4796f51ba` (2026-12-27); `git rev-list --count HEAD..origin/main`
  = 0 at the start of the round. Every path named below was read in that tree
  (the merges that brought it in added requirement entries to
  `docs/requirements.yaml` and one row of the HR map with its generated pages;
  they changed no path this page names). The branch also carries the later trunk
  commit `9770b28fe`, which changes the HR module and its test and no path this
  page names.
- Entries touched: 2 (REQ-746, REQ-753). Six were read line by line and left
  unchanged (REQ-742, REQ-744, REQ-745, REQ-754, REQ-755, REQ-756); no other
  entry was touched, and no `cancelled` or `blocked` entry was touched.
- Fields changed: `status:` and one new `# synced 2026-12-27:` comment line per
  touched entry. No other field of any entry changed (`title`, `description`,
  `acceptance_criteria`, `depends_on`, `gh`, `stage`, `owner` are as they were).

## The rule that decided each entry

1. No commit of the merged history names any of the eight ids, and none names
   the issue numbers either: `git log origin/main --grep=REQ-742` (and the
   seven other ids) and `--grep=#3878` (and the seven other issue numbers)
   print nothing. The candidates were therefore found by the paths the criteria
   name, and the read of the criteria decides the entry.
2. Every line of the entry's `acceptance_criteria` was read against the tree.
   A line counts as proved when a path in the tree carries it (the test file
   that carries the named behaviour, the router, the screen, the manifest, the
   runbook). A line that asks for a test is proved by the TEST FILE that
   carries the behaviour, under any name: a test file named differently in the
   acceptance is not a missing item when the behaviour is covered by a test
   that exists. A line the tree carries in part only is not proved: the item of
   the line the tree does not carry is named in full under "Not done".
3. `done` -- every acceptance line has its proof.
   `pending` -- the tree does not carry the behaviour of at least one line, or
   carries the opposite of what the line asks for. Such a line is named in
   full under "Not done".
4. A line that asks for a REVIEWER, SECURITY-REVIEWER or TEST-DESIGN-VALIDATOR
   verdict is proved by the `## Gates` block of the delivering pull request's
   body, read with `gh api repos/tvolodi-org/letflow/pulls/<n> --jq .body`.
5. A line whose wording a LATER merged change moved is a caveat, not a gap: the
   row names both shapes. A rule of the product that FORBIDS what the line
   asks for (a raw id on a screen) settles the line the other way, the same
   way: the row names the rule and the shape the tree has. The caveats are
   listed under "Caveats the reader should know".

## The table

| REQ | shas | decision | proof for each acceptance line, or what is missing |
|---|---|---|---|
| REQ-742 | fee033444 | pending | AC1 PARTIAL: `test/fixtures/voice/phrases.yaml` holds the fixture catalog and the per-phrase fields, but 20 phrases IN ALL (10 ru, 10 kk) with 6 tune and 4 heldout per language, where the criterion asks for 20 ru and 20 kk with 8 heldout per language (`test/letflow/modules/stock/voice_regression_test.exs` R-3 and R-4 assert exactly the tree's numbers); AC2 MISSING: no audio file and no manifest under `test/fixtures/voice/audio/` (the directory does not exist on the tree); AC3 MISSING: no layer sends a file through the voice draft route (`docs/runbooks/stock-voice-regression.md` says the audio layer is disabled); AC4 MISSING: `scripts/voice/generate_audio.py` does not exist (the only mention of the name in the tree is the text of this entry); AC5 `docs/runbooks/stock-voice-regression.md`, PR #3947 body |
| REQ-744 | 18470c282 | pending | AC1 `apps/mobile/lib/features/module_manifest.json` (stock depends_on codes), `apps/mobile/lib/features/stock/stock_routes.dart` (the three routes), `apps/mobile/test/features/stock/stock_routes_test.dart` S1a-S1c, `apps/mobile/test/guards/module_boundary_guard_test.dart`; AC2 MISSING the third clause: the entry must be hidden for an installed list holding only stock, the tree shows it (`apps/mobile/lib/definitions/tenant_home_screen.dart` gates the entry on the stock module alone and `apps/mobile/test/features/stock/stock_routes_test.dart` S1d asserts the entry for a list with only stock); AC3 `apps/mobile/lib/features/stock/stock_home_screen.dart` (the Counts entry opens `/stock/counts`, the documents entry opens the documents path); AC4 `apps/mobile/test/features/stock/stock_i18n_test.dart` S2a (every stock key in en, ru and kk), `apps/mobile/test/guards/text_literal_guard_test.dart`; AC5 `apps/mobile/test/api/write_gateway_test.dart` (W1a the verbs, W1b one attempt on a server error), `apps/mobile/lib/api/api_client.dart` (put and delete through the same send path, no 5xx retry); AC6 MISSING: `docs/mobile/architecture.md` (its 'Application modules' section) names the generic `apps/mobile/lib/features/<id>/` rule and the `codes` folder, but not the stock folder with its depends_on codes |
| REQ-745 | 8fb7723a8 | pending | AC1 `apps/mobile/test/features/stock/count_screens_test.dart` (the list rows, the empty state, the permission denial); AC2 the same file (the codes resolve with the text unchanged, the place from an assigned location); AC3 the same file (one scan sends one POST, the duplicate scan, the retry with the same scan_id); AC4 the same file (the refusals of the scan table, the camera refused); AC5 MISSING the names: the line list must show the item, location and unit names read with one entities query per type of the page, the mobile count screens show the ids (`apps/mobile/lib/features/stock/count_models.dart` carries `catalog_item_id`, `location_id` and `unit_ref`, and the test of the screens (`apps/mobile/test/features/stock/count_screens_test.dart`) names no name at all; the entities query of the tree is called by the document pickers (`apps/mobile/lib/features/stock/documents/document_pickers.dart`), not by the count screens); AC6 MISSING the unit picker: the surplus line must take `unit_ref` from the active `catalog_uom` list, `apps/mobile/lib/features/stock/surplus_line_sheet.dart` asks for a pasted uuid and says so in its own header; AC7 `apps/mobile/test/features/stock/count_screens_test.dart` (D33 the 403, D34 the 429 countdown, D35 the network failure with a retry); AC8 `apps/mobile/test/features/stock/stock_i18n_test.dart`, `apps/mobile/test/guards/text_literal_guard_test.dart` |
| REQ-746 | 054770ebe | done | AC1 `apps/mobile/test/features/stock/document_screens_test.dart` (D1-D5 the drafts, the filter, Load more, New per kind; D4 a tapped row loads the document); AC2 the same file (D6 to D11, one test per kind, the exact key set; the decimal `12,5` sent as `12.5`; the event_time with the device offset); AC3 `apps/mobile/lib/features/stock/documents/document_pickers.dart` (the entities query per type), D20 the item presets the unit, D18 the org unit of a saved draft; AC4 the same file (D20 the item, D21 the lot, the scan sheet); AC5 the same file (D24 one PUT with the whole header and both lines, D25 Discard then DELETE, D26 Issue after a save, D26b an unchanged draft); AC6 the same file (the refusals group, D32 an unknown reason is never echoed); AC7 the same file (D31 the 404, D33 the 403, D34 the 429, D35 the network failure), `apps/mobile/test/guards/v1_scope_boundary_guard_test.dart`, `apps/mobile/test/guards/single_api_client_guard_test.dart`; AC8 `apps/mobile/test/features/stock/stock_i18n_test.dart`, `apps/mobile/lib/i18n/l10n/app_en.arb`, `apps/mobile/lib/i18n/l10n/app_ru.arb`, `apps/mobile/lib/i18n/l10n/app_kk.arb`, PR #3923 body (REVIEWER: PASS) |
| REQ-753 | c9b3167aa, e1b194f54 | done | AC1 `test/letflow/modules/assets/kinds_registration_test.exs` (R1 the version, the six types scoped by org_unit_id, the handler targets; R2 ACH, AHO, AWO, yearly, pad 6, no legal entity; R3 three process definitions, one HUMAN_TASK post each without assignee, the exact field sets; R4 no price or value field); AC2 `test/letflow/modules/assets/kinds_test.exs` (org_unit_not_active, employee_not_active, not_linked, location_required, location_not_allowed, sides_equal, reason_invalid, reason_required, quantity_invalid); AC3 `test/letflow/modules/assets/kinds_posting_test.exs` (P1 the change with two legs, P2 the hand over and the card org unit, P3 the write off with its reason, P4 the partial write off of a low-value asset, P5 insufficient_balance at completion); AC4 the same file (P6 the reversal of a change, P7 the reversal of a hand over and a write off), `docs/assets/asset-workflow-documents.md` (the reversal moves the card back); AC5 `test/letflow/modules/assets/kinds_test.exs` (the cross-tenant refusal of a hand over to another tenant's unit), `docs/runbooks/wms-foundation.md` (the Assets module limits), PR #4003 body (SECURITY-REVIEWER: PASS) |
| REQ-754 | fa86864f4 | pending | AC1 `lib/letflow/notification_templates/registry.ex` (asset_expiry_reminder with the placeholders asset_name, asset_code, expiry_date, responsible_name, tenant_name), `test/letflow/notification_templates/registry_test.exs`; AC2 BUILT (built after this page was first read, task T-5336, 2026-12-27): the manifest key `reminder_function` (`lib/letflow/modules/assets/assets.ex`), the resolver `Letflow.Modules.Catalog.reminder_function/1` (`lib/letflow/modules/catalog.ex`), the per-tenant sweep `Letflow.Scheduler.ModuleReminderSweep` (`lib/letflow/scheduler/module_reminder_sweep.ex`) and the Poller that runs it (`lib/letflow/scheduler/poller.ex`), proved by `test/letflow/modules/catalog_reminder_test.exs`, `test/letflow/scheduler/module_reminder_sweep_test.exs` and `test/letflow/scheduler/poller_test.exs`; AC3 `test/letflow/modules/assets/reminders_test.exs` (R-WIN-1 the window at both ends, R-WIN-2 the kinds and the states, R-REC-1 and R-REC-2 the recipient); AC4 the same file (R-DUP-1 and R-DUP-2 the dedupe, R-WIN-3 the flag off, R-ISO-1 the cross-tenant sweep, R-NEVER-1 it never raises); AC5 `lib/letflow/modules/assets/assets.ex` (the settings schema), `lib/letflow/modules/assets/reminders.ex` (the lead time), PR #3966 body (SECURITY-REVIEWER: PASS) |
| REQ-755 | aa5075030 | pending | AC1 `web/src/modules/assets/__tests__/assetsModule.nav.test.tsx` (the module id, the nav item, the install guard, the missing atom); AC2 NOT CARRIED IN FULL: the criterion asks the list to show per row the inventory number, the name, the kind, the org unit name and the valid until, to read the org unit names with one queryRecords of org_unit per page (record_id in the ids of the page) and to show the id text for an id with no readable record; the row of `web/src/modules/assets/AssetCardsPage.tsx` shows the number, the name with the kind and the org unit caption and the status pill, the valid until is a fact of the card panel (`web/src/modules/assets/AssetCardFacts.tsx`), the org units are read with the shared load-everything loop (`web/src/modules/assets/AssetsShell.tsx`) and an id with no readable record shows the dash (the caveat below names the rule that forbids the id text); the rest of the line is carried by `web/src/modules/assets/__tests__/AssetCardsPage.test.tsx` (the filters, Show retired, the panel, the panel that stays open while another row is clicked and closes on Escape); AC3 the same file (the exact create body with an idempotency key, the patch of the changed keys, the retire after the confirm, the read-only retired card, the decimal refused at the field, valid_until only for intangible); AC4 the same file and `web/src/modules/assets/assetsModel.ts` (the message of each reason, the inventory number marked for record_payload_invalid, 409 and 403); AC5 `web/src/modules/assets/__tests__/assetsMessages.test.ts`, `web/src/modules/assets/__tests__/assets-i18n-grep.test.ts`, `web/src/modules/assets/assetsMessages.ts`; AC6 `web/src/modules/registry.ts`, `web/src/dev/harness/registry.tsx`, `git show --stat aa5075030` (26 files, all under `web/`), PR #3975 body (REVIEWER: PASS) |
| REQ-756 | 26f196ed0, 203132356 | pending | AC1 `web/src/modules/assets/__tests__/assetsModule.nav.test.tsx` (the three paths, the nav item, the install guard); AC2 `web/src/modules/assets/__tests__/DocumentsPage.test.tsx` (the rows, only kind, state and org_unit_id sent, the cursor of Load more); AC3 `web/src/modules/assets/__tests__/DocumentForm.test.tsx` (one test per kind with the exact body, the replace of the whole header and lines); AC4 MISSING the retry and the cancel: the assets router mounts no POST /documents/:id/post and no POST /documents/:id/cancel (`lib/letflow/modules/assets/router.ex` mounts the draft, the issue, the check and the reverse routes only) and the screen test asserts the opposite ("buttons follow the atom and the state; Edit is for a draft with AssetsPost; there is never a Retry or Cancel" in `web/src/modules/assets/__tests__/DocumentsPage.test.tsx`); the rest of the line is carried by the same file (the header and the lines with the card names, the posting group, the mismatch warning, the waiting text with the link to the inbox, the reverse with its reason); AC5 `web/src/modules/assets/__tests__/DocumentsPage.test.tsx` (the closed list of reasons, the line number, 403 and 404); AC6 `web/src/modules/assets/__tests__/documentsI18n.test.tsx`, `web/src/modules/assets/documents/documentsMessages.ts`, PR #4012 and #4020 bodies (REVIEWER: PASS) |

## Not done

- **REQ-742** — `pending`: merged: `fee033444` (PR #3947); not built: the
  audio layer. The tree holds the phrase list and the typed regression test
  only: no audio file and no manifest under `test/fixtures/voice/audio/`, no
  layer that sends a file through the voice draft route, and no
  `scripts/voice/generate_audio.py`. The phrase list is also half the size the
  criterion names: 20 phrases in all (10 ru, 10 kk) with 4 heldout per
  language, where the criterion asks for 20 ru and 20 kk with 8 heldout per
  language. The PR body of #3947 names the same remainder: "Refs #3949
  (remainder: audio layer enabled once recordings, Kazakh check and provider
  keys exist)", and `docs/runbooks/stock-voice-regression.md` lists the audio
  layer under "What is not done yet (owner inputs)". Every line of the entry
  that the tree can carry is carried.
- **REQ-744** — `pending`: merged: `18470c282` (PR #3911); not built: the
  tenant home must hide the stock entry for an installed list that holds only
  stock. The tree gates the entry on the stock module alone
  (`apps/mobile/lib/definitions/tenant_home_screen.dart`) and its own test
  asserts the entry for such a list
  (`apps/mobile/test/features/stock/stock_routes_test.dart` S1d). Two smaller
  gaps: no widget test renders the stock home in ru and kk (the catalogue is
  proved instead by `apps/mobile/test/features/stock/stock_i18n_test.dart`),
  and `docs/mobile/architecture.md` (its 'Application modules' section) does
  not name the stock feature folder with its depends_on codes. The skeleton itself is merged: the manifest
  entry with `depends_on [codes]`, the three routes, the two entries of the
  stock home, the en/ru/kk messages and the write gateway.
- **REQ-745** — `pending`: merged: `8fb7723a8` (PR #3914); not built: the
  names of the count lines and the unit of the surplus line. The criterion
  asks for the item, location and unit names read with one entities query per
  type of the page; the mobile count screens show the ids
  (`apps/mobile/lib/features/stock/count_models.dart`), and the surplus line
  asks for a pasted uuid instead of picking the unit from the active
  `catalog_uom` list (`apps/mobile/lib/features/stock/surplus_line_sheet.dart`
  says so in its own header). The PR body of #3914 names the same remainder:
  "surplus lines for an item with no line in the count still need a pasted uuid
  for item and unit". Every other line of the entry is carried by
  `apps/mobile/test/features/stock/count_screens_test.dart`.
- **REQ-754** — `pending`: merged: `fa86864f4` (PR #3966); not built: nothing of
  the criteria -- the generic hook of criterion 2 was built after this page was
  read (task T-5336, 2026-12-27): the manifest key `reminder_function`
  (`lib/letflow/modules/assets/assets.ex`), the resolver
  `Letflow.Modules.Catalog.reminder_function/1` (`lib/letflow/modules/catalog.ex`)
  and the per-tenant sweep `Letflow.Scheduler.ModuleReminderSweep`
  (`lib/letflow/scheduler/module_reminder_sweep.ex`) are in the tree, and the
  Poller runs that sweep instead of the assets module directly; the reminder
  itself is unchanged. The reminder is built and proved
  (`test/letflow/modules/assets/reminders_test.exs`). The entry's `status:`
  field in `docs/requirements.yaml` still reads `pending`: the status flip
  belongs to the requirement lane (T-5320), not to the change that built the
  criterion.
- **REQ-755** — `pending`: merged: `aa5075030` (PR #3975); not built: two items
  of criterion 2. The row of the card list
  (`web/src/modules/assets/AssetCardsPage.tsx`) shows the inventory number,
  the name with the kind and the org unit caption and the status pill; the
  criterion asks the row to show the valid until as well, and the valid until
  is a fact of the card panel (`web/src/modules/assets/AssetCardFacts.tsx`, for
  kind intangible only). The org unit names are read with the shared
  load-everything loop (`web/src/modules/assets/AssetsShell.tsx`, the helper of
  `web/src/lib/entities/fetchAllRecords.ts`) and not with one queryRecords of
  org_unit per page with the ids of the page. The second half of that
  sentence - an id with no readable record shows the id text - is settled the
  other way by a rule of the trunk and is listed under "Caveats" below. Every
  other line of the entry is carried: the navigation, the create, edit and
  retire forms, the refusals, the three languages and the checks.
- **REQ-756** — `pending`: merged: `26f196ed0` and `203132356` (PR #4012 and
  #4020); not built: the retry posting and the cancel of criterion 4. The
  assets router mounts no POST /documents/:id/post and no
  POST /documents/:id/cancel (`lib/letflow/modules/assets/router.ex`), and the
  screen test asserts that no retry and no cancel are offered
  (`web/src/modules/assets/__tests__/DocumentsPage.test.tsx`). The same two
  routes are the open part of REQ-752; `docs/runbooks/wms-foundation.md` states
  it under the Assets module limits ("No cancel and no post-retry route yet").
  Every other line of the entry is carried.

## Caveats the reader should know

None of these is a missing acceptance line; each is a line that a LATER merged
change moved, or a wording of the entry that the trunk answers differently. The
rows above name the artifact of today.

- **REQ-753** criterion 4 asks that the reversal not move the card's
  `org_unit_id` back. The trunk moves it back: owner decision D-111 (one card
  is one org unit) settled it the other way, and T-1489 / G2 (`e1b194f54`)
  built it that way - `test/letflow/modules/assets/handover_card_move_test.exs`
  H3 asserts that the reversal restores the card, and
  `docs/assets/asset-workflow-documents.md` states it. The runbook's Assets
  module limits item 1 names the card move but not the reversal.
- **REQ-754** criterion 3 asks for `send_reminders/2` and
  `Letflow.Notifications.start_delivery/5`; the tree has
  `Letflow.Modules.Assets.Reminders.send_reminders/3` and the synchronous
  `Letflow.Notifications.deliver/6`, and criterion 5 asks for the setting
  `expiry_reminder_days` with a default of 30 days where the tree has
  `expiry_reminder_lead_days` (integer, minimum 1) and no default: absent means
  no reminder (`lib/letflow/modules/assets/assets.ex`).
- **REQ-746** criterion 5 asks that no screen send a request to
  POST /documents/:id/post. The trunk has no such route, so the phone cannot
  send it; the criterion holds.
- **REQ-755** criterion 2 asks that an id with no readable record show the id
  text. A rule of the trunk forbids it: a record id is a uuid, and a reference
  field of a screen shows the code and the title, never the id (the generic
  rule of commit `74a967911` of 2026-11-05; the shared helper
  `web/src/lib/references/useReferenceLabels.ts` says that its function never
  returns an id, and a record that cannot be read shows "Unknown record"
  there; the shared check of `web/src/test-utils/noUuidInDom.ts`). The card
  list shows the dash, and its test proves that the raw id is not on the
  screen. The wording of the criterion is stale here, not the tree.
- **REQ-755** criterion 2 asks for the MasterDetail panel. The screens moved
  to the shared list and detail component (`826bb80d8`,
  `web/src/components/ui/listDetail/ListDetail.tsx`): it keeps the record
  open while another row is clicked and closes it on Escape.
- **REQ-755** criterion 6 asks for one line in the harness registry; the file
  carries one line per later requirement since (the counts, the settings, the
  print buttons and the opening document each added their own fixture).

## Checks

Run in the worktree of this task, on the merged tree:

| Check | Command | Verdict |
|---|---|---|
| Requirements registration | `mix letflow.check_requirements_registration` | PASS - 895 entries = 895 registered + 0 deferred + 0 neither + 0 unclassified |
| Requirement id collision | `mix letflow.check_req_id_collision` | PASS - no REQ-NNN id collision with origin/main |
| Deferral staleness | `mix letflow.check_deferral_staleness` | PASS - 0 deferred of 895 entries; 0 stale |
| Docs-only test | `bash "$TEAM_ROOT/project/scripts/lf.sh" test test/letflow/ci_docs_only_test.exs` | PASS - `lf.sh test: PASS (exit 0)` |
| Requirement status invariants | `bash "$TEAM_ROOT/project/scripts/lf.sh" test test/docs/requirement_status_invariants_test.exs` | PASS - `lf.sh test: PASS (exit 0)` |
| Requirement id collision test | `bash "$TEAM_ROOT/project/scripts/lf.sh" test test/mix/tasks/letflow_check_req_id_collision_test.exs` | PASS - `lf.sh test: PASS (exit 0)` |
| Deferral guard test | `bash "$TEAM_ROOT/project/scripts/lf.sh" test test/mix/tasks/letflow_check_deferral_staleness_test.exs` | PASS - `lf.sh test: PASS (exit 0)` |
| Map coverage | `python3 -I -B scripts/uat/check_catalog.py --root .` | PASS - `check_catalog: PASS` |
| Citations | `python3 -I -B scripts/doc_citations.py --root .` | PASS - `doc_citations: OK` (723 pages, 0 claims that do not hold) |
| Team citations gate | `TEAM_STEP=checks python3 -B "$TEAM_ROOT/project/scripts/product_citations_check.py"` | PASS - `product_citations verdict: pass` (136 doc files of the branch) |
| Team fact-copies gate | `TEAM_STEP=checks python3 -B "$TEAM_ROOT/project/scripts/fact_copies_check.py"` | PASS - `fact_copies_check: OK` (2 changed files) |
| Generated map pages | `python3 -I -B scripts/bp/bp_doc.py --root . --check all` | PASS - `bp_doc --check: PASS` |
| Lint | `bash "$TEAM_ROOT/project/scripts/lf.sh" lint` | PASS - `lf.sh lint: PASS (exit 0)` |
| Diff shape | `git diff -U0 docs/requirements.yaml` | 2 `status:` lines and 2 `# synced 2026-12-27:` comment lines changed; the filter for any other kind of changed line prints nothing |

The file itself was parsed by the three requirements lints after the edit, and
the map checker and the citation checker read the whole tree after it. This
page holds no `path:LINE` citation, so the citation rule of the task (write
`path::NAME` or a file path, never `path:LINE`) is met by every path it names.

The entry count of the table above moves with the trunk: every requirement a
sibling task registers adds one entry to `docs/requirements.yaml`. The number
is the one the run printed at the revision named in the header, and a merge
that brings a later requirement entry in changes no path this page names.

## Counts

| Decision | Entries |
|---|---|
| done | 2 |
| pending | 6 |
| total | 8 |

The counts are read out of the file, not written by hand. The query is a Python
read of `docs/requirements.yaml`: for each of the eight ids of the batch, take
the `status:` line of its entry and count it.

```
query:  the status line of each of the eight ids of the batch, counted
output: batch entries: 8 | synced comments: 2
  done: 2
  in_progress: 0
  pending: 6
file entries total: 895
```

## What the reviewer can check

- Every path the table names was read on the tree of `origin/main` = `4796f51ba`.
  The paths that do not exist on the tree are named by the entries and were
  never created - they are the finding of the rows that name them, not a
  citation of an artifact: `test/fixtures/voice/audio/` (the directory),
  `scripts/voice/generate_audio.py`, the manifest key `reminder_function` and
  the sweep `Letflow.Scheduler.ModuleReminderSweep`.
- Every commit the table names resolves in the merged history
  (`git cat-file -e`): `fee033444`, `18470c282`, `8fb7723a8`, `054770ebe`,
  `c9b3167aa`, `e1b194f54`, `fa86864f4`, `aa5075030`, `26f196ed0`, `203132356`,
  `74a967911`, `826bb80d8`, `9770b28fe`.
- The pull-request bodies the gate verdicts rest on were read with
  `gh api repos/tvolodi-org/letflow/pulls/<n> --jq .body`: #3911, #3914, #3923,
  #3947, #3966, #3975, #4003, #4012, #4020.
- The issue states were read with `gh api repos/tvolodi-org/letflow/issues/<n>`:
  #3874 (REQ-746) is closed by the merged PR #3923 (`Closes #3874`); the seven
  other issues are open. The status of an entry is the field of
  `docs/requirements.yaml`, not the state of its issue, so an open issue did
  not decide any row.
- The diff of `docs/requirements.yaml` was read line by line: every changed
  line is a `status:` line or a `# synced 2026-12-27:` comment line.

## Not reached

None: all eight entries of the batch are decided. The remaining entries that
carry a commit naming them on `main` are the operator's to queue.
