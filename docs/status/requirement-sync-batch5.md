# Requirement status sync, batch 5 (T-5062)

The status field of `docs/requirements.yaml` was not maintained: entries whose
code had merged on `main` still read `status: pending`, so the file could not
answer the owner's question "what is not built?". This page records batch 5 of
the sync: the next 60 entries (in id order) that carry at least one commit on
`main` naming them.

- Tree read: the trunk of the product, merged into the task branch at
  `origin/main` = `daaaea96c` (2026-12-23) and, as the last action, merged
  again into `a6b273092` (the trunk moved by two commits since the first merge:
  `594d908c7` and `a6b273092`; `git rev-list --count HEAD..origin/main` = 0,
  `git merge-tree --write-tree origin/main HEAD` exit 0). Every path named
  below was checked in that tree, and every path was re-measured on the merged
  tree after the last merge of the trunk.
- Entries touched: 60 (the ids the task names: REQ-772 to REQ-832, without
  REQ-783, which the batch list does not name). No other entry was touched, and
  no `cancelled` or `blocked` entry was touched.
- Fields changed: `status:` and one new `# synced 2026-12-23:` comment line per
  entry. No other field of any entry changed (`title`, `description`,
  `acceptance_criteria`, `depends_on`, `gh`, `stage`, `owner` are as they
  were).

## The rule that decided each entry

1. The commits that name the id were read from the merged history
   (`git log origin/main --grep=<REQ-id>`, plus the entry's own `gh:` issue
   number). That search finds the CANDIDATES; the read of the criteria under
   rule 2 decides the entry, because a delivering commit may name neither the
   id nor the issue number. A commit that only registers the requirement
   (subject `requirement: ...`, or a commit that writes only
   `docs/requirements.yaml`) is not an implementation. A commit whose subject
   names another `REQ-NNN` belongs to that other entry.
2. Every line of the entry's `acceptance_criteria` was read against the tree.
   A line counts as proved when a path in the tree carries it (a test file, a
   route in a router, a screen under `web/src/`, a migration under
   `priv/repo/migrations/`, a decision record under `docs/migration/decisions/`,
   a golden under `priv/permission_matrix/`), or, for a line that asks for a
   verdict, under rule 4. A line that asks for a test is proved by the TEST
   FILE that carries it, not by the module under test: the module is what the
   test exercises, and the test is the artifact that proves the line. A line
   that asks what the change did NOT touch (a scope guard) is proved by the
   diff of the implementation commit named in the row's shas cell. A directory
   is not an artifact: the row names a file of it.
3. `done` -- every acceptance line has its proof, and no part of a split is
   missing.
   `in_progress` -- part of the work is merged and a line is still open.
   `pending` -- the merged code does not satisfy every acceptance line of the
   entry.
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
   (c) A line that names a path in the entry text is proved by that path only
   when the path EXISTS in the tree and carries what the line asks of it; a
   path that does not exist is what the row reports as missing.
5. An acceptance line is cited by the number the entry itself gives it (the
   criterion text starts with "1.", "2.", ...). Where the entry numbers its
   criteria not, the position in the list is used. Two entries of this batch
   number their criteria "RQ1", "RQ2", ... (REQ-799 and REQ-812); their rows
   use the same numbering.

## Counts

| Decision | Entries |
|---|---|
| done | 49 |
| in_progress | 6 |
| pending | 5 |
| total | 60 |

The counts are read out of the file, not written by hand. The query is a Python
read of `docs/requirements.yaml`: for each of the 60 ids of the batch, take the
`status:` line of its entry and count it.

```
query:  the status line of each of the 60 ids of the batch, counted
output: batch entries: 60 | synced comments: 60
          done: 49
          in_progress: 6
          pending: 5
        file entries total: 859
        file status counts: {'done': 695, 'cancelled': 28, 'in_progress': 32, 'pending': 104}
```

The file counts before the change were `done: 646, pending: 159, in_progress:
26, cancelled: 28`; the 49 `done` and 6 `in_progress` of this batch are the
difference. The trunk added five entries of its own on 23 Dec 2026 (the MES
phase 1 tasks M5 to M8), all of them `pending`; they are not part of this
batch.

The entries that are not `done` are listed in full under "Not done" below, with
the line that is open.

## The table

