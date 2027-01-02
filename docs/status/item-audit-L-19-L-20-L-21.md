# Item audit: L-19, L-20 and L-21 (asset register, phone scan and voice, paperwork and reports)

PM, 2 Jan 2027: the dashboard items look out of date. This report checks each part of the three
item outcomes against the CODE on the trunk, not against task counts or documents alone.

- Read on `origin/main` at **8920e5234** (2 Jan 2027), merged into this branch. The first reading was
  at 2b9ed01bd; the trunk moved by four commits since (three sibling item audits, a solution-pack fix
  and a web translation fix) and none of them touched a file this report cites, except
  `docs/requirements.yaml`, whose three entries named below carry the same statuses and the same
  sync notes.
- The item texts are the engine's `items` table: L-19 "Assets C: asset register" (dashboard
  status `designed`), L-20 "Assets D: phone scan and voice" (dashboard status `designed`) and
  L-21 "Assets E: paperwork, labels and reports" (dashboard status `designed`).
- Every claim below names a file of the tree at that revision. Code is cited as `path::NAME`; a
  route is named as the method and the path it answers.
- The status ladder used here: `idea` (nothing built) → `designed` (specified, nothing built) →
  `building` (partly built, a user cannot use it yet) → `on_qa` (a user CAN use it on QA) →
  `accepted` (the owner accepted the item) → `in_production`.
- The three items are the phases C, D and E of the assets-and-stock application. The phase table
  of the owner's brief (`ai-dala-portfolio/architectures/assets.md`, section "Phases") names the
  same outcomes, and the product keeps the design of each phase in `docs/assets/`.

---

## L-19 — Assets C: asset register

**Outcome (the dashboard):** "Keep fixed, low-value and intangible assets with responsible and
user; hand over; write off; change of kind"

**Dashboard status on 2 Jan 2027:** `designed`
**True status:** `on_qa`

**Why.** Every part of the outcome has a writer, a route and a screen on the trunk (and a scenario
of its own for every part but the change of kind), and the platform deploys the trunk to QA. The
register itself was walked there: the scenario
`test/uat/processes/BP-ASSETS-03-commission.json` (create a card, commission it into the
register, read the balances back) **passed on the QA tenant `qoimeks-qa2` at build b8a0f280**
(the run of 27 Dec 2026, `state/uat-runs/smoke-T-5127-qoimeks-qa2-BP-ASSETS-03/summary.md`,
verdict **PASS**), and the security scenarios of the area (the refused roles, the foreign ids) passed
on the same tenant in the run `state/uat-runs/20261126T101158Z-4c7f87/summary.md`. The item is one
rung below `accepted`: the phase C gate became the item O-001 of the owner's list ("Review the
asset screens on QA", the `owner_list` table of the team's `state/team.db`), and that item is
`owner-reviewed` — the owner walked the asset screens on the tenant gate-b6 (the cards of the
three kinds, the actions menu, the documents with the change of kind, the print with the ДА-1 and
ДА-4 forms, the balances and the movements) and the defects that walk found are the tasks T-1942,
T-1943, T-1952 and T-1954, all of them closed. The item of the owner list is not closed, so
`accepted` is the owner's word to say, not this report's.

Three of the requirement entries still read `pending` or `in_progress` in `docs/requirements.yaml`
(the expiry reminder of the intangible assets, the web screen of the change of kind and the
posting of the change of kind). Their own sync notes say the code is merged and only a verdict of
a gate is open, so the statuses of the register are older than the code; this report changes no
status.

### The parts of the outcome

