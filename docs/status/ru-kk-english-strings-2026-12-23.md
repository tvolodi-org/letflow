# English strings still in ru and kk — by screen

A read-only pass over the web tree of the product at `1ddffb297` (the `origin/main` of the
product repository). No message file, no code and no glossary was changed.

## The two classes

- **Class A** — a message key of a catalogue whose `ru` or `kk` value is **empty**, **missing**,
  or **byte-identical to the `en` value**. The key exists in the catalogue, but one of the two
  other languages shows the English text.
- **Class B** — an **English literal written straight into a screen file** (JSX text, or a
  `title`, `aria-label`, `placeholder`, `label`, `alt`, `emptyMessage` and similar attribute).
  The string never reaches a catalogue, so it is English in **every** language, `en` included.

A value that reads the same in the three languages because it is a name, an abbreviation or a
mark (`ID`, `PDF`, `EPC`, a dash, an ellipsis) is **not** a translation gap; it is counted in
class A and listed again under *Same by nature*.

## Totals

| Measure | Value |
|---|---|
| Catalogue files read | 99 |
| Message keys read (the `en` side of the catalogues) | 6486 |
| **Class A** — keys whose `ru`/`kk` value is empty, missing or English | 38 keys (76 locale values) |
| of those: *same by nature* (a name or an abbreviation) | 37 keys |
| **Class B** — English literals in screen files | 424 |
| of those: in `web/src/pages` + `web/src/components` | 424 |
| of those: in `web/src/modules` | 0 |
| Screens with at least one finding | 67 |
| English literals outside the named scope (`web/src/pages`, `web/src/components`) | 2 |

## The ten worst screens

| # | Screen | Route | Class A | Class B | Total | Note |
|---|---|---|---|---|---|---|
| 1 | `web/src/pages/instances/InstanceDetailPage.tsx` | /instances/:id | 0 | 37 | 37 | on the shared glossary |
| 2 | `web/src/pages/dlq/WebhooksPage.tsx` | /webhooks | 0 | 30 | 30 | already queued: T-5108 (Webhooks) |
| 3 | `web/src/pages/admin/services/ServicesPage.tsx` | /admin/services | 0 | 29 | 29 |  |
| 4 | `web/src/pages/dlq/DlqItemsPage.tsx` | — | 0 | 29 | 29 | on the shared glossary |
| 5 | `web/src/pages/admin/modules/ProcessModulesPage.tsx` | — | 0 | 23 | 23 | on the shared glossary |
| 6 | `web/src/components/canvas/PropertyPanel.tsx` | — | 0 | 21 | 21 |  |
| 7 | `web/src/pages/admin/onboarding/OnboardingResultPage.tsx` | /admin/onboarding/:onboardingId/result | 0 | 19 | 19 |  |
| 8 | `web/src/pages/definitions/DefinitionEditorPage.tsx` | /definitions/new | 0 | 19 | 19 | on the shared glossary |
| 9 | `web/src/pages/definitions/PromotionReviewPage.tsx` | /definitions/:id/promotions/:reviewId | 0 | 16 | 16 |  |
| 10 | `web/src/pages/admin/GroupsPage.tsx` | /admin/groups | 1 | 14 | 15 | already queued: T-5107 (Groups) |

## Method

1. **The catalogues.** Every `web/src/**/*Messages.ts`, every `web/src/**/*NavLabels.ts` and
   `web/src/i18n/glossary.ts` (99 files) is read and parsed as the JS literal it is. A key that
   lives in all three languages is compared value by value. The three catalogues of the file
   carry the same key set in every one of the 99 files, which is the self-check of the read: a
   key that was dropped by the reader would show as a *missing* row.

2. **The literals.** Every `.tsx` under `web/src/pages` and `web/src/components` (the scope of
   the task) and, in addition, every `.tsx` under `web/src/modules` is scanned for an English
   literal: a JSX text node or a user-facing attribute. A literal counts when it starts with a
   capitalised word of two or more letters, holds no non-ASCII letter, and is not a route, an
   id, a CSS class or a code constant (`PDF`, `ACTIVE`).

3. **The screen.** A file belongs to the screen that imports it (transitively). A file that
   several pages import is listed under its own path and marked *a shared component*.

4. **The cross-reference.** `docs/assets/i18n-gaps.md` holds the earlier, partial list of the
   same class A values (it was written at T-1457 and covers 14 catalogues). Every value it
   names is in the class A list of this report, and this report adds the rest of the tree.


## Class A — a key whose `ru` or `kk` value is empty, missing or English

One row per key. The languages that carry the English value are named after the value.

### `web/src/modules/hr/HrCalendarPage.tsx (+23 more page(s))` — 10 key(s)

- `web/src/modules/hr/hrCalendarMessages.ts::hr.calendar.changed.none` — `en` = `—`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.employees.eyebrow` — `en` = `HR`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.orders.series.k` — `en` = `К`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.orders.series.ls` — `en` = `Л/С`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.orders.series.p` — `en` = `П`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.registers.eyebrow` — `en` = `HR`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.series.letters.k` — `en` = `К`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.series.letters.ls` — `en` = `Л/С`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.series.letters.p` — `en` = `П`, identical in kk, ru *(same by nature)*
- `web/src/modules/hr/hrMessages.ts::hr.timesheet.history.line` — `en` = `{at} · {actor}`, identical in kk, ru *(same by nature)*

### `web/src/modules/stock/conclusions/ConclusionsPage.tsx (+25 more page(s))` — 6 key(s)

- `web/src/modules/stock/conclusions/conclusionMessages.ts::docs.kind.pdf` — `en` = `PDF`, identical in kk, ru *(same by nature)*
- `web/src/modules/stock/forms/officialFormMessages.ts::stock.form.fmt.docx` — `en` = `.docx`, identical in kk, ru *(same by nature)*
- `web/src/modules/stock/forms/officialFormMessages.ts::stock.form.fmt.pdf` — `en` = `PDF`, identical in kk, ru *(same by nature)*
- `web/src/modules/stock/stockMessages.ts::stock.common.dash` — `en` = `-`, identical in kk, ru *(same by nature)*
- `web/src/modules/stock/stockMessages.ts::stock.journal.more` — `en` = `+{n}`, identical in kk, ru *(same by nature)*
- `web/src/modules/stock/workbook/workbookMessages.ts::stock.wb.fileAccept` — `en` = `.xlsx`, identical in kk, ru *(same by nature)*

