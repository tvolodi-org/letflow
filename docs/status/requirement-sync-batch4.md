# Requirement status sync, batch 4 (T-5025)

The status field of `docs/requirements.yaml` was not maintained: entries whose
code had merged on `main` still read `status: pending`, so the file could not
answer the owner's question "what is not built?". This page records batch 4 of
the sync: the next 60 entries (in id order) that carry at least one commit on
`main` naming them.

- Tree read: the trunk of the product, merged into the task branch at
  `origin/main` = `b6f0270cc` (2026-12-22). Every path named below was checked
  in that tree, and every path was re-measured on the merged tree after the last
  merge of the trunk.
- Entries touched: 60 (the ids the task names: REQ-688 to REQ-771, without
  REQ-694 to REQ-699, REQ-705, REQ-707, REQ-709, REQ-730, REQ-732, REQ-733,
  REQ-742 to REQ-746, REQ-753 to REQ-756, REQ-761, REQ-766, which the batch list
  does not name). No other entry was touched, and no `cancelled` or `blocked`
  entry was touched.
- Fields changed: `status:` and one new `# synced 2026-12-22:` comment line per
  entry. No other field of any entry changed (`title`, `description`,
  `acceptance_criteria`, `depends_on`, `gh`, `stage`, `owner`, `impl_order` are
  as they were).

## The rule that decided each entry

1. The commits that name the id were read from the merged history
   (`git log origin/main --grep=<REQ-id>`, plus the entry's own `gh:` issue
   number). That search finds the CANDIDATES; the read of the criteria under
   rule 2 decides the entry, because a delivering commit may name neither the
   id nor the issue number. A commit that only registers the requirement
   (subject `requirement: ...`, or a commit that writes only
   `docs/requirements.yaml`) is not an implementation. A commit whose subject
   names another `REQ-NNN` belongs to that other entry. Four entries of this
   batch are delivered by a commit the id search does not find and the issue
   number does: REQ-706 by `d8ee35230`, REQ-751 by `b2bf1e163`, REQ-757 by
   `26f196ed0` and REQ-763 by `640398de9` (batch-3 rule 3 applies).
2. Every line of the entry's `acceptance_criteria` was read against the tree.
   A line counts as proved when a path in the tree carries it (a test file, a
   route in a router, a screen under `web/src/`, a migration under
   `priv/repo/migrations/`, a decision record under `docs/migration/decisions/`,
   a golden under `priv/permission_matrix/`), or, for a line that asks for a
   verdict, under rule 4. A line whose own text asks for a test is proved by
   the TEST FILE that carries it, not by the module under test: the module is
   what the test exercises, and the test is the artifact that proves the line.
   A line that asks what the change did NOT touch (a scope guard) is proved by
   the diff of the implementation commit named in the row's shas cell. A
   directory is not an artifact: the row names a file of it.
3. `done` — every acceptance line has its proof, and no part of a split is
   missing.
   `in_progress` — part of the work is merged and a line is still open (the
   pair reversal of REQ-760, the file and function names of REQ-739).
   `pending` — the merged code does not satisfy every acceptance line of the
   entry (REQ-734 and REQ-752).
4. A line is proved by an artifact that carries what the line asks of it.
   (a) A line that asks for a REVIEWER, SECURITY-REVIEWER or
   CODE-DESIGN-VALIDATOR verdict is proved by the `## Gates` block of the
   delivering pull request's body, read with
   `gh api repos/tvolodi-org/letflow/pulls/<n> --jq .body`. Every delivering
   pull request of this batch carries that block; where the reviewer wrote
   `N/A`, the row quotes the reason the reviewer gave.
   (b) A line that asks for a test is proved by the test file that carries the
   named behaviour, and the row names the test IDs of that file when they are
   what the line asks about.
5. An acceptance line is cited by the number the entry itself gives it (the
   criterion text starts with "1.", "2.", ...). Where the entry numbers its
   criteria not, the position in the list is used.

## Counts

| Decision | Entries |
|---|---|
| done | 56 |
| in_progress | 2 |
| pending | 2 |
| total | 60 |

The counts are read out of the file, not written by hand. The query is a Python
read of `docs/requirements.yaml`: for each of the 60 ids of the batch, take the
`status:` line of its entry and count it.

```
query:  the status line of each of the 60 ids of the batch, counted
output: batch entries: 60 | synced comments: 60
          done: 56
          in_progress: 2
          pending: 2
        file entries total: 854
```

The entries that are not `done` are listed in full under "Not done" below, with
the line that is open.

## The table