| Part of the outcome | State | Evidence on main (8920e5234) |
|---|---|---|
| keep fixed assets | built | The card kind is one of three: `priv/modules/assets/entity_definitions/assets_card.json` (the enum of the `kind` field is `fixed`, `low_value` or `intangible`); the write path `lib/letflow/modules/assets/cards.ex::create_card` and `lib/letflow/modules/assets/cards.ex::update_card`; the register placement comes from the commission document (`lib/letflow/modules/assets/documents/kinds.ex::Letflow.Modules.Assets.Documents.Kinds`, the kind `commission`), which posts through `lib/letflow/modules/assets/ledger_policy/declare.ex::Letflow.Modules.Assets.LedgerPolicy` (the cause `commission` puts `+q` at the `to` side); the screen `web/src/modules/assets/AssetCardsPage.tsx::AssetCardsPage` and the form `web/src/modules/assets/documents/DocumentForm.tsx::DocumentForm`; the scenario `test/uat/processes/BP-ASSETS-03-commission.json` (PASS on QA) |
| keep low-value assets | built | The same card kind; a low-value card carries a whole positive quantity instead of one (`lib/letflow/modules/assets/documents/checks.ex::Letflow.Modules.Assets.Documents.Checks`, the rule `quantity_ok?`); the balance row of the register keeps the quantity per placement; the screen `web/src/modules/assets/register/BalancesPage.tsx::BalancesPage` |
| keep intangible assets | built | The third kind of the card; an intangible has no place, only a department, a materially responsible person and a user (`lib/letflow/modules/assets/documents/opening_checks.ex::Letflow.Modules.Assets.Documents.OpeningChecks`, the rule that refuses a place on an intangible); its expiry reminder is `lib/letflow/modules/assets/reminders.ex::Letflow.Modules.Assets.Reminders` (the template key `asset_expiry_reminder`, the setting `expiry_reminder_days`, default off) |
| with responsible and user | built | The commission header carries `material_responsible_id` and `actual_user_id` (`lib/letflow/modules/assets/documents/kinds.ex::Letflow.Modules.Assets.Documents.Kinds`); the register placement holds them (`lib/letflow/modules/assets/ledger_policy/declare.ex::Letflow.Modules.Assets.LedgerPolicy`, the key of a leg is the asset, the unit, the place, the responsible and the user); changing them is the document of the kind `change` (the same kinds table), which posts `-q` at the old placement and `+q` at the new one; the scenario `test/uat/processes/BP-ASSETS-04-change-responsible.json` |
| hand over | built | The document of the kind `handover` (`lib/letflow/modules/assets/documents/kinds.ex::Letflow.Modules.Assets.Documents.Kinds`), two sides, one leg out and one leg in (`lib/letflow/modules/assets/ledger_policy/declare.ex::Letflow.Modules.Assets.LedgerPolicy`); the route `POST /api/v1/modules/assets/documents` with the kind of the body and `POST /api/v1/modules/assets/documents/:id/issue` (`lib/letflow/modules/assets/router.ex::Letflow.Modules.Assets.Router`); the scenario `test/uat/processes/BP-ASSETS-05-hand-over.json`. The state of the card after the hand over is the owner's decision D-111: a `fixed` or `intangible` card follows to the new unit in the same transaction, a `low_value` card does not (its split by a partial hand over is a named follow-up) — `lib/letflow/modules/assets/assets.ex::Letflow.Modules.Assets` |
| write off | built | The document of the kind `writeoff` (`lib/letflow/modules/assets/documents/kinds.ex::Letflow.Modules.Assets.Documents.Kinds`), one negative leg at the `from` side with a reason code (`lib/letflow/modules/assets/ledger_policy/declare.ex::Letflow.Modules.Assets.LedgerPolicy`); the reason code is a required header field of that kind (`lib/letflow/modules/assets/documents/kinds.ex::Letflow.Modules.Assets.Documents.Kinds`, the `required` list of the writeoff kind) and the shape refuses a draft without it with `reason_required` (`lib/letflow/modules/assets/documents/shape.ex::Letflow.Modules.Assets.Documents.Shape`), so an issued write-off always carries one; the commission of the act of write-off is stored on the document (`commission_order_number`, `commission_order_date`, `commission_chair_id` and the members of the child type `assets_writeoff_commission_member`) — the print of the act does not show that commission yet, and that gap is a part of phase E, listed under L-21; the scenario `test/uat/processes/BP-ASSETS-06-write-off.json` |
| change of kind | built, in one direction | The document of the kind `kind_change` (`lib/letflow/modules/assets/documents/kinds.ex::Letflow.Modules.Assets.Documents.Kinds`) turns a quantity of a stock item into asset cards: the checks at issue are `lib/letflow/modules/assets/documents/kind_change_checks.ex::Letflow.Modules.Assets.Documents.KindChangeChecks` and the posting in one transaction is `lib/letflow/modules/assets/documents/kind_change_posting.ex::Letflow.Modules.Assets.Documents.KindChangePosting`; the target kind of a line is `low_value` or `fixed` (`lib/letflow/modules/assets/documents/shape.ex::Letflow.Modules.Assets.Documents.Shape`). The built direction is one way (a stock item becomes an asset) because the reverse direction is an OPEN owner question, not a settled rule: the design of the phase lists "Whether the reverse direction (asset back to stock) is needed" among the questions no answer is given for, and its rule table of section 1 is headed "Which items change kind (proposal)", to be confirmed at the phase C gate (`docs/assets/change-of-kind.md`, section 9, items 3 and 5). The sync note of REQ-760 of 2027-01-01 in `docs/requirements.yaml` says the same ("the reverse direction of the open question stays not built"), and the phase C gate, the owner item O-001, is not closed. The row of the map names no scenario for this kind, so no scenario has walked it; the owner's own walk of the screens (the item O-001 of the owner list) lists the change of kind among the documents to try |