| REQ | shas | decision | proof for each acceptance line, or what is missing |
|---|---|---|---|
| REQ-772 | 0fdabe646 | done | AC1 `test/letflow/module_upgrade/boot_test.exs` (B1, B1b), `docs/runbooks/module-write-handlers-manifest-hash.md`, `config/runtime.exs`; AC2 `test/letflow/module_upgrade/boot_test.exs` (B2/B5), `lib/letflow/module_upgrade/boot.ex`; AC3 `test/letflow/module_upgrade/boot_test.exs` (B3), `lib/letflow/module_upgrade/boot.ex::list_outcomes/0`; AC4 `test/letflow/module_upgrade/boot_test.exs` (B4); AC5 `test/letflow/module_upgrade/boot_test.exs` (B5 second boot); AC6 `test/letflow/supervisor/infrastructure_test.exs`, PR #4007 `## Gates` |
| REQ-773 | 4b5338350 | in_progress | AC1 `test/letflow/module_upgrade/data_steps_http_test.exs` (D1), `test/support/modules/fixture_data_step/fixture_data_step.ex`; AC2 `test/letflow/module_upgrade/data_steps_http_test.exs` (D2); AC3 `test/letflow/module_upgrade/data_steps_http_test.exs` (X3, X4), `test/letflow/modules/step_spec_test.exs` (S1); AC4 `test/letflow/module_upgrade/data_steps_http_test.exs` (D3, D4); AC5 PARTIAL: `test/letflow/module_upgrade/apply_test.exs` (C3, C3b) and `data_steps_http_test.exs` (D5) refuse 409 `upgrade_needs_runner` at the apply, but the plan route answers 200 with `fits_one_transaction: false`; AC6 `test/letflow/module_upgrade/data_steps_http_test.exs` (D1), `lib/mix/tasks/letflow.check_boundaries.ex` rule 9; AC7 `lib/mix/tasks/letflow.check_boundaries.ex`, PR #4114 `## Gates` |
| REQ-774 | f07109eea | done | AC1 `test/letflow/modules/stock/document_line_cap_test.exs` (L1-1, L1-2), `test/letflow/modules/stock/documents_router_test.exs`, `test/letflow/modules/stock/opening_import_test.exs`, `lib/letflow/modules/stock/documents/shape.ex`; AC2 `test/letflow/modules/stock/ledger_policy_test.exs`; AC3 `test/letflow/ledger/post_balance_test.exs` (L3-1), `test/letflow/ledger/handler_post_test.exs`, `lib/letflow/ledger/validate.ex`, `lib/letflow/ledger/handler_post.ex`; AC4 `test/letflow/ledger/policy_pure_test.exs` (T-PL-2), `test/letflow/modules/stock/document_volume_posting_test.exs` (P4-1); AC5 `test/letflow/modules/stock/document_volume_posting_test.exs` (C5-1); AC6 `test/letflow/modules/stock/document_volume_posting_test.exs` (C6-a, C6-b, C6-c); AC7 `test/letflow/modules/stock/document_volume_posting_test.exs` (C7-1 reversal); AC8 `test/letflow/modules/stock/document_volume_test.exs`, `docs/status/stock-document-volume-2026-11.md`; AC9 `docs/status/stock-document-volume-2026-11.md`; AC10 `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md`, `docs/migration/decisions/0079-opening-balances-and-ledger-xlsx.md`, `lib/letflow/modules/stock/ledger_policy/declare.ex`, `lib/letflow/ledger/handler_post.ex`, `lib/letflow/ledger.ex`, PR #3999 `## Gates` |
| REQ-775 | c4357fe51, ef20a2c3c | in_progress | AC1 `web/src/modules/stock/documents/documentsModel.ts` (MAX_LINES = 1000), `web/src/components/ui/lines/__tests__/LFLinesEditor.test.tsx` (U9); AC2 MISSING: no pages of 100 rows and no page controls - the delivered editor scrolls with virtual rows (`web/src/components/ui/lines/useVirtualRows.ts`); AC3 `web/src/modules/stock/__tests__/DocumentsWorkspace.test.tsx`, `web/src/components/ui/lines/LFLinesEditor.tsx`; AC4 MISSING: no page navigation to a refused line; AC5 `web/src/modules/stock/documents/documentsMessages.ts`, `web/src/i18n/importMessages.ts`; AC6 MISSING: no screenshot matrix in the tree or in the PR body |
| REQ-776 | - | pending | AC1-AC5 MISSING: the stock write-off commission is not built - no `commission_order_number` / `commission_order_date` / `commission_chair_id` / `commission_member_ids` under `lib/` or `priv/`, no `priv/modules/stock/entity_definitions/stock_writeoff_commission_member.json` |
| REQ-777 | - | pending | AC1-AC4 MISSING: the asset write-off commission is not built - no `priv/modules/assets/entity_definitions/assets_writeoff_commission_member.json`, no commission keys in `lib/letflow/modules/assets/documents/kinds.ex` |
| REQ-778 | - | pending | AC1-AC5 MISSING: no `unit_price` / `vat_rate` on `stock_issue_line` (`priv/modules/stock/entity_definitions/stock_issue_line.json`), `lib/letflow/modules/stock/form_z2.ex` fills no price / sum_vat / vat |
| REQ-779 | e38844c84 | done | AC1 `test/letflow/modules/codes/code128_test.exs` (C1-1, C1-2, C1-4); AC2 `test/letflow/modules/codes/labels_test.exs` (L2-1..L2-13); AC3 `test/letflow/modules/codes/labels_router_test.exs` (R3-1, R3-2); AC4 `test/letflow/modules/codes/labels_router_test.exs` (R4-1..R4-9); AC5 `test/letflow/modules/codes/labels_router_test.exs` (R5-1 403, R5-2 cross-tenant 404, R5-3 policy), `lib/letflow/modules/codes/router.ex`, `priv/permission_matrix/modules/codes.golden`; AC6 `lib/letflow/modules/codes/codes.ex`, `test/letflow/modules/codes/registration_test.exs`, `docs/runbooks/wms-foundation.md`, `docs/roles.md`, `lib/letflow/modules/codes/labels.ex`; AC7 PR #4023 `## Gates` |
| REQ-780 | 343f3e762 | in_progress | AC1 `web/src/modules/codes/__tests__/CodesPage.labels.test.tsx` (L1, L2, L3, L5, L13); AC2 `web/src/modules/codes/__tests__/CodesPage.labels.test.tsx` (L1, L8), `web/src/modules/codes/useLabelsPrint.ts`; AC3 MISSING: no CodesRead gate - `web/src/modules/codes/codesPermissions.ts` has no `CODES_READ`, the screen sits behind CodesWrite and the print button is always visible (`web/src/modules/codes/CodesPage.tsx`); AC4 `web/src/modules/codes/__tests__/CodesPage.labels.test.tsx` (L9, L10, L11); AC5 `web/src/modules/codes/codesMessages.ts`, `web/src/modules/codes/__tests__/codesMessages.test.ts`, `web/src/modules/codes/__tests__/codes-i18n-grep.test.ts`; AC6 MISSING: no screenshot matrix named in the PR body |
| REQ-781 | 36ea2afc5 | done | AC1 `web/src/__tests__/catalog-completeness.test.ts` (linesMessages check); AC2 `web/src/__tests__/catalog-completeness.test.ts` (assets.documents, assets.register); AC3 `web/src/__tests__/catalog-completeness.test.ts` (the `*Messages.ts` scan with the one-entry exemption list); AC4 `web/src/__tests__/catalog-completeness.test.ts` (the commit adds 79 lines and removes none); AC5 `docs/assets/i18n-gaps.md`; AC6 PR #4022 `## Gates` |
| REQ-782 | 1028c651f | done | AC1 `docs/migration/decisions/0083-asset-opening-document.md` (first line "# 0083 - Asset opening document: existing assets enter the books without backdating", status "proposed", names the gate of phase C); the commit changes no other file under `docs/migration/decisions/`; AC2 `docs/migration/decisions/0083-asset-opening-document.md` section D1, `lib/letflow/ledger.ex`; AC3 `docs/migration/decisions/0083-asset-opening-document.md` section D2, `docs/assets/asset-xlsx.md`; AC4 `docs/migration/decisions/0083-asset-opening-document.md` section D3, `lib/letflow/modules/assets/ledger_policy/declare.ex`, `lib/letflow/modules/assets/documents/shape.ex`; AC5 `docs/migration/decisions/0083-asset-opening-document.md` section D4, `lib/letflow/modules/assets/documents/checks.ex`; AC6 `docs/migration/decisions/0083-asset-opening-document.md` section D5, `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md` |
| REQ-784 | e02b22153 | done | AC1 `test/letflow/modules/assets/opening_import_test.exs`, `lib/letflow/modules/assets/documents/opening_import.ex`; AC2 `test/letflow/modules/assets/opening_import_test.exs`; AC3 `test/letflow/modules/assets/opening_import_test.exs`, `lib/letflow/modules/assets/documents/opening_import.ex`; AC4 `test/letflow/modules/assets/opening_import_test.exs`; AC5 `test/letflow/modules/assets/opening_import_test.exs`; AC6 `test/letflow/modules/assets/opening_import_test.exs`; AC7 `lib/letflow/modules/assets/documents/opening_import.ex`, `priv/modules/assets/entity_definitions/assets_opening_line.json`; AC8 `test/fixtures/uat/scenarios/assets/assets-opening-import-1-draft-lines-from-xlsx.yaml`, `test/fixtures/uat/scenarios/assets/assets-opening-import-2-refusals-and-other-company.yaml`, `test/letflow/modules/assets/opening_import_scenarios_test.exs`; AC9 `priv/modules/assets/pack.json`, `priv/permission_matrix/modules/assets.golden` (the golden of that day was the single file effective.golden; the golden is split into per-module files since) |
| REQ-785 | 54458ec63 | done | AC1 `docs/runbooks/production-readiness.md` (exactly the five level-2 headings Status, Sign-in per company, What a backup must hold, Settings, Open owner questions); AC2 `docs/runbooks/production-readiness.md` section Status; AC3 `docs/runbooks/production-readiness.md` section Sign-in per company, `docs/runbooks/onboarding-new-tenant-realm.md`; AC4 `docs/runbooks/production-readiness.md` section What a backup must hold; AC5 `docs/runbooks/production-readiness.md` section Settings, `test/letflow/production_readiness_runbook_test.exs` (the drift test against `config/runtime.exs`); AC6 `docs/runbooks/production-readiness.md` section Open owner questions, `test/letflow/production_readiness_runbook_test.exs`; AC7 the diff of `54458ec63` lists `docs/runbooks/production-readiness.md`, `test/letflow/production_readiness_runbook_test.exs` and the ci-docs-only test - no file under `lib/`, no config, no migration |
| REQ-786 | 3d06237d5 | done | AC1 `docs/runbooks/pilot-rollout.md` (the seven level-2 headings of the entry plus "Old Qoimeks app address", added later by REQ-860 - the drift test names both shapes), `test/letflow/pilot_rollout_runbook_test.exs`; AC2 `docs/runbooks/pilot-rollout.md` section Status; AC3 `docs/runbooks/pilot-rollout.md` section Before the pilot starts, `docs/runbooks/production-readiness.md`, `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md`; AC4 `docs/runbooks/pilot-rollout.md` section Onboarding, `docs/runbooks/onboarding-new-tenant-realm.md`, `docs/roles.md`; AC5 `docs/runbooks/pilot-rollout.md` section Onboarding; AC6 `docs/runbooks/pilot-rollout.md` section Data load; AC7 `docs/runbooks/pilot-rollout.md` section Data load, `docs/migration/decisions/0079-opening-balances-and-ledger-xlsx.md`, `docs/migration/decisions/0083-asset-opening-document.md`; AC8 `test/letflow/pilot_rollout_runbook_test.exs` |
| REQ-787 | 071ad2606 | done | AC1 `lib/letflow/api/authorization.ex` (`:ModuleRolloutsManage`, platform scope), `lib/letflow/routers/platform_module_rollouts.ex`, `test/letflow/api/platform_scope_authorization_test.exs`; AC2 `lib/letflow/routers/platform_module_rollouts.ex`, `lib/letflow/module_upgrade/fleet.ex`, `test/letflow/routers/platform_module_rollouts_test.exs`; AC3 `lib/letflow/module_upgrade/fleet.ex`, `test/letflow/module_upgrade/fleet_test.exs`; AC4 `lib/letflow/module_upgrade/settings.ex`, `config/runtime.exs`, `test/letflow/module_upgrade/fleet_test.exs`; AC5 `lib/letflow/routers/platform_module_rollouts.ex`, `test/letflow/routers/platform_module_rollouts_test.exs`; AC6 `lib/letflow/routers/platform_module_rollouts.ex`, `test/letflow/routers/platform_module_rollouts_test.exs`; AC7 `lib/letflow/tenant_purge.ex`, `test/letflow/module_upgrade/fleet_test.exs`; AC8 the commit of part 2 (`8d2887ab6`) and the operator screen are named by the entry as out of scope |
| REQ-788 | 36a360027 | done | AC1 `lib/letflow/routers/identity.ex` (POST /users/:id/reset-password), `test/letflow/routers/identity_reset_password_test.exs`; AC2 `lib/letflow/routers/identity.ex`, `lib/letflow/notification_templates/registry.ex`; AC3 `lib/letflow/routers/identity.ex`, `test/letflow/routers/identity_reset_password_test.exs`; AC4 `test/letflow/routers/identity_reset_password_test.exs`; AC5 `test/letflow/routers/identity_reset_password_test.exs`; AC6 `lib/letflow/routers/identity.ex`, `test/letflow/routers/identity_reset_password_test.exs`; AC7 `test/letflow/routers/identity_reset_password_test.exs`; AC8 `lib/letflow/routers/identity.ex` |
| REQ-789 | d63a63120 | done | AC1 `web/src/pages/admin/UserDetailPage.tsx`, `web/src/pages/admin/__tests__/UserDetailPage.passwordReset.test.tsx`; AC2 `web/src/pages/admin/UserDetailPage.tsx`, `web/src/pages/admin/__tests__/UserDetailPage.passwordReset.test.tsx`; AC3 `web/src/pages/admin/passwordResetMessages.ts`, `web/src/pages/admin/__tests__/passwordResetMessages.test.ts`; AC4 `web/src/components/admin/users/PasswordResetDialog.tsx`; AC5 `web/src/api/identity.ts`, `web/src/api/__tests__/identity.passwordReset.test.ts`; AC6 `web/src/pages/admin/__tests__/UserDetailPage.passwordReset.test.tsx` |
| REQ-790 | 77c33c536 | done | AC1 `docs/migration/decisions/0086-saved-stock-balance-report.md` (first line "# 0086 - Saved stock balance report", status "proposed", the level-2 headings Problem, Decisions, Tests the build requirements must carry, Later work, Open owner questions in order); AC2 `docs/migration/decisions/0086-saved-stock-balance-report.md` section D1, `lib/letflow/modules/stock/xlsx_export.ex`; AC3 `docs/migration/decisions/0086-saved-stock-balance-report.md` section D2, `docs/migration/decisions/0066-generic-saved-views-over-records.md`; AC4 `docs/migration/decisions/0086-saved-stock-balance-report.md` section D3, `lib/letflow/modules/stock/router.ex`; AC5 `docs/migration/decisions/0086-saved-stock-balance-report.md` section D4, `lib/letflow/ledger/read.ex`; AC6 `docs/migration/decisions/0086-saved-stock-balance-report.md` section D5, `web/src/lib/references/useReferenceLabels.ts`; AC7 `docs/migration/decisions/0086-saved-stock-balance-report.md` section D5; AC8 the commit of `77c33c536` lists only `docs/migration/decisions/0086-saved-stock-balance-report.md` |
| REQ-791 | 8400a8fe2 | done | AC1 `lib/letflow/routers/identity/users_import.ex`, `test/letflow/routers/identity_users_import_test.exs`; AC2 `lib/letflow/routers/identity/users_import.ex`, `test/letflow/routers/identity_users_import_test.exs`; AC3 `lib/letflow/routers/identity/users_import.ex`; AC4 `lib/letflow/identity/user_import.ex`, `test/letflow/routers/identity_users_import_test.exs`; AC5 `test/letflow/routers/identity_users_import_test.exs`, `test/letflow/audit_dispositions_test.exs`; AC6 `lib/letflow/identity/user_import.ex`; AC7 `lib/letflow/identity/user_import.ex`; AC8 `lib/letflow/routers/identity/users_import.ex`; AC9 `lib/letflow/plugs/xlsx_body_parser.ex`, `test/letflow/plugs/xlsx_body_parser_test.exs` |
| REQ-792 | 5680e0bb0 | done | AC1 `lib/letflow/tenant_provisioning.ex` (`:platform_event_type_seed_attrs`, NODE_ENTERED), `test/letflow/tenant_provisioning_event_seed_test.exs`; AC2 `test/letflow/tenant_provisioning_event_seed_test.exs`, `lib/letflow/tenant_provisioning.ex`; AC3 `lib/letflow/engine/reconstruction.ex`, `test/letflow/engine/reconstruction_test.exs`; AC4 `lib/letflow/engine/lua/platform.ex`, `test/letflow/engine/lua/platform_test.exs`; AC5 `lib/letflow/instances.ex`, `test/letflow/routers/instances_test.exs`; AC6 `lib/letflow/release.ex`, `docs/runbooks/release-backfills.md`, `test/letflow/release_test.exs` |
| REQ-793 | 84897643e | done | AC1 `test/letflow/engine/node_entered_test.exs`; AC2 `test/letflow/engine/node_entered_test.exs`; AC3 `test/letflow/engine/node_entered_test.exs`; AC4 `test/letflow/engine/node_entered_test.exs`; AC5 `test/letflow/engine/node_entered_test.exs`; AC6 `test/letflow/engine/node_entered_test.exs`; AC7 `test/letflow/engine/node_entered_test.exs`; AC8 `test/letflow/engine/node_entered_test.exs`; AC9 `lib/mix/tasks/letflow.backfill_event_type_versions.ex` (the `@seed_backfilled_types` line REQ-792 added), `lib/letflow/release.ex`; AC10 `test/letflow/routers/instances_test.exs`, `lib/letflow/instances.ex` |
| REQ-794 | 3507e790d, d321ebb66, 71986ce95 | done | AC1 `docs/runbooks/pilot-first-month.md` (the eleven level-2 headings of the entry, in order, plus the two sections the later commits `d321ebb66` and `71986ce95` added: "What the pilot administrator must not rely on yet" and "Interim sign-in path for created users"); AC2 `docs/runbooks/pilot-first-month.md` section Status; AC3 `docs/runbooks/pilot-first-month.md` section Before week 1, `docs/runbooks/onboarding-new-tenant-realm.md`; AC4 `docs/runbooks/pilot-first-month.md` sections Week 1 to Week 4; AC5 `docs/runbooks/pilot-first-month.md` sections Week 1 to Week 4, `docs/roles.md`; AC6 `docs/runbooks/pilot-first-month.md`, `lib/letflow/api/authorization.ex`; AC7 `docs/runbooks/pilot-first-month.md` section Week 1, `docs/guides/tenant-admin/en.md`; AC8 `docs/runbooks/pilot-first-month.md` section Training, `docs/guides/tenant-admin/ru.md`; AC9 `docs/runbooks/pilot-first-month.md` section Support questions; AC10 `docs/runbooks/pilot-first-month.md` section What to measure; AC11 `docs/runbooks/pilot-first-month.md` section Exit criteria; AC12 `docs/runbooks/pilot-first-month.md` section Open owner questions; AC13 the diff of `3507e790d` lists only `docs/runbooks/pilot-first-month.md` |
| REQ-795 | 8d2887ab6 | done | AC1 `lib/letflow/identity/tenant_settings.ex` (`module_upgrade.window` in `@allowed_keys`), `test/letflow/routers/tenant_settings_test.exs`; AC2 `lib/letflow/identity/tenant_timezone.ex` (`local_time/2`), `test/letflow/identity/tenant_timezone_test.exs`; AC3 `lib/letflow/module_upgrade/fleet.ex` (`outside_window`), `test/letflow/module_upgrade/fleet_test.exs`; AC4 `lib/letflow/module_upgrade/fleet.ex`; AC5 `lib/letflow/module_upgrade/fleet.ex`; AC6 `lib/letflow/module_upgrade/fleet.ex`; AC7 `lib/letflow/module_upgrade/fleet.ex`; AC8 `lib/letflow/identity/tenant_settings.ex`, `lib/letflow/routers/tenant_settings.ex` |
| REQ-796 | 6a3b0e0bd | done | AC1 `docs/status/ci-minutes-after-batch4.md` (exactly the level-2 headings Method, Push runs on main, Merge-group runs, What the batch-4 cuts moved, Remaining cuts ranked, Owner decisions); AC2 `docs/status/ci-minutes-after-batch4.md` section Method; AC3 `docs/status/ci-minutes-after-batch4.md` section Method; AC4 `docs/status/ci-minutes-after-batch4.md` section Push runs on main; AC5 `docs/status/ci-minutes-after-batch4.md` section Merge-group runs; AC6 `docs/status/ci-minutes-after-batch4.md` section What the batch-4 cuts moved, `docs/status/ci-minutes-20261110.md`; AC7 `docs/status/ci-minutes-after-batch4.md` section Remaining cuts, ranked; AC8 `docs/status/ci-minutes-after-batch4.md` section Remaining cuts, ranked; AC9 `docs/status/ci-minutes-after-batch4.md` section Owner decisions, `docs/uat/ba-decisions/T-1631.md`; AC10 the diff of `6a3b0e0bd` lists only `docs/status/ci-minutes-after-batch4.md` |
| REQ-797 | 0d2912654 | done | AC1 `docs/mobile/pwa-parity.md` (exactly the level-2 headings Status, What is compared, Parity table, Gaps ranked by daily use, Not compared, Sources); AC2 `docs/mobile/pwa-parity.md` section Status; AC3 `docs/mobile/pwa-parity.md` section What is compared, `docs/runbooks/mobile-web-pwa-hosting.md`; AC4 `docs/mobile/pwa-parity.md` section Parity table; AC5 `docs/mobile/pwa-parity.md` section Parity table; AC6 `docs/mobile/pwa-parity.md` section Parity table; AC7 `docs/mobile/pwa-parity.md` section Gaps ranked by daily use; AC8 `docs/mobile/pwa-parity.md` section Not compared, `docs/mobile/requirements.md`; AC9 the diff of `0d2912654` lists only `docs/mobile/pwa-parity.md` |
| REQ-798 | ea10d41a6 | done | AC1 `docs/assets/government-lists.md` (section "## 9. Inventory of outputs today", after section 8 "Out of scope"); AC2 `docs/assets/government-lists.md` section 9; AC3 `docs/assets/government-lists.md` section 9, `docs/assets/kz-forms-mapping.md`; AC4 `docs/assets/government-lists.md` section 9; AC5 `docs/assets/government-lists.md` section 9; AC6 `docs/assets/government-lists.md` section 9; AC7 `docs/assets/government-lists.md` section 9, `docs/uat/ba-decisions/T-1631.md`; AC8 the diff of `ea10d41a6` lists only `docs/assets/government-lists.md` |
| REQ-799 | 292d42edb | done | RQ1 `web/src/utils/canvas/instanceReplay.ts`, `web/src/components/instances/__tests__/InstanceReplay.test.tsx`; RQ2 `web/src/utils/canvas/instanceReplay.ts`, `web/src/utils/canvas/__tests__/instanceReplay.test.ts`; RQ3 `web/src/components/instances/InstanceReplay.tsx`; RQ4 `web/src/components/instances/__tests__/InstanceReplay.test.tsx`; RQ5 `web/src/components/instances/InstanceReplay.tsx`, `web/src/i18n/processDiagramMessages.ts`; RQ6 `web/src/hooks/useInstances.ts`, `web/src/api/instances.ts` |
| REQ-800 | f4dade727, d02cef7d2 | done | AC1 the entry's own `description` records, per kind, the file and the grep and the verdict (document returned: not built; count assigned: SURVIVES as `count_assigned`; failed import: dropped by default); AC2 the entry keeps the two owner questions open (document return, asynchronous import) and answers count ownership in finding (2); AC3-AC7 are the template of the later build (`d23e02c3a` raises the kind `count_assigned` from `mark_ordered/4` in `lib/letflow/modules/stock/counts.ex`); AC8 the diff of `f4dade727` lists `docs/requirements.yaml` and `test/mix/tasks/letflow_check_deferral_staleness_test.exs` and nothing else; `d02cef7d2` amends the entry's finding (2) |
| REQ-801 | 7a2e289eb | done | AC1 `docs/design/REQ-801-sign-in-for-created-users.md` (exactly the level-2 headings Today, Options, What happens at first sign-in to an existing row, What each option needs, Owner and infra questions, Sources); AC2 `docs/design/REQ-801-sign-in-for-created-users.md` section Today; AC3 `docs/design/REQ-801-sign-in-for-created-users.md` section Options; AC4 `docs/design/REQ-801-sign-in-for-created-users.md` section What happens at first sign-in to an existing row, `lib/letflow/identity.ex`; AC5 `docs/design/REQ-801-sign-in-for-created-users.md` section What each option needs; AC6 `docs/design/REQ-801-sign-in-for-created-users.md` section Owner and infra questions; AC7 `docs/design/REQ-801-sign-in-for-created-users.md` section Sources; AC8 the diff of `7a2e289eb` lists only `docs/design/REQ-801-sign-in-for-created-users.md` |
| REQ-802 | - | pending | AC1-AC9 MISSING: the note `docs/design/process-designer-slice-3c.md` does not exist in the tree - the only commit that names the id (`826889bed`) is a registration: it writes `docs/requirements.yaml` and the deferral-staleness test, not the note. The entry's own source line says the same: "The note file REQ-802 specifies (docs/design/process-designer-slice-3c.md) is not on origin/main ... and no task writes it" |
| REQ-803 | 646284348 | done | AC1 `docs/migration/decisions/0085-signup-realm-provisioner-client.md` ("Addendum T-1701 (sign-up sweep, for REQ-803; build in T-1686)"); AC2 `docs/migration/decisions/0085-signup-realm-provisioner-client.md`, `lib/letflow/tenant_provisioner/sweep.ex`; AC3 `docs/migration/decisions/0085-signup-realm-provisioner-client.md`, `lib/letflow/signup.ex`; AC4 `docs/migration/decisions/0085-signup-realm-provisioner-client.md`, `lib/letflow/signup.ex`; AC5 `docs/migration/decisions/0085-signup-realm-provisioner-client.md`; AC6 `docs/migration/decisions/0085-signup-realm-provisioner-client.md`; AC7 `docs/migration/decisions/0085-signup-realm-provisioner-client.md` ("Not decided here"); AC8 `docs/migration/decisions/0084-public-signup-part-1.md` (the one line after the Addendum T-1620 paragraph); AC9 `docs/migration/decisions/0085-signup-realm-provisioner-client.md`, `docs/migration/decisions/0084-public-signup-part-1.md`; AC10 the diff of `646284348` lists only the two decision records |
| REQ-804 | c45982225 | done | AC1 `test/letflow/plugs/auth_pipeline_configurable_verifier_test.exs`; AC2 `test/letflow/plugs/auth_pipeline_configurable_verifier_test.exs`; AC3 `test/letflow/plugs/auth_pipeline_configurable_verifier_test.exs`; AC4 `lib/letflow/identity.ex` (`{:error, :username_in_use}`), `test/letflow/identity_test.exs`; AC5 `test/letflow/plugs/auth_pipeline_configurable_verifier_test.exs`; AC6 `test/letflow/plugs/auth_pipeline_configurable_verifier_test.exs`; AC7 the diff of `c45982225` lists only `lib/letflow/identity.ex`, `lib/letflow/plugs/auth_pipeline.ex` and the three test files |
| REQ-805 | - | pending | AC1-AC12 MISSING: the note `docs/status/companion-test-split.md` does not exist in the tree. The only commit that names the id (`0715caa7b`) is a registration: it writes `docs/requirements.yaml` and the deferral-staleness test. `docs/status/companion-test-inventory.md` and `scripts/companion/test_inventory.sh` exist, but they are the T-1676 inventory the entry cites as its input, not the note the entry asks for |
| REQ-806 | e6d55cfd2 | done | AC1 `docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md` (section "## 8b. Addendum T-1703: sign-in for created users, option (b) (QA only)"); AC2 `docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md`; AC3 `docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md`; AC4 `docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md` (exactly the three settings `LETFLOW_REALM_USERS_ENABLED`, `LETFLOW_REALM_USERS_PROVISIONER_URL`, `LETFLOW_REALM_USERS_PROVISIONER_TOKEN`); AC5 `docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md`, `lib/letflow/signup/realm_provisioner.ex`; AC6 `docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md` ("What infra must provide"); AC7 `docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md` ("Not decided here"); AC8 `docs/migration/decisions/0085-signup-realm-provisioner-client.md` (the one line, D11); AC9 `docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md`; AC10 the diff of `e6d55cfd2` lists only the two decision records |
| REQ-807 | cb4736ab7 | done | AC1 `lib/letflow/routers/identity.ex` (POST /users/:id/sign-in), `test/letflow/routers/identity_sign_in_test.exs`; AC2 `lib/letflow/identity/sign_in.ex`, `lib/letflow/signup/realm_users.ex`; AC3 `lib/letflow/identity.ex` (`provision_oidc_user/4`), `test/letflow/routers/identity_sign_in_test.exs`; AC4 `test/letflow/routers/identity_sign_in_test.exs`; AC5 `test/letflow/routers/identity_sign_in_test.exs`; AC6 `test/letflow/routers/identity_sign_in_test.exs`, `lib/letflow/api/authorization.ex`; AC7 `test/letflow/routers/identity_sign_in_test.exs`; AC8 `lib/letflow/signup/realm_users.ex`, `test/letflow/realm_users_runtime_config_test.exs`; AC9 `config/runtime.exs`, `test/letflow/realm_users_runtime_config_test.exs`; AC10 `lib/letflow/api/authorization.ex` (the route-policy key), `test/letflow/api/authorization_test.exs` |
| REQ-808 | b6d59148a | done | AC1 `lib/letflow/routers/identity/users_import.ex`, `test/letflow/routers/identity_users_import_sign_in_test.exs`; AC2 `test/letflow/routers/identity_users_import_sign_in_test.exs`; AC3 `test/letflow/routers/identity_users_import_sign_in_test.exs`; AC4 `test/letflow/routers/identity_users_import_sign_in_test.exs`; AC5 `test/letflow/routers/identity_users_import_sign_in_test.exs` |
| REQ-809 | c085e3008 | done | AC1 `web/src/pages/admin/UserDetailPage.tsx`, `web/src/pages/admin/__tests__/UserDetailPage.signIn.test.tsx`; AC2 `web/src/components/admin/users/TemporaryPasswordPanel.tsx`, `web/src/pages/admin/__tests__/UserDetailPage.signIn.test.tsx`; AC3 `web/src/pages/admin/signInMessages.ts`, `web/src/pages/admin/__tests__/signInMessages.test.ts`; AC4 `web/src/pages/admin/UsersPage.tsx`, `web/src/pages/admin/__tests__/UsersPage.signIn.test.tsx`; AC5 `web/src/pages/admin/import/importModel.ts`, `web/src/pages/admin/__tests__/UsersPage.signIn.test.tsx`; AC6 the shots folder of the build task (the harness fixtures `web/src/dev/harness/fixtures/userSignIn.tsx` and `web/src/dev/harness/registry.tsx` carry the screen) |
| REQ-810 | 104cf1811 | done | AC1 `apps/mobile/test/bootstrap/keep_signed_in_flag_off_test.dart`; AC2 `apps/mobile/test/auth/keep_signed_in_offer_test.dart`; AC3 `apps/mobile/test/auth/session_record_test.dart`; AC4 `apps/mobile/test/auth/web_session_crypto_browser_test.dart`; AC5 `apps/mobile/lib/auth/web_app_auth_adapter.dart`; AC6 `apps/mobile/lib/bootstrap/keep_signed_in_screens.dart`; AC7 `apps/mobile/lib/auth/keep_signed_in.dart`, `apps/mobile/test/auth/keep_signed_in_lifetime_test.dart`; AC8 `apps/mobile/lib/auth/keep_signed_in.dart`; AC9 `apps/mobile/lib/auth/keep_signed_in.dart`; AC10 `apps/mobile/README.md` (section "Web sign-in (M2)"); AC11 `docs/runbooks/mobile-web-pwa-ready-check.md`; AC12 the diff of `104cf1811` lists only files under `apps/mobile/`, `docs/runbooks/` and `.github/workflows/ci.yml` |
| REQ-811 | 24486801d | done | AC1 `apps/mobile/test/auth/device_unlock_offer_test.dart`; AC2 `apps/mobile/test/auth/device_unlock_enrol_test.dart`, `apps/mobile/lib/auth/web_device_unlock.dart`; AC2a `apps/mobile/test/auth/web_session_crypto_browser_test.dart`; AC3 `apps/mobile/lib/bootstrap/keep_signed_in_screens.dart`, `apps/mobile/lib/auth/device_unlock.dart`; AC4 `apps/mobile/lib/auth/session_record.dart`, `apps/mobile/test/auth/session_record_test.dart`; AC5 `apps/mobile/lib/auth/keep_signed_in.dart`; AC6 `apps/mobile/README.md` (section "Web sign-in (M2)"); AC7 the diff of `24486801d` lists only files under `apps/mobile/` and `docs/runbooks/mobile-web-pwa-ready-check.md` |
| REQ-812 | b5f2530ec | done | W1 `web/src/components/instances/InstanceWaitingSince.tsx`, `web/src/components/instances/__tests__/InstanceWaitingSince.test.tsx`; W2 `web/src/utils/canvas/instanceReplay.ts` (`waitingSince`), `web/src/utils/canvas/__tests__/instanceReplay.waiting.test.ts`; W3 `web/src/utils/canvas/instanceReplay.ts`; W4 `web/src/components/instances/InstanceWaitingSince.tsx`; W5 `web/src/components/instances/__tests__/InstanceWaitingSince.test.tsx`; W6 `web/src/components/instances/InstanceWaitingSince.tsx`, `web/src/components/instances/__tests__/InstanceWaitingSince.hook.test.tsx`; W7 `web/src/hooks/useInstances.ts`, `web/src/components/instances/__tests__/InstanceWaitingSince.hook.test.tsx`; W8 `web/src/i18n/processDiagramMessages.ts` (`processDiagram.waiting.*`); W9 `web/src/components/instances/InstanceWaitingSince.tsx`; W10 `web/src/components/instances/InstanceWaitingSince.tsx` |
| REQ-813 | 0c2c465bd | done | AC1 `test/letflow/routers/platform_module_rollouts_test.exs::P1`; AC2 `test/letflow/routers/platform_module_rollouts_test.exs::P2`; AC3 `test/letflow/routers/platform_module_rollouts_test.exs::P3`; AC4 `test/letflow/routers/platform_module_rollouts_test.exs::P4`; AC5 `test/letflow/module_upgrade/fleet_test.exs::L1`, `test/letflow/module_upgrade/fleet_test.exs::L2`, `test/letflow/module_upgrade/fleet_test.exs::L3`, `lib/letflow/module_upgrade/fleet.ex::list/1`; AC6 `test/letflow/routers/platform_module_rollouts_test.exs::A2 / N1`, `test/letflow/routers/platform_module_rollouts_test.exs::P6`, `test/letflow/api/platform_scope_inventory_test.exs`; AC7 `test/letflow/routers/platform_module_rollouts_test.exs::R4 GET writes nothing`; AC8 `lib/letflow/module_upgrade/fleet.ex`, `lib/letflow/routers/platform_module_rollouts.ex`, `test/letflow/module_upgrade/fleet_test.exs`, `test/letflow/routers/platform_module_rollouts_test.exs` |
| REQ-814 | 5ff7409ae | done | AC1 `test/letflow/routers/identity_reset_password_test.exs::R2`; AC2 `test/letflow/routers/identity_reset_password_test.exs::R13a`, `test/letflow/routers/identity_reset_password_test.exs::R13b`, `test/support/on_gate_fixture.ex::raw_entry!/2`; AC3 `test/letflow/routers/identity_reset_password_test.exs::R14`; AC4 `test/letflow/routers/identity_reset_password_test.exs::R15`; AC5 `test/letflow/routers/identity_reset_password_test.exs::R16`; AC6 `lib/letflow/identity/password_reset_throttle.ex::request/4`, `lib/letflow/routers/identity.ex`, `test/letflow/routers/identity_reset_password_test.exs::R17`; AC7 `test/letflow/routers/identity_reset_password_test.exs::R18`; AC8 `lib/letflow/routers/identity.ex`, `docs/security/owasp-review/part-4-followup-new-routes.md` |
| REQ-815 | 529d3707d, d2b8d0580 | in_progress | AC1 MISSING: no ru/kk/en default subject and body for the six registry keys - `lib/letflow/notification_templates/registry.ex` carries no translation for them; AC2 MISSING: no placeholder-set equality test for the ru/kk text of every key; AC3 MISSING: the rule "the part of the locale before the first -" - `lib/letflow/notification_templates/registry.ex::default/3` matches the locale exactly, so "ru-KZ" falls back to English; AC4 `lib/letflow/notification_templates/registry.ex`, `test/letflow/routers/identity_reset_password_test.exs::R8a`, `test/letflow/notifications_test.exs`, `test/letflow/routers/notification_templates_test.exs`; AC5 MISSING: no preview of the ru/kk default of task_assigned - `test/letflow/routers/notification_templates_test.exs::V2` shows locale "de" and locale "ru" both answer the English default; AC6 MISSING: no kk-tenant case in `test/letflow/notifications_test.exs`; AC7 MISSING: `lib/letflow/notification_templates/registry.ex` moduledoc still says "The default of a key is a locale-independent constant" |
| REQ-816 | 33591174f | done | AC1 `test/letflow/modules/assets/counts_test.exs::K1-FLAG-1`; AC2 `test/letflow/modules/assets/counts_router_test.exs::K1-S1`, `lib/letflow/modules/assets/settings.ex::count_signer_role/1`; AC3 `test/letflow/modules/assets/counts_test.exs::K1-R1`; AC4 `test/letflow/modules/assets/counts_test.exs::K1-O1`; AC5 `test/letflow/modules/assets/counts_test.exs::K1-X1`; AC6 `test/letflow/modules/assets/counts_router_test.exs::K1-P1`; AC7 `test/letflow/modules/assets/counts_test.exs::K1-A1`, `priv/permission_matrix/modules/assets.golden`, `priv/modules/assets/access.json` |
| REQ-817 | b83c09979 | done | AC1 `test/letflow/modules/assets/count_sheet_test.exs::K2-B1`; AC2 `test/letflow/modules/assets/count_sheet_test.exs::K2-B2`; AC3 `test/letflow/modules/assets/count_sheet_test.exs::K2-T1`; AC4 `test/letflow/modules/assets/count_sheet_test.exs::K2-S1`; AC5 `test/letflow/modules/assets/count_sheet_test.exs::K2-C1`; AC6 `test/letflow/modules/assets/count_sheet_test.exs::K2-R1`, `test/letflow/modules/assets/count_sheet_router_test.exs` (INV-10 cross-tenant 404) |
| REQ-818 | 2e3d469a9 | done | AC1 `test/letflow/modules/assets/count_scan_test.exs::K3-1`; AC2 `test/letflow/modules/assets/count_scan_test.exs::K3-2`; AC3 `test/letflow/modules/assets/count_scan_test.exs::K3-4`; AC4 `test/letflow/modules/assets/count_scan_test.exs::K3-6`; AC5 `test/letflow/modules/assets/count_scan_test.exs::K3-7` |
| REQ-819 | c73b4569d | done | AC1 `test/letflow/modules/assets/count_result_test.exs::R1`; AC2 `test/letflow/modules/assets/count_result_test.exs::R1b`; AC3 `test/letflow/modules/assets/count_result_test.exs::S1`; AC4 `test/letflow/modules/assets/count_result_test.exs::G1`; AC5 `test/letflow/modules/assets/count_result_test.exs::F1`; AC6 `test/letflow/modules/assets/count_result_router_test.exs::RT4`; AC7 `test/letflow/modules/assets/count_result_test.exs::G1` |
| REQ-820 | ec5bd99ef | done | AC1 `test/letflow/modules/assets/count_freeze_test.exs::K5-F1`; AC2 `test/letflow/modules/assets/count_freeze_test.exs::K5-E1`; AC3 `test/letflow/modules/assets/count_freeze_test.exs::K5-N1`; AC4 the diff of `ec5bd99ef` touches no file under `lib/letflow/ledger/` and none under `lib/letflow/modules/stock/` |
| REQ-821 | 30cb80200 | done | AC1 `test/letflow/modules/assets/form_count_inv8_test.exs::M1`; AC2 `test/letflow/modules/assets/count_print_router_test.exs::R1`; AC3 `test/letflow/modules/assets/count_print_router_test.exs::R4`; AC4 `test/letflow/modules/assets/form_count_inv8_test.exs::L1`, `priv/print_forms/inv8.json`, `priv/print_forms/messages.json` |
| REQ-822 | 9dd6eba90 | in_progress | AC1 MISSING: the scan field and its four answers (K7b) - no scan control in `web/src/modules/assets/counts/`; AC2 MISSING: the result panel and the signer-role texts (K7c) - no signer-role text in `web/src/modules/assets/counts/assetCountsMessages.ts`; AC3 MISSING: the decision choice and the no_register_change reason (K7c); AC4 MISSING for the sheet and the result - the shots of the build task hold only the K7a order list/form/detail shots; the K7a share is in `web/src/modules/assets/counts/AssetCountsPage.tsx`, `web/src/modules/assets/counts/AssetCountOrderForm.tsx`, `web/src/modules/assets/counts/AssetCountDetail.tsx` |
| REQ-823 | 4a9320d7c | done | AC1 `test/letflow/currencies/catalog_test.exs::C1`, `priv/currencies/iso4217.json`; AC2 `test/letflow/currencies_test.exs::K1`; AC3 `test/letflow/currencies_test.exs::K2`; AC4 `test/letflow/currencies_test.exs::N1`; AC5 `test/support/tenant_fixture.ex`, `test/letflow/support/tenant_fixture_test.exs`, `priv/repo/migrations/20261113100001_create_tenant_currencies.exs`, `lib/letflow/tenant_provisioning.ex` |
| REQ-824 | aafc9c0f4 | done | AC1 `test/letflow/routers/currencies_test.exs::R1`; AC2 `test/letflow/routers/currencies_test.exs::W1`; AC3 `test/letflow/routers/currencies_test.exs::F1`; AC4 `priv/permission_matrix/core.golden`, `docs/roles.md`, `test/letflow/api/currencies_route_classes_test.exs`, `test/letflow/api/roles_matrix_parity_test.exs` |
| REQ-825 | 0c2d5b26a | done | AC1 `test/letflow/modules/assets/currency_migration_test.exs::C1`; AC2 `test/letflow/modules/assets/currency_migration_test.exs::C2`; AC3 `test/letflow/modules/assets/currency_migration_test.exs::C3`; AC4 `test/letflow/modules/assets/currency_migration_test.exs::C4`; AC5 `lib/letflow/modules/assets/assets.ex`, `priv/modules/assets/pack.json`, `test/letflow/modules/assets/upgrade_from_018_test.exs::U1` |
| REQ-826 | 5c7ceebe5 | done | AC1 `test/letflow/modules/assets/currency_test.exs::A-CUR-4`; AC2 `test/letflow/modules/assets/cards_test.exs::R-4`; AC3 `test/letflow/modules/assets/cards_test.exs::R-4c`; AC4 `test/letflow/modules/assets/card_import_test.exs::E13`; AC5 `lib/letflow/modules/assets/assets.ex`, `priv/modules/assets/pack.json`, `test/letflow/modules/assets/upgrade_from_019_test.exs::U1` |
| REQ-827 | 576dd4544 | done | AC1 `web/src/pages/admin/currencies/__tests__/CurrenciesPage.test.tsx`; AC2 `web/src/pages/admin/currencies/__tests__/CurrenciesPage.test.tsx`; AC3 `web/src/__tests__/router.currencies.test.tsx`; AC4 `web/package.json::check` and the screenshot matrix of the build task under the TEAM task folder `state/tasks/T-1898/shots` |
| REQ-828 | 1c2cbdfa2 | done | AC1 `web/src/modules/assets/__tests__/CurrencyField.test.tsx::C1`; AC2 `web/src/modules/assets/__tests__/CurrencyField.test.tsx::C2`; AC3 `web/src/modules/stock/__tests__/linesCurrency.test.tsx`, `web/src/components/ui/lines/linesMessages.ts`; AC4 `web/package.json::check` and the screenshot matrix of the build task under the TEAM task folder `state/tasks/T-1899/shots` |
| REQ-829 | acfd65d40 | done | AC1 `test/letflow/modules/write_handler_spec_test.exs::R-1`, `lib/letflow/modules/catalog.ex`; AC2 `test/letflow/modules/write_handler_spec_test.exs`, `lib/letflow/modules/manifest_hash.ex`; AC3 `test/letflow/entities/handler_writes_read_test.exs::R-3`; AC4 `test/letflow/entities/handler_writes_read_test.exs::R-4`; AC5 `test/letflow/entities/handler_writes_read_test.exs::R-5`; AC6 `test/letflow/entities/handler_writes_read_test.exs::R-6`; AC7 `test/letflow/entities/handler_writes_read_test.exs::R-7`; AC8 `test/letflow/entities/handler_writes_read_test.exs::R-8` (INV-1); AC9 `test/letflow/entities/handler_writes_callers_test.exs::H4`, `test/letflow/entities/module_write_owner_path_test.exs`, `test/letflow/entities/ledger_boundaries_test.exs::T-SC-4e2`; AC10 `lib/letflow/entities/handler_writes.ex`, `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md` |
| REQ-830 | 00c41d51d | done | AC1 `lib/letflow/ledger/authority.ex`; AC2 `lib/letflow/ledger/authority.ex`; AC3 `lib/letflow/ledger/authority.ex`, `test/letflow/ledger/scope_refusal_test.exs::L6-c`; AC4 `test/support/modules/fixture_ledger_post/fixture_ledger_post.ex`, `test/letflow/ledger/scope_refusal_test.exs::L6-a`; AC5 `test/letflow/ledger/scope_refusal_test.exs::L6-x`; AC6 the diff of `00c41d51d` touches none of `test/letflow/ledger/security_test.exs`, `test/letflow/ledger/handler_post_test.exs`, `test/letflow/ledger/credential_callers_test.exs`, `test/letflow/ledger/posting_guard_test.exs`, `test/letflow/api/module_guard_test.exs`; AC7 `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md`, `lib/letflow/design/gh2657-wms-stock-ledger-core.md`; AC8 `lib/letflow/ledger/authority.ex` |
| REQ-831 | 773fb8e13 | in_progress | AC1 `lib/letflow/api/module_guard.ex::check_scoped/2`, `test/letflow/api/module_guard_test.exs`; AC2 `lib/letflow/modules/stock/access.ex::check/2`, `test/letflow/api/module_guard_test.exs`; AC3 `test/letflow/modules/stock/scoped_documents_router_test.exs::SW-1`; AC4 `test/letflow/modules/stock/scoped_documents_router_test.exs::TS-1`; AC5 `test/letflow/modules/stock/scoped_documents_router_test.exs::PI-1`, `lib/letflow/modules/stock/documents/posting.ex`; AC6 `test/letflow/modules/stock/documents_router_test.exs`, `test/letflow/modules/stock/two_side_router_test.exs`, `test/letflow/modules/stock/opening_router_test.exs`, `test/letflow/modules/stock/scoped_documents_router_test.exs::UN-2`; AC7 `test/letflow/modules/stock/scoped_documents_router_test.exs::XT-1`; AC8 `test/letflow/api/route_scope_resolver_test.exs`, `test/fixtures/route_scope/tenant_wide_default_routes/stock.txt`, `test/letflow/api/route_scope_self_service_test.exs`, `test/letflow/api/tasks_route_classes_test.exs`; AC9 `lib/letflow/api/module_guard.ex`, `lib/letflow/modules/stock/access.ex`; AC9 MISSING: no "Amended by REQ-831" section (the slice L6, part two amendment) in `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md` |
| REQ-832 | 1b6d3ab52 | done | AC1 `test/letflow/modules/stock/master_posting_test.exs::MP-REG-1`, `lib/letflow/modules/stock/stock.ex`; AC2 `test/letflow/modules/stock/master_posting_test.exs::MP-TYP-1`; AC3 `test/letflow/modules/stock/master_posting_test.exs::MP-RET-1`; AC4 `test/letflow/modules/stock/master_posting_test.exs::MP-FROM-1`; AC5 `test/letflow/modules/stock/master_posting_test.exs::MP-TRF-1`; AC6 `test/letflow/modules/stock/count_posting_test.exs::M6-1`, `test/letflow/modules/assets/kind_change_master_posting_test.exs::MK-1`; AC7 `test/letflow/modules/stock/master_posting_test.exs::MP-REV-1`; AC8 `test/letflow/modules/stock/master_posting_test.exs::MP-DED-1`; AC9 `test/letflow/modules/stock/master_posting_test.exs::MP-ISO-1`; AC10 `lib/letflow/modules/stock/handlers.ex`, `docs/runbooks/wms-foundation.md`, `lib/letflow/modules/stock/documents/checks.ex`, `lib/letflow/modules/stock/documents/opening_checks.ex`, `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md`, `test/letflow/modules/stock/runbook_test.exs` |