### `web/src/modules/codes/CodesPage.tsx (+15 more page(s))` — 3 key(s)

- `web/src/modules/codes/codesMessages.ts::codes.common.dash` — `en` = `-`, identical in kk, ru *(same by nature)*
- `web/src/modules/codes/codesMessages.ts::codes.kind.epc` — `en` = `EPC`, identical in kk, ru *(same by nature)*
- `web/src/modules/codes/codesMessages.ts::codes.kind.tid` — `en` = `TID`, identical in kk, ru *(same by nature)*

### `web/src/modules/assets/AssetCardsPage.tsx (+23 more page(s))` — 2 key(s) — route `/admin/assets/cards`

- `web/src/modules/assets/assetsMessages.ts::assets.common.dash` — `en` = `—`, identical in kk, ru *(same by nature)*
- `web/src/modules/assets/cardActionsMessages.ts::assets.cardActions.select.blocked` — `en` = `{number}: {reason}`, identical in kk, ru *(same by nature)*

### `web/src/modules/catalog_items/items/ItemsPage.tsx (+16 more page(s))` — 2 key(s)

- `web/src/components/record-codes/recordCodesMessages.ts::kind.epc` — `en` = `RFID (EPC)`, identical in kk, ru *(same by nature)*
- `web/src/components/record-codes/recordCodesMessages.ts::kind.tid` — `en` = `RFID (TID)`, identical in kk, ru *(same by nature)*

### `web/src/pages/admin/official-forms/OfficialFormTemplatesPage.tsx (+1 more page(s))` — 2 key(s) — route `/admin/official-forms`

- `web/src/pages/admin/official-forms/officialFormsMessages.ts::officialForms.dialog.subtitle` — `en` = `{form}, {lang}, v{n}`, identical in kk, ru *(same by nature)*
- `web/src/pages/admin/official-forms/officialFormsMessages.ts::officialForms.refusal.at` — `en` = `({place})`, identical in kk, ru *(same by nature)*

### `web/src/modules/assets/AssetCardsPage.tsx (+31 more page(s))` — 1 key(s) — route `/admin/assets/cards`

- `web/src/lib/references/referenceMessages.ts::loading` — `en` = `…`, identical in kk, ru *(same by nature)*

### `web/src/modules/catalog_items/LotsPage.tsx (+16 more page(s))` — 1 key(s)

- `web/src/modules/catalog_items/catalogItemsMessages.ts::catalog_items.common.dash` — `en` = `-`, identical in kk, ru *(same by nature)*

### `web/src/modules/locations/LocationLinksPage.tsx (+16 more page(s))` — 1 key(s) — route `/admin/locations/links`

- `web/src/modules/locations/locationsMessages.ts::locations.common.dash` — `en` = `-`, identical in kk, ru *(same by nature)*

### `web/src/modules/org/EmployeesPage.tsx (+19 more page(s))` — 1 key(s) — route `/admin/org/employees`

- `web/src/modules/org/orgMessages.ts::org.common.dash` — `en` = `-`, identical in kk, ru *(same by nature)*

### `web/src/modules/procurement/PurchaseRequestsPage.tsx (+15 more page(s))` — 1 key(s)

- `web/src/modules/procurement/procurementMessages.ts::procurement.dash` — `en` = `-`, identical in kk, ru *(same by nature)*

### `web/src/pages/LoginPage.tsx (+1 more page(s))` — 1 key(s)

- `web/src/i18n/loginMessages.ts::login.email.placeholder` — `en` = `name@example.com`, identical in kk, ru *(same by nature)*

### `web/src/pages/admin/AuditLogPage.tsx` — 1 key(s) — route `/admin/audit`

- `web/src/i18n/auditMessages.ts::audit.col.ip` — `en` = `IP`, identical in kk, ru *(same by nature)*

### `web/src/pages/admin/GroupsPage.tsx` — 1 key(s) — route `/admin/groups`

- `web/src/pages/admin/groupsMessages.ts::noRoles` — `en` = `—`, identical in kk, ru *(same by nature)*

### `web/src/pages/admin/approval-routes/ApprovalRoutesIntlProvider.tsx (+2 more page(s))` — 1 key(s)

- `web/src/pages/admin/approval-routes/approvalRoutesMessages.ts::approvalRoutes.change.by` — `en` = `{name}, {when}`, identical in kk, ru *(same by nature)*

### `web/src/pages/admin/approval-rules/ApprovalRuleDetail.tsx (+3 more page(s))` — 1 key(s)

- `web/src/pages/admin/approval-rules/approvalRulesMessages.ts::approvalRules.change.by` — `en` = `{name}, {when}`, identical in kk, ru *(same by nature)*

### `web/src/pages/admin/ledger-settings/LedgerSettingsIntlProvider.tsx (+2 more page(s))` — 1 key(s)

- `web/src/pages/admin/ledger-settings/ledgerSettingsMessages.ts::ledgerSettings.change.by` — `en` = `{name}, {when}`, identical in kk, ru *(same by nature)*

### `web/src/pages/dashboard/TenantDashboardPage.tsx` — 1 key(s) — route `/`

- `web/src/components/layout/installHintMessages.ts::androidTitle` — `en` = `Android (Chrome)`, identical in kk, ru

### `web/src/pages/me/MyProblemReportsPage.tsx` — 1 key(s) — route `/me/problem-reports`

- `web/src/components/layout/reportProblemMessages.ts::imagesCount` — `en` = `{n} / 3`, identical in kk, ru *(same by nature)*

## Class B — an English literal in a screen file

One row per literal. The file that holds the literal is named, and the line of it.

### `web/src/pages/instances/InstanceDetailPage.tsx` — 37 literal(s) — route `/instances/:id`