### What is NOT built, and the slice that closes it

No part of the L-19 outcome is missing on the trunk: the register, the three kinds, the holder,
the hand over, the write off and the change of kind are all there and a QA run proves the
register. This item has **no unbuilt buildable slice** — the paperwork of the write-off act (the
commission block that the official form does not print) is a part of phase E and is listed under
L-21, not a missing part of the register. The limits that are not missing parts but named bounds
are these:

- a `low_value` card does not follow the hand over to the new unit (owner decision D-111): the
  quantity moves in the register, the card keeps its unit, because one low-value card may be split
  over two units;
- a change of kind posts with the created card ids stored only for a document of at most a
  certain number of lines; a longer one posts with the field empty (the read derives it) and a
  longer one still is refused at issue. The bound is the write limit of the platform, and raising
  it is a platform change, not a part of this outcome;
- the reverse direction of the change of kind (an asset back to stock) is an open owner question
  and not a settled limit: the design of the phase says the rule table of section 1 is to be
  confirmed at the phase C gate and lists that question among the unanswered ones
  (`docs/assets/change-of-kind.md`, section 9, items 3 and 5). The outcome audited here names no
  direction, so this report proposes no slice for it and hands it to the owner with the other open
  questions of the phase.

---

## L-20 — Assets D: phone scan and voice

**Outcome (the dashboard):** "Do counts and movements on the phone by camera scan and voice"

**Dashboard status on 2 Jan 2027:** `designed`
**True status:** `building`

**Why.** The phone screens of the phase D design are built and the code of the phone client is in
the tree: the count flow, the draft, the issue and the direct posting of a stock movement, the
camera scan and the voice. What is missing is what a user needs to use them. The phase D gate
became the item O-003 of the
owner's list ("Phone and voice check on the PWA", the `owner_list` table of the team's
`state/team.db`), and that item is `in-work`: the walk is open, nobody has tried the camera or
the voice on a real phone, and the voice stays off until the speech and the model provider keys
are set on QA — those keys are the owner's, and the same item says so. The voice code is off in
every environment until then: all the settings of the voice service are optional and unset, and
the module answers `:off` when one of them is missing
(`lib/letflow/voice/settings.ex::Letflow.Voice.Settings`). The bundle of the phone client is
published as a web bundle by the CI of the trunk (`.github/workflows/cd-pwa-web.yml`), but the
deploy of the product ships the web SPA only, which is why the scenario
`test/uat/browser/BP-STOCK-47-voice-fill-ui.json` walks the same panel on the web document form.
A user on QA cannot do a count or a movement by camera scan and by voice, so the item is
`building`, not `on_qa`.

The design of the phase is `docs/assets/phone-flows.md`; its header still says "specification, not
built", which is older than the code.

### The parts of the outcome