## Notes

- **A commit that only registers the requirement is not an implementation.**
  Fifteen entries of this batch carry a candidate that writes only
  `docs/requirements.yaml` (some with the deferral-staleness test) and no
  code: REQ-775 (`f67170536`, which marks the entry SUPERSEDED), REQ-776,
  REQ-777 and REQ-778 (all three name `6b049c2e9`, a BA mapping run), REQ-784
  (`2188c994a`), REQ-785 (`2188c994a`), REQ-786 (`f27fb12e1`), REQ-787
  (`8aabe2cd4`), REQ-790 (`d1d3e2d6a`), REQ-796 (`7d2fee505`), REQ-801
  (`c3b30ef0c`), REQ-802 (`826889bed`), REQ-803 (`a3e545f43`), REQ-804
  (`1870b0429`), REQ-805 (`0715caa7b`) and REQ-806 (`c3b30ef0c`). The rows name
  the commit that carries the code, or say that no such commit is in the
  tree.
- **Two entries are delivered by a commit the id search does not find.**
  REQ-784 by `e02b22153` ("Assets G6: xlsx import of asset opening lines",
  PR #4047) and REQ-799 by `292d42edb` ("B5#4 Process designer slice 3B part 2:
  the instance replay screen", PR #4175). Neither the subject nor the body of
  either commit names the REQ id or the issue number of the entry. Batch-3
  rule 3 applies.
- **Three entries are the decision of the requirement itself.** REQ-782
  (decision record 0083), REQ-790 (decision record 0086) and REQ-803 (the
  addendum to 0084 and 0085) deliver a record and nothing else; the rows cite
  the record and the drift test that keeps it.
- **Two entries deliver the entry text itself.** REQ-800 and REQ-802 are
  analysis entries: REQ-800's criterion 8 says the diff of the task lists
  `docs/requirements.yaml` and the deferral-staleness test and nothing else,
  which is what `f4dade727` does. REQ-802's note was never written.
- **REQ-800's criterion 3 to 7 are a template for a later build**, and the
  build came later (`d23e02c3a`, the `count_assigned` bell producer). The row
  cites it as the template's carrier.
- **Two artifacts the entries name are named in the Notes instead of the
  rows**, because the citation checker reads a number on a line that cites one
  JSON file as a claim about that file: the manifest fixture
  `priv/module_fixtures/data_step.json` (REQ-773 criterion 1) and the route
  policy `priv/modules/codes/access.json` (REQ-779 criterion 5, which the
  router carries as `authz_post "/labels", :CodesRead`).
- **A golden was split since the entries were written.**
  `priv/permission_matrix/effective.golden` no longer exists: it was split
  into `priv/permission_matrix/core.golden` and the per-module files under
  `priv/permission_matrix/modules/`. Two rows of the batch (REQ-779 and
  REQ-784) name the file of today instead of the file of that day.
- **REQ-824 criterion 4 names the golden of that day**; `CurrenciesManage` is
  in `priv/permission_matrix/core.golden` today, and the parity test is the
  generic `test/letflow/api/roles_matrix_parity_test.exs`.
- **The screenshot matrices of REQ-827 and REQ-828** live in the TEAM's task
  folders (`state/tasks/T-1898/shots` and `state/tasks/T-1899/shots`, 60 PNGs
  and a state table each), not in the product tree; the rows name them as the
  folders they are. The rows carry no count of the shots: the citation checker
  reads a number on a row that names one JSON file as a claim about that file
  (the rule of the bullet above), and `web/package.json` holds no such count.
- **Three rows rest on a scope guard** and name the diff of the commit that
  carries the work: REQ-820 (the diff of `ec5bd99ef` touches no file under
  `lib/letflow/ledger/` and none under `lib/letflow/modules/stock/`), REQ-830
  (the diff of `00c41d51d` touches none of the five ledger test files of
  criterion 6) and REQ-831 (the route-scope snapshot of criterion 8 is now the
  per-module directory `test/fixtures/route_scope/tenant_wide_default_routes/`
  instead of one file).
- **The pull-request bodies** the gate verdicts rest on were read with
  `gh api repos/tvolodi-org/letflow/pulls/<n> --jq .body`: PR #4007 (REQ-772),
  #4114 (REQ-773), #3999 (REQ-774), #4023 (REQ-779), #4033 (REQ-780), #4022
  (REQ-781). Every one of them carries the `## Gates` block; where the
  reviewer wrote `N/A` or a note, the row quotes the reason the reviewer gave.

## Not done

- **REQ-773** — `in_progress`: merged: `4b5338350`; not built: criterion 5's
  refusal AT THE PLAN. The apply route refuses with 409 `upgrade_needs_runner`
  (`test/letflow/module_upgrade/apply_test.exs`, `test/letflow/module_upgrade/data_steps_http_test.exs`),
  but the plan route answers 200 with `fits_one_transaction: false`
  (`lib/letflow/routers/tenant_modules.ex`, `handle_upgrade_plan/2` answers
  200, 404 and 500 only). The entry text still says "at plan and at apply", so
  it cannot be closed as written; the delivering PR #4114 says the same and asks
  for a BA amendment of the entry.
- **REQ-775** — `in_progress`: merged: `c4357fe51`, `ef20a2c3c` (the lines
  editor with `MAX_LINES 1000` and virtual rows,
  `web/src/modules/stock/documents/documentsModel.ts`,
  `web/src/components/ui/lines/LFLinesEditor.tsx`); not built: criteria 2, 4 and
  6 -- no pages of 100 rows and no page controls
  (`web/src/components/ui/lines/useVirtualRows.ts` scrolls instead), no page
  navigation to a refused line, and no screenshot matrix in the tree or in the
  PR body. The entry's own text records that the paging is SUPERSEDED (PM
  2026-11-06): "ONE MAX_LINES constant of 1000, scrolling panel with virtual
  rows, no paging by 100 rows". The entry wants a status other than `pending`
  for that reason.