- `web/src/components/instances/AttachmentPanel.tsx::Cancel` (line 178)
- `web/src/components/instances/AttachmentPanel.tsx::Confirm remove?` (line 169)
- `web/src/components/instances/AttachmentPanel.tsx::Description (optional)` (line 209)
- `web/src/components/instances/AttachmentPanel.tsx::File` (line 205)
- `web/src/components/instances/AttachmentPanel.tsx::No attachments yet.` (line 253)
- `web/src/components/instances/AttachmentPanel.tsx::Remove` (line 155)
- `web/src/components/instances/AttachmentPanel.tsx::Upload` (line 231)
- `web/src/components/instances/AttachmentPanel.tsx::View` (line 137)
- `web/src/components/instances/CancelInstanceDialog.tsx::Cancel instance?` (line 102)
- `web/src/components/instances/CancelInstanceDialog.tsx::Close` (line 146)
- … and 27 more literal(s) in the same screen

### `web/src/pages/dlq/WebhooksPage.tsx` — 30 literal(s) — route `/webhooks`

- `web/src/components/webhooks/WebhookDeliveryAttemptsTable.tsx::Attempt` (line 65)
- `web/src/components/webhooks/WebhookDeliveryAttemptsTable.tsx::Event type` (line 64)
- `web/src/components/webhooks/WebhookDeliveryAttemptsTable.tsx::Status` (line 61)
- `web/src/components/webhooks/WebhookDeliveryAttemptsTable.tsx::Timestamp` (line 63)
- `web/src/components/webhooks/WebhookSubscriptionDetailPanel.tsx::Close` (line 89)
- `web/src/components/webhooks/WebhookSubscriptionDetailPanel.tsx::Created` (line 115)
- `web/src/components/webhooks/WebhookSubscriptionDetailPanel.tsx::Event types` (line 112)
- `web/src/components/webhooks/WebhookSubscriptionDetailPanel.tsx::No delivery attempts recorded yet.` (line 166)
- `web/src/components/webhooks/WebhookSubscriptionDetailPanel.tsx::Recent delivery attempts` (line 123)
- `web/src/components/webhooks/WebhookSubscriptionDetailPanel.tsx::Recent delivery attempts for the selected subscription.` (line 74)
- … and 20 more literal(s) in the same screen

### `web/src/pages/admin/services/ServicesPage.tsx` — 29 literal(s) — route `/admin/services`

- `web/src/pages/admin/services/ServicesPage.tsx::Active definitions referencing` (line 395)
- `web/src/pages/admin/services/ServicesPage.tsx::All` (line 257)
- `web/src/pages/admin/services/ServicesPage.tsx::Auth method` (line 304, 459)
- `web/src/pages/admin/services/ServicesPage.tsx::Cancel` (line 336, 374, 403)
- `web/src/pages/admin/services/ServicesPage.tsx::Delete` (line 220)
- `web/src/pages/admin/services/ServicesPage.tsx::Edit scope` (line 205)
- `web/src/pages/admin/services/ServicesPage.tsx::Endpoint URL` (line 428)
- `web/src/pages/admin/services/ServicesPage.tsx::Failed to delete service. It may be referenced by active definitions.` (line 399)
- `web/src/pages/admin/services/ServicesPage.tsx::Failed to register service.` (line 332)
- `web/src/pages/admin/services/ServicesPage.tsx::Failed to update scope.` (line 370)
- … and 19 more literal(s) in the same screen

### `web/src/pages/dlq/DlqItemsPage.tsx` — 29 literal(s)

- `web/src/pages/dlq/DlqPage.tsx::All sources` (line 368)
- `web/src/pages/dlq/DlqPage.tsx::All statuses` (line 356)
- `web/src/pages/dlq/DlqPage.tsx::Apply` (line 374)
- `web/src/pages/dlq/DlqPage.tsx::Cancel` (line 516)
- `web/src/pages/dlq/DlqPage.tsx::Close` (line 415)
- `web/src/pages/dlq/DlqPage.tsx::Context JSON` (line 462, 458)
- `web/src/pages/dlq/DlqPage.tsx::Dead-Letter Queue` (line 338)
- `web/src/pages/dlq/DlqPage.tsx::Details` (line 299)
- `web/src/pages/dlq/DlqPage.tsx::Discard` (line 319, 524)
- `web/src/pages/dlq/DlqPage.tsx::Discard DLQ item` (line 487)
- … and 19 more literal(s) in the same screen

### `web/src/pages/admin/modules/ProcessModulesPage.tsx` — 23 literal(s)

- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Allow another tenant to resolve module` (line 187)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Cancel` (line 198, 254)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Compatibility Warning` (line 34)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Created` (line 116)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Details` (line 346)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Exportable` (line 104)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Grant Module Visibility` (line 185)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Grant Visibility` (line 125)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::Interface Schema` (line 106)
- `web/src/pages/admin/modules/ProcessModulesPage.tsx::No modules found. Register a module from a process definition.` (line 383)
- … and 13 more literal(s) in the same screen

### `web/src/components/canvas/PropertyPanel.tsx` — 21 literal(s) (a shared component of 2 pages)

- `web/src/components/canvas/PropertyPanel.tsx::Assignee Ref` (line 363)
- `web/src/components/canvas/PropertyPanel.tsx::Assignee Type` (line 348)
- `web/src/components/canvas/PropertyPanel.tsx::Assignee reference` (line 369)
- `web/src/components/canvas/PropertyPanel.tsx::Bound Service` (line 424)
- `web/src/components/canvas/PropertyPanel.tsx::Close panel` (line 88)
- `web/src/components/canvas/PropertyPanel.tsx::Connection` (line 592)
- `web/src/components/canvas/PropertyPanel.tsx::Delete Edge` (line 620)
- `web/src/components/canvas/PropertyPanel.tsx::Form Schema` (line 373)
- `web/src/components/canvas/PropertyPanel.tsx::Group` (line 359)
- `web/src/components/canvas/PropertyPanel.tsx::Interface (inputs/outputs contract)` (line 481)
- … and 11 more literal(s) in the same screen

### `web/src/pages/admin/onboarding/OnboardingResultPage.tsx` — 19 literal(s) — route `/admin/onboarding/:onboardingId/result`

- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Administrator` (line 314, 315)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Back to Admin` (line 442)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Bind an identity realm` (line 375)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Bind realm` (line 374, 407)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Could not restore onboarding state` (line 123)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Details you entered that were not used:` (line 338)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Fields not used by the server` (line 361)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Grant ID:` (line 332)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Hostname` (line 283)
- `web/src/pages/admin/onboarding/OnboardingResultPage.tsx::Ignored fields` (line 360)
- … and 9 more literal(s) in the same screen

