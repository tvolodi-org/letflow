# Requirement status sync, batch 8 (T-5321)

The status field of `docs/requirements.yaml` was not maintained: entries whose
code had merged on `main` still read `status: pending` or `status: in_progress`,
so the file could not answer the owner's question "what is not built?". This page
records batch 8: the nine entries of the assets and stock work that batch 7
(part 1, `docs/status/requirement-sync-batch7.md`) did not name — REQ-760,
REQ-761, REQ-776, REQ-777, REQ-778, REQ-780, REQ-783, REQ-822 and REQ-921.

- Tree read: the trunk of the product, merged into the task branch at
  `origin/main` = `ac6281d2c` (2026-12-27, the batch-7 part-1 merge; the branch
  was fast-forwarded to it at the start of the round), and again at the end of
  the round at `origin/main` = `e4025820a`. That later merge touches only
  `web/src/modules/stock/voice/`, its test files, two harness fixtures and
  `web/src/styles/base.css` — it changes no path this page names
  (`git diff --name-only ac6281d2c..origin/main -- lib/letflow/modules/assets/
  test/letflow/modules/assets/ priv/modules/assets/` prints nothing), so every
  claim below was re-read and re-verified at `e4025820a`. The first rework
  round merged the trunk twice more, at `origin/main` = `30c546b7d` (the MES
  platform roles) and at `origin/main` = `23e865bf9` (the tenant realm template
  v4): the first touches `lib/letflow/api/authorization.ex`, `docs/roles.md`,
  the realm template, the web role mirror, the permission-matrix goldens and
  their tests — 34 files in all, 17 of them test files (16 under `test/` and
  `web/tests/guards/no-role-literals.spec.ts`) — of the paths this page names
  only `priv/permission_matrix/modules/assets.golden` (the four new MES roles
  hold no core permission, so that golden gained only `false` rows for them
  and the assets rows of the other roles are unchanged; its two header comment
  lines, the role count and the row count, moved with them) — and the second
  touches only the tenant provisioner, the Keycloak template and their tests,
  which this page names nowhere. This round merged the trunk three times more,
  at `origin/main` = `5e891b1c2` (the realm role checker, the two demo realms
  and the onboarding runbook), `1a0be3486` (the ru and kk default texts of the
  six mail templates) and `608e177ae` (the stale role and permission pins of
  the nightly): the first and the third touch no path this page names, and the
  second touches `docs/requirements.yaml` — the file this change edits — in the
  entry of REQ-815 alone, which leaves the nine entries of this batch
  byte-identical and the counts below unchanged. It merged the trunk once
  more, at `origin/main` = `1693a9a2b` (the mobile count screens read the item,
  location and unit names), which touches only `apps/mobile/` — a tree this
  page names nowhere. Every claim below was therefore re-read and re-verified
  again at `1693a9a2b`, the tip the branch carries at the end of the round:
  `git rev-list --count HEAD..origin/main` = 0 at that moment.
- Entries touched: 1 (REQ-783). Eight were read line by line and left
  unchanged (REQ-760, REQ-761, REQ-776, REQ-777, REQ-778, REQ-780, REQ-822,
  REQ-921); no other entry was touched, and no `cancelled` or `blocked` entry
  was touched.
- Fields changed: `status:` and one new `# synced 2026-12-27:` comment line, both
  on REQ-783. No other field of any entry changed (`title`, `description`,
  `acceptance_criteria`, `depends_on`, `gh`, `stage`, `owner` are as they were).

## The rule that decided each entry

1. The candidates were found by the paths the criteria name and by the `gh:` line
   of each entry. The merged history names most of the ids and three of the issue
   numbers, so a commit message is not the evidence: `git log origin/main
   --oneline --grep=REQ-760` prints four commits (d7f7bb226, 25fb26358,
   6912c4c69, 09fbd4251) and `--grep=REQ-761` prints none; `--grep=REQ-776`
   prints one (6b049c2e9), `--grep=REQ-777` two (7305505de, 6b049c2e9),
   `--grep=REQ-778` one (6b049c2e9), `--grep=REQ-780` one (5a6ed15c8),
   `--grep=REQ-783` one (fc5979877) and `--grep=REQ-822` two (9dd6eba90,
   3833db080); only REQ-761 and REQ-921 print nothing. By issue number
   `--grep=#3901` prints 09fbd4251, `--grep=#4016` prints 5a6ed15c8 and
   `--grep=#4369` prints 9dd6eba90; the six other issue numbers print nothing.
   Most of those hits are a body mention of a requirement or a forms-mapping
   commit, so the read of the criteria decides the entry, and the table names
   the sha of the delivering commit of each entry.