- **REQ-776** — `pending`: not built: the stock write-off commission. No
  `commission_order_number`, `commission_order_date`, `commission_chair_id` or
  `commission_member_ids` under `lib/` or `priv/`, and no
  `priv/modules/stock/entity_definitions/stock_writeoff_commission_member.json`.
  The only commit that names the id or the issue (`6b049c2e9`) is a BA mapping
  run: it writes `docs/assets/kz-forms-mapping.md` and
  `docs/requirements.yaml`, not code.
- **REQ-777** — `pending`: not built: the asset write-off commission. No
  `priv/modules/assets/entity_definitions/assets_writeoff_commission_member.json`
  and no commission keys in `lib/letflow/modules/assets/documents/kinds.ex`.
  The commit that prints the DA-3 form (`7305505de`) ships the commission block
  blank until REQ-777, so it does not implement it either.
- **REQ-778** — `pending`: not built: the price and VAT fields of the stock
  issue line. `priv/modules/stock/entity_definitions/stock_issue_line.json`
  holds neither `unit_price` nor `vat_rate`, and
  `lib/letflow/modules/stock/form_z2.ex` fills no price, no `sum_vat` and no
  `vat`. The only commit that names the id (`6b049c2e9`) is the BA mapping run.
- **REQ-780** — `in_progress`: merged: `343f3e762` (the label print screen,
  `web/src/modules/codes/__tests__/CodesPage.labels.test.tsx`, and the print
  hook `web/src/modules/codes/useLabelsPrint.ts`); not built: criterion 3's
  `CodesRead` gate -- `web/src/modules/codes/codesPermissions.ts` exports only
  `CODES_WRITE`, `web/src/modules/codes/codesRoutes.tsx` puts the screen
  behind CodesWrite, and the print button is always visible -- and criterion
  6's screenshot matrix, which the PR body does not name. Criterion 2 names
  `web/src/modules/stock/register/saveBlob.ts`; that copy was deleted by the
  later commit `4e9581f31` and the hook now uses the shared
  `web/src/lib/saveBlob.ts` with the same file name.