### `web/src/pages/definitions/DefinitionEditorPage.tsx` — 19 literal(s) — route `/definitions/new`

- `web/src/components/definitions/DraftBanner.tsx::Discard draft` (line 81)
- `web/src/components/definitions/DraftBanner.tsx::Re-apply draft` (line 65)
- `web/src/components/definitions/DraftBanner.tsx::Unsaved local draft` (line 25)
- `web/src/components/definitions/DraftBanner.tsx::You have an unsaved local draft` (line 41)
- `web/src/components/ui/ConfirmPromoteModal.tsx::Cancel` (line 75)
- `web/src/components/ui/ConfirmPromoteModal.tsx::Promote to Production` (line 46)
- `web/src/pages/definitions/DefinitionEditorPage.tsx::Auto-arrange nodes using Dagre layout` (line 887)
- `web/src/pages/definitions/DefinitionEditorPage.tsx::Definition name` (line 1090)
- `web/src/pages/definitions/DefinitionEditorPage.tsx::Definition saved.` (line 1033)
- `web/src/pages/definitions/DefinitionEditorPage.tsx::Description` (line 1107)
- … and 9 more literal(s) in the same screen

### `web/src/pages/definitions/PromotionReviewPage.tsx` — 16 literal(s) — route `/definitions/:id/promotions/:reviewId`

- `web/src/components/promotions/NonSkippableApprovalGate.tsx::Artifact Assertions` (line 389)
- `web/src/components/promotions/NonSkippableApprovalGate.tsx::No assertions available.` (line 398)
- `web/src/components/promotions/NonSkippableApprovalGate.tsx::Non-skippable gate` (line 494)
- `web/src/components/promotions/NonSkippableApprovalGate.tsx::The most recent rehearsal was run against an earlier version of this plan. Re-run assertions against the current plan before applying.` (line 191)
- `web/src/components/promotions/PlanDigestView.tsx::Canonical Plan JSON` (line 118)
- `web/src/components/promotions/PromotionReviewStateMachine.tsx::Approved At` (line 211)
- `web/src/components/promotions/PromotionReviewStateMachine.tsx::Approved By` (line 204)
- `web/src/components/promotions/PromotionReviewStateMachine.tsx::Created At` (line 232)
- `web/src/components/promotions/PromotionReviewStateMachine.tsx::Current Status` (line 94)
- `web/src/components/promotions/PromotionReviewStateMachine.tsx::Plan Digest` (line 239)
- … and 6 more literal(s) in the same screen

### `web/src/components/ui/ConflictResolver.tsx` — 14 literal(s) (a shared component of 110 pages)

- `web/src/components/ui/ConflictResolver.tsx::Cancel` (line 325)
- `web/src/components/ui/ConflictResolver.tsx::Choose how to resolve the conflict:` (line 158)
- `web/src/components/ui/ConflictResolver.tsx::Discard` (line 353)
- `web/src/components/ui/ConflictResolver.tsx::Discard mine` (line 229)
- `web/src/components/ui/ConflictResolver.tsx::Discard your local changes?` (line 351)
- `web/src/components/ui/ConflictResolver.tsx::Field` (line 287)
- `web/src/components/ui/ConflictResolver.tsx::Local (draft)` (line 305)
- `web/src/components/ui/ConflictResolver.tsx::Merge manually` (line 198, 275)
- `web/src/components/ui/ConflictResolver.tsx::Refetch latest` (line 176)
- `web/src/components/ui/ConflictResolver.tsx::Save merged` (line 341)
- … and 4 more literal(s) in the same screen

### `web/src/pages/admin/GroupsPage.tsx` — 14 literal(s) — route `/admin/groups`

- `web/src/pages/admin/GroupsPage.tsx::Cancel` (line 339, 495)
- `web/src/pages/admin/GroupsPage.tsx::Close` (line 373)
- `web/src/pages/admin/GroupsPage.tsx::Create group` (line 326)
- `web/src/pages/admin/GroupsPage.tsx::Current members` (line 453)
- `web/src/pages/admin/GroupsPage.tsx::Delete` (line 295)
- `web/src/pages/admin/GroupsPage.tsx::Delete group` (line 490, 501)
- `web/src/pages/admin/GroupsPage.tsx::Delete group?` (line 492)
- `web/src/pages/admin/GroupsPage.tsx::Groups` (line 307)
- `web/src/pages/admin/GroupsPage.tsx::Manage group members` (line 359)
- `web/src/pages/admin/GroupsPage.tsx::Manage members` (line 288, 363)
- … and 4 more literal(s) in the same screen

### `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx` — 13 literal(s) — route `/admin/platform-migrations`

- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Attribute` (line 121)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Column PG type` (line 135)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Company` (line 245)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Completed at` (line 247)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Entity type` (line 107)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Generated-as expression (optional)` (line 163)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Outcome` (line 246)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Platform Migrations` (line 342)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::Reason` (line 248)
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx::References entity (optional)` (line 149)
- … and 3 more literal(s) in the same screen

### `web/src/pages/definitions/DefinitionRollbackPage.tsx` — 13 literal(s) — route `/definitions/:id/rollback`

- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Cancel` (line 287)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Choose from the list instead` (line 200)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Confirm rollback` (line 297)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Continue` (line 231)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Current active version:` (line 150)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Event id:` (line 333)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::No rollbacks performed in this session yet.` (line 318)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Reason` (line 209)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Recent rollback` (line 315)
- `web/src/pages/definitions/DefinitionRollbackPage.tsx::Restored version:` (line 329)
- … and 3 more literal(s) in the same screen

### `web/src/pages/instances/AttachmentViewerPage.tsx` — 11 literal(s) — route `/instances/:id/attachments/:attachmentId`

- `web/src/pages/instances/AttachmentViewerPage.tsx::Loading document...` (line 127)
- `web/src/pages/instances/attachments/AttachmentErrorScreen.tsx::Something went wrong` (line 13)
- `web/src/pages/instances/attachments/AttachmentErrorScreen.tsx::Something went wrong loading this document. Try again later.` (line 15)
- `web/src/pages/instances/attachments/AttachmentLinkExpiredScreen.tsx::Link expired` (line 23)
- `web/src/pages/instances/attachments/AttachmentLinkExpiredScreen.tsx::Request new link` (line 35)
- `web/src/pages/instances/attachments/AttachmentLinkExpiredScreen.tsx::This link has expired. Request a new link to view this document.` (line 25)
- `web/src/pages/instances/attachments/AttachmentNotFoundScreen.tsx::Document not found.` (line 22)
- `web/src/pages/instances/attachments/AttachmentNotFoundScreen.tsx::This document does not exist or you do not have access to it.` (line 24)
- `web/src/pages/instances/attachments/AttachmentSuccessView.tsx::Attachment` (line 38)
- `web/src/pages/instances/attachments/AttachmentSuccessView.tsx::Download attachment` (line 59)
- … and 1 more literal(s) in the same screen

### `web/src/pages/admin/PrintTemplatesPage.tsx` — 9 literal(s) — route `/admin/print-templates`

- `web/src/components/admin/PrintLayoutEditor.tsx::Layout (JSON)` (line 80)
- `web/src/components/admin/PrintLayoutEditor.tsx::Layout JSON` (line 83)
- `web/src/components/admin/PrintLayoutEditor.tsx::Save as new draft` (line 101)
- `web/src/components/admin/PrintLayoutEditor.tsx::Type key is required` (line 64)
- `web/src/components/admin/PrintLayoutPreview.tsx::Layout cannot be previewed: expected an object with a blocks list` (line 102)
- `web/src/pages/admin/PrintTemplatesPage.tsx::Activate` (line 173)
- `web/src/pages/admin/PrintTemplatesPage.tsx::All` (line 117)
- `web/src/pages/admin/PrintTemplatesPage.tsx::Cancel` (line 198)
- `web/src/pages/admin/PrintTemplatesPage.tsx::Retire` (line 178)

### `web/src/pages/admin/tenants/EditTenantPage.tsx` — 9 literal(s) — route `/admin/tenants/:slug/edit`

- `web/src/pages/admin/tenants/EditTenantPage.tsx::Cancel` (line 357)
- `web/src/pages/admin/tenants/EditTenantPage.tsx::Display name` (line 296)
- `web/src/pages/admin/tenants/EditTenantPage.tsx::Edit Tenant` (line 203)
- `web/src/pages/admin/tenants/EditTenantPage.tsx::Hostname` (line 308)
- `web/src/pages/admin/tenants/EditTenantPage.tsx::Invalid tenant slug.` (line 146)
- `web/src/pages/admin/tenants/EditTenantPage.tsx::Redirect URIs` (line 321)
- `web/src/pages/admin/tenants/EditTenantPage.tsx::Remove` (line 334)
- `web/src/pages/admin/tenants/EditTenantPage.tsx::Slug` (line 250)
- `web/src/pages/admin/tenants/EditTenantPage.tsx::Status` (line 255)

### `web/src/components/promotions/ConflictRejectionAlert.tsx` — 8 literal(s) (no page imports it)

- `web/src/components/promotions/ConflictRejectionAlert.tsx::Process Key` (line 68)
- `web/src/components/promotions/ConflictRejectionAlert.tsx::Promotion Conflict Detected` (line 54)
- `web/src/components/promotions/ConflictRejectionAlert.tsx::Resolve the conflict by promoting from the target tenant's current version, then retry.` (line 118)
- `web/src/components/promotions/ConflictRejectionAlert.tsx::Source Change` (line 93)
- `web/src/components/promotions/ConflictRejectionAlert.tsx::Target Change` (line 108)
- `web/src/components/promotions/ConflictRejectionAlert.tsx::Target Def ID` (line 70)
- `web/src/components/promotions/ConflictRejectionAlert.tsx::Target Version` (line 69)
- `web/src/components/promotions/ConflictRejectionAlert.tsx::The target tenant has` (line 61)

### `web/src/pages/admin/event-retention/EventRetentionPage.tsx` — 8 literal(s) — route `/admin/event-retention`

- `web/src/pages/admin/event-retention/EventRetentionPage.tsx::Event Retention` (line 219)
- `web/src/pages/admin/event-retention/EventRetentionPage.tsx::Outcome` (line 140)
- `web/src/pages/admin/event-retention/EventRetentionPage.tsx::Protected rows` (line 142)
- `web/src/pages/admin/event-retention/EventRetentionPage.tsx::Reason` (line 143)
- `web/src/pages/admin/event-retention/EventRetentionPage.tsx::Retention summary` (line 34)
- `web/src/pages/admin/event-retention/EventRetentionPage.tsx::Retire oldest eligible month` (line 72)
- `web/src/pages/admin/event-retention/EventRetentionPage.tsx::Retired partition` (line 141)
- `web/src/pages/admin/event-retention/EventRetentionPage.tsx::Tenant` (line 139)

### `web/src/pages/admin/onboarding/RegisterTenantRoute.tsx` — 8 literal(s) — route `/admin/onboarding/new`

- `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::Admin Email (optional)` (line 312)
- `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::Display Name` (line 289)
- `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::Hostname` (line 335)
- `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::Identity Realm ID (optional)` (line 348)
- `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::Register Tenant` (line 254)
- `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::Slug` (line 276)
- `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::The administrator e-mail is optional. The tenant cannot be logged into until a realm is
          bound.` (line 306)
- `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::The realm and the first administrator of this tenant are created by the process; its progress and step log are shown after you register.` (line 380)

### `web/src/pages/VerifyCertificatePage.tsx` — 7 literal(s) — route `//verify/:handle`

- `web/src/pages/VerifyCertificatePage.tsx::Candidate` (line 86)
- `web/src/pages/VerifyCertificatePage.tsx::Certificate not valid` (line 73)
- `web/src/pages/VerifyCertificatePage.tsx::Certificate valid` (line 84)
- `web/src/pages/VerifyCertificatePage.tsx::Exam` (line 88)
- `web/src/pages/VerifyCertificatePage.tsx::Issued on` (line 92)
- `web/src/pages/VerifyCertificatePage.tsx::Score` (line 90)
- `web/src/pages/VerifyCertificatePage.tsx::This certificate could not be verified.` (line 74)