| Part of the outcome | State | Evidence on main (8920e5234) |
|---|---|---|
| counts on the phone | built, one criterion open | The count screens of the phone are `apps/mobile/lib/features/stock/count_list_screen.dart::CountListScreen` (the list) and `apps/mobile/lib/features/stock/count_detail_screen.dart::CountDetailScreen` (open, place by scan, the lines, the counted quantity, the surplus line, the close); the data layer is `apps/mobile/lib/features/stock/count_api.dart::StockCountApi` and `apps/mobile/lib/features/stock/count_detail_controller.dart::CountDetailController`; the test file `apps/mobile/test/features/stock/count_screens_test.dart`. The close is the one gap: the button sends the close on the first tap (`apps/mobile/lib/features/stock/count_detail_screen.dart::CountDetailScreen`, the handler of the close button), while the criterion of the requirement names a confirmation |
| movements on the phone | built | The draft screens of the phone are `apps/mobile/lib/features/stock/documents/documents_list_screen.dart::DocumentsListScreen` and `apps/mobile/lib/features/stock/documents/document_form_screen.dart::DocumentFormScreen`; the kinds are `apps/mobile/lib/features/stock/documents/document_kinds.dart::DocKind` (receipt, issue, write off, transfer, hand over, return); the data layer is `apps/mobile/lib/features/stock/documents/documents_api.dart::StockDocumentsApi` (save, change, discard, issue — and post: `postDirect/2` against `POST /api/v1/modules/stock/voice/documents/:id/post-direct`). The phone posts the draft directly when the caller may post and the four-eyes rule is off (`apps/mobile/lib/features/stock/documents/document_form_controller.dart::DocFormController`, `post/0` — save when changed, then `post-direct`: issue and the caller's own post task in one call, with the checks of the server; the button is shown under `showPost`, which is `canPostNow && draft.fourEyesOn != true`; the screen asks first, `apps/mobile/lib/features/stock/documents/document_form_screen.dart::DocumentFormScreen`, the key `stock-doc-post` and the confirmation `stock.doc.post.confirm`). Where the four-eyes rule applies, the posting stays the human task of the process (`showIssue` takes over). The server route needs the permission `StockPost` and answers `posted`, `issued_not_posted` with a reason (for example `waits_for_approval` for a four-eyes document) or `refused` (`lib/letflow/modules/stock/router.ex::Letflow.Modules.Stock.Router`). The screen of the module is `apps/mobile/lib/features/stock/stock_home_screen.dart::StockHomeScreen` |
| camera scan | built in the phone, not in the web | The scan screen of the phone is `apps/mobile/lib/features/codes/scan_screen.dart::CodesScanScreen` and the camera adapter is `apps/mobile/lib/features/codes/mobile_scanner_source.dart::MobileScannerSource`; the lookup route is `POST /api/v1/modules/codes/resolve` (`lib/letflow/modules/codes/router.ex::Letflow.Modules.Codes.Router`); the package and the permissions are in `apps/mobile/pubspec.yaml` (the camera package) and in the manifests of Android and iOS. The web tier has no camera: its scan input is a keyboard scanner (`web/src/modules/stock/counts/ScanField.tsx::ScanField` and `web/src/modules/assets/counts/CountScanPanel.tsx::CountScanPanel`), and no page of `web/src` opens a camera |
| voice | built in the phone and in the web, off without a provider | The panel of the phone is `apps/mobile/lib/features/stock/voice/voice_panel.dart::VoicePanel` and the data layer `apps/mobile/lib/features/stock/voice/voice_api.dart::StockVoiceApi`; the panel of the web is `web/src/modules/stock/voice/VoicePanel.tsx::VoicePanel`; the server is `lib/letflow/modules/stock/voice_service.ex::Letflow.Modules.Stock.VoiceService` behind the routes `POST /api/v1/modules/stock/voice/draft`, `/voice/draft-text`, `/voice/transcribe` and the posting routes of the voice (`lib/letflow/modules/stock/router.ex::Letflow.Modules.Stock.Router`). The step is off until the provider is configured: the settings are read from the environment (`lib/letflow/voice/settings.ex::Letflow.Voice.Settings`, the kinds of the speech provider `openai_transcriptions` and `elevenlabs`), and `lib/letflow/voice/speech_client.ex::Letflow.Voice.SpeechClient` calls the provider. Two gaps inside the built voice: the spoken discard of the unsaved form is not built and the entry point of the voice on the home screen is not built (both rows of the map are `partial`: the rows of `docs/bp/stock.json` for the save and post by voice, and for the voice on the web document form) |

### What is NOT built, and the slice that closes it

Left over: **L-20 slice 1 — the phone asks before it closes a count**

- **Acceptance criteria.** (1) The Close button of the count screen of the phone opens a
  confirmation that names the count and asks whether to close it, in English, Russian and Kazakh
  (`apps/mobile/lib/i18n/screen_text.dart` carries the texts of the screens). (2) Only the
  confirmation sends `POST /api/v1/modules/stock/counts/:id/close`; a cancel sends nothing and
  leaves the count open. (3) The refusal of the close keeps the count open and shows its own
  message. (4) A test in `apps/mobile/test/features/stock/count_screens_test.dart` proves that no
  close request is sent before the confirmation and that one is sent after it.
- **What it needs.** The count screens of the phone and the message catalogue of the mobile tier.
  No new route, no new permission, no key, no money.

Left over: **L-20 slice 2 — the spoken discard of the unsaved form**

- **Acceptance criteria.** (1) The voice panel of the stock document form of the phone accepts
  the spoken word that means "cancel" and asks the question the owner decision D-235 of 2 Dec 2026
  names. (2) The answer discards the unsaved draft through the same path as the Discard button of
  the form (`apps/mobile/lib/features/stock/documents/documents_api.dart::StockDocumentsApi`).
  (3) A spoken phrase that is not a discard changes nothing and the form keeps its content.
  (4) The texts of the question and of its answer are in English, Russian and Kazakh. (5) A test
  in `apps/mobile/test/features/stock/post_voice_test.dart` proves the two branches.
- **What it needs.** The voice panel and the discard path that are already there, and the design
  of the task that is not on the trunk yet. No new route, no new permission, no key, no money.

Left over: **L-20 slice 3 — the entry point of the voice on the tenant home screen of the phone**

- **Acceptance criteria.** (1) The tenant home screen of the phone carries the voice button that
  opens the voice of the count and of the document (the panel that
  `apps/mobile/lib/features/stock/voice/voice_panel.dart::VoicePanel` already renders on the
  screens). (2) The button is shown only when the caller holds the permission the voice needs, and
  it is hidden otherwise. (3) Its texts are in English, Russian and Kazakh. (4) A test in
  `apps/mobile/test/features/stock/voice_test.dart` proves that the button opens the panel and
  that it is gone without the permission.
- **What it needs.** The voice panel and the home screen of the phone. No new route, no new
  permission, no key, no money.

The parts below are **not buildable slices**: each one needs the owner.

- **The fixed-asset count and movement on the phone — needs the owner.** The design of the phase
  (`docs/assets/phone-flows.md`) scopes the phone flows to the stock module: it says the phone
  calls the routes of the stock module and adds no route of its own. The mobile tier has no
  feature of the assets module (`apps/mobile/lib/features/module_manifest.json` names the features
  `codes`, `maintenance` and `stock`). Whether the asset half of phase D is in scope is the
  owner's word, not this report's.
- **The voice with a real provider — needs the owner.** The voice needs a speech-to-text provider
  and a language-model provider; the keys are platform settings of the owner, are unset by default
  and are QA only (the runbook of the area). Until they are set the panel answers that the phrase
  was heard but not understood.
- **The voice phrases and their audio — needs the owner.** The regression list of the voice (the
  phrases with their expected drafts, and the audio files made once by the owner's own
  text-to-speech run) is not in the repository, and the sign-up and the purchase are the owner's.
  The requirement that carries it is still `pending` in `docs/requirements.yaml`.
- **The nightly accuracy report of the voice — needs the owner.** It runs the real providers, so
  it needs the same keys.
- **The camera and the voice on a real device — needs the owner.** The phone client is served on
  QA as a web bundle (the owner list opens the walk of the phase D at the pwa address of the QA
  domain), and the router of the phone client was fixed after the owner found that the scan and
  the warehouse pages answered "Page not found" (the task T-1901, closed). Nobody has tried the
  camera or the voice on a real phone, and the camera asks the device for its permission. That
  walk is the owner's.

---

## L-21 — Assets E: paperwork, labels and reports

**Outcome (the dashboard):** "Print count paperwork, hand-over documents and government lists in
Russian and Kazakh; print code labels"

**Dashboard status on 2 Jan 2027:** `designed`
**True status:** `building`

**Why.** Three of the four parts of the outcome line are built and reachable from the screens: the
count paperwork prints in Russian and Kazakh, the hand-over documents print in Russian and Kazakh,
and the code labels print as a PDF sheet. The fourth part — the government lists — is a
specification only: the design of the phase E list is a document
(`docs/assets/government-lists.md`) and its own header says that nothing of it is built, and the
columns of the lists are provisional until the owner sends the link to the government forms. A user
cannot print the government lists today, so the item is `building`.

The paperwork of the phase is wider than the four parts of the outcome line: it covers the
official forms of the asset documents, and the walk of the owner for this phase (the item O-004,
step 3) lists them — "Asset documents: DA-1, DA-4, DA-3". One of them is built with a hole in
it: the official form ДА-3 of the write-off prints without the commission that the document stores
(the row of the table below, and the slice that closes it). That gap is one more reason the item
is `building` and not `on_qa`.

The owner's own walk of this phase is also open: the phase E gate became the item O-004 of the
owner's list ("Paperwork and reports check"), and that item is `for-review` — the official forms
are built (the tasks T-1905, T-1912, T-1913, T-1914, T-1921, T-1922 and T-1923 are closed), but
the owner has not looked at them yet and the item says that the Kazakh wording needs the owner's
eye.

Two more facts belong to the status and not to the parts: no QA run has ever printed an assets
form or a code label — the only print call of the assets module in the traces of the runs is the
404 of the cross-tenant negative scenario SEC-ASSETS-05
(`state/uat-runs/smoke-T-5127-qoimeks-qa2-SEC-ASSETS-05/run.jsonl`, step s6, a card of another
tenant), and the route `POST /api/v1/modules/codes/labels` has never been called at all — and the
codes module is not among the modules a new tenant gets by default (the default set is the module
list of `lib/letflow/tenant_provisioner/config.ex::Letflow.TenantProvisioner.Config`). The
counting paperwork of the assets module also needs the tenant setting `count_enabled` on
(`lib/letflow/modules/assets/settings.ex::Letflow.Modules.Assets.Settings`), which is off by
default.

### The parts of the outcome

| Part of the outcome | State | Evidence on main (8920e5234) |
|---|---|---|
| print count paperwork | built for the sheet, not for the order and the result | The assets count sheet prints as the official form Инв-8 / Түг-8 (Russian and Kazakh) and as a plain sheet (Russian, Kazakh and English): the route `GET /api/v1/modules/assets/counts/:id/print/sheet` (`lib/letflow/modules/assets/router.ex::Letflow.Modules.Assets.Router`), the source `lib/letflow/modules/assets/count_print_source.ex::Letflow.Modules.Assets.CountPrintSource`, the layout `lib/letflow/modules/assets/count_sheet_print.ex::Letflow.Modules.Assets.CountSheetPrint`, the official form `lib/letflow/modules/assets/form_count_inv8.ex::Letflow.Modules.Assets.FormCountInv8` and its layout `priv/print_forms/inv8.json`; the menu of the screen is `web/src/modules/assets/counts/CountSheetPrintMenu.tsx::CountSheetPrintMenu`. The stock side prints the whole paperwork (the order, the sheet and the differences sheet) as xlsx and as the official forms Инв-10 and Инв-18 (`lib/letflow/modules/stock/router.ex::Letflow.Modules.Stock.Router`, the routes `/counts/:id/paperwork/:kind` and `/counts/:id/print/:kind`, the source `lib/letflow/modules/stock/count_paperwork_source.ex::Letflow.Modules.Stock.CountPaperworkSource`). **Not built:** the assets module has no print of its count ORDER (with its commission) and none of its count RESULT (with the signer lines) — the three print routes of the assets module are the card, the document and the count sheet |
| print hand-over documents | built | The assets act of the hand over prints as a plain act in Russian, Kazakh and English: the route `GET /api/v1/modules/assets/documents/:id/print` (`lib/letflow/modules/assets/router.ex::Letflow.Modules.Assets.Router`), the source `lib/letflow/modules/assets/document_print_source.ex::Letflow.Modules.Assets.DocumentPrintSource`, the layout `lib/letflow/modules/assets/form_act.ex::Letflow.Modules.Assets.FormAct` and its file `priv/print_forms/asset_act_handover.json`; the same route answers the official forms ДА-1 and ДА-4 of a hand over in Russian and Kazakh
  (`lib/letflow/modules/assets/form_da1.ex::Letflow.Modules.Assets.FormDa1` and
  `lib/letflow/modules/assets/form_da4.ex::Letflow.Modules.Assets.FormDa4`), and the menu of the screen is `web/src/modules/assets/documents/assetForms.ts::ASSET_FORMS`. The stock acts of the transfer, the hand over and the return print the same way (`lib/letflow/modules/stock/form_act.ex::Letflow.Modules.Stock.FormAct`) |
| print the act of write-off (the official form ДА-3, a part of the paperwork of the phase and not of the four parts of the outcome line) | built, without its commission block | The form is filled in from the stored facts of the issued write-off (`lib/letflow/modules/assets/form_da3.ex::Letflow.Modules.Assets.FormDa3`, the layout `priv/print_forms/da3.json`, Russian and Kazakh) and prints through the same route as the other acts (`GET /api/v1/modules/assets/documents/:id/print`, `lib/letflow/modules/assets/router.ex::Letflow.Modules.Assets.Router`). **Not built:** the whole commission block stays empty — the order of the head, the chair and the members are stored on the write-off document since REQ-777, and the form does not show them ("the print does not show them yet", the moduledoc of the form). The cells that nothing stores at all (the inspection, the asset state, the conclusion) are empty on purpose and must stay empty |
| government lists in Russian and Kazakh | **NOT built** | The design is a document: `docs/assets/government-lists.md` (its header: specification, not built; no code, no route, no screen, no saved report row). The only list output of the assets module is the saved report "Asset list" over the card, created when the module is installed (`lib/letflow/modules/assets/reports.ex::Letflow.Modules.Assets.Reports`), whose summary is a single count and which has no print and no export; the stock list is not shipped at all (the same module says so). The balances of the assets register go out as xlsx with the machine keys as headers, in no language
  (`lib/letflow/modules/assets/xlsx_export.ex::Letflow.Modules.Assets.XlsxExport` and `lib/letflow/modules/assets/data_export.ex::Letflow.Modules.Assets.DataExport`), and the report builder itself has no print (`web/src/pages/entities/ReportBuilderPage.tsx::ReportBuilderPage`). The forms of the assets module (ДА-1 to ДА-4 and Инв-8) do print in Russian and Kazakh; what is missing is the LIST of the government, and its columns |
| print code labels | built | The route `POST /api/v1/modules/codes/labels` (`lib/letflow/modules/codes/router.ex::Letflow.Modules.Codes.Router`) answers a PDF sheet of labels; the renderer is `lib/letflow/modules/codes/labels.ex::Letflow.Modules.Codes.Labels` and the barcode is `lib/letflow/modules/codes/code128.ex::Letflow.Modules.Codes.Code128`; the screen is `web/src/modules/codes/CodesPage.tsx::CodesPage` and the hook `web/src/modules/codes/useLabelsPrint.ts::useLabelsPrint`; the scenario `test/uat/processes/BP-MASTER-10-print-code-labels.json` walks the route (it has never been played on QA) |

### What is NOT built, and the slice that closes it

Left over: **L-21 slice 1 — the count order and the count result of the assets print**

- **Acceptance criteria.** (1) The route `GET /api/v1/modules/assets/counts/:id/print/order`
  answers the issued count order with its commission (the chair and the members) and the route
  `GET /api/v1/modules/assets/counts/:id/print/result` answers the issued count result with the
  signer lines, both as PDF in Russian, Kazakh and English, and both behind the permission
  `AssetsRead` like the sheet. (2) The print menu of the asset count screen offers the three
  documents of the count (the order, the sheet and the result) and names each of them in
  English, Russian and Kazakh. (3) A count that is not issued answers `document_not_issued`, and
  a count of a tenant the caller may not see answers as the sheet does. (4) A test in
  `test/letflow/modules/assets/count_print_router_test.exs` proves the two routes and the
  refusals.
- **What it needs.** The count print source of the assets module and the stock count paperwork as
  the precedent. Two new routes of the assets router: the route inventory of the area and the
  route-scope snapshot of the module move with them. The permission is the one the sheet already
  uses, so no new grant. No key, no money.

Left over: **L-21 slice 2 — the act of write-off prints its commission**

This slice answers the row "print the act of write-off (the official form ДА-3)" of the table
above; it changes no part of the L-19 outcome, whose write-off row carries the commission in the
document.

- **Acceptance criteria.** (1) The official form ДА-3 of an issued write-off prints the commission
  of the act: the number and the date of the order that appointed it, the chair and the members
  (`lib/letflow/modules/assets/form_da3.ex::Letflow.Modules.Assets.FormDa3` reads them from the
  issued document, where the requirement that stores them put them). (2) A write-off without a
  commission prints the block as it prints today (empty), and the cells of the block that nothing
  stores at all (the inspection, the asset state and the conclusion) stay empty: the print must
  not invent a value. (3) The texts of the block are in
  Russian and Kazakh, as the rest of the form. (4) A test in
  `test/letflow/modules/assets/form_da3_test.exs` proves the block with and without a commission.
- **What it needs.** Nothing but the fields that are already stored on the write-off document. The
  route and the screen stay as they are. No new route, no new permission, no key, no money.

Left over: **L-21 slice 3 — a saved report prints as a list in the language of the interface**

- **Acceptance criteria.** (1) The report screen offers a print of the open report and answers a
  PDF (or the xlsx the export already renders) whose column headers are the columns of the report
  in the language of the interface, in English, Russian and Kazakh. (2) The print of a report of
  a reader with a scope shows only the rows that reader may see. (3) A report with no columns and
  a report whose run failed are refused with a typed reason, and no file is written. (4) A test
  in the test folder of the entities screens proves the print and the two refusals.
- **What it needs.** The report builder of the web and the print engine of the core. The COLUMNS
  of the government list are a separate question (below), so this slice is the way to print any
  list, not the list of the government itself. No new grant, no key, no money.

The part below is **not a buildable slice**: it needs the owner.

- **The government lists themselves — needs the owner.** The two lists (the stock list and the
  asset list) are the design of the phase E item E2 (`docs/assets/government-lists.md`) and their
  columns are provisional: the owner has not sent the link to the government forms, so the columns
  are the six the brief names, not the ones of a form. Two more of the questions of that design are
  the owner's: the price of a balance that was built from several receipts (last, average or by
  lot) and the currency of the money columns. The slice above gives the lists their way out; the
  columns wait for the owner.