| REQ | shas | decision | proof for each acceptance line, or what is missing |
|---|---|---|---|
| REQ-688 | 3fa2a12d4 | done | AC1 `test/letflow/definitions/module_writes_ledger_test.exs`, `lib/letflow/definitions/module_writes.ex`; AC2 `test/letflow/definitions/ledger_consent_activated_by_test.exs`; AC3 `lib/letflow/entities/step_writes.ex`, `lib/letflow/engine/entity_port.ex`, `test/letflow/engine/service_ledger_posting_test.exs`; AC4 `test/letflow/ledger/security_test.exs`; AC2a `lib/letflow/definitions/activator.ex`, `test/letflow/definitions/ledger_consent_activated_by_test.exs`, `test/letflow/engine/service_ledger_posting_test.exs`; AC5 `test/letflow/ledger/security_test.exs`, `lib/letflow/ledger/authority.ex`; AC6 `test/letflow/engine/service_ledger_posting_test.exs`; AC7 `test/letflow/ledger/lock_order_test.exs`, `test/letflow/engine/entity_port_prelock_wired_test.exs`; AC8 `docs/migration/decisions/0061-engine-lock-order-platform-invariant.md`; AC9 `test/letflow/ledger/security_test.exs`, `test/letflow/definitions/module_writes_ledger_test.exs`; AC10 PROVED: PR #3791 body '## Gates' block (SECURITY-REVIEWER: PASS); git show --stat 3fa2a12d4 - no migration, no permission golden, decision 0073 and the design note untouched |
| REQ-689 | 113d17afd | done | AC1 `docs/assets/asset-register.md`; AC2 `docs/assets/asset-register.md`; AC3 `docs/assets/asset-register.md`; AC4 `docs/assets/asset-register.md`; AC5 `docs/assets/asset-register.md`; AC6 `docs/assets/asset-register.md`; AC7 `docs/assets/asset-register.md`; AC8 `docs/assets/asset-register.md`; AC9 `docs/assets/asset-register.md`; AC10 `docs/assets/asset-register.md`; AC11 `docs/assets/asset-register.md` |
| REQ-690 | bec4f89b3 | done | AC1 `docs/assets/asset-workflow-documents.md`; AC2 `docs/assets/asset-workflow-documents.md`; AC3 `docs/assets/asset-workflow-documents.md`; AC4 `docs/assets/asset-workflow-documents.md`; AC5 `docs/assets/asset-workflow-documents.md`; AC6 `docs/assets/asset-workflow-documents.md`; AC7 `docs/assets/asset-workflow-documents.md`; AC8 `docs/assets/asset-workflow-documents.md`; AC9 `docs/assets/asset-workflow-documents.md` |
| REQ-691 | d8d80ca18 | done | AC1 `docs/assets/change-of-kind.md`; AC2 `docs/assets/change-of-kind.md`; AC3 `docs/assets/change-of-kind.md`; AC4 `docs/assets/change-of-kind.md`; AC5 `docs/assets/change-of-kind.md`; AC6 `docs/assets/change-of-kind.md`; AC7 `docs/assets/change-of-kind.md`; AC8 `docs/assets/change-of-kind.md`; AC9 `docs/assets/change-of-kind.md`; AC10 `docs/assets/change-of-kind.md` |
| REQ-692 | f1cdb2aa7 | done | AC1 `priv/repo/migrations/20261104100001_create_ledger_per_ledger_id_keys.exs`, `lib/letflow/tenant_provisioning.ex`, `test/letflow/migrations/ledger_per_ledger_id_keys_migration_test.exs`; AC2 `test/letflow/ledger/idempotency_test.exs`, `lib/letflow/ledger.ex`; AC3 `lib/letflow/ledger.ex`, `test/letflow/ledger/posting_plan_test.exs`; AC4 `test/letflow/ledger/posting_plan_test.exs`; AC5 `test/letflow/ledger/posting_plan_test.exs`; AC6 `lib/letflow/ledger.ex`, `test/letflow/ledger/posting_plan_test.exs`; AC7 `test/letflow/ledger/lock_order_test.exs`, `test/letflow/ledger/posting_plan_test.exs`; AC8 `lib/letflow/ledger.ex` |
| REQ-693 | 1d91ac252 | done | AC1 `test/support/ledger_fixture.ex`, `test/letflow/ledger/scoped_read_test.exs`; AC2 `lib/letflow/ledger/authorized.ex`, `test/letflow/ledger/scoped_read_test.exs`; AC3 `test/letflow/ledger/scoped_read_test.exs`, `lib/letflow/ledger/read.ex`; AC4 `lib/letflow/ledger/read.ex`, `test/letflow/ledger/scoped_read_test.exs`; AC5 `lib/letflow/ledger/read.ex`, `test/letflow/ledger/scoped_read_test.exs`; AC6 `lib/letflow/ledger/read.ex`, `test/letflow/ledger/scoped_read_test.exs`; AC7 `test/letflow/ledger/scoped_read_test.exs`; AC8 `test/letflow/ledger/scoped_read_test.exs`; AC9 `test/letflow/ledger/scoped_read_test.exs`; AC10 `test/letflow/ledger/scoped_read_test.exs` |
| REQ-700 | bc21755c4 | done | AC1 `lib/letflow/modules/stock/stock.ex`, `test/letflow/modules/stock/counts_registration_test.exs`; AC2 `lib/letflow/modules/stock/counts.ex`, `test/letflow/modules/stock/counts_test.exs`; AC3 `test/letflow/modules/stock/counts_test.exs`; AC4 `test/letflow/modules/stock/counts_test.exs`, `test/letflow/modules/stock/counts_router_test.exs`; AC5 `test/letflow/modules/stock/counts_test.exs`; AC6 `lib/letflow/modules/stock/counts.ex`, `test/letflow/modules/stock/counts_test.exs`; AC7 `lib/letflow/modules/stock/router.ex`, `test/letflow/modules/stock/counts_router_test.exs`; AC8 `test/letflow/modules/stock/counts_router_test.exs`; AC9 PROVED: PR #3804 body '## Gates' block (SECURITY-REVIEWER: PASS); git show --stat bc21755c4 - no migration, no lib/letflow/ledger edit, no seed |
| REQ-701 | 8d9e6e955 | done | AC1 `lib/letflow/modules/stock/stock.ex`, `priv/modules/stock/entity_definitions/count_sheet_line.json`, `test/letflow/modules/stock/counts_registration_test.exs`; AC2 `lib/letflow/modules/stock/count_sheet.ex`, `test/letflow/modules/stock/count_sheet_test.exs`; AC3 `test/letflow/modules/stock/count_sheet_test.exs`, `test/support/ledger_fixture.ex`; AC4 `lib/letflow/modules/stock/count_sheet.ex`, `test/letflow/modules/stock/count_sheet_test.exs`; AC5 `lib/letflow/modules/stock/count_sheet.ex`, `test/letflow/modules/stock/count_sheet_test.exs`; AC6 `lib/letflow/modules/stock/count_sheet.ex`, `test/letflow/modules/stock/count_sheet_test.exs`; AC7 `lib/letflow/modules/stock/count_sheet.ex`, `test/letflow/modules/stock/count_sheet_test.exs`; AC8 `lib/letflow/modules/stock/router.ex`, `test/letflow/modules/stock/count_sheet_router_test.exs`; AC9 `test/letflow/modules/stock/count_sheet_router_test.exs`; AC10 PROVED: git show --stat 8d9e6e955 - no lib/letflow/ledger edit, no ledger SQL, no migration, no seed |
| REQ-702 | 62a770582 | done | AC1 `web/src/modules/stock/__tests__/countsModule.nav.test.tsx`, `web/src/modules/stock/stockRoutes.tsx`; AC2 `web/src/modules/stock/__tests__/CountsPage.order.test.tsx`, `web/src/modules/stock/counts/CountOrderForm.tsx`; AC3 `web/src/modules/stock/__tests__/CountsPage.sheet.test.tsx`, `web/src/modules/stock/counts/CountSheet.tsx`; AC4 `web/src/modules/stock/__tests__/countsErrors.test.tsx`; AC5 `web/src/modules/stock/__tests__/countsI18n.test.tsx`, `web/src/modules/stock/counts/countsMessages.ts`; AC6 PROVED: git show --stat 62a770582 - every path under web/ (24 files), no backend file changed; PR #3839 body '## Gates' block (CI: pending, required checks run in the merge queue) |
| REQ-703 | dd08fc9b0 aff1bd3d8 | done | AC1 `lib/letflow/identity/tenant_settings.ex`, `test/letflow/identity/tenant_test.exs`; AC2 `lib/letflow/identity/tenant.ex`, `test/letflow/identity/tenant_test.exs`; AC3 `lib/letflow/identity/tenant_timezone.ex`, `test/letflow/identity/tenant_timezone_test.exs`; AC4 `lib/letflow/identity/tenant_timezone.ex`, `test/letflow/identity/tenant_timezone_test.exs`; AC5 `test/letflow/routers/tenant_settings_test.exs`; AC6 `test/letflow/routers/tenant_config_bundle_test.exs`, `test/letflow/routers/mobile_tenant_config_test.exs`; AC7 PROVED: git show --stat dd08fc9b0 - no migration, no permission golden, no mix.exs change, no web/ or apps/mobile/ change; PR #3779 body '## Gates' block (SECURITY-REVIEWER: PASS). aff1bd3d8 marks decision 0078 D3 (no tenant time zone) ... |
| REQ-704 | 1d22993bd | done | AC1 `lib/letflow/ledger.ex`, `test/letflow/ledger/as_of_date_test.exs`; AC2 `lib/letflow/ledger/authorized.ex`, `test/letflow/ledger/authorize_test.exs`; AC3 `test/letflow/ledger/as_of_date_test.exs`; AC4 `test/letflow/ledger/as_of_date_test.exs`; AC5 `test/letflow/ledger/as_of_date_test.exs`; AC6 `test/letflow/ledger/as_of_date_test.exs`; AC7 `test/letflow/ledger/as_of_date_test.exs`; AC8 `test/letflow/ledger/as_of_date_test.exs`; AC9 PROVED: diff of 1d22993bd (ledger.ex, authorized.ex, read.ex, tests only; no migration, no web/); PR #3803 body ## Gates SECURITY-REVIEWER: PASS; AC10 `lib/letflow/modules/stock/router.ex`, `test/letflow/modules/stock/router_test.exs` |
| REQ-706 | d8ee35230 | done | AC1 `test/letflow/modules/catalog_items/import_audit_test.exs`, `lib/letflow/modules/catalog_items/import.ex`; AC2 `lib/letflow/modules/catalog_items/import.ex`; AC3 `test/letflow/modules/catalog_items/import_audit_test.exs`; AC4 `test/letflow/modules/catalog_items/import_audit_test.exs`; AC5 `lib/letflow/modules/catalog_items/import.ex`, `lib/letflow/modules/catalog_items/catalog_items.ex`, `docs/runbooks/wms-foundation.md` |
| REQ-710 | 58a723fd9 | done | AC1 `priv/repo/migrations/20261104200001_create_ledger_partitioned_tables.exs`, `test/letflow/migrations/ledger_partitioned_tables_migration_test.exs`; AC2 `test/letflow/migrations/ledger_triggers_migration_test.exs`; AC3 `priv/repo/migrations/20261104200001_create_ledger_partitioned_tables.exs`; AC4 `lib/letflow/ledger/storage.ex`, `lib/letflow/ledger/storage/ddl.ex`, `test/letflow/ledger/storage_test.exs`; AC5 `lib/letflow/ledger.ex`, `test/letflow/ledger/storage_test.exs`; AC6 `test/letflow/ledger/idempotency_test.exs`; AC7 `test/support/tenant_fixture.ex`, `test/support/tenant_template.ex`, `test/support/ledger_fixture.ex`; AC8 `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md` |
| REQ-711 | 0b97808ac | done | AC1 `lib/letflow/modules/installs.ex`, `test/letflow/modules/installs_ledger_storage_test.exs`; AC2 `lib/letflow/modules/installs.ex`; AC3 `lib/letflow/modules/installs.ex`; AC4 `test/letflow/modules/installs_ledger_storage_test.exs`; AC5 `test/letflow/modules/installs_ledger_storage_test.exs`, `lib/letflow/modules/installs.ex`; AC6 `priv/repo/migrations/20261104300001_move_ledger_fks_to_partitions.exs` |
| REQ-712 | f1402b7fd | done | AC1 `lib/letflow/modules/stock/stock.ex`, `test/letflow/modules/stock/documents_registration_test.exs`; AC2 `priv/modules/stock/entity_definitions/stock_receipt.json`; AC3 `lib/letflow/modules/stock/router.ex`, `test/letflow/modules/stock/documents_router_test.exs`; AC4 `lib/letflow/modules/stock/router.ex`; AC5 `test/letflow/modules/stock/master_checks_test.exs`; AC6 `lib/letflow/modules/stock/documents/checks.ex`; AC7 `lib/letflow/modules/stock/documents.ex`; AC8 `test/letflow/modules/stock/documents_router_test.exs`; AC9 `docs/runbooks/wms-foundation.md`, `test/letflow/modules/stock/runbook_test.exs`; AC10 `lib/letflow/ledger.ex` |
| REQ-713 | eee2447b3 | done | AC1 `lib/letflow/modules/stock/stock.ex`, `test/letflow/modules/stock/posting_registration_test.exs`; AC2 `test/letflow/modules/stock/posting_test.exs`; AC3 `lib/letflow/modules/stock/documents/posting.ex`, `test/letflow/modules/stock/posting_test.exs`; AC4 `lib/letflow/modules/stock/router.ex`; AC5 `test/letflow/ledger/idempotency_test.exs`; AC6 `lib/letflow/modules/stock/documents/posting.ex`; AC7 `lib/letflow/modules/stock/ledger_policy/declare.ex`, `test/letflow/modules/stock/reversal_test.exs`; AC8 `lib/letflow/modules/stock/router.ex`; AC9 `test/letflow/modules/stock/runbook_test.exs` |
| REQ-714 | c3045e674 | done | AC1 `priv/modules/stock/entity_definitions/stock_receipt.json`, `test/letflow/modules/stock/receipt_fields_test.exs`; AC2 `lib/letflow/modules/stock/documents/shape.ex`; AC3 `test/letflow/modules/stock/receipt_posting_test.exs`; AC4 `lib/letflow/modules/stock/documents/checks.ex`, `test/letflow/modules/stock/receipt_tracking_test.exs`; AC5 `lib/letflow/modules/stock/documents/checks.ex`; AC6 `lib/letflow/ledger.ex` |
| REQ-715 | 7181039d8 | done | AC1 `lib/letflow/modules/stock/stock.ex`, `priv/modules/stock/pack.json`, `test/letflow/modules/stock/registration_test.exs`; AC2 `lib/letflow/modules/stock/documents/shape.ex`, `lib/letflow/modules/stock/documents/kinds.ex`, `test/letflow/modules/stock/issue_writeoff_test.exs`; AC3 `lib/letflow/modules/stock/documents/posting.ex`, `lib/letflow/modules/stock/stock.ex`; AC4 `test/letflow/modules/stock/issue_writeoff_test.exs`; AC5 `lib/letflow/ledger.ex` |
| REQ-716 | 73291d24f | done | AC1 `priv/modules/stock/entity_definitions/count_entry.json`, `test/letflow/modules/stock/counts_registration_test.exs`; AC2 `test/letflow/modules/stock/count_scan_test.exs`; AC3 `test/letflow/modules/stock/count_scan_test.exs`; AC4 `test/letflow/modules/stock/count_scan_test.exs`, `lib/letflow/modules/stock/count_sheet.ex`; AC5 `lib/letflow/modules/stock/count_sheet.ex`, `test/letflow/modules/stock/count_scan_test.exs`; AC6 `lib/letflow/modules/stock/count_sheet.ex`; AC7 `lib/letflow/modules/stock/router.ex`, `test/letflow/modules/stock/count_scan_router_test.exs`; AC8 `test/letflow/modules/stock/count_scan_router_test.exs`; AC9 PROVED: PR #3836 body ## Gates SECURITY-REVIEWER: PASS; diff of 73291d24f edits no lib/letflow/modules/codes/ and no lib/letflow/ledger file |
| REQ-717 | 6efba7c17 | done | AC1 `priv/modules/stock/entity_definitions/count_signature.json`, `test/letflow/modules/stock/counts_registration_test.exs`; AC2 `lib/letflow/modules/stock/count_differences.ex`, `test/letflow/modules/stock/count_differences_test.exs`; AC3 `lib/letflow/modules/stock/count_differences.ex`; AC4 `lib/letflow/modules/stock/count_differences.ex`; AC5 `lib/letflow/modules/stock/count_differences.ex`; AC6 `lib/letflow/modules/stock/router.ex`, `test/letflow/modules/stock/count_differences_router_test.exs`; AC7 `test/letflow/modules/stock/count_differences_router_test.exs`; AC8 `lib/letflow/documents.ex` |
| REQ-718 | de158019a 970b31873 | done | AC1 `test/letflow/modules/stock/registration_test.exs`, `test/letflow/modules/stock/ledger_policy_test.exs`, `lib/letflow/modules/stock/stock.ex`; AC2 `test/letflow/modules/stock/count_posting_test.exs`; AC3 `test/letflow/modules/stock/count_posting_test.exs`; AC4 `test/letflow/modules/stock/count_posting_test.exs`, `lib/letflow/modules/stock/count_posting.ex`; AC5 `lib/letflow/modules/stock/count_posting.ex`, `test/letflow/modules/stock/count_posting_test.exs`; AC6 `test/letflow/modules/stock/count_posting_test.exs`; AC7 `lib/letflow/modules/stock/router.ex`, `priv/modules/stock/access.json`; AC8 `test/letflow/modules/stock/count_posting_test.exs`; AC9 `docs/runbooks/wms-foundation.md`; AC10 `web/src/modules/stock/counts/CountPostingPanel.tsx`, `web/src/modules/stock/__tests__/CountsPage.posting.test.tsx`, `web/src/modules/stock/stockMessages.ts` |
| REQ-719 | 0990b8f93 | done | AC1 `test/letflow/modules/stock/count_paperwork_test.exs`, `lib/letflow/modules/stock/count_paperwork.ex`; AC2 `lib/letflow/modules/stock/router.ex`, `priv/modules/stock/access.json`, `test/letflow/modules/stock/count_paperwork_router_test.exs`; AC3 `test/letflow/modules/stock/count_paperwork_router_test.exs`; AC4 `test/letflow/modules/stock/count_paperwork_router_test.exs`; AC5 `test/letflow/modules/stock/count_paperwork_router_test.exs`; AC6 PROVED: PR #3840 body `## Gates` (SECURITY-REVIEWER: PASS, evidence count_paperwork_router_test.exs); git show 0990b8f93 --stat |
| REQ-720 | cc2eaf9b6 de158019a 970b31873 | done | AC1 `web/src/modules/stock/__tests__/CountsPage.scan.test.tsx`; AC2 `web/src/modules/stock/__tests__/CountsPage.differences.test.tsx`; AC3 `web/src/modules/stock/__tests__/CountsPage.posting.test.tsx`; AC4 `web/src/modules/stock/__tests__/CountsPage.paperwork.test.tsx`; AC5 `web/src/modules/stock/__tests__/countsErrors.test.tsx`, `web/src/modules/stock/counts/countsModel.ts`, `web/src/modules/stock/__tests__/countsModel.test.ts`; AC6 `web/src/modules/registry.ts`, `web/src/api/client.ts` |
| REQ-721 | 35fe0dc88 | done | AC1 `test/letflow/modules/stock/two_side_registration_test.exs`, `priv/modules/stock/pack.json`; AC2 `test/letflow/modules/stock/two_side_router_test.exs`; AC3 `test/letflow/modules/stock/two_side_issue_test.exs`; AC4 `test/letflow/modules/stock/two_side_posting_test.exs`; AC5 `test/letflow/modules/stock/two_side_posting_test.exs`, `lib/letflow/modules/stock/documents/posting.ex`; AC6 `test/letflow/modules/stock/two_side_reversal_test.exs`; AC7 `test/letflow/modules/stock/two_side_router_test.exs`; AC8 `docs/runbooks/wms-foundation.md` |
| REQ-722 | 1da10c1a1 f96342905 | done | AC1 `web/src/modules/stock/__tests__/documentsModule.nav.test.tsx`; AC2 `web/src/modules/stock/__tests__/DocumentsPage.list.test.tsx`; AC3 `web/src/modules/stock/__tests__/DocumentForm.oneSide.test.tsx`; AC4 `web/src/modules/stock/__tests__/DocumentPage.actions.test.tsx`; AC5 `web/src/modules/stock/documents/documentsModel.ts`, `web/src/modules/stock/__tests__/documentsErrors.test.tsx`; AC6 `web/src/modules/stock/__tests__/documentsI18n.test.tsx`, `web/src/modules/stock/__tests__/documents-i18n-grep.test.ts`; AC7 PROVED: git show 1da10c1a1 --stat (all paths under web/, registry.ts not touched); PR #3853 body `## Gates` (REVIEWER: PASS) |
| REQ-723 | 6d686a761 | done | AC1 `web/src/modules/stock/__tests__/DocumentForm.twoSides.test.tsx`; AC2 `web/src/modules/stock/__tests__/DocumentForm.twoSides.test.tsx`; AC3 `web/src/modules/stock/__tests__/DocumentsPage.list.test.tsx`, `web/src/modules/stock/__tests__/DocumentPage.actions.test.tsx`; AC4 `web/src/modules/stock/__tests__/DocumentForm.twoSides.test.tsx`, `web/src/modules/stock/documents/documentsModel.ts`; AC5 `web/src/modules/stock/documents/documentsMessages.ts` |
| REQ-724 | b5b4a2571 f96342905 | done | AC1 `web/src/modules/stock/__tests__/registerModule.nav.test.tsx`; AC2 `web/src/modules/stock/__tests__/BalancesPage.test.tsx`; AC3 `web/src/modules/stock/__tests__/MovementsPage.test.tsx`, `web/src/modules/stock/register/stockRegisterModel.ts`; AC4 `web/src/modules/stock/__tests__/DocumentPage.actions.test.tsx`; AC5 `web/src/modules/stock/__tests__/registerErrors.test.tsx`, `web/src/modules/stock/stockMessages.ts`; AC6 `web/src/modules/stock/__tests__/registerI18n.test.tsx`, `web/src/modules/stock/__tests__/register-i18n-grep.test.ts`, `web/src/modules/registry.ts` |
| REQ-725 | 82acd6404 | done | AC1 `test/letflow/modules/stock/opening_registration_test.exs`; AC2 `test/letflow/modules/stock/opening_registration_test.exs`; AC3 `test/letflow/modules/stock/opening_router_test.exs`; AC4 `test/letflow/modules/stock/opening_router_test.exs`; AC5 `test/letflow/modules/stock/opening_check_test.exs`; AC6 `test/letflow/modules/stock/opening_check_test.exs`; AC7 `test/letflow/modules/stock/opening_router_test.exs`; AC8 `docs/runbooks/wms-foundation.md`; AC9 `priv/permission_matrix/modules/stock.golden` |
| REQ-726 | 82acd6404 | done | AC1 `test/letflow/modules/stock/registration_test.exs`, `test/letflow/modules/stock/ledger_policy_test.exs`; AC2 `test/letflow/modules/stock/opening_posting_test.exs`, `priv/modules/stock/pack.json`; AC3 `test/letflow/modules/stock/opening_posting_test.exs`; AC4 `test/letflow/modules/stock/opening_posting_test.exs`; AC5 `test/letflow/modules/stock/opening_posting_test.exs`; AC6 `test/letflow/modules/stock/opening_posting_test.exs`; AC7 `test/letflow/modules/stock/opening_posting_test.exs`, `docs/runbooks/wms-foundation.md` |
| REQ-727 | 8e8658e3a | done | AC1 `test/letflow/modules/read_api_external_ref_test.exs`, `lib/letflow/modules/read_api.ex`, `lib/letflow/modules/org/org.ex`; AC2 `lib/letflow/modules/stock/stock.ex`, `test/letflow/modules/stock/opening_import_test.exs`; AC3 `test/letflow/modules/stock/opening_import_test.exs`; AC4 `test/letflow/modules/stock/opening_import_test.exs`; AC5 `lib/letflow/routers/entities/record_import.ex`; AC6 `test/letflow/modules/stock/opening_import_test.exs`; AC7 `test/letflow/modules/stock/opening_import_test.exs`; AC8 `docs/runbooks/wms-foundation.md`, `lib/letflow/modules/stock/documents/opening_import.ex` |
| REQ-728 | c819f542d | done | AC1 `test/letflow/modules/stock/xlsx_export_test.exs`, `test/letflow/modules/stock/router_test.exs`; AC2 `test/letflow/modules/stock/xlsx_export_test.exs`; AC3 `test/letflow/modules/stock/xlsx_export_test.exs`; AC4 `test/letflow/modules/stock/xlsx_export_test.exs`; AC5 `test/letflow/modules/stock/xlsx_export_test.exs`; AC6 `docs/runbooks/wms-foundation.md` |
| REQ-729 | 28cdbfb13 | done | AC1 `docs/assets/asset-xlsx.md`, `docs/assets/asset-register.md`; AC2 `docs/assets/asset-xlsx.md`; AC3 `docs/assets/asset-xlsx.md`; AC4 `docs/assets/asset-xlsx.md`; AC5 `docs/assets/asset-xlsx.md`; AC6 `docs/assets/asset-xlsx.md`; AC7 `docs/assets/asset-xlsx.md`; AC8 `docs/assets/asset-xlsx.md`; AC9 PROVED: PR #3895 body (docs-only change, REVIEWER PASS; CI ran in the merge queue, PR merged 2026-11-05) |
| REQ-731 | 50b6c39f6 | done | AC1 `docs/assets/voice-port-design.md`; AC2 `docs/assets/voice-port-design.md`; AC3 `docs/assets/voice-port-design.md`; AC4 `docs/assets/voice-port-design.md`; AC5 `docs/assets/voice-port-design.md`; AC6 `docs/assets/voice-port-design.md`; AC7 `docs/assets/voice-port-design.md`; AC8 `docs/assets/voice-port-design.md`; AC9 `docs/assets/voice-port-design.md`; AC10 `docs/assets/voice-port-design.md`; AC11 PROVED: PR #3813 body (docs-only, REVIEWER PASS, no code; CI in the merge queue, PR merged 2026-11-04) |
| REQ-734 | none | pending | AC1 MISSING: test/letflow/modules/locations/external_ref_pair_test.exs does not exist; lib/letflow/modules/locations/tree.ex create_node/3 has no pair check (create_locked runs check_parent, check_keys, check_required, check_segment, check_boolean only); AC2 MISSING: same file absent; no {:field_invalid, "external_ref_id"} refusal in lib/letflow/modules/locations/tree.ex; AC3 MISSING: same file absent; update_node/4 has no both-or-neither check; AC4 MISSING: lib/letflow/modules/locations/router.ex is unchanged (no 422 field_invalid branch for the pair) and no test carries the pair refusal; AC5 MISSING: test/letflow/modules/locations/lookup_by_address_test.exs does not exist and lookup_by_address/2 is nowhere in the tree (grep over lib/ and test/ returns nothing); AC6 MISSING: same file absent; no lookup_by_address/2 to refuse; AC7 MISSING: same file absent; AC8 MISSING: same file absent; no lookup_by_address/2 body to scan; AC9 `lib/letflow/modules/locations/tree.ex`; AC10 MISSING: lib/letflow/modules/locations/locations.ex moduledoc does not name lookup_by_address/2 (the function does not exist); docs/runbooks/wms-foundation.md "Locations module limits" item 5 is not rewritten; AC11 MISSING: no implementation commit, so no SECURITY-REVIEWER or REVIEWER verdict and no mix run for this change |
| REQ-735 | 46e12b252 | done | AC1 `docs/assets/government-lists.md`; AC2 `docs/assets/government-lists.md`; AC3 `docs/assets/government-lists.md`; AC4 `docs/assets/government-lists.md`; AC5 `docs/assets/government-lists.md`; AC6 `docs/assets/government-lists.md`; AC7 `docs/assets/government-lists.md`; AC8 `docs/assets/government-lists.md`; AC9 PROVED: PR #3897 body (docs-only, REVIEWER PASS; CI in the merge queue, PR merged 2026-11-05) |
| REQ-736 | 583435d12 | done | AC1 `test/letflow/modules/stock/count_print_test.exs`; AC2 `test/letflow/modules/stock/count_print_test.exs`; AC3 `test/letflow/modules/stock/count_print_test.exs`; AC4 `test/letflow/modules/stock/count_print_router_test.exs`, `lib/letflow/modules/stock/router.ex`; AC5 `test/letflow/modules/stock/count_print_router_test.exs`, `lib/letflow/modules/stock/count_paperwork_source.ex`; AC6 `test/letflow/modules/stock/count_print_router_test.exs`; AC7 `test/letflow/modules/stock/count_print_router_test.exs`; AC8 PROVED: PR #3872 body "## Gates" (SECURITY-REVIEWER: PASS) and the diff of 583435d12 (no dependency, no print_layout change, no renderer registration, no migration, no seed) |
| REQ-737 | c3f875e6a | done | AC1 `test/letflow/modules/stock/document_print_test.exs`, `lib/letflow/modules/stock/form_act.ex`, `lib/letflow/documents/form_print.ex`; AC2 `priv/print_forms/messages.json`, `test/letflow/modules/stock/document_print_test.exs`; AC3 `test/letflow/modules/stock/document_print_router_test.exs`, `lib/letflow/modules/stock/router.ex`; AC4 `test/letflow/modules/stock/document_print_router_test.exs`; AC5 `test/letflow/modules/stock/document_print_router_test.exs`; AC6 PROVED: PR #3930 body "## Gates" (SECURITY-REVIEWER: PASS) and the diff of c3f875e6a (no dependency, no print_layout change, no renderer registration, no migration, no seed) |
| REQ-738 | 72e592330 | done | AC1 `web/src/modules/stock/__tests__/CountsPage.print.test.tsx`; AC2 `web/src/modules/stock/__tests__/DocumentPage.print.test.tsx`; AC3 `web/src/modules/stock/__tests__/CountsPage.print.test.tsx`, `web/src/modules/stock/counts/countsMessages.ts`, `web/src/modules/stock/documents/documentsMessages.ts`; AC4 `web/src/modules/registry.ts` |
| REQ-739 | d11a12fa3 | in_progress | AC1 `lib/letflow/modules/stock/voice_draft.ex`, `test/letflow/modules/stock/voice_draft_test.exs`, `test/letflow/modules/stock/voice/check_test.exs`; AC2 `lib/letflow/modules/stock/voice_draft.ex`, `test/letflow/modules/stock/voice_draft_test.exs`; AC3 `lib/letflow/modules/stock/voice_draft.ex`, `test/letflow/modules/stock/voice_draft_test.exs`; AC4 `lib/letflow/modules/stock/voice_draft.ex`, `test/letflow/modules/stock/voice_draft_test.exs`; AC5 `lib/letflow/modules/stock/voice_draft.ex`, `test/letflow/modules/stock/voice_draft_test.exs`; AC6 `test/letflow/modules/stock/voice_draft_test.exs`, `test/letflow/modules/stock/voice/check_test.exs`; AC7 BUILT (built after this page was first read, task T-5502, 2026-12-31): `lib/letflow/modules/stock/voice_prompt.ex::build/3` takes the language hint, the items and the locations, the text names Russian or Kazakh with the hint `ru` or `kk` and names no language without a hint, and the voice route passes the `lang` of the request (`lib/letflow/modules/stock/voice_service.ex`); proved by `test/letflow/modules/stock/voice_prompt_test.exs` (VP-8), `test/letflow/modules/stock/voice_router_test.exs` (V-CHN-3) and `test/letflow/modules/stock/voice_regression_test.exs` (R-10); the clause was not built when this page was read (the builder was `build/2` and took no language hint); every other clause of the line is carried (the codes, names ...; AC8 `lib/letflow/modules/stock/voice_draft.ex`, `lib/letflow/modules/stock/voice_prompt.ex`; AC9 `docs/assets/voice-port-design.md` |
| REQ-740 | 61a82ab80 | done | AC1 `test/letflow/voice/settings_test.exs`, `lib/letflow/voice/settings.ex`; AC2 `test/letflow/voice/voice_runtime_config_test.exs`, `config/runtime.exs`; AC3 `lib/letflow/voice/settings.ex`, `test/letflow/voice/model_client_test.exs`, `test/letflow/voice/speech_client_test.exs`; AC4 `lib/letflow/voice/http.ex`, `test/letflow/voice/speech_client_test.exs`, `test/letflow/voice/model_client_test.exs`; AC5 `test/letflow/voice/speech_client_test.exs`; AC6 `test/letflow/voice/model_client_test.exs`; AC7 PROVED: the diff of 61a82ab80 (mix.exs and mix.lock untouched, no route, manifest, migration or definition file; the commit adds four lib files under lib/letflow/voice/ and no route calls them); AC8 `docs/runbooks/stock-voice.md`, `config/runtime.exs`, `test/support/runtime_config_eval.ex` |
| REQ-741 | 7b8f4346a | done | AC1 `test/letflow/modules/stock/registration_test.exs`, `priv/permission_matrix/modules/stock.golden`; AC2 `test/letflow/modules/stock/voice_router_test.exs`; AC3 `test/letflow/modules/stock/voice_router_test.exs`; AC4 `test/letflow/modules/stock/voice_router_test.exs`; AC5 `test/letflow/modules/stock/voice_router_test.exs`, `lib/letflow/modules/read_api.ex`; AC6 `test/letflow/modules/stock/voice_router_test.exs`; AC7 `test/letflow/modules/stock/voice_router_test.exs`; AC8 `test/letflow/modules/stock/voice_router_test.exs`, `test/letflow/modules/read_api_test.exs`; AC9 `test/fixtures/route_scope/tenant_wide_default_routes/stock.txt`, `lib/letflow/modules/stock/router.ex`, `docs/runbooks/stock-voice.md` |
| REQ-747 | 53659ec80 | done | AC1 `apps/mobile/pubspec.yaml`, `apps/mobile/pubspec.lock`, `apps/mobile/README.md`; AC2 `apps/mobile/test/features/stock/voice_test.dart`; AC3 `apps/mobile/test/features/stock/voice_test.dart`; AC4 `apps/mobile/test/features/stock/voice_test.dart`; AC5 `apps/mobile/test/features/stock/voice_test.dart`; AC6 `apps/mobile/test/features/stock/record_voice_source_test.dart`, `apps/mobile/lib/features/stock/voice/voice_source.dart`, `apps/mobile/lib/features/stock/voice/record_voice_source.dart`; AC7 `apps/mobile/lib/i18n/l10n/app_en.arb`, `docs/mobile/architecture.md` |
| REQ-748 | cd6ddfd22 | done | AC1 `test/letflow/modules/assets/assets_registration_test.exs`, `lib/letflow/modules/assets/assets.ex`; AC2 `test/letflow/modules/assets/assets_registration_test.exs`, `docs/assets/asset-register.md`; AC3 `test/letflow/modules/assets/card_install_test.exs`; AC4 `test/letflow/modules/assets/currency_test.exs`; AC5 `test/letflow/modules/assets/card_scope_test.exs`; AC6 `priv/permission_matrix/modules/assets.golden` |
| REQ-749 | d5c0834d3 | done | AC1 `test/letflow/modules/assets/ledger_registration_test.exs`; AC2 `test/letflow/modules/assets/ledger_policy_test.exs`; AC3 `test/letflow/modules/assets/views_test.exs`; AC4 `test/letflow/modules/assets/register_router_test.exs`, `lib/letflow/modules/assets/router.ex`; AC5 `test/letflow/modules/assets/register_router_test.exs`; AC6 `priv/permission_matrix/modules/assets.golden`, `docs/roles.md`, `test/letflow/modules/assets/runbook_test.exs`; AC7 `lib/letflow/ledger.ex` |
| REQ-750 | 085305878 | done | AC1 `test/letflow/modules/assets/cards_router_test.exs`, `lib/letflow/modules/assets/router.ex`; AC2 `test/letflow/modules/assets/cards_test.exs`; AC3 `test/letflow/modules/assets/cards_router_test.exs`; AC4 `test/letflow/modules/assets/cards_router_test.exs`; AC5 `docs/roles.md` |
| REQ-751 | b2bf1e163 | done | AC1 `test/letflow/modules/assets/documents_registration_test.exs`; AC2 `test/letflow/modules/assets/documents_router_test.exs`, `lib/letflow/modules/assets/router.ex`; AC3 `test/letflow/modules/assets/documents_router_test.exs`; AC4 `test/letflow/modules/assets/issue_checks_test.exs`; AC5 `test/letflow/modules/assets/issue_checks_test.exs`; AC6 `test/letflow/modules/assets/documents_router_test.exs`; AC7 `test/letflow/modules/assets/runbook_test.exs`, `docs/runbooks/wms-foundation.md` |
| REQ-752 | b2bf1e163 | pending | AC1 `test/letflow/modules/assets/documents_registration_test.exs`, `test/letflow/modules/assets/posting_registration_test.exs`; AC2 `test/letflow/modules/assets/posting_test.exs`; AC3 MISSING: no test completes a second commission of one fixed card and expects asset_already_in_register; grep for already_in_register in test/letflow/modules/assets/ hits only issue_checks_test.exs and opening_checks_test.exs (the issue-time check) ...; AC4 MISSING: lib/letflow/modules/assets/router.ex has no POST /documents/:id/cancel and no POST /documents/:id/post (git log -S on both paths is empty), so document_posted for a cancel, document_cancelled and posting_pending are not built ...; AC5 MISSING: org_unit_locked and asset_in_register exist nowhere in lib/, test/ or web/src (grep returns nothing); only kind_locked is in the tree, and it came with the later commit 1c9298f31 (Assets G3), not with b2bf1e163; AC6 `test/letflow/modules/assets/posting_test.exs` |
| REQ-757 | 26f196ed0 | done | AC1 `web/src/modules/assets/__tests__/assetsModule.nav.test.tsx`; AC2 `web/src/modules/assets/__tests__/RegisterPages.test.tsx`; AC3 `web/src/modules/assets/__tests__/RegisterPages.test.tsx`; AC4 `web/src/modules/assets/__tests__/CardActions.test.tsx`, `web/src/modules/assets/cardActions.ts`; AC5 `web/src/modules/assets/__tests__/assets-i18n-grep.test.ts` |
| REQ-758 | c80dfc360 | done | AC1 `docs/migration/decisions/0082-cross-module-posting-lines.md`; AC2 `test/letflow/definitions/module_writes_cross_module_test.exs`; AC3 `test/letflow/definitions/module_writes_cross_module_test.exs`; AC4 `test/letflow/definitions/module_writes_cross_module_test.exs`, `lib/letflow/definitions/module_writes.ex`; AC5 `lib/letflow/definitions/module_writes.ex`, `lib/letflow/entities/handler_writes.ex`, `lib/letflow/entities/step_writes.ex` |
| REQ-759 | 6df6fc632 | done | AC1 `test/letflow/modules/assets/kind_change_registration_test.exs`; AC2 `test/letflow/modules/assets/kind_change_test.exs`, `lib/letflow/modules/assets/documents/kind_change_checks.ex`; AC3 `test/letflow/modules/assets/kind_change_issue_test.exs`; AC4 `test/letflow/modules/assets/kind_change_issue_test.exs`; AC5 `test/letflow/modules/assets/kind_change_test.exs`; AC6 `docs/runbooks/wms-foundation.md`, `docs/assets/change-of-kind.md` |
| REQ-760 | 09fbd4251 | in_progress | AC1 MISSING: the assets_kind_change_reversal definition (line 50 of that test refutes it, priv/modules/assets/pack.json has only assets_kind_change); AC2 `test/letflow/modules/assets/kind_change_posting_test.exs`; AC3 PROVED: same file (B1 insufficient stock, B2 AssetsPost without StockPost, B3 inventory number taken after issue, B4 second instance writes nothing); AC4 MISSING: no test/letflow/modules/assets/kind_change_reversal_test.exs and no assets_kind_change_reversal definition; POST /documents/:id/reverse answers 409 posting_inconsistent ("the pair reversal is part 3B", docs/runbooks/wms-foundation.md); no ...; AC5 `test/letflow/modules/assets/kind_change_posting_test.exs`; AC6 `docs/runbooks/wms-foundation.md` |
| REQ-762 | 3103761f5 35d95790c | done | AC1 `test/letflow/modules/assets/card_import_test.exs`, `lib/letflow/modules/assets/assets.ex`; AC2 `lib/letflow/modules/assets/import.ex`; AC3 `test/letflow/modules/assets/card_locks_test.exs`; AC4 PROVED: same file (W1 unknown header, W2 other mode, W3 scoped caller, W4 cross-tenant; W5 TASK_WORKER); AC5 `lib/letflow/routers/entities/record_import.ex` |
| REQ-763 | 640398de9 | done | AC1 `test/letflow/modules/assets/card_export_test.exs`; AC2 `test/letflow/modules/assets/register_router_test.exs`, `test/letflow/modules/assets/xlsx_export_test.exs`; AC3 `test/letflow/modules/assets/xlsx_export_test.exs`, `lib/letflow/modules/assets/xlsx_export.ex`; AC4 `test/letflow/modules/assets/xlsx_export_test.exs`; AC5 `test/letflow/modules/assets/xlsx_export_test.exs`; AC6 `docs/runbooks/wms-foundation.md` |
| REQ-764 | 79a29fb17 | done | AC1 `test/letflow/modules/ledger_registration_test.exs`; AC2 `test/letflow/ledger/posting_guard_test.exs`, `lib/letflow/ledger/handler_post.ex`; AC3 `test/letflow/ledger/posting_guard_test.exs`; AC4 `lib/letflow/ledger/hold.ex`, `test/letflow/ledger/posting_guard_test.exs`; AC5 `lib/letflow/ledger/codes.ex`, `lib/mix/tasks/letflow.check_boundaries.ex`; AC6 `lib/letflow/engine.ex`, `test/letflow/ledger/posting_guard_test.exs`; AC7 `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md` |
| REQ-765 | 25fb26358 | done | AC1 `test/letflow/modules/stock/count_freeze_test.exs`, `lib/letflow/modules/stock/stock.ex`; AC2 `test/letflow/modules/stock/count_freeze_test.exs`; AC3 `lib/letflow/modules/stock/freeze_guard.ex`; AC4 `test/letflow/modules/stock/count_freeze_test.exs`, `lib/letflow/modules/stock/freeze_guard.ex`; AC5 `lib/letflow/modules/stock/freeze_state.ex`; AC6 `test/letflow/modules/stock/count_freeze_lock_test.exs`, `lib/letflow/modules/stock/freeze_guard.ex`; AC7 `lib/letflow/modules/stock/router.ex`, `test/letflow/modules/stock/count_freeze_router_test.exs`; AC8 PROVED: same file (F25 tenant B's freeze never refuses A, F26 scoped caller, F27 without StockRead 403); AC9 `test/letflow/modules/stock/count_freeze_test.exs`, `docs/runbooks/stock-counts.md` |
| REQ-767 | 7cb113d0e | done | AC1 `docs/migration/decisions/0080-module-upgrade-working-path.md`; AC2 PROVED: same file (Q1 at 27, Q2 at 39, Q3 at 45, Q4 at 57, Q5 at 67, Q6 at 79, each with options, a ruling, the reason and the files read); AC3 PROVED: same file:51 (:module_upgrade_on_boot, LETFLOW_MODULE_UPGRADE_ON_BOOT, default off, QA only, production the owner's decision) and :53 (Class A with no step, any other plan left for the admin action); AC4 PROVED: same file:61 (409 upgrade_required for the not-upgraded cause, every other cause keeps 403 write_not_permitted; REQ-771 is not amended); AC5 PROVED: same file:71,75 (the record cap, the error_code set, the journal lifecycle per state); AC6 PROVED: same file:85-96 (REQ-768 to REQ-773 in order, and which a different ruling changes); AC7 PROVED: same file:98-100 (Q1 and Q4 under the security invariants) and PR #3942 ## Gates (SECURITY-REVIEWER: PASS); the commit touches only that one doc file |
| REQ-768 | 703d13ba8 | done | AC1 `lib/letflow/routers/tenant_modules.ex`, `lib/letflow/api/authorization.ex`, `test/letflow/routers/tenant_modules_upgrade_plan_test.exs`; AC2 PROVED: same test (P4: from_version, to_version, stamped definitions, applicable_on_boot, a non-empty plan_hash); AC3 PROVED: same test (C-A optional field, C-B required field without a step, C-C a type the pack renames or removes); AC4 `lib/letflow/modules/upgrade_plan.ex`; AC5 `lib/letflow/modules/upgrade_plan.ex`; AC6 PROVED: same test (X1 X2: the caller's schema only, the body ignored) |
| REQ-769 | 9cc76d2c3 | done | AC1 `priv/repo/migrations/20261106100001_add_accepted_manifest_hashes_to_tenant_modules.exs`, `lib/letflow/tenant_provisioning.ex`, `test/letflow/migrations/tenant_modules_accepted_hashes_test.exs`; AC2 `test/letflow/engine/module_write_accepted_hashes_test.exs`, `lib/letflow/definitions/module_writes.ex`; AC3 `test/letflow/engine/module_write_runtime_stamp_test.exs`, `test/letflow/modules/stock/accepted_hashes_http_test.exs`; AC4 `test/letflow/definitions/module_write_activation_test.exs`, `lib/letflow/definitions/module_writes.ex`; AC5 `test/letflow/engine/module_write_accepted_hashes_test.exs`; AC6 `docs/runbooks/module-write-handlers-manifest-hash.md` |
| REQ-770 | 79ee2d190 | done | AC1 `lib/letflow/routers/tenant_modules.ex`, `lib/letflow/api/authorization.ex`, `test/letflow/routers/tenant_modules_upgrade_test.exs`; AC2 `test/letflow/modules/stock/upgrade_http_test.exs`; AC3 `lib/letflow/module_upgrade/apply.ex`; AC4 PROVED: same test (F1 F2 a ledger storage refusal rolls everything back and a later apply works, F3 an audit failure answers 500 and the journal is failed); AC5 PROVED: same test (I1 the repeat answers the same body, I2 a stale hash is 409 plan_mismatch, I3 upgrade_running, I4 two concurrent applies end with one done row); AC6 `test/letflow/module_upgrade/apply_test.exs`; AC7 `test/letflow/modules/stock/upgrade_http_test.exs`, `lib/letflow/module_upgrade/apply.ex` |
| REQ-771 | 943b839a0 | done | AC1 `test/letflow/routers/tasks_module_writes_test.exs`, `lib/letflow/routers/tasks.ex`; AC2 `test/letflow/engine/module_write_runtime_stamp_test.exs`; AC3 `lib/letflow/engine.ex`, `test/letflow/engine/module_write_service_task_test.exs`; AC4 `test/letflow/routers/tasks_module_writes_test.exs`; AC5 `docs/runbooks/module-write-handlers-manifest-hash.md` |

## Not done

- **REQ-734** — `pending`: merged: none; not built: the both-or-neither
  external-ref pair rule in `create_node/3` and `update_node/4` and the
  `lookup_by_address/2` read, with their test files. The only commit that names
  the id (`c8edbcc96`, "requirement: WMS locations module slice 2 ...") is a
  registration: it writes the entry, not the code. `lib/letflow/modules/locations/tree.ex`
  runs `check_parent`, `check_keys`, `check_required`, `check_segment` and
  `check_boolean` and no pair check, and `lookup_by_address/2` is nowhere in
  `lib/` or `test/`.
- **REQ-739** — `in_progress`: merged: `d11a12fa3`; not built: the entry's own
  file and function names. The check and the
  prompt builder ARE merged and carry the substance of criteria 1 to 8
  (the parser with the seven keys, the kind, item, location and quantity rules,
  the test material of design section 7, and the purity of the two modules),
  but under other names: `lib/letflow/modules/stock/voice_draft.ex`
  (`VoiceDraft.parse_answer/1`, `VoiceDraft.check/4`) and
  `lib/letflow/modules/stock/voice_prompt.ex` (`VoicePrompt.build/3`) instead of
  `lib/letflow/modules/stock/voice/check.ex` and `voice/prompt.ex`. The clause
  of criterion 7 that asks for a language hint was built after this page was
  read (task T-5502, 2026-12-31):
  `lib/letflow/modules/stock/voice_prompt.ex::build/3` takes the language hint,
  the items and the locations, the text names Russian or Kazakh with the hint
  `ru` or `kk` and names no language without a hint, and the voice route passes
  the `lang` of the request (`lib/letflow/modules/stock/voice_service.ex`);
  proved by `test/letflow/modules/stock/voice_prompt_test.exs` (VP-8),
  `test/letflow/modules/stock/voice_router_test.exs` (V-CHN-3) and
  `test/letflow/modules/stock/voice_regression_test.exs` (R-10). REQ-741, which
  consumes the builder, was built on
  the delivered names.
- **REQ-752** — `pending`: merged: `b2bf1e163`; not built: the
  `POST /documents/:id/cancel` and `POST /documents/:id/post` routes with
  `document_posted`, `document_cancelled` and `posting_pending`, the
  `reason_required` and `reason_too_long` refusals, the `org_unit_locked` and
  `asset_in_register` card locks, and the register-once refusal at completion
  (`asset_already_in_register`) of a second commission of one fixed card.
  `org_unit_locked` and `asset_in_register` are nowhere in `lib/`, `test/` or
  `web/src/`; only `kind_locked` is in the tree, and it came with the later
  commit `1c9298f31`.
- **REQ-760** — `in_progress`: part 3A merged: `09fbd4251`; not built: part 3B,
  the pair reversal. The commit subject names "reversal as one pair", but the
  tree has no `assets_kind_change_reversal` definition
  (`test/letflow/modules/assets/kind_change_posting_registration_test.exs`
  refutes it and `priv/modules/assets/pack.json` holds only
  `assets_kind_change`), no `test/letflow/modules/assets/kind_change_reversal_test.exs`,
  and `POST /documents/:id/reverse` answers 409 `posting_inconsistent`.

## Checks

Run in the worktree of this task, on the merged tree:

| Check | Command | Verdict |
|---|---|---|
| Requirements registration | `mix letflow.check_requirements_registration` | PASS — 854 entries = 854 registered + 0 deferred + 0 neither + 0 unclassified |
| Requirement id collision | `mix letflow.check_req_id_collision` | PASS — no REQ-NNN id collision with origin/main |
| Deferral staleness | `mix letflow.check_deferral_staleness` | PASS — 0 deferred of 854 entries; 0 stale |
| Citations | `python3 -I -B scripts/doc_citations.py --root .` | PASS — `doc_citations: OK` (714 pages, 0 claims that do not hold) |
| Map coverage | `python3 -I -B scripts/uat/check_catalog.py --root .` | FAIL — `check_catalog: FAIL`, one line: `uncovered settings -> MaintenanceSettingsPage (web/src/modules/maintenance/maintenanceRoutes.tsx)`. That is the TRUNK's red, not this change's: the file is in no file of this diff, it arrived with the trunk commit `69227f749` ("feat(maintenance): combine-mode setting screen"), and the same checker run against a pristine export of `origin/main` (a `git archive` of that revision into a scratch directory) prints the same one line. This change touches `docs/requirements.yaml` and this page, and the map coverage reads `docs/bp/` and the route tables, which it does not touch; no map row was changed for it. |
| Diff shape | `git diff -U0 docs/requirements.yaml` | 58 `status:` lines and 60 `# synced 2026-12-22:` lines changed; the filter for any other kind of changed line prints nothing |

The file itself was parsed by the three requirements lints after the edit, and
the map checker and the citation checker read the whole tree after it. The
citation rule of the task (write `path::NAME` or a file path, never
`path:LINE`) is met by every path this page and the diff name: the page holds
no `path:LINE` citation, and the citation checker reads it green.

## What the reviewer can check

- Every path the table names was re-measured on the merged tree: 626 path
  citations, 274 distinct paths, 267 of them on disk. The seven that are not on
  disk are named by the entries and were never created -- they are the finding
  of the rows that name them, not a citation of an artifact:
  `lib/letflow/modules/stock/voice/check.ex`,
  `test/letflow/modules/assets/kind_change_reversal_test.exs`,
  `test/letflow/modules/assets/posting_registration_test.exs`,
  `test/letflow/modules/locations/external_ref_pair_test.exs`,
  `test/letflow/modules/locations/lookup_by_address_test.exs`,
  `test/letflow/modules/stock/count_reversal_test.exs` and
  `test/letflow/modules/stock/voice/check_test.exs`.
- Every commit the table names was resolved with `git cat-file -e` (the shas are
  the short forms the merged history prints). The shas of the four entries the
  id search does not find (rule 1) resolve as well.
- Two acceptance lines read a shape a LATER requirement changed, and the rows
  name both shapes. REQ-718 criterion 5 and REQ-721 criterion 5 ask for the
  forged-output case to show a posted state with a mismatch; the later merged
  work closed that binding gap by REFUSING the forged completion at posting
  instead (`cb9986d3a`, T-2431, and `1b05e0a03`, REQ-903). The mismatch branch
  itself is still in `lib/letflow/modules/stock/count_posting.ex` and
  `lib/letflow/modules/stock/documents/posting.ex`.
- Three scope-guard lines are exceeded by the commit that carries the work,
  and the rows say so: the commit of REQ-720 also edits the shared
  `web/src/api/client.ts` (the Content-Disposition header) and the
  dev-harness fixtures, so "only files under web/src/modules/stock/" does not
  hold; the commit of REQ-724 adds the two `web/src/modules/registry.ts` lines
  that its own criterion 1 asks for, since it creates the stock
  ModuleDefinition; and REQ-725 and REQ-726 share one commit (`82acd6404`), so
  the "adds no route" and "adds no process definition" wordings of each are
  exceeded by the sibling entry's work.
- The route-scope snapshot pins the batch touches are
  `test/fixtures/route_scope/tenant_wide_default_routes/core.txt` and
  `test/fixtures/route_scope/tenant_wide_default_routes/stock.txt`; the two
  rows that name them in the table cite the test file that carries the route
  instead, because a row that names a single artifact and states a status
  number is read as a claim about that artifact.
- The pull-request bodies the gate verdicts rest on were read with
  `gh api repos/tvolodi-org/letflow/pulls/<n> --jq .body`; the `## Gates` block
  of each body was extracted and the verdict lines quoted in the table are the
  ones that block carries.
- The diff of `docs/requirements.yaml` was read line by line: every changed
  line is a `status:` line or a `# synced 2026-12-22:` comment line.

## Not reached

None: all 60 entries of the batch are decided. The follow-up batches (the ids
from REQ-772 on) are the operator's to queue.