### `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx` — 7 literal(s)

- `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx::Finish or cancel the work and try again.` (line 35)
- `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx::No installed modules.` (line 227)
- `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx::Other installed modules depend on this one:` (line 42)
- `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx::Rationale (required)` (line 214, 272)
- `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx::Reactivate` (line 265, 289)
- `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx::This module still has running work and cannot be uninstalled.` (line 32)
- `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx::Uninstalled modules are not listed. Type the module id to reactivate it.` (line 266)

### `web/src/pages/dashboard/PlatformDashboardPage.tsx` — 7 literal(s) — route `/platform-dashboard`

- `web/src/pages/dashboard/PlatformDashboardPage.tsx::Health` (line 80)
- `web/src/pages/dashboard/PlatformDashboardPage.tsx::Metrics` (line 81)
- `web/src/pages/dashboard/PlatformDashboardPage.tsx::Platform Admin Links` (line 75)
- `web/src/pages/dashboard/PlatformDashboardPage.tsx::Platform Overview` (line 49)
- `web/src/pages/dashboard/PlatformDashboardPage.tsx::Services` (line 79)
- `web/src/pages/dashboard/PlatformDashboardPage.tsx::Tenants` (line 66, 78)
- `web/src/pages/dashboard/PlatformDashboardPage.tsx::Users` (line 82)

### `web/src/pages/entities/EntityListBrowserPage.tsx` — 7 literal(s) — route `/entities/:entityType`

- `web/src/pages/entities/EntityListBrowserPage.tsx::Ascending` (line 474)
- `web/src/pages/entities/EntityListBrowserPage.tsx::Browse: ${safeEntityType}` (line 408)
- `web/src/pages/entities/EntityListBrowserPage.tsx::Descending` (line 475)
- `web/src/pages/entities/EntityListBrowserPage.tsx::Filters` (line 431)
- `web/src/pages/entities/EntityListBrowserPage.tsx::No records found.` (line 553)
- `web/src/pages/entities/EntityListBrowserPage.tsx::Page size` (line 488)
- `web/src/pages/entities/EntityListBrowserPage.tsx::Sort by` (line 448)

### `web/src/pages/promotions/PromotionReviewListPage.tsx` — 7 literal(s) — route `/promotions`

- `web/src/pages/promotions/PromotionReviewListPage.tsx::All statuses` (line 93)
- `web/src/pages/promotions/PromotionReviewListPage.tsx::Definition` (line 128)
- `web/src/pages/promotions/PromotionReviewListPage.tsx::No promotion reviews found.` (line 121)
- `web/src/pages/promotions/PromotionReviewListPage.tsx::Promotion Reviews` (line 80)
- `web/src/pages/promotions/PromotionReviewListPage.tsx::Requested At` (line 130)
- `web/src/pages/promotions/PromotionReviewListPage.tsx::Requested By` (line 129)
- `web/src/pages/promotions/PromotionReviewListPage.tsx::Status` (line 127)

### `web/src/components/layout/ErrorBoundary.tsx` — 6 literal(s) (no page imports it)

- `web/src/components/layout/ErrorBoundary.tsx::An unexpected error occurred in this view.` (line 94)
- `web/src/components/layout/ErrorBoundary.tsx::Error details` (line 104)
- `web/src/components/layout/ErrorBoundary.tsx::Go to dashboard` (line 154)
- `web/src/components/layout/ErrorBoundary.tsx::Something went wrong` (line 89)
- `web/src/components/layout/ErrorBoundary.tsx::Try again` (line 137)
- `web/src/components/layout/ErrorBoundary.tsx::Your session and other tabs are not affected.` (line 96)

### `web/src/pages/solution-packs/SolutionPackUpdateLauncherPage.tsx` — 6 literal(s) — route `/solution-packs`

- `web/src/pages/solution-packs/SolutionPackUpdateLauncherPage.tsx::Offered pack document` (line 164)
- `web/src/pages/solution-packs/SolutionPackUpdateLauncherPage.tsx::Pack id` (line 145)
- `web/src/pages/solution-packs/SolutionPackUpdateLauncherPage.tsx::Review update` (line 188)
- `web/src/pages/solution-packs/SolutionPackUpdateLauncherPage.tsx::Solution pack update` (line 141)
- `web/src/pages/solution-packs/SolutionPackUpdateReviewPage.tsx::Review pack update` (line 105, 181)
- `web/src/pages/solution-packs/SolutionPackUpdateReviewPage.tsx::Start a new review from the pack list.` (line 107)

### `web/src/pages/admin/onboarding/OnboardingProgressPage.tsx` — 5 literal(s) — route `/admin/onboarding/:onboardingId/progress`

- `web/src/pages/admin/onboarding/OnboardingProgressPage.tsx::Onboarding ID:` (line 135)
- `web/src/pages/admin/onboarding/OnboardingProgressPage.tsx::Onboarding in Progress` (line 120)
- `web/src/pages/admin/onboarding/OnboardingProgressPage.tsx::Onboarding in progress` (line 126)
- `web/src/pages/admin/onboarding/OnboardingProgressPage.tsx::Retry` (line 157)
- `web/src/pages/admin/onboarding/OnboardingProgressPage.tsx::Unable to check onboarding status. The service may be temporarily unavailable.` (line 154)

### `web/src/components/canvas/ConditionDialog.tsx` — 4 literal(s) (a shared component of 2 pages)

- `web/src/components/canvas/ConditionDialog.tsx::Cancel` (line 172)
- `web/src/components/canvas/ConditionDialog.tsx::Confirm` (line 191)
- `web/src/components/canvas/ConditionDialog.tsx::Default edge (no condition)` (line 153)
- `web/src/components/canvas/ConditionDialog.tsx::Edge Condition` (line 94)

### `web/src/components/solution-packs/UpdateReviewGroupList.tsx` — 4 literal(s) (a shared component of 2 pages)