Two more of the things the phase asks for are not slices either, because they are not missing but
unconfirmed: every official form of the assets module (ДА-1, ДА-2, ДА-3, ДА-4 and Инв-8) is
"to be confirmed by the accountant", and the Kazakh wording was transcribed from the text of the
law because there is no official Kazakh template of the Ministry to copy.

---

## How to read the three statuses

| Item | Dashboard status (2 Jan 2027) | True status | The difference is |
|---|---|---|---|
| L-19 Assets C: asset register | `designed` | `on_qa` | every part is built, a QA run of the current build proves the register and the owner has reviewed the asset screens (the item O-001 of the owner list); the paperwork of the write-off act is a phase E part and is listed under L-21; `accepted` is the owner's word and that item is not closed |
| L-20 Assets D: phone scan and voice | `designed` | `building` | the phone screens, the camera scan and the voice are built, but the walk of the phone on a real device is open (the item O-003 of the owner list) and the voice is off until the owner sets the provider keys, so a user cannot use the outcome yet |
| L-21 Assets E: paperwork, labels and reports | `designed` | `building` | the count paperwork, the hand-over documents and the code labels print in Russian and Kazakh and wait for the owner's eye (the item O-004 of the owner list), but the government lists are a specification only and their columns wait for the owner's form link, and the form ДА-3 of the write-off prints without its commission |

L-19 has a user on QA today (a tenant administrator and a storekeeper for the assets). The other
two get one when their missing part is built: a storekeeper on the phone for the stock, and an
accountant or an inspector for the paperwork. None of the three is `in_production`: no production
deployment of these areas is recorded.