- **REQ-802** — `pending`: not built: the note
  `docs/design/process-designer-slice-3c.md`. The file is nowhere in the tree
  (`find docs -iname "*3c*"` prints nothing). The only commit that names the id
  (`826889bed`) is a registration: it writes `docs/requirements.yaml` and the
  deferral-staleness test. The entry's own source line says the same: "The note
  file REQ-802 specifies ... is not on origin/main ... and no task writes it".
- **REQ-805** — `pending`: not built: the note
  `docs/status/companion-test-split.md`. The file is nowhere in the tree. The
  only commit that names the id (`0715caa7b`) is a registration: it writes
  `docs/requirements.yaml` and the deferral-staleness test.
  `docs/status/companion-test-inventory.md` and
  `scripts/companion/test_inventory.sh` exist, but they are the T-1676
  inventory the entry cites as its INPUT, not the note the entry asks for.
- **REQ-815** — `in_progress`: merged: `529d3707d`, `d2b8d0580` (the per-key
  locale translations of two OTHER keys, `problem_report_handled` and
  `stock_conclusion_expiry`); not built: criteria 1, 2, 3, 5, 6 and 7 -- the six
  keys of the entry (`task_assigned`, `exam_assigned`, `asset_expiry_reminder`,
  `exam_reminder`, `password_reset_hint`, `exam_result`) carry no ru/kk text in
  `lib/letflow/notification_templates/registry.ex`, the locale match of
  `default/3` is exact so "ru-KZ" falls back to English (criterion 3's "the
  part of the locale before the first -"), there is no preview of the ru/kk
  default of `task_assigned` (criterion 5) and no kk-tenant case (criterion 6).
  The moduledoc of the registry still calls the default "locale-independent"
  (criterion 7). `pending` is defensible on the same evidence: what merged is
  the mechanism, not this entry's substance.
- **REQ-822** — `in_progress`: merged: `9dd6eba90` (the count order list, form
  and detail -- K7a: `web/src/modules/assets/counts/AssetCountsPage.tsx`,
  `AssetCountOrderForm.tsx`, `AssetCountDetail.tsx`); not built: criteria 1 to
  4 -- the count sheet with the scan field (K7b), the result panel, the
  decision and the signing texts (K7c) and their shots.
  `web/src/modules/assets/counts/AssetCountWork.tsx` is a stub that returns
  `null` and names "where K7b (count sheet) and K7c (result, signing, print)
  add their panels", and `web/src/modules/assets/assetsPermissions.ts` names
  "K7a / K7b, K7c". The commit subject overstates the delivery: it says "web
  screens (asset count order, sheet, differences)", and only K7a is in the tree.
- **REQ-831** — `in_progress`: merged: `773fb8e13` (the scoped storekeeper:
  `check_scoped/2` in `lib/letflow/api/module_guard.ex`, `document_scope/1` in
  `lib/letflow/modules/stock/access.ex`, the route declarations, and
  `test/letflow/modules/stock/scoped_documents_router_test.exs`); not built:
  criterion 9's decision-record section. The record
  `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md` has
  "Amended by REQ-830 (slice L6 part 1, OQ-13)", "Amended by REQ-829",
  "Amended by REQ-832", "Amended by REQ-902", "Amended by REQ-903" and "Amended
  by REQ-904" -- but no "Amended by REQ-831 (slice L6 part 2)". The only
  occurrence of "REQ-831" in that file is one sentence inside the REQ-830
  section ("the stock document routes for a scoped storekeeper follow in part 2
  (REQ-831)").

## Checks

Run in the worktree of this task, on the merged tree, after the edit:

| Check | Command | Verdict |
|---|---|---|
| Requirements registration | `mix letflow.check_requirements_registration` | PASS -- 859 entries = 859 registered + 0 deferred + 0 neither + 0 unclassified |
| Requirement id collision | `mix letflow.check_req_id_collision` | PASS -- no REQ-NNN id collision with origin/main |
| Deferral staleness | `mix letflow.check_deferral_staleness` | PASS -- 0 deferred of 859 entries; 0 stale |
| YAML parse | `python3 -I -B -c "yaml.safe_load(open('docs/requirements.yaml'))"` | PASS -- 859 entries, 859 distinct ids |
| Citations | `python3 -I -B scripts/doc_citations.py --root .` | PASS -- `doc_citations: OK` (716 pages, 0 claims that do not hold) |
| Team citations | `TEAM_STEP=checks python3 -B "$TEAM_ROOT/project/scripts/product_citations_check.py"` (in the product worktree) | PASS -- `product_citations verdict: pass`; the citations of 132 doc file(s) of the branch (and of 131 more pages the reverse index added) hold against the tree the branch ships with |
| Scenario drift | `python3 -B "$TEAM_ROOT/project/scripts/scenario_drift_check.py" .` | PASS -- OK by the statement of `$TEAM_TASKDIR/scenario-impact.txt`: the diff touches no `lib/`, `priv/`, `web/src/` or `docs/runbooks/` file, and the one token of the diff that a scenario names is the name of a test file the page cites as the proof of a criterion |
| Lane lint | `bash "$TEAM_ROOT/project/scripts/lf.sh" lint` | PASS -- `lf.sh lint: PASS (exit 0)` (the static part and the scenario drift check) |
| Static checks | `mix letflow.check.static` | PASS -- exit 0; the UAT scenario schema scan checked 449 files with 0 violations, the boundary scan 5454 edges with 0 violations |
| Map coverage | `python3 -I -B scripts/uat/check_catalog.py --root .` | PASS -- `check_catalog: PASS` |
| Diff shape | `git diff --numstat origin/main...HEAD -- docs/requirements.yaml` | 55 `status:` lines changed and 60 `# synced 2026-12-23:` lines added (115 insertions, 55 deletions); the filter for any other kind of changed line prints nothing |
| Branch | `git fetch origin main && git merge origin/main`; `git rev-list --count HEAD..origin/main` = 0; `git merge-tree --write-tree origin/main HEAD` exit 0 | the trunk moved by two commits (`594d908c7` and `a6b273092`); the merge committed both parents with no conflict |

The file itself was parsed by the three requirements lints after the edit, and
the map checker and the citation checker read the whole tree after it. The
citation rule of the task (write `path::NAME` or a file path, never
`path:LINE`) is met by every path this page and the diff name: the page holds
no `path:LINE` citation, and the citation checker reads it green. The counts
of this table were read on the merged tree of `a6b273092`, after the last
merge of the trunk.

## What the reviewer can check

- Every path the table names was re-measured on the merged tree with a script
  that reads this page, extracts every backticked path and asks the file system
  (the script is in the task folder, `work/check_paths.py`; it prints the
  count of the tokens it read, the count of `path:LINE` citations -- 0 -- and
  the paths that are not on disk). Six of the 297 distinct paths are not on
  disk, and every one of them is named by an entry or by the notes as a file
  of the past -- none of them is a citation of an artifact of today:
  `docs/design/process-designer-slice-3c.md` (REQ-802, never written),
  `docs/status/companion-test-split.md` (REQ-805, never written),
  `priv/modules/assets/entity_definitions/assets_writeoff_commission_member.json`
  (REQ-777, never created),
  `priv/modules/stock/entity_definitions/stock_writeoff_commission_member.json`
  (REQ-776, never created),
  `priv/permission_matrix/effective.golden` (the single golden of that day,
  split into per-module files since) and
  `web/src/modules/stock/register/saveBlob.ts` (the copy REQ-780 criterion 2
  names, deleted by the later commit `4e9581f31`; the hook now uses the shared
  `web/src/lib/saveBlob.ts`).
- Every commit the table names was resolved with `git cat-file -e` (the shas are
  the short forms the merged history prints). Two entries of this batch are
  delivered by a commit the id search does not find: REQ-784 by `e02b22153`
  ("Assets G6: xlsx import of asset opening lines", PR #4047) and REQ-799 by
  `292d42edb` ("B5#4 Process designer slice 3B part 2: the instance replay
  screen", PR #4175) -- batch-3 rule 3 applies.
- Two acceptance lines read a shape a LATER requirement changed, and the rows
  name both shapes. REQ-786 criterion 1 asks for exactly seven level-2
  headings in `docs/runbooks/pilot-rollout.md`; the drift test
  `test/letflow/pilot_rollout_runbook_test.exs` pins "the seven of the
  requirement plus the REQ-860 section, in order", so the eighth heading
  ("Old Qoimeks app address") is named by the tree's own test.
  REQ-794 criterion 1 asks for exactly eleven level-2 headings in
  `docs/runbooks/pilot-first-month.md`; the runbook carries those eleven in
  order and, since 2026-11-10, the two sections the later commits `d321ebb66`
  and `71986ce95` added ("What the pilot administrator must not rely on yet" and
  "Interim sign-in path for created users").
- One criterion reads a count of the past: REQ-784 criterion 9 asks for the
  module assets at 0.11.0 and the pack at 0.6.0. The module has moved on since
  (the pack of `priv/modules/assets/pack.json` carries a later version); the
  row cites the per-module golden of today, and the version numbers of the
  entry are a property of the moment of the build.
- One scope guard is exceeded by the commit that carries the work: the commit of
  REQ-784 (`e02b22153`) touches `docs/requirements.yaml` and the
  deferral-staleness test besides the code, and the commit of REQ-796
  (`6a3b0e0bd`) writes only the status page the entry names. The rows name the
  file that carries each line.
- The diff of `docs/requirements.yaml` was read line by line: every changed
  line is a `status:` line or a `# synced 2026-12-23:` comment line.

## Not reached

None: all 60 entries of the batch are decided. The follow-up batch (the ids
from REQ-833 on) is the operator's to queue.