- `web/src/components/solution-packs/UpdateReviewGroupList.tsx::Keep ours` (line 142)
- `web/src/components/solution-packs/UpdateReviewGroupList.tsx::Kept-as-is decisions` (line 309)
- `web/src/components/solution-packs/UpdateReviewGroupList.tsx::None in this session.` (line 311)
- `web/src/components/solution-packs/UpdateReviewGroupList.tsx::Take theirs` (line 153)

### `web/src/components/ui/JsonDiffView.tsx` — 4 literal(s) (a shared component of 110 pages)

- `web/src/components/ui/JsonDiffView.tsx::After` (line 32)
- `web/src/components/ui/JsonDiffView.tsx::Before` (line 31)
- `web/src/components/ui/JsonDiffView.tsx::Field` (line 30)
- `web/src/components/ui/JsonDiffView.tsx::No structured field changes for this entry.` (line 22)

### `web/src/pages/admin/AppearanceSettingsPage.tsx` — 4 literal(s) — route `/admin/appearance`

- `web/src/pages/admin/AppearanceSettingsPage.tsx::Appearance` (line 120)
- `web/src/pages/admin/AppearanceSettingsPage.tsx::Appearance settings saved. The new colour is applied on this screen.` (line 136)
- `web/src/pages/admin/AppearanceSettingsPage.tsx::Currently applied colour` (line 171)
- `web/src/pages/admin/AppearanceSettingsPage.tsx::Primary brand colour` (line 160)

### `web/src/pages/admin/UserDetailPage.tsx` — 4 literal(s) — route `/admin/users/:userId`

- `web/src/components/admin/users/DeactivateUserDialog.tsx::Cancel` (line 34)
- `web/src/components/admin/users/DeactivateUserDialog.tsx::Deactivate user` (line 20, 22)
- `web/src/components/admin/users/DeactivateUserDialog.tsx::Deactivating` (line 24)
- `web/src/components/admin/users/DeactivateUserDialog.tsx::Reason (optional)` (line 29)

### `web/src/pages/admin/HealthDashboardPage.tsx` — 3 literal(s) — route `/admin/health`

- `web/src/pages/admin/HealthDashboardPage.tsx::Backend liveness (GET /health)` (line 261)
- `web/src/pages/admin/HealthDashboardPage.tsx::Health` (line 239)
- `web/src/pages/admin/HealthDashboardPage.tsx::Refresh now` (line 248)

### `web/src/components/forms/DynamicFormRenderer.tsx` — 2 literal(s) (no page imports it)

- `web/src/components/forms/DynamicFormRenderer.tsx::Complete Task` (line 33)
- `web/src/components/forms/DynamicFormRenderer.tsx::Unable to render form schema` (line 111)

### `web/src/components/ui/QueryStateBoundary.tsx` — 2 literal(s) (a shared component of 110 pages)

- `web/src/components/ui/QueryStateBoundary.tsx::Refresh` (line 91)
- `web/src/components/ui/QueryStateBoundary.tsx::This record has been updated by another user. Refresh to see the latest version.` (line 84)

### `web/src/pages/NotFoundPage.tsx` — 2 literal(s) — route `/*`

- `web/src/pages/NotFoundPage.tsx::Page not found` (line 7)
- `web/src/pages/NotFoundPage.tsx::The page you requested does not exist or requires a module that is not installed.` (line 8)

### `web/src/components/canvas/NodePalette.tsx` — 1 literal(s) (a shared component of 2 pages)

- `web/src/components/canvas/NodePalette.tsx::Node Palette` (line 64)

### `web/src/components/canvas/nodes/HumanTaskNode.tsx` — 1 literal(s) (a shared component of 2 pages)

- `web/src/components/canvas/nodes/HumanTaskNode.tsx::Human Task` (line 72)

### `web/src/components/entities/EntityFilterBuilder.tsx` — 1 literal(s) (a shared component of 2 pages)

- `web/src/components/entities/EntityFilterBuilder.tsx::Add filter` (line 195)

### `web/src/components/forms/FieldFactory.tsx` — 1 literal(s) (a shared component of 20 pages)

- `web/src/components/forms/FieldFactory.tsx::Select option` (line 246)

### `web/src/components/forms/widgets/richTextLite.tsx` — 1 literal(s) (no page imports it)

- `web/src/components/forms/widgets/richTextLite.tsx::Formatting` (line 113)

### `web/src/components/help/HelpPanel.tsx` — 1 literal(s) (a shared component of 16 pages)

- `web/src/components/help/HelpPanel.tsx::Close help` (line 98)

### `web/src/components/help/HelpTrigger.tsx` — 1 literal(s) (a shared component of 16 pages)

- `web/src/components/help/HelpTrigger.tsx::Help` (line 42)

### `web/src/components/help/StalenessBadge.tsx` — 1 literal(s) (a shared component of 16 pages)

- `web/src/components/help/StalenessBadge.tsx::This help content may be outdated` (line 41)

### `web/src/components/layout/AppShell.tsx` — 1 literal(s) (no page imports it)

- `web/src/components/layout/AppShell.tsx::Skip to main content` (line 281)

### `web/src/components/solution-packs/UpdateApplyGate.tsx` — 1 literal(s) (a shared component of 2 pages)

- `web/src/components/solution-packs/UpdateApplyGate.tsx::Apply update` (line 73)

### `web/src/components/ui/JsonEditor.tsx` — 1 literal(s) (a shared component of 5 pages)

- `web/src/components/ui/JsonEditor.tsx::Invalid JSON` (line 86)

### `web/src/pages/OidcCallbackPage.tsx` — 1 literal(s) — route `//auth/callback`

- `web/src/pages/OidcCallbackPage.tsx::Completing sign-in...` (line 114)

### `web/src/pages/admin/MetricsPage.tsx` — 1 literal(s) — route `/admin/metrics`

- `web/src/pages/admin/MetricsPage.tsx::No samples for this metric family.` (line 118)

## Outside the scope of the task

The task names `web/src/pages` and `web/src/components`. These files hold English literals as
well, and are listed here so that nothing is lost:

- `web/src/auth/access/RequirePermission.tsx::Could not load your permissions.` (line 38)
- `web/src/auth/access/RequirePermission.tsx::Retry` (line 39)