2. Every line of the entry's `acceptance_criteria` was read against the tree.
   A line counts as proved when a path in the tree carries it (the test file
   that carries the named behaviour, the router, the screen, the manifest, the
   runbook). A line that asks for a test is proved by the TEST FILE that
   carries the behaviour, under any name: a test file named differently in the
   acceptance is not a missing item when the behaviour is covered by a test
   that exists. A line the tree carries in part only is not proved: the item of
   the line the tree does not carry is named in full under "Not done".
3. `done` — every acceptance line has its proof.
   `pending` / `in_progress` — the tree does not carry the behaviour of at least
   one line, or carries the opposite of what the line asks for. Such a line is
   named in full under "Not done".
4. A line whose wording a LATER merged change moved is a caveat, not a gap:
   the row names both shapes. The caveats are listed under "Caveats the reader
   should know". This is the rule of batch 7 part 1, applied unchanged.

## The table

| REQ | shas | decision | proof for each acceptance line, or what is missing |
|---|---|---|---|
| REQ-760 | 09fbd4251 | in_progress | AC1 PARTIAL: the stock cause `kind_change_out` (`lib/letflow/modules/stock/stock.ex`), the write handler `post_kind_change_out` (`lib/letflow/modules/stock/stock.ex`), the assets cause `kind_change_in` and the write handler `post_kind_change` (`lib/letflow/modules/assets/assets.ex`), the pack definition `assets_kind_change` with one HUMAN_TASK without assignee (`priv/modules/assets/pack.json`) and the two policy leg tests (`test/letflow/modules/assets/kind_change_posting_registration_test.exs` R1, R2) are on the tree, but the second definition the criterion names, `assets_kind_change_reversal`, is not (`priv/modules/assets/pack.json` holds `assets_kind_change` alone; the registration test at line 50 refutes the reversal definition), the handler `post_kind_change` carries two targets (`assets_posting_mark`, `assets_card`) and not the third the description names (`assets_kind_change_line`), and the two R2 policy tests assert a ONE-line command where the criterion asks for a two-line one; AC2 `test/letflow/modules/assets/kind_change_posting_test.exs` (P1 one instance, two entries with one `correlation_id`, two cards, both marks, the balances); AC3 PARTIAL: the same file (B1 insufficient stock, B3 an inventory number taken, B4 a second instance writes nothing, B5 the first line's card is not created), but the row "the completer holds AssetsPost but not StockPost" is not covered — B2 asserts the opposite direction (StockPost without AssetsPost); AC4 MISSING: no `test/letflow/modules/assets/kind_change_reversal_test.exs` on the tree, no `assets_kind_change_reversal` definition, and the reverse of a posted change of kind is REFUSED `409 posting_inconsistent` (`lib/letflow/modules/assets/documents/posting.ex`), so neither the paired reversal, nor the reversed marks, nor the retired cards, nor the `posting_is_paired` refusal is built; AC5 PARTIAL: the same file (T1 the cross-tenant 404 and the unchanged document, T2 a TASK_WORKER gets 403), but there is no `POST /documents/:id/cancel` and no `POST /documents/:id/retry` route on `lib/letflow/modules/assets/router.ex`, so the cancel and retry rows of the criterion cannot be exercised; AC6 `docs/runbooks/wms-foundation.md` (the Assets module limits, item 11: the two handlers in one transaction, the unit `pcs` on the asset leg, the shared `correlation_id`, the binding gap), PR #4026 body (SECURITY-REVIEWER: PASS) |
| REQ-761 | 6912c4c69 | pending | AC1 PARTIAL: `web/src/modules/assets/__tests__/KindChangeForm.test.tsx` (K5 the exact create body with the 13 line keys and no card id, K6 the edit replaces the whole header and every line value) and `web/src/modules/assets/__tests__/kindChangeForm.test.ts` (K3 the trimmed body and `asset_card_id` never sent, K4 a refusal is shown on its field or side) — but the web sends `asset_org_unit_id` only when the user filled it (`web/src/modules/assets/documents/kindChangeForm.ts::BODY_KEYS` marks the line key optional and `web/src/modules/assets/documents/kindChangeForm.ts::buildKindChangeLines` sends an optional key only when its value is not empty; the edit test's fixture carries `asset_org_unit_id: 'u2'`, `web/src/modules/assets/__tests__/KindChangeForm.test.tsx::SAVED`), so the body never carries the header's org unit and the server's default fills an OMITTED key only (`lib/letflow/modules/assets/documents/shape.ex::default_asset_unit`) — the criterion's clause "asset_org_unit_id equal to the header org unit when the user did not change it" is therefore not met; the tests assert the exact body of a ONE-line document and no test removes one line of three, and the quantity field of a fixed line is not read-only (`web/src/modules/assets/documents/KindChangeLinesEditor.tsx` renders a plain input); AC2 PARTIAL: `web/src/modules/assets/__tests__/KindChangeView.test.tsx` (K8 the draft, the issued and the posted document, both line groups) — but the card is shown as a NAME and not as a link to the card, and the actions deviate from REQ-756 criterion 4 (the Reverse is closed for a change of kind, `web/src/modules/assets/documents/documentsModel.ts`); AC3 PARTIAL: `web/src/modules/assets/__tests__/kindChangeForm.test.ts` (K4 the field placement) and `web/src/modules/assets/__tests__/KindChangeForm.test.tsx` (K7 a refusal on a line in en, ru and kk), `web/src/modules/assets/documents/documentsMessages.ts` — but three of the thirteen reasons the criterion names have no message in the assets catalogue: `tracking_policy_not_supported` is in the STOCK catalogue only, and `insufficient_stock` and `posting_is_paired` carry no entry in the assets catalogue (`posting_is_paired` appears nowhere under `web/src` at all, and `insufficient_stock` is mapped only by the tasks module, `web/src/pages/tasks/taskErrors.ts::taskErrorText`, into its own `errInsufficientStock`); AC4 PARTIAL: `web/src/modules/assets/__tests__/documentsI18n.test.tsx` (I1 the same key set in en, ru and kk) and PR #4029 body (REVIEWER: PASS) — but the criterion's "neither registry file gains a line" does not hold: the delivering commit added the import and the entry of `assetsKindChangeScreens` to `web/src/dev/harness/registry.tsx` |
| REQ-776 | - | pending | AC1-AC5 MISSING: the stock write-off commission is not built — no `stock_writeoff_commission_member` in `manages_entity_types` (`lib/letflow/modules/stock/stock.ex`), no such file under `priv/modules/stock/entity_definitions/`, no commission key in `@write_off_keys` (`lib/letflow/modules/stock/documents/kinds.ex`) and no commission in `priv/modules/stock/entity_definitions/stock_writeoff.json`; the Shape of `lib/letflow/modules/stock/documents/shape.ex` refuses every unknown key with `field_not_allowed`; `docs/assets/kz-forms-mapping.md` still names the Z-6 commission as a registered gap (REQ-776 not built) |
| REQ-777 | - | pending | AC1-AC4 MISSING: the asset write-off commission is not built — no `assets_writeoff_commission_member` in `manages_entity_types` (`lib/letflow/modules/assets/assets.ex`), no such file under `priv/modules/assets/entity_definitions/`, no commission key in the header keys of the `writeoff` kind (`lib/letflow/modules/assets/documents/kinds.ex`); `lib/letflow/modules/assets/form_da3.ex` prints the commission block blank and says so; `docs/assets/kz-forms-mapping.md` still lists the DA-3 commission as a registered gap |
| REQ-778 | - | pending | AC1-AC5 MISSING: the price and VAT fields of the stock issue line are not built — `priv/modules/stock/entity_definitions/stock_issue_line.json` carries no `unit_price` and no `vat_rate`, and `vat_rate` appears nowhere under `lib/`, `priv/` or `test/letflow/modules/stock/` on the tree; `lib/letflow/modules/stock/documents/shape.ex` still refuses a price on an issue line (the receipt-only rule) and `test/letflow/modules/stock/issue_writeoff_shape_test.exs` still asserts `field_not_allowed` for `unit_price` on an issue; `lib/letflow/modules/stock/form_z2.ex` fills no price, no sum with VAT and no VAT sum; `docs/assets/kz-forms-mapping.md` still lists columns 7 to 9 of form Z-2 as a missing gap (REQ-778) |
| REQ-780 | 343f3e762 | in_progress | AC1 `web/src/modules/codes/__tests__/CodesPage.labels.test.tsx` (L1 ticking two rows, L2 ticking does not open the detail panel, L3 select all, L4 a retired row, L13 an empty list); AC2 PARTIAL: the same file (L1 the one request, L8 two clicks send one request) and `web/src/modules/codes/useLabelsPrint.ts` (the file name `code-labels.pdf`, `saveBlob`) — but the ids go in TICK order, not in the list's display order the criterion names (L1 asserts `code_ids: ['c2','c1']` after ticking c2 then c1); AC3 MISSING: `web/src/modules/codes/codesPermissions.ts` holds only `CODES_WRITE` and no `CODES_READ` exists anywhere under `web/src` on the tree, so the screen sits behind CodesWrite and the print button is always visible (L12 asserts the opposite of the criterion); the ticked code of kind epc or tid cannot be ticked at all (its tick box is disabled), so no count of unprintable codes is shown, and the 1001-code case shows a limit banner without disabling the button; AC4 PARTIAL: the same file (L9 the 422 names the position, the value and the reason) — but only one of the six `entry_reason` values the criterion names is tested (`value_too_long`) and no mocked 500 is tested; AC5 `web/src/modules/codes/__tests__/codesMessages.test.ts` (M1 every reason has a text in three locales) and `web/src/modules/codes/__tests__/codes-i18n-grep.test.ts` (I2 no hard-coded JSX text); AC6 PARTIAL: the CI check "Frontend gate (npm run check)" is green on the delivering commit `343f3e762`, but the screenshot matrix the criterion names is in no pull-request body (PR #4033 names no matrix); the matrix itself exists under `state/tasks/T-1355/shots/` |
| REQ-783 | dc3f84934 | done | AC1 `lib/letflow/modules/assets/documents/kinds.ex` (the kind `opening`, prefix AOP, the header keys `org_unit_id` and `note` without `event_time`, the five line keys) and `test/letflow/modules/assets/opening_router_test.exs` (the document type AOP is registered, yearly, pad 6; a body with an event time is `field_not_allowed`); AC2 the same file (D1 save and reads, the list filters by kind, D2 replace takes the whole document and discard answers 204); AC3 the same file (C1 a clean draft is ok with empty reasons and nothing is written, C3 a document that is not a draft is 409 `document_not_draft`, another kind is 422 `unknown_kind`, an unknown or malformed id is 404) and `test/letflow/modules/assets/opening_checks_test.exs` (C2 every reason on its own line, all lines checked, the header reason, the fields); AC4 the same file (I1 issue refuses with the first failing line's reason, `line_no` and field, nothing written, the document stays a draft and takes no number); AC5 the same file (O1 an issued commission holds a fixed card until its reversal mark, O1 an issued opening holds a low-value card while a draft holds nothing, O2 a commission naming a card held by an issued opening is refused) and `lib/letflow/modules/assets/documents/opening_checks.ex` (`Checks.held?/2` matches on the asset id and not on the kind, so the rule holds for every card kind the criterion names); AC6 the same file (O3 a low-value asset is split over placements, the same placement twice and a repeated fixed card are `duplicate_asset` on the later line) and `lib/letflow/modules/assets/documents/opening_checks.ex` (`duplicate?/4` refuses a fixed or an intangible asset twice); AC7 the same file (N1 another tenant's document, card, location and employee ids answer like unknown ones, a TASK_WORKER is forbidden on the check route and on save); AC8 the delivering commit `dc3f84934` (assets 0.10.0, the pack 0.5.0 regenerated, the permission-matrix golden of that day — the single file `priv/permission_matrix/effective.golden`, which `b6908daf5` later split per module into the `priv/permission_matrix/modules/assets.golden` the tree holds today — and the route-scope pins updated) and `mix letflow.check.static` green on the tree under test |
| REQ-822 | 9dd6eba90 | in_progress | AC1 MISSING: the count sheet with the scan field — `web/src/modules/assets/counts/` holds no scan control on the tree (no match for "scan" in that folder), so the field that submits on Enter, clears and keeps focus, and the four scan answers are not built; AC2 MISSING: the result panel and the signer-role texts — the assets count messages carry no `signer_role` text, and the stock counts module holds that text (the criterion asks for the assets screens); AC3 MISSING: the decision choice and the `no_register_change` reason — no such id exists under `web/src/modules/assets/`; AC4 PARTIAL: `npm run check` runs in the checks step, but the screenshot matrix of the order form, the sheet and the result is in no pull-request body (PR #4502 names no matrix); the matrix of the order list and the order form alone exists under `state/tasks/T-1933/shots/` (K7a, the delivering task) |
| REQ-921 | 9cab9dbb5 | pending | AC1 `lib/letflow/routers/tenant_modules.ex` (`GET /:module_id/settings`, permission ModulesManage) and `test/letflow/routers/tenant_modules_settings_test.exs` (G1 the stored map, a never-configured module answers `{}`, G3 not installed and unknown answer the same 404, G4 the roles without the atom are refused, G5 a tenant reads only its own map); AC2 `web/src/modules/assets/__tests__/AssetsSettingsPage.test.tsx` (W1 the stored values with the read-only currency and grants, W2 the whole map is saved with the flag overwritten, W3 the stored map is re-read before the save) and `web/src/modules/assets/settings/assetsSettingsModel.ts`; AC3 PARTIAL: the same file (W5 nothing edited sends no PUT) — but the expiry reminder is no longer a field of this screen: the test W4 asserts that the moved settings (the signer role, the freeze and the expiry lead) are no longer fields of it, and they moved to the company settings screen (`web/src/pages/admin/ModuleSettings.tsx`, T-4820), so the absent key showing off, the days empty and required when turned on and the key removed when turned off are not built here; AC4 PARTIAL: the same file (W9 a 404 shows the not-installed state and a load error offers Retry) and `web/src/modules/assets/__tests__/assetsSettingsModel.test.ts` (the same message ids in en, ru and kk) and W6 (no English left in the titles) — but a server error is shown in a banner and not next to the field (W8 asserts the banner); AC5 `web/src/modules/assets/__tests__/assetsModule.nav.test.tsx` (the link with the atom, no link without it or without the module, the forbidden page), `web/src/components/layout/__tests__/navVisibility.test.ts` (the golden nav) and `web/src/components/layout/__tests__/navRoleWalk.test.tsx` |

## Not done

- **REQ-760** — `in_progress`: merged: `09fbd4251` (PR #4026); not built:
  part 3B, the pair reversal of a change of kind. The tree holds the posting
  half: the two handlers, the two causes, the `assets_kind_change` definition
  and the two cards the posting creates. It does not hold the reversal: there is
  no `assets_kind_change_reversal` definition in the pack, no
  `test/letflow/modules/assets/kind_change_reversal_test.exs`, and the reverse of
  a posted change of kind is refused `409 posting_inconsistent`
  (`lib/letflow/modules/assets/documents/posting.ex`) — so neither the paired
  reversal in one transaction, nor the reversed marks, nor the retired cards,
  nor the `posting_is_paired` refusal of one of the two entries is built. Two
  smaller gaps: the criterion's row "the completer holds AssetsPost but not
  StockPost" is covered in the opposite direction only (the test B2 gives the
  completer StockPost without AssetsPost), and the assets router has no
  `POST /documents/:id/cancel` and no `POST /documents/:id/retry` route, so the
  cancel and retry rows of criterion 5 cannot be exercised. The requirement's own
  comment line says the same: "part 3A merged: 09fbd4251; not built: part 3B".
- **REQ-761** — `pending`: merged: `6912c4c69` (PR #4029); not built: three
  items of criterion 1, one of criterion 2, three reasons of criterion 3 and the
  registry clause of criterion 4. The web sends `asset_org_unit_id` only when
  the user filled it and never the header's org unit, so the criterion's clause
  "asset_org_unit_id equal to the header org unit when the user did not change
  it" is not met (the server's default in
  `lib/letflow/modules/assets/documents/shape.ex::default_asset_unit` fills an
  OMITTED key only); no test asserts the exact body of a two-line document or an
  edit that removes one line of three, and the quantity of a fixed line is
  editable. The view shows the created card as a name and not as a link to it,
  and it closes the Reverse for a change of kind, which the criterion asks to
  follow REQ-756 criterion 4. Three of the thirteen reasons the criterion names
  have no message in the assets catalogue: `tracking_policy_not_supported` is in
  the stock catalogue only, and `insufficient_stock` and `posting_is_paired`
  carry no entry in it (`posting_is_paired` appears nowhere under `web/src` at
  all, and `insufficient_stock` is mapped only by the tasks module,
  `web/src/pages/tasks/taskErrors.ts::taskErrorText`, into its own
  `errInsufficientStock`).
  The criterion's "neither registry file
  gains a line" does not hold: the delivering commit added the kind-change
  screens to `web/src/dev/harness/registry.tsx`.
- **REQ-776** — `pending`: not built: the stock write-off commission. The tree
  holds neither the `stock_writeoff_commission_member` type, nor the three
  optional keys of the write-off document, nor the refusals of criterion 2, nor
  the issue check of criterion 4; `docs/assets/kz-forms-mapping.md` still names
  the Z-6 commission as a registered gap.
- **REQ-777** — `pending`: not built: the asset write-off commission. The tree
  holds neither the `assets_writeoff_commission_member` type, nor the three
  optional keys of the `writeoff` kind, nor the refusals and the issue check the
  criterion names; `lib/letflow/modules/assets/form_da3.ex` prints the
  commission block blank and says so.
- **REQ-778** — `pending`: not built: the price and the VAT rate of the stock
  issue line. `vat_rate` appears nowhere under `lib/`, `priv/` or
  `test/letflow/modules/stock/` on the tree; the Shape still refuses a price on
  an issue line (the receipt-only rule) and its test still asserts that refusal;
  `FormZ2.data/2` fills no price, no sum with VAT and no VAT sum, so columns 7
  to 9 of form Z-2 stay blank.
- **REQ-780** — `in_progress`: merged: `343f3e762` (PR #4033); not built: the
  `CodesRead` gate of criterion 3, the display order of criterion 2, the count of
  unprintable codes and the disabled button at 1001 of criterion 3, five of the
  six refusal reasons and the 500 of criterion 4, and the screenshot matrix of
  criterion 6. `web/src/modules/codes/codesPermissions.ts` holds only
  `CODES_WRITE` and no `CODES_READ` exists anywhere under `web/src`, so the
  screen sits behind CodesWrite and the print button is always visible — the
  test L12 asserts the opposite of what the criterion asks for. The ticked ids
  go in tick order, not in the list's display order. A ticked code of kind epc
  or tid cannot be ticked at all, so no count of unprintable codes is shown.
  Only one of the six `entry_reason` values is tested and no mocked 500 is
  tested. The screenshot matrix is not named in the pull-request body; it exists
  under `state/tasks/T-1355/shots/`.
- **REQ-822** — `in_progress`: merged: `9dd6eba90` (the count order list, form
  and detail — K7a); not built: criteria 1 to 4 — the count sheet with the scan
  field (K7b), the result panel, the decision choice and the signing texts
  (K7c) and their shots. `web/src/modules/assets/counts/` holds no scan control
  on the tree, no `signer_role` text and no `no_register_change` reason; the
  matrix of the order list and the order form alone exists under
  `state/tasks/T-1933/shots/` (the delivering task, K7a).
- **REQ-921** — `pending`: merged: `9cab9dbb5` (PR #5609); not built: the expiry
  reminder of criterion 3 and the per-field errors of criterion 4. The six
  settings of the assets module are no longer six fields of one screen: the
  signer role, the count freeze and the expiry lead moved to the company
  settings screen (`web/src/pages/admin/ModuleSettings.tsx`, T-4820) and this
  screen keeps the count switch alone — the test W4 asserts exactly that. The
  criterion's three expiry behaviours (an absent key shows off and sends no
  number, turning on leaves the days empty and required, turning off removes
  the key) are therefore not built on this screen, and a server error is shown in
  a banner and not next to the field (W8 asserts the banner).

## Caveats the reader should know

- **REQ-783, criteria 1, 4 and 8** — the wording of these three lines moved with
  LATER merged work, so the tree reads differently from the text the criterion
  was written against:
  - criterion 1 read `posts? false` and the tree reads `posts?: true`, and the
    header and line keys carry the external reference pair the criterion does
    not name. The fence was lifted by commit `711d277c0` (the G5 part 2 build,
    PR #4409, 2026-11-13), which built the posting, and by REQ-784 (the G6
    xlsx import, `e02b22153`), which added the pair. The behaviour of the
    criterion — the opening kind, its header and line keys, the document type
    AOP and the check route — is on the tree and is tested.
  - criterion 4 read "a clean opening answers 409 `posting_not_available`, stays
    a draft and takes no number" and the tree answers 200 and issues the
    opening. The same commit `711d277c0` removed that refusal; the decision
    record `docs/migration/decisions/0083-asset-opening-document.md` names the
    refusal as the part-1 fence and names part 2 as the work that removes it.
    The refusal half of the criterion — a failing line refuses the issue with
    the first failing line's reason, `line_no` and field, and nothing is
    written — is on the tree and is tested (I1).
  - criterion 8 named the module version 0.10.0 and the pack 0.5.0; the tree
    reads 0.34.0 and 0.6.0 because later features of the module moved them. The
    pack's own version is the top-level `"version"` key of
    `priv/modules/assets/pack.json` (0.6.0 at the tip this branch carries, set
    by `priv/modules/assets/generate_pack.exs` and pinned by
    `test/letflow/modules/assets/kind_change_posting_registration_test.exs`);
    the eight `"version": "1.0.0"` entries of that file are the versions of its
    eight definitions, not the pack's, and six of them were already 1.0.0 at
    the delivering commit `dc3f84934`. That commit set exactly the versions the
    criterion names, and it regenerated the pack and updated the
    permission-matrix golden and the route-scope pins, as the criterion asks.
- **REQ-780, criterion 4** — the six `entry_reason` values the criterion names
  are the six of REQ-779, and all six have a text in en, ru and kk in
  `web/src/modules/codes/codesMessages.ts`. What is missing is the TEST for five
  of them, not the message.
- **REQ-921, criterion 3** — the expiry reminder the criterion names is not
  built on the assets screen, but the lead time it names IS built on the company
  settings screen (`web/src/pages/admin/ModuleSettings.tsx`), as the tenant
  setting `assets.expiry_lead_days`. The shortfall is the three interactions the
  criterion names on the assets screen, not the reminder.

## Checks

The three requirements lints of the product, the map checker of the product, the
citation checkers of the product and of the team, and the lint of the machine
read the tree after the edit, and the results are quoted here:

- `mix letflow.check_requirements_registration` — exit 0:
  "897 entries = 897 registered + 0 deferred + 0 neither + 0 unclassified".
- `mix letflow.check_deferral_staleness` — exit 0: "0 deferred of 897 entries;
  0 stale"; stage S7 reads "18 cancelled, 338 done, 35 in_progress, 53 pending"
  after the flip.
- `mix letflow.check_req_id_collision` — exit 0: "OK -- no REQ-NNN id collision
  with origin/main".
- `python3 -I -B scripts/bp/bp_doc.py --root . --check all` — exit 0:
  "bp_doc --check: PASS".
- `python3 -I -B scripts/uat/check_catalog.py` — exit 0: "check_catalog: PASS".
- `python3 -I -B scripts/doc_citations.py` — exit 0: "read 724 page(s): 0 claim(s)
  do not hold, 0 of them in the baseline, 0 new".
- `TEAM_STEP=citations python3 -B "$TEAM_ROOT/project/scripts/citations_check.py"`
  — exit 0: "the citations of 1 markdown page(s) of the branch hold against the
  tree the branch ships with".
- `TEAM_STEP=citations python3 -B "$TEAM_ROOT/project/scripts/fact_copies_check.py"`
  — exit 0: "OK: 2 changed file(s); no removed name is still stated elsewhere,
  every copy of a fact the change moved states the new answer and every new
  counts() key reaches a reader".
- `bash "$TEAM_ROOT/project/scripts/lf.sh" lint` — exit 0: "lf.sh lint: PASS";
  its scenario-drift phase reads "OK (9 changed token(s) from the diff, 39 token(s)
  of the diff were already at the base and are not changed ones, 0 scenario file(s)
  name one, all touched or none; scanned test/fixtures/uat/scenarios,
  test/uat/processes, test/uat/chains, test/uat/fixtures)".
- `bash "$TEAM_ROOT/project/scripts/lf.sh" test
  test/docs/requirement_status_invariants_test.exs` — exit 0: "lf.sh test: PASS";
  the run reports "Result: 25 passed".

The change touches no product code, no test file and no scenario file, so no
backend test file of the product belongs to it; the one test file that reads the
file the change edits is the requirements status test above. The proof of the one
flipped status is the tree read the table names.

## Counts

| Decision | Entries |
|---|---|
| done | 1 |
| pending | 5 |
| in_progress | 3 |
| total | 9 |

The counts are read out of the file, not written by hand. The query is a Python
read of `docs/requirements.yaml`: for each of the nine ids of the batch, take
the `status:` line of its entry and count it.

```
query:  the status line of each of the nine ids of the batch, counted
output: batch entries: 9 | synced comments: 1
  done: 1
  in_progress: 3
  pending: 5
file entries total: 897
```

The `synced comments: 1` counts the comment lines this round ADDED (one, on
REQ-783). Six of the nine entries already carried a `# synced 2026-12-22:` or
`# synced 2026-12-23:` comment line from the earlier batches, and two (REQ-761
and REQ-921) carry none; those lines were not rewritten, because an entry that
is left unchanged keeps the comment that states what is missing.

## What the reviewer can check

- Every path the table names was read on the tree of `origin/main` = `1693a9a2b`
  (the tip the branch carries at the end of the round). The tree moved seven
  times under the task — `ac6281d2c` → `e4025820a` → `30c546b7d` →
  `23e865bf9` → `5e891b1c2` → `1a0be3486` → `608e177ae` → `1693a9a2b` — and none
  of those merges changed a path this page names, with two exceptions that
  change nothing below: `30c546b7d` touched
  `priv/permission_matrix/modules/assets.golden`, whose assets rows the four new
  MES roles leave unchanged, and `1a0be3486` touched `docs/requirements.yaml`,
  the file this change edits, in the entry of REQ-815 alone (the nine entries of
  this batch and the counts of the file are unchanged by it).
- The commit greps of rule 1 were re-measured on that tip: `git log
  origin/main --oneline --grep=REQ-760` prints four commits, `--grep=REQ-761`
  prints none, and by issue number `--grep=#3901` prints 09fbd4251,
  `--grep=#4016` prints 5a6ed15c8 and `--grep=#4369` prints 9dd6eba90.
- The absences the table reports are absences of the tree, not of the reading:
  `git grep -n "assets_kind_change_reversal" origin/main -- priv/modules/assets/ lib/`
  prints nothing, `git grep -n "CODES_READ" origin/main -- web/src/` prints
  nothing, `git grep -n "vat_rate" origin/main -- lib/ priv/modules/ test/letflow/modules/stock/`
  prints nothing, `git grep -n "commission_order_number" origin/main -- lib/ priv/ test/`
  prints nothing, and `git grep -in "scan" origin/main -- web/src/modules/assets/counts/`
  prints nothing.
- The commits the table names resolve in the merged history (`git cat-file -e`):
  `09fbd4251`, `6912c4c69`, `343f3e762`, `dc3f84934`, `9dd6eba90`, `9cab9dbb5`,
  and the two later merges the caveats name, `711d277c0` and `e02b22153`.
- The pull-request bodies the gate verdicts rest on were read with
  `gh api repos/tvolodi-org/letflow/pulls/<n> --jq .body`: #4026 (REQ-760,
  SECURITY-REVIEWER: PASS), #4029 (REQ-761, REVIEWER: PASS), #4033 (REQ-780),
  #4409 (the G5 part 2 build that lifted the fence of REQ-783) and #5609
  (REQ-921).
- The diff of `docs/requirements.yaml` was read line by line: every changed line
  is the `status:` line of REQ-783 or its new `# synced 2026-12-27:` comment
  line.

## Not reached

None: all nine entries of the batch are decided. The remaining entries that
carry a commit naming them on `main` are the operator's to queue.