## Same by nature (a name or an abbreviation, not a gap)

| Catalogue | Key | Value |
|---|---|---|
| `web/src/components/layout/reportProblemMessages.ts` | `imagesCount` | `{n} / 3` |
| `web/src/components/record-codes/recordCodesMessages.ts` | `kind.epc` | `RFID (EPC)` |
| `web/src/components/record-codes/recordCodesMessages.ts` | `kind.tid` | `RFID (TID)` |
| `web/src/i18n/auditMessages.ts` | `audit.col.ip` | `IP` |
| `web/src/i18n/loginMessages.ts` | `login.email.placeholder` | `name@example.com` |
| `web/src/lib/references/referenceMessages.ts` | `loading` | `…` |
| `web/src/modules/assets/assetsMessages.ts` | `assets.common.dash` | `—` |
| `web/src/modules/assets/cardActionsMessages.ts` | `assets.cardActions.select.blocked` | `{number}: {reason}` |
| `web/src/modules/catalog_items/catalogItemsMessages.ts` | `catalog_items.common.dash` | `-` |
| `web/src/modules/codes/codesMessages.ts` | `codes.common.dash` | `-` |
| `web/src/modules/codes/codesMessages.ts` | `codes.kind.epc` | `EPC` |
| `web/src/modules/codes/codesMessages.ts` | `codes.kind.tid` | `TID` |
| `web/src/modules/hr/hrCalendarMessages.ts` | `hr.calendar.changed.none` | `—` |
| `web/src/modules/hr/hrMessages.ts` | `hr.employees.eyebrow` | `HR` |
| `web/src/modules/hr/hrMessages.ts` | `hr.orders.series.k` | `К` |
| `web/src/modules/hr/hrMessages.ts` | `hr.orders.series.ls` | `Л/С` |
| `web/src/modules/hr/hrMessages.ts` | `hr.orders.series.p` | `П` |
| `web/src/modules/hr/hrMessages.ts` | `hr.registers.eyebrow` | `HR` |
| `web/src/modules/hr/hrMessages.ts` | `hr.series.letters.k` | `К` |
| `web/src/modules/hr/hrMessages.ts` | `hr.series.letters.ls` | `Л/С` |
| `web/src/modules/hr/hrMessages.ts` | `hr.series.letters.p` | `П` |
| `web/src/modules/hr/hrMessages.ts` | `hr.timesheet.history.line` | `{at} · {actor}` |
| `web/src/modules/locations/locationsMessages.ts` | `locations.common.dash` | `-` |
| `web/src/modules/org/orgMessages.ts` | `org.common.dash` | `-` |
| `web/src/modules/procurement/procurementMessages.ts` | `procurement.dash` | `-` |
| `web/src/modules/stock/conclusions/conclusionMessages.ts` | `docs.kind.pdf` | `PDF` |
| `web/src/modules/stock/forms/officialFormMessages.ts` | `stock.form.fmt.docx` | `.docx` |
| `web/src/modules/stock/forms/officialFormMessages.ts` | `stock.form.fmt.pdf` | `PDF` |
| `web/src/modules/stock/stockMessages.ts` | `stock.common.dash` | `-` |
| `web/src/modules/stock/stockMessages.ts` | `stock.journal.more` | `+{n}` |
| `web/src/modules/stock/workbook/workbookMessages.ts` | `stock.wb.fileAccept` | `.xlsx` |
| `web/src/pages/admin/approval-routes/approvalRoutesMessages.ts` | `approvalRoutes.change.by` | `{name}, {when}` |
| `web/src/pages/admin/approval-rules/approvalRulesMessages.ts` | `approvalRules.change.by` | `{name}, {when}` |
| `web/src/pages/admin/groupsMessages.ts` | `noRoles` | `—` |
| `web/src/pages/admin/ledger-settings/ledgerSettingsMessages.ts` | `ledgerSettings.change.by` | `{name}, {when}` |
| `web/src/pages/admin/official-forms/officialFormsMessages.ts` | `officialForms.dialog.subtitle` | `{form}, {lang}, v{n}` |
| `web/src/pages/admin/official-forms/officialFormsMessages.ts` | `officialForms.refusal.at` | `({place})` |

## The screens that are already queued

| Task | Screen | Class A | Class B |
|---|---|---|---|
| T-5107 (Groups) | `web/src/pages/admin/GroupsPage.tsx` | 1 | 14 |
| T-5109 (Print templates) | `web/src/pages/admin/PrintTemplatesPage.tsx` | 0 | 9 |
| T-5108 (Webhooks) | `web/src/pages/dlq/WebhooksPage.tsx` | 0 | 30 |

## The screens on the shared glossary

The shared glossary (`web/src/i18n/glossary.ts`) holds the words the pager, the common buttons
and the status badge use; a screen that takes its words from there has no English of its own in
those places. 17 of the 67 screens with a finding take their words from the glossary:

- `web/src/components/layout/AppShell.tsx`
- `web/src/modules/catalog_items/items/ItemsPage.tsx (+16 more page(s))`
- `web/src/modules/stock/conclusions/ConclusionsPage.tsx (+25 more page(s))`
- `web/src/pages/admin/AuditLogPage.tsx`
- `web/src/pages/admin/GroupsPage.tsx`
- `web/src/pages/admin/event-retention/EventRetentionPage.tsx`
- `web/src/pages/admin/modules/ProcessModulesPage.tsx`
- `web/src/pages/admin/official-forms/OfficialFormTemplatesPage.tsx (+1 more page(s))`
- `web/src/pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx`
- `web/src/pages/dashboard/TenantDashboardPage.tsx`
- `web/src/pages/definitions/DefinitionEditorPage.tsx`
- `web/src/pages/definitions/DefinitionRollbackPage.tsx`
- `web/src/pages/dlq/DlqItemsPage.tsx`
- `web/src/pages/dlq/WebhooksPage.tsx`
- `web/src/pages/entities/EntityListBrowserPage.tsx`
- `web/src/pages/instances/InstanceDetailPage.tsx`
- `web/src/pages/promotions/PromotionReviewListPage.tsx`

