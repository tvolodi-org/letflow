# Walk coverage of the implemented BP rows (2026-12-23)

One read-only pass over the business-process map and the UAT corpus: which implemented
business-process rows name a scenario file inside it, and which name none. The list of the
rows that name none is the input of the operator and the PM for the night batch of browser
walks (at most five new walk files per night).

Nothing else was touched: no scenario file, no code and no map row. The numbers below come
from one script (standard library only) over the tree of this branch.

## Counts per area

| Area | Implemented rows | With a browser walk | With only a process/chain scenario | With no scenario | Of those: a web screen | a mobile screen | no screen |
|---|---|---|---|---|---|---|---|
| stock | 55 | 9 | 41 | 5 | 0 | 3 | 2 |
| assets | 20 | 2 | 17 | 1 | 0 | 0 | 1 |
| tenant-admin | 38 | 14 | 9 | 15 | 6 | 0 | 9 |
| platform | 42 | 13 | 26 | 3 | 2 | 0 | 1 |
| hr | 8 | 3 | 1 | 4 | 4 | 0 | 0 |
| maintenance | 20 | 0 | 16 | 4 | 0 | 0 | 4 |
| mes | 11 | 0 | 2 | 9 | 1 | 0 | 8 |
| master | 17 | 2 | 14 | 1 | 0 | 0 | 1 |
| procurement | 16 | 3 | 11 | 2 | 0 | 0 | 2 |
| designer | 33 | 0 | 32 | 1 | 0 | 0 | 1 |
| exam | 13 | 0 | 13 | 0 | 0 | 0 | 0 |
| **total** | 273 | 46 | 182 | 45 | 13 | 3 | 29 |

## (a) Rows with a browser walk

A browser walk file names the row inside itself: these rows are walked today.

### stock

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-STOCK-01` | Receive goods | test/uat/browser/BP-STOCK-01-receive-goods-ui.json | test/uat/processes/BP-01-receive-goods.json | - |
| `BP-STOCK-09` | Count order: issue, count on the sheet, close | test/uat/browser/BP-STOCK-09-10-count-order-ui.json | test/uat/processes/BP-10-formal-count-order.json | - |
| `BP-STOCK-10` | Count: sign the sheet, differences, sign, post | test/uat/browser/BP-STOCK-09-10-count-order-ui.json | - | - |
| `BP-STOCK-17` | Voice or typed draft of a document | test/uat/browser/BP-STOCK-17-voice-draft-ui.json | - | - |
| `BP-STOCK-47` | Voice fill of a stock document form (mobile voice panel) | test/uat/browser/BP-STOCK-47-voice-fill-ui.json | - | - |
| `BP-STOCK-53` | Units and ids shown by code and name, never a raw UUID (sweep) | test/uat/browser/BP-STOCK-53-unit-labels-ui.json | - | - |
| `BP-STOCK-57` | Keep the register of import and export conclusions | test/uat/browser/BP-STOCK-17-voice-draft-ui.json, test/uat/browser/BP-STOCK-47-voice-fill-ui.json, test/uat/browser/BP-STOCK-57-conclusions-ui.json | test/uat/processes/BP-STOCK-57-conclusions.json, test/uat/processes/BP-STOCK-59-conclusion-scan.json | - |
| `BP-STOCK-58` | Warn before an import or export conclusion ends | test/uat/browser/BP-STOCK-58-conclusion-warning-ui.json | test/uat/processes/BP-STOCK-57-conclusions.json, test/uat/processes/BP-STOCK-58-conclusion-warning.json | - |
| `BP-STOCK-59` | Keep the scan of the conclusion with the record | test/uat/browser/BP-STOCK-59-conclusion-scan-ui.json | test/uat/processes/BP-STOCK-59-conclusion-scan.json | - |

### assets

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-ASSETS-07` | Change of kind: a stock item becomes an asset | test/uat/browser/seed-stock-balance-ui.json | - | - |
| `BP-ASSETS-10` | Find, correct and discard a draft asset document | test/uat/browser/BP-ASSETS-10-asset-document-draft-ui.json | test/uat/processes/BP-ASSETS-11-12-asset-count-decisions-signing.json | - |

### tenant-admin

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-TENANT-ADMIN-02` | See my access, modules and the first screen | test/uat/browser/BP-TENANT-ADMIN-19-first-admin-installs-module.json, test/uat/browser/BP-TENANT-ADMIN-19-install-modules-in-order.json | test/uat/processes/BP-TENANT-ADMIN-02-see-my-access-and-modules.json | - |
| `BP-TENANT-ADMIN-03` | Create and maintain a user of the company | test/uat/browser/BP-TENANT-ADMIN-19-first-admin-installs-module.json | - | - |
| `BP-TENANT-ADMIN-05` | Give a user a sign-in or send a password reminder | test/uat/browser/BP-TENANT-ADMIN-05-sign-in-and-password-reminder-ui.json | - | - |
| `BP-TENANT-ADMIN-08` | Manage groups and their members | test/uat/browser/BP-TENANT-ADMIN-08-groups-and-members-ui.json | - | - |
| `BP-TENANT-ADMIN-14` | Issue and revoke an API token | test/uat/browser/BP-TENANT-ADMIN-14-token-issue-and-revoke-ui.json | - | - |
| `BP-TENANT-ADMIN-16` | Set company settings and appearance | test/uat/browser/BP-TENANT-ADMIN-16-company-settings-ui.json | - | - |
| `BP-TENANT-ADMIN-19` | Install, set up, upgrade and remove modules and solutions | test/uat/browser/BP-TENANT-ADMIN-19-first-admin-installs-module.json, test/uat/browser/BP-TENANT-ADMIN-19-install-modules-in-order.json | test/uat/processes/BP-TENANT-ADMIN-19-install-and-upgrade-modules.json, test/uat/processes/SEC-EXAM-02-managed-types-not-writable.json | - |
| `BP-TENANT-ADMIN-20` | Switch the four-eyes rule per process step | test/uat/browser/BP-TENANT-ADMIN-20-approval-rules-ui.json | - | - |
| `BP-TENANT-ADMIN-21` | Same person approving: separation of duties at claim and completion | test/uat/browser/seed-second-approver-ui.json | - | - |
| `BP-TENANT-ADMIN-25` | My settings and problem reports | test/uat/browser/BP-TENANT-ADMIN-25-my-settings-and-reports-ui.json | - | - |
| `BP-TENANT-ADMIN-26` | Edit notification templates and read the delivery log | test/uat/browser/BP-TENANT-ADMIN-26-notification-templates-ui.json | - | - |
| `BP-TENANT-ADMIN-29` | Define number sequences for documents | test/uat/browser/BP-TENANT-ADMIN-29-number-sequences-ui.json | - | - |
| `BP-TENANT-ADMIN-32` | Work my tasks in My Tasks | test/uat/browser/BP-TENANT-ADMIN-32-task-list-filter-and-sort.json | test/uat/processes/BP-TENANT-ADMIN-32-my-tasks-read-and-unknown-task.json | - |
| `BP-TENANT-ADMIN-49` | Define a custom role (a named bundle of grantable permissions) | test/uat/browser/BP-TENANT-ADMIN-49-custom-role-hr-clerk-ui.json | - | - |

### platform

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-PLATFORM-01` | Register a tenant (company) through the registration process and look it up | test/uat/browser/BP-PLATFORM-01-first-admin-reset-ui.json | test/uat/processes/BP-PLATFORM-01-register-tenant.json, test/uat/processes/BP-PLATFORM-02-tenant-lifecycle-process.json, test/uat/processes/BP-PLATFORM-05-onboarding-records.json, test/uat/processes/BP-PLATFORM-14-promote-process.json, test/uat/processes/BP-PLATFORM-24-definition-drives-execution.json, test/uat/processes/BP-PLATFORM-25-designer.json, test/uat/processes/BP-PLATFORM-26-no-bypass.json, test/uat/processes/BP-QOIMEKS-P7-dry-run.json | - |
| `BP-PLATFORM-05` | Onboard a company (register, bind identity realm, pending administrators) | test/uat/browser/BP-PLATFORM-05-first-admin-invitation-ui.json | test/uat/processes/BP-PLATFORM-05-onboarding-records.json | - |
| `BP-PLATFORM-31` | Read the cycle time of the company's processes (median, p90, count) | test/uat/browser/BP-PLATFORM-31-process-metrics-ui.json | - | - |
| `BP-PLATFORM-51` | The tenant administrator sets the code and legend of each kind of time | test/uat/browser/BP-PLATFORM-51-time-codes-ui.json | - | - |
| `BP-PLATFORM-52` | HR screens and prints show a kind of time through the tenant's code table | test/uat/browser/BP-PLATFORM-51-time-codes-ui.json | - | - |
| `BP-PLATFORM-54` | A tenant binds its own copy of a module process, so the module starts the copy instead of the standard (design, D-221 Q1 option 1) | test/uat/browser/BP-PLATFORM-54-process-binding-ui.json | - | - |
| `BP-PLATFORM-55` | HR: grant an annual paid leave (application, order) and keep the vacation balance (design H5) | test/uat/browser/BP-HR-52-leave-ui.json, test/uat/browser/BP-PLATFORM-55-annual-leave-ui.json | - | - |
| `BP-PLATFORM-56` | HR: correct an employee's vacation balance with a reason, including the opening balance (design H5) | test/uat/browser/BP-PLATFORM-57-leave-holidays-setting-ui.json | - | - |
| `BP-PLATFORM-57` | Choose whether public holidays inside a leave are counted as leave days (company setting, default: not counted) | test/uat/browser/BP-HR-52-leave-ui.json, test/uat/browser/BP-PLATFORM-57-leave-holidays-setting-ui.json | - | - |
| `BP-PLATFORM-60` | HR: fill, correct, close, reopen and print the month timesheet (design H6) | test/uat/browser/BP-PLATFORM-60-hr-timesheet-ui.json | - | - |
| `BP-PLATFORM-64` | HR: dismiss an employee by agreement of the parties (design H4) | test/uat/browser/BP-HR-41-dismissal-ui.json, test/uat/browser/BP-PLATFORM-64-dismissal-by-agreement-ui.json | - | - |
| `BP-PLATFORM-65` | HR: dismiss an employee for a negative probation result, with the employer's notice (design H4) | test/uat/browser/BP-HR-41-dismissal-ui.json, test/uat/browser/BP-PLATFORM-65-dismissal-probation-ui.json | - | - |
| `BP-PLATFORM-69` | The tenant administrator manages the tenant's own dictionary values on a settings screen, and a form picks a value by its code with the DictionaryPicker | test/uat/browser/BP-PLATFORM-69-dictionaries-ui.json | - | - |

### hr

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-HR-23` | Read the order register | test/uat/browser/BP-HR-23-order-register-ui.json | - | - |
| `BP-HR-33` | Record the tax-deduction ticks and the probation result on the card | test/uat/browser/BP-HR-33-card-hiring-ui.json | - | - |
| `BP-HR-71` | See an employee's documents and start an unlinked document from the card | test/uat/browser/BP-HR-71-card-documents-ui.json | - | - |

### master

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-MASTER-01` | Maintain legal entities and sites | test/uat/browser/BP-MASTER-02-org-unit-create-ui.json | test/uat/processes/BP-MASTER-01-legal-entities-and-sites.json | - |
| `BP-MASTER-02` | Maintain the org unit tree | test/uat/browser/BP-MASTER-02-org-unit-create-ui.json, test/uat/browser/BP-STOCK-01-receive-goods-ui.json, test/uat/browser/BP-STOCK-09-10-count-order-ui.json | test/uat/processes/BP-MASTER-02-org-unit-tree.json | - |

### procurement

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-PROCUREMENT-14` | Purchase request list and detail screen (read) | test/uat/browser/BP-PROCUREMENT-14-list-and-detail-ui.json | - | - |
| `BP-PROCUREMENT-16` | Approval screen: approve, reject, return on one version | test/uat/browser/seed-second-approver-ui.json | - | - |
| `BP-PROCUREMENT-17` | Officer, supplier, reference and cancel on a line (screen) | test/uat/browser/seed-second-approver-ui.json | - | - |

## (b) Rows with only a process or chain scenario

No browser walk file names these rows, but a process scenario or a chain names them: they are covered by the API leg only.

### stock

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-STOCK-02` | Issue goods | - | test/uat/processes/BP-02-issue-goods.json | - |
| `BP-STOCK-03` | Write off stock | - | test/uat/processes/BP-12-write-off.json | - |
| `BP-STOCK-04` | Transfer between places | - | test/uat/processes/BP-03-transfer.json | - |
| `BP-STOCK-05` | Hand over to another responsible person | - | test/uat/processes/BP-13-hand-over.json | - |
| `BP-STOCK-06` | Return goods | - | test/uat/processes/BP-14-return.json | - |
| `BP-STOCK-07` | Opening balances | - | test/uat/processes/BP-STOCK-07.json | test/uat/chains/rc-stock-documents.json |
| `BP-STOCK-08` | Quick count of one item at one place | - | test/uat/processes/BP-04-count.json | - |
| `BP-STOCK-11` | Count paperwork and print forms | - | test/uat/processes/BP-STOCK-11.json | test/uat/chains/rc-stock-documents.json |
| `BP-STOCK-12` | Reverse a posted document or cancel an issued one | - | test/uat/processes/BP-05-reversal.json | - |
| `BP-STOCK-13` | Excel balances workbook: export, check, apply, cancel | - | test/uat/processes/BP-06-stock-load-from-excel.json, test/uat/processes/BP-11-excel-load-and-quick-count.json, test/uat/processes/BP-QOIMEKS-CLIENT1-SHAPE-LOAD.json, test/uat/processes/BP-QOIMEKS-P7-dry-run.json, test/uat/processes/BP-QOIMEKS-REHEARSAL-03.json | - |
| `BP-STOCK-14` | Find, correct and discard a draft document | - | test/uat/processes/BP-15-draft-find-correct-discard.json | - |
| `BP-STOCK-15` | Balances, movements, stock card and official stock forms | - | test/uat/processes/BP-16-balances-movements-and-reads.json | - |
| `BP-STOCK-16` | Old-app (Qoimeks address) phone operations | - | test/uat/processes/BP-08-old-app-phone-operations.json, test/uat/processes/BP-10-old-address-retry-by-client-id.json | - |
| `BP-STOCK-18` | Stock side of the change of kind (stock item becomes an asset) | - | test/uat/processes/BP-STOCK-18.json | test/uat/chains/rc-bp-stock-assets.json |
| `BP-STOCK-19` | Crafted completion or start is refused (write targets) (security) | - | test/uat/processes/BP-09-crafted-completion-start-refused.json | - |
| `BP-STOCK-20` | Cross-tenant read and write refused (security) | - | test/uat/processes/SEC-STOCK-04-cross-tenant-refused.json | - |
| `BP-STOCK-21` | Permission matrix per role of the stock area (security) | - | test/uat/processes/SEC-STOCK-05-permission-matrix.json | - |
| `BP-STOCK-23` | Upload types and limits (security) | - | test/uat/processes/SEC-STOCK-13-upload-types-and-limits-refused.json | - |
| `BP-STOCK-25` | Voice and typed-draft inputs (security) | - | test/uat/processes/SEC-STOCK-14-typed-draft-is-untrusted-text.json | - |
| `BP-STOCK-26` | Approval and separation of duties (security) | - | test/uat/processes/SEC-STOCK-06-quick-count-four-eyes.json | - |
| `BP-STOCK-27` | New-company onboarding: fresh-tenant defaults, phone count without setup, explicit count rule | - | test/uat/processes/BP-07-new-company-onboarding.json | - |
| `BP-STOCK-28` | Old address: revoked and rotated-away values refused; only the administrator manages the value (security) | - | test/uat/processes/SEC-OLD-01-revoked-and-rotated-value-refused.json | - |
| `BP-STOCK-29` | Old address: a valid value at another slug is refused (security) | - | test/uat/processes/SEC-OLD-02-value-at-another-slug-refused.json | - |
| `BP-STOCK-30` | Old address: only the old app's calls are served (security) | - | test/uat/processes/SEC-OLD-03-only-the-old-app-calls-are-served.json | - |
| `BP-STOCK-31` | The shared value is never an API token (security) | - | test/uat/processes/SEC-OLD-04-value-on-standard-api-refused.json | - |
| `BP-STOCK-32` | Old address: one client id posts once; malformed writes refused (security) | - | test/uat/processes/SEC-OLD-05-client-id-idempotency-and-body-refusals.json | - |
| `BP-STOCK-33` | Old address: count with the four-eyes switch ON waits for one administrator (security) | - | test/uat/processes/SEC-OLD-06-count-switch-on-waits-for-the-administrator.json | - |
| `BP-STOCK-34` | Old address: zero count is a real count; negative count refused (security) | - | test/uat/processes/SEC-OLD-07-zero-count-and-negative-count.json | - |
| `BP-STOCK-35` | Old address: count with the four-eyes switch OFF posts at once (security) | - | test/uat/processes/SEC-OLD-08-count-switch-off-posts-at-once.json | - |
| `BP-STOCK-36` | Old address: code lookup, microphone call and reads refuse bad input and never write (security) | - | test/uat/processes/SEC-OLD-09-code-lookup-voice-and-reads-refuse-bad-input.json | - |
| `BP-STOCK-37` | Four-eyes cannot be bypassed by starting a stock posting process directly (security) | - | test/uat/processes/SEC-STOCK-01-start-route-refused.json | - |
| `BP-STOCK-38` | Four-eyes cannot be bypassed through a sub-process child (security) | - | test/uat/processes/SEC-STOCK-02-sub-process-start-refused.json | - |
| `BP-STOCK-39` | Quick count with four-eyes OFF approves only the counter's own count (security) | - | test/uat/processes/SEC-STOCK-07-quick-count-self-approval-own-only.json | - |
| `BP-STOCK-40` | Negative balance rule REFUSED: an issue of more than the balance does not post (security) | - | test/uat/processes/SEC-STOCK-08-negative-balance-refused.json | - |
| `BP-STOCK-41` | Negative balance rule ALLOWED: the same issue posts below zero | - | test/uat/processes/SEC-STOCK-09-negative-balance-allowed.json | - |
| `BP-STOCK-42` | Excel stock workbook: who may export, check, apply and cancel a load (security) | - | test/uat/processes/SEC-STOCK-10-workbook-load-permissions.json | - |
| `BP-STOCK-43` | Retry and replay never act twice (security) | - | test/uat/processes/SEC-STOCK-11-idempotency-replay.json | - |
| `BP-STOCK-44` | A completer cannot redirect a post or reversal task to another document or entry (security) | - | test/uat/processes/SEC-STOCK-03-completion-write-targets-refused.json | - |
| `BP-STOCK-45` | The generic record routes refuse a stock-owned type (security) | - | test/uat/processes/BP-STOCK-60-tenant-copy-replaces-process.json, test/uat/processes/SEC-STOCK-12-module-owned-type-generic-route-refused.json | - |
| `BP-STOCK-55` | Receive with inspection: the composite stock_receive_inspect | - | test/uat/processes/BP-SUB-01-receive-with-inspection.json | - |
| `BP-STOCK-56` | Low-stock list: items below their minimum at a place | - | test/uat/processes/BP-STOCK-56-low-stock-minimum.json | test/uat/chains/rc-stock-documents.json |

### assets

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-ASSETS-01` | Register, correct and retire an asset card | - | test/uat/processes/BP-ASSETS-01-register-correct-retire.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-02` | Card photos | - | test/uat/processes/BP-ASSETS-02-card-photos.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-03` | Commission an asset (enter it in the register) | - | test/uat/processes/BP-ASSETS-03-commission.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-04` | Change the responsible person or user | - | test/uat/processes/BP-ASSETS-04-change-responsible.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-05` | Hand over an asset to another org unit | - | test/uat/processes/BP-ASSETS-04-change-responsible.json, test/uat/processes/BP-ASSETS-05-hand-over.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-06` | Write off an asset | - | test/uat/processes/BP-ASSETS-06-write-off.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-08` | Opening of the asset register | - | test/uat/processes/BP-ASSETS-08-opening-second-approver.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-09` | Reverse an asset document | - | test/uat/processes/BP-ASSETS-09-reverse.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-11` | Asset count: order, sheet, scan, close | - | test/uat/processes/BP-ASSETS-11-12-asset-count-decisions-signing.json | - |
| `BP-ASSETS-12` | Asset count: result decisions and signing | - | test/uat/processes/BP-ASSETS-11-12-asset-count-decisions-signing.json | - |
| `BP-ASSETS-13` | Asset register reports: balances, movements, reconcile | - | test/uat/processes/BP-ASSETS-13-reports-reconcile.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-14` | Cross-tenant read and write refused (security) | - | test/uat/processes/SEC-ASSETS-02-cross-tenant-refused.json, test/uat/processes/SEC-ASSETS-05-real-card-document-cross-tenant.json | - |
| `BP-ASSETS-15` | Permission matrix per role of the assets area (security) | - | test/uat/processes/SEC-ASSETS-01-approval-permission.json, test/uat/processes/SEC-ASSETS-03-permission-matrix.json | - |
| `BP-ASSETS-16` | Photo upload types and limits (security) | - | test/uat/processes/BP-ASSETS-16-photo-types-limits.json | test/uat/chains/rc-bp-assets.json |
| `BP-ASSETS-17` | Crafted completion or start refused (write targets) (security) | - | test/uat/processes/SEC-ASSETS-04-start-route-refused.json, test/uat/processes/SEC-ASSETS-06-crafted-completion-real-target.json | - |
| `BP-ASSETS-18` | Fixed asset acquisition: the composite assets_acquire | - | test/uat/processes/BP-SUB-02-fixed-asset-acquisition.json | - |
| `BP-ASSETS-19` | The company administrator sets the six settings of the assets module on one screen | - | test/uat/processes/BP-ASSETS-19-module-settings-screen.json | - |

### tenant-admin

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-TENANT-ADMIN-01` | Sign in to the company's own address and map the person to the company | - | test/uat/processes/BP-TENANT-ADMIN-01-sign-in-company-address.json | - |
| `BP-TENANT-ADMIN-23` | Read the audit log | - | test/uat/processes/BP-TENANT-ADMIN-23-read-the-audit-log.json | - |
| `BP-TENANT-ADMIN-24` | See and read my notifications | - | test/uat/processes/BP-TENANT-ADMIN-24-my-notifications.json | - |
| `BP-TENANT-ADMIN-27` | Switch currencies on or off and choose the company currency | - | test/uat/processes/BP-TENANT-ADMIN-27-currencies-read-and-refused-change.json, test/uat/processes/SEC-TENANT-ADMIN-01-upload-refusals.json | - |
| `BP-TENANT-ADMIN-42` | SECURITY: Login lookup by host and company code: unknown host, bare host and unknown code answer the default | - | test/uat/processes/BP-TENANT-ADMIN-01-sign-in-company-address.json, test/uat/processes/SEC-ID-01-login-host-and-realm-lookup.json | - |
| `BP-TENANT-ADMIN-43` | SECURITY: A signed-in administrator of another company: the token's company decides, this company's ids answer not-found | - | test/uat/processes/SEC-ID-02-other-company-token.json | - |
| `BP-TENANT-ADMIN-45` | SECURITY: Shared stock access value lifecycle: create, use, rotate, revoke, refused after revoke, never in the status | - | test/uat/processes/SEC-ID-04-shared-access-lifecycle.json | - |
| `BP-TENANT-ADMIN-46` | SECURITY: Platform routes need the platform role; the platform administrator is kept out of a company's approval and ledger switches | - | test/uat/processes/SEC-ID-05-platform-routes-need-platform-role.json | - |
| `BP-TENANT-ADMIN-48` | Scroll a long list past a day: the My Tasks inbox | - | test/uat/processes/BP-TENANT-ADMIN-48-long-list-scroll-past-a-day.json | - |

### platform

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-PLATFORM-02` | Suspend, reactivate and purge a tenant | - | test/uat/processes/BP-PLATFORM-02-self-service-signup.json, test/uat/processes/BP-PLATFORM-02-tenant-lifecycle-process.json, test/uat/processes/BP-PLATFORM-02-tenant-lifecycle.json, test/uat/processes/BP-PLATFORM-26-no-bypass.json, test/uat/processes/SEC-PLATFORM-07-platform-and-company-tenants-separated.json | - |
| `BP-PLATFORM-03` | Give a company its own host name (set and remove) | - | test/uat/processes/BP-PLATFORM-03-host-name.json, test/uat/processes/BP-PLATFORM-04-script-policy-process.json, test/uat/processes/BP-PLATFORM-05-onboarding-records.json | - |
| `BP-PLATFORM-04` | Set a tenant's script policy (kill switch, solo-audited) | - | test/uat/processes/BP-PLATFORM-04-script-policy-process.json, test/uat/processes/BP-PLATFORM-04-script-policy.json | - |
| `BP-PLATFORM-06` | Provision a tenant through the provisioner interface (create, suspend, resume, expire, delete) | - | test/uat/processes/BP-PLATFORM-06-provisioner.json, test/uat/processes/BP-QA-PKCE-RETIRE.json, test/uat/processes/BP-QA-PKCE-TEST.json | - |
| `BP-PLATFORM-07` | Roll a module version out to the fleet of tenants | - | test/uat/processes/BP-PLATFORM-07-module-rollout-read-only.json, test/uat/processes/SEC-PLATFORM-09-registration-replay.json | - |
| `BP-PLATFORM-08` | Run a tenant-schema migration across all tenants (fanout) | - | test/uat/processes/BP-PLATFORM-08-migration-fanout-read-only.json | - |
| `BP-PLATFORM-10` | Watch the platform: health, readiness, backup status, metrics | - | test/uat/processes/BP-PLATFORM-10-watch-platform.json | - |
| `BP-PLATFORM-11` | Maintain the global service catalogue (register, rescope, publish version, retire, delete) | - | test/uat/processes/BP-PLATFORM-11-service-catalogue-lifecycle.json, test/uat/processes/BP-PLATFORM-11-service-catalogue.json | - |
| `BP-PLATFORM-12` | Platform owner handles problem reports from companies | - | test/uat/processes/BP-PLATFORM-12-handle-problem-report.json, test/uat/processes/BP-PLATFORM-12-problem-reports.json | - |
| `BP-PLATFORM-13` | A new company signs up; a user finds the company by e-mail | - | test/uat/processes/BP-PLATFORM-13-signup-and-email-lookup.json | - |
| `BP-PLATFORM-16` | SECURITY: the permission matrix of the platform routes (who may, who gets 403) | - | test/uat/processes/BP-PLATFORM-14-promote-definition.json, test/uat/processes/BP-PLATFORM-16-platform-routes-refused.json, test/uat/processes/SEC-PLATFORM-01-permission-matrix-per-role.json | test/uat/chains/rc-platform.json |
| `BP-PLATFORM-17` | SECURITY: cross-tenant naming refused with a uniform 404 (promotion source, other company's slug) | - | test/uat/processes/SEC-PLATFORM-04-cross-tenant-refused.json | - |
| `BP-PLATFORM-18` | SECURITY: the provisioner credential class (wrong, missing, read-only, unconfigured) | - | test/uat/processes/SEC-PLATFORM-08-provisioner-credential-class.json | - |
| `BP-PLATFORM-20` | SECURITY: separation between the platform tenant and company tenants (platform tenant protected, inactive tenant refused) | - | test/uat/processes/SEC-PLATFORM-07-platform-and-company-tenants-separated.json | - |
| `BP-PLATFORM-21` | SECURITY: platform actions are separated by credential and by approval (onboarding realm, script kill switch) | - | test/uat/processes/SEC-PLATFORM-06-script-policy-switches-operator-only.json | - |
| `BP-PLATFORM-27` | SECURITY: the platform registration process cannot be started from a company (start routes refused) | - | test/uat/processes/SEC-PLATFORM-02-start-refused.json | - |
| `BP-PLATFORM-28` | SECURITY: a company cannot save a process with a platform step (crafted write refused) | - | test/uat/processes/SEC-PLATFORM-03-crafted-platform-step-refused.json | - |
| `BP-PLATFORM-29` | SECURITY: idempotency and replay of the tenant registration (the same slug never creates a second tenant) | - | test/uat/processes/SEC-PLATFORM-09-registration-replay.json | - |
| `BP-PLATFORM-30` | Roll the tenant registration process back to its previous version and forward again | - | test/uat/processes/BP-PLATFORM-G16-ROLLBACK.json | - |
| `BP-PLATFORM-33` | The year in a document number follows the tenant time zone | - | test/uat/processes/BP-PLATFORM-33-number-year-tenant-zone.json | - |
| `BP-PLATFORM-35` | Set the country of a company (default Kazakhstan; existing companies keep today's behaviour) | - | test/uat/processes/BP-PLATFORM-35-country-setting.json | - |
| `BP-PLATFORM-36` | Install the country data pack of a company (Kazakhstan first): default time zone and currency, holidays and transfers, legal minimum leave days, default print forms | - | test/uat/processes/BP-PLATFORM-36-country-pack-load.json, test/uat/processes/BP-PLATFORM-41-print-template-editor.json | - |
| `BP-PLATFORM-37` | Legal minimum of leave days: a company may raise it, never go below it | - | test/uat/processes/BP-PLATFORM-37-leave-minimum.json | - |
| `BP-PLATFORM-38` | Default print forms by country: the company copies a default template and edits its own | - | test/uat/processes/BP-PLATFORM-38-country-print-defaults.json | - |
| `BP-PLATFORM-41` | Print-template editor: the company edits its own copy of a form template, inserts known fields from a picker, and may reset the copy to the country default | - | test/uat/processes/BP-PLATFORM-41-print-template-editor.json, test/uat/processes/BP-PLATFORM-42-print-template-preview-print.json | - |
| `BP-PLATFORM-42` | Print-template preview with a sample document and print as the company edited it (the document data and the numbering stay fixed) | - | test/uat/processes/BP-PLATFORM-42-print-template-preview-print.json | - |

### hr

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-HR-91` | See the working calendar of a year and the day in it | - | test/uat/processes/BP-HR-91.json | - |

### maintenance

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-MAINTENANCE-01` | Report a fault on an asset (work request) | - | test/uat/processes/BP-MAINTENANCE-01.json | test/uat/chains/rc-maintenance.json |
| `BP-MAINTENANCE-02` | Attach photos to a work request | - | test/uat/processes/BP-MAINTENANCE-02.json | test/uat/chains/rc-maintenance.json |
| `BP-MAINTENANCE-03` | Review work requests: list, read, reject | - | test/uat/processes/BP-MAINTENANCE-03.json | test/uat/chains/rc-maintenance.json |
| `BP-MAINTENANCE-04` | Create a work order (from a request or directly) | - | test/uat/processes/BP-MAINTENANCE-04-work-order-module-call.json, test/uat/processes/BP-MAINTENANCE-04.json | test/uat/chains/rc-maintenance.json |
| `BP-MAINTENANCE-05` | Assign or reassign a work order to a technician | - | test/uat/processes/BP-MAINTENANCE-05.json | test/uat/chains/rc-maintenance.json |
| `BP-MAINTENANCE-06` | Report the work done (technician completes the work task) | - | test/uat/processes/BP-MAINTENANCE-06.json | test/uat/chains/rc-maintenance.json |
| `BP-MAINTENANCE-07` | Close a work order | - | test/uat/processes/BP-MAINTENANCE-07.json | test/uat/chains/rc-maintenance.json |
| `BP-MAINTENANCE-08` | Read and list work orders | - | test/uat/processes/BP-MAINTENANCE-08.json | test/uat/chains/rc-maintenance.json |
| `BP-MAINTENANCE-14` | Security: a crafted completion cannot write another work order | - | test/uat/processes/BP-MAINTENANCE-04-work-order-module-call.json, test/uat/processes/SEC-MAINTENANCE-01-start-route-refused.json, test/uat/processes/SEC-MAINTENANCE-02-crafted-completion-refused.json, test/uat/processes/SEC-MAINTENANCE-03-cross-tenant-refused.json, test/uat/processes/SEC-MAINTENANCE-04-permission-matrix.json, test/uat/processes/SEC-MAINTENANCE-05-no-credential-refused.json, test/uat/processes/SEC-MAINTENANCE-06-photo-upload-refusals.json, test/uat/processes/SEC-MAINTENANCE-07-separation-of-duties.json, test/uat/processes/SEC-MAINTENANCE-08-idempotency-and-input-rules.json | - |
| `BP-MAINTENANCE-15` | Security: cross-tenant read and write refused with one uniform 404 | - | test/uat/processes/SEC-MAINTENANCE-03-cross-tenant-refused.json | - |
| `BP-MAINTENANCE-16` | Security: permission matrix per role | - | test/uat/processes/SEC-MAINTENANCE-04-permission-matrix.json | - |
| `BP-MAINTENANCE-17` | Security: token kind, scope and release flag | - | test/uat/processes/SEC-MAINTENANCE-05-no-credential-refused.json | - |
| `BP-MAINTENANCE-18` | Security: photo upload types and limits | - | test/uat/processes/SEC-MAINTENANCE-06-photo-upload-refusals.json | - |
| `BP-MAINTENANCE-19` | Security: separation of duties on the work order | - | test/uat/processes/SEC-MAINTENANCE-07-separation-of-duties.json | - |
| `BP-MAINTENANCE-22` | Security: the work order process cannot be started from outside | - | test/uat/processes/SEC-MAINTENANCE-01-start-route-refused.json | - |
| `BP-MAINTENANCE-23` | Security: retries and malformed inputs on the creating routes | - | test/uat/processes/SEC-MAINTENANCE-08-idempotency-and-input-rules.json | - |

### mes

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-MES-03` | Security: who may install or remove the module (permission matrix of the module-management routes) | - | test/uat/processes/SEC-MES-03-module-management-per-role.json | - |
| `BP-MES-05` | Security: a module the catalog does not know is answered with one zero-detail 404 and nothing is written | - | test/uat/processes/SEC-MES-01-unknown-module-uniform-404.json | - |

### master

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-MASTER-03` | Maintain positions and employees | - | test/uat/processes/BP-MASTER-03-positions-and-employees.json | - |
| `BP-MASTER-04` | Maintain the location tree | - | test/uat/processes/BP-MASTER-04-location-tree.json | - |
| `BP-MASTER-05` | Link org units to locations | - | test/uat/processes/BP-MASTER-05-link-units-to-locations.json | - |
| `BP-MASTER-06` | Load the catalog (units, items, counterparties) from a file | - | test/uat/processes/BP-MASTER-06-catalog-load-from-files.json, test/uat/processes/BP-MASTER-08-lots-of-an-item.json | - |
| `BP-MASTER-07` | Load org units, locations and codes from a file | - | test/uat/processes/BP-MASTER-07-load-org-places-codes-from-file.json | - |
| `BP-MASTER-08` | Maintain lots of an item | - | test/uat/processes/BP-MASTER-08-lots-of-an-item.json | - |
| `BP-MASTER-09` | Receive, assign, release and retire a code | - | test/uat/processes/BP-MASTER-09-codes-lifecycle.json | - |
| `BP-MASTER-10` | Print code labels | - | test/uat/processes/BP-MASTER-10-print-code-labels.json | - |
| `BP-MASTER-11` | Security: permission matrix of the master data routes | - | test/uat/processes/BP-MASTER-10-print-code-labels.json, test/uat/processes/BP-MASTER-11-permission-matrix.json | - |
| `BP-MASTER-12` | Security: another tenant's data is never reachable (uniform 404) | - | test/uat/processes/BP-MASTER-12-other-tenant-uniform-404.json, test/uat/processes/BP-MASTER-14-no-credential-refused.json, test/uat/processes/SEC-MASTER-02-cross-tenant-refused.json | - |
| `BP-MASTER-13` | Security: crafted write requests are refused and change nothing | - | test/uat/processes/BP-MASTER-12-other-tenant-uniform-404.json, test/uat/processes/BP-MASTER-13-crafted-requests.json | - |
| `BP-MASTER-17` | Security: the master data modules have no process to start or complete | - | test/uat/processes/SEC-MASTER-01-no-process-start-routes.json | - |
| `BP-MASTER-18` | Security: a repeated write with the same key gives the same record | - | test/uat/processes/SEC-MASTER-04-idempotency-replay.json | - |
| `BP-MASTER-19` | Security: master data business rules hold (tree, codes) | - | test/uat/processes/SEC-MASTER-05-area-rules-refused.json | - |

### procurement

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-PROCUREMENT-01` | Raise and submit a purchase request | - | test/uat/processes/BP-PROCUREMENT-01-raise-submit-revise.json | - |
| `BP-PROCUREMENT-02` | Decide a purchase request: approve, reject or return | - | test/uat/processes/BP-PROCUREMENT-02-decide-a-request.json | - |
| `BP-PROCUREMENT-03` | Record who handles an approved line, the supplier and the order | - | test/uat/processes/BP-PROCUREMENT-03-officer-supplier-order.json | - |
| `BP-PROCUREMENT-04` | Cancel a line and close a request | - | test/uat/processes/BP-PROCUREMENT-04-cancel-line-close-request.json | - |
| `BP-PROCUREMENT-05` | Attach, replace and download files of a purchase request | - | test/uat/processes/BP-PROCUREMENT-05-attach-replace-list.json, test/uat/processes/BP-PROCUREMENT-10-upload-types-and-order.json | - |
| `BP-PROCUREMENT-06` | SECURITY: permission matrix of the procurement routes | - | test/uat/processes/SEC-PROCUREMENT-02-permission-matrix.json | - |
| `BP-PROCUREMENT-07` | SECURITY: another tenant's token and ids are refused (uniform 404) | - | test/uat/processes/SEC-PROCUREMENT-03-cross-tenant-uniform-404.json | - |
| `BP-PROCUREMENT-08` | SECURITY: separation of duties (requester cannot decide, only the requester changes) | - | test/uat/processes/BP-PROCUREMENT-08-separation-of-duties.json | - |
| `BP-PROCUREMENT-09` | SECURITY: crafted request bodies are ignored or refused | - | test/uat/processes/SEC-PROCUREMENT-04-crafted-bodies-and-no-token.json | - |
| `BP-PROCUREMENT-10` | SECURITY: upload types, size and scan of request files | - | test/uat/processes/BP-PROCUREMENT-10-upload-types-and-order.json | - |
| `BP-PROCUREMENT-12` | SECURITY: idempotent retry and concurrent decisions | - | test/uat/processes/BP-PROCUREMENT-12-idempotent-retry.json | - |

### designer

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-DESIGNER-01` | Draft, check and change a process definition | - | test/uat/processes/BP-DESIGNER-01.json, test/uat/processes/BP-DESIGNER-02-lifecycle.json, test/uat/processes/SEC-DESIGNER-02.json, test/uat/processes/SEC-DESIGNER-06.json | - |
| `BP-DESIGNER-02` | Activate, retire and archive a process definition | - | test/uat/processes/BP-DESIGNER-02-lifecycle.json | - |
| `BP-DESIGNER-03` | Export, import and roll back a process definition | - | test/uat/processes/BP-DESIGNER-03-export-import.json | - |
| `BP-DESIGNER-04` | Promote a definition from one tenant to another with review | - | test/uat/processes/BP-DESIGNER-04-promotion-review.json | - |
| `BP-DESIGNER-05` | Install, update and override a solution pack | - | test/uat/processes/BP-DESIGNER-05-solution-pack.json | - |
| `BP-DESIGNER-06` | Define an entity type (a record kind) and activate it | - | test/uat/processes/BP-DESIGNER-06-entity-definitions.json | - |
| `BP-DESIGNER-07` | Create, change, find and attach to records | - | test/uat/processes/BP-DESIGNER-07-record-attachments.json | - |
| `BP-DESIGNER-08` | Import and export records, import field restrictions | - | test/uat/processes/BP-DESIGNER-08-records-import-export.json | - |
| `BP-DESIGNER-09` | Save and share a list view of records | - | test/uat/processes/BP-DESIGNER-09-saved-list-view.json | - |
| `BP-DESIGNER-10` | Derive field values before a record is saved (entity type hook) | - | test/uat/processes/BP-DESIGNER-10-entity-type-hooks.json | - |
| `BP-DESIGNER-11` | Run a script after a record event (record trigger) | - | test/uat/processes/BP-DESIGNER-11-record-triggers.json | - |
| `BP-DESIGNER-12` | Write, test, publish and withdraw a business rule script | - | test/uat/processes/BP-DESIGNER-12-script-rules.json | - |
| `BP-DESIGNER-13` | Set the tenant's script policy | - | test/uat/processes/BP-DESIGNER-13-script-policy.json | - |
| `BP-DESIGNER-14` | Start a process and follow it | - | test/uat/processes/BP-DESIGNER-14-start-menu.json, test/uat/processes/BP-DESIGNER-16-task-inbox.json | - |
| `BP-DESIGNER-15` | Attach files to a running process instance | - | test/uat/processes/BP-DESIGNER-15-instance-files.json | - |
| `BP-DESIGNER-16` | Work the task inbox | - | test/uat/processes/BP-DESIGNER-16-task-inbox.json | - |
| `BP-DESIGNER-17` | Retry or discard failed jobs (dead-letter queue) | - | test/uat/processes/BP-DESIGNER-17-dlq.json | - |
| `BP-DESIGNER-18` | Notify another system by webhook | - | test/uat/processes/BP-DESIGNER-18-webhooks.json | - |
| `BP-DESIGNER-19` | Map fields for an integration | - | test/uat/processes/BP-DESIGNER-19-integration-mappings-read-refuse.json | - |
| `BP-DESIGNER-20` | Run a job on a schedule | - | test/uat/processes/BP-DESIGNER-20-scheduled-jobs-read-refuse.json | - |
| `BP-DESIGNER-21` | Govern documents: retention, hold and print forms | - | test/uat/processes/BP-DESIGNER-21-document-governance.json | - |
| `BP-DESIGNER-23` | List the services a process may call | - | test/uat/processes/BP-DESIGNER-23.json | - |
| `BP-DESIGNER-24` | SECURITY: permission matrix of the designer area, role by role | - | test/uat/processes/BP-DESIGNER-24.json, test/uat/processes/SEC-DESIGNER-04.json | - |
| `BP-DESIGNER-25` | SECURITY: cross-tenant read and write refused, uniform 404 | - | test/uat/processes/SEC-DESIGNER-03.json | - |
| `BP-DESIGNER-26` | SECURITY: unknown, malformed and absent ids answer one uniform 404 | - | test/uat/processes/BP-DESIGNER-26.json, test/uat/processes/SEC-DESIGNER-05.json | - |
| `BP-DESIGNER-27` | SECURITY: crafted start and completion refused (write targets) | - | test/uat/processes/SEC-DESIGNER-01.json, test/uat/processes/SEC-DESIGNER-02.json | - |
| `BP-DESIGNER-28` | SECURITY: token and host lookup (wrong, expired, other-tenant token; unknown host) | - | test/uat/processes/BP-DESIGNER-28-no-credential.json | - |
| `BP-DESIGNER-29` | SECURITY: upload types and limits | - | test/uat/processes/SEC-DESIGNER-08.json | - |
| `BP-DESIGNER-30` | SECURITY: outbound URLs, webhook inputs and the public handle | - | test/uat/processes/BP-DESIGNER-18-webhooks.json, test/uat/processes/SEC-DESIGNER-09.json | - |
| `BP-DESIGNER-31` | SECURITY: separation of duties for scripts and definitions | - | test/uat/processes/SEC-DESIGNER-07.json | - |
| `BP-DESIGNER-33` | SECURITY: module-managed entity types cannot be redefined by the tenant | - | test/uat/processes/BP-DESIGNER-06-entity-definitions.json | - |
| `BP-DESIGNER-34` | Prove that a process definition can be a sub-process of another (input filtered, output merged, child failure, missing and upgraded child) | - | test/uat/processes/BP-DESIGNER-34-sub-process-proof.json | - |

### exam

| Row | Title | Browser walk file(s) | Process scenario file(s) | Chain file(s) |
|---|---|---|---|---|
| `BP-EXAM-01` | Write the question bank | - | test/uat/processes/BP-EXAM-01-write-the-question-bank.json, test/uat/processes/BP-EXAM-02-build-an-exam.json | - |
| `BP-EXAM-03` | Find and start an exam | - | test/uat/processes/BP-EXAM-03-find-and-start-an-exam.json, test/uat/processes/BP-EXAM-05-grade-short-text-answers.json, test/uat/processes/BP-EXAM-13-play-the-assigned-part.json | - |
| `BP-EXAM-04` | Sit the exam and submit | - | test/uat/processes/BP-EXAM-04-sit-the-exam-and-submit.json, test/uat/processes/BP-EXAM-05-grade-short-text-answers.json, test/uat/processes/BP-EXAM-13-play-the-assigned-part.json | - |
| `BP-EXAM-05` | Grade short-text answers | - | test/uat/processes/BP-EXAM-05-grade-short-text-answers.json, test/uat/processes/BP-EXAM-13-play-the-assigned-part.json | - |
| `BP-EXAM-06` | See my results and get the certificate | - | test/uat/processes/BP-EXAM-06-results-and-certificate.json, test/uat/processes/BP-EXAM-13-play-the-assigned-part.json | - |
| `BP-EXAM-07` | Security: roles and crafted input are refused | - | test/uat/processes/BP-EXAM-01-write-the-question-bank.json, test/uat/processes/BP-EXAM-04-sit-the-exam-and-submit.json, test/uat/processes/BP-EXAM-07-security-roles-and-crafted-input.json, test/uat/processes/BP-EXAM-14-answer-after-deadline-and-certificate-once.json | - |
| `BP-EXAM-08` | Security: the exam module has no process to start (start and completion refused) | - | test/uat/processes/SEC-EXAM-01-no-process-to-start.json | - |
| `BP-EXAM-09` | Security: results, certificates and assignments must be written only by the module (partly unproven on bilimbaga) | - | test/uat/processes/SEC-EXAM-02-managed-types-not-writable.json | - |
| `BP-EXAM-10` | Security: another company's ids and token reach nothing in the exam module | - | test/uat/processes/SEC-EXAM-03-cross-tenant-refused.json | - |
| `BP-EXAM-11` | Security: permission matrix of the exam module | - | test/uat/processes/SEC-EXAM-04-permission-matrix.json | - |
| `BP-EXAM-12` | Security: crafted input is refused cleanly; a repeated authoring write returns the first result | - | test/uat/processes/BP-EXAM-14-answer-after-deadline-and-certificate-once.json, test/uat/processes/SEC-EXAM-05-crafted-input-and-replay.json | - |
| `BP-EXAM-13` | Play the assigned exam end to end: assign, list, start, answer, submit, grade, certificate | - | test/uat/processes/BP-EXAM-13-play-the-assigned-part.json | - |
| `BP-EXAM-14` | Answer or signal after the deadline is refused; the certificate is issued once (real session) | - | test/uat/processes/BP-EXAM-14-answer-after-deadline-and-certificate-once.json | - |

## (c) Rows with no scenario of any kind

No file of the three corpora names these rows. The candidates of the night batch of walks are the rows whose screen is a web screen; a row with a mobile screen belongs to the Flutter tier, and a row with no screen is an API or a system function that needs no walk.

### stock

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-STOCK-22` | Token and host lookup (security) | no screen | - |
| `BP-STOCK-24` | Old-address access refused (security) | no screen | - |
| `BP-STOCK-50` | Voice help page and training mode | mobile screen | mobile: stock home -> stock_home_screen.dart (VoiceHelpButton); voice panel training switch |
| `BP-STOCK-51` | Voice pause setting and input mode | mobile screen | mobile: stock document form -> document_form_screen.dart (VoicePanel) |
| `BP-STOCK-52` | Microphone permission fix texts per platform | mobile screen | mobile: stock document form -> document_form_screen.dart (VoicePanel) |

### assets

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-ASSETS-20` | The author withdraws their own pending posting request | no screen | - |

### tenant-admin

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-TENANT-ADMIN-04` | Import users from an Excel file | web screen | admin/users/import; admin/users/import |
| `BP-TENANT-ADMIN-06` | Deactivate or reactivate a user | web screen | admin/users/:userId |
| `BP-TENANT-ADMIN-07` | Flag a user as a service principal | web screen | admin/users/:userId |
| `BP-TENANT-ADMIN-09` | Bind a role to a group and move it | no screen | - |
| `BP-TENANT-ADMIN-10` | Read and change what each role may do in the company | no screen | - |
| `BP-TENANT-ADMIN-11` | Give a role access to a part of the organisation (scoped grants) | no screen | - |
| `BP-TENANT-ADMIN-12` | Switch scope enforcement off, shadow or on | no screen | - |
| `BP-TENANT-ADMIN-13` | Name the first administrator and see pending grants | no screen | - |
| `BP-TENANT-ADMIN-15` | Shared stock access for the old phone app | web screen | admin/tokens; admin/tokens |
| `BP-TENANT-ADMIN-17` | Upload and remove the company logo | web screen | admin/appearance; admin/appearance |
| `BP-TENANT-ADMIN-18` | Export and import the company configuration bundle | no screen | - |
| `BP-TENANT-ADMIN-22` | Choose whether stock may go negative per ledger | web screen | admin/ledger-settings; admin/ledger-settings |
| `BP-TENANT-ADMIN-28` | Override screen wording (labels) | no screen | - |
| `BP-TENANT-ADMIN-30` | Export company data | no screen | - |
| `BP-TENANT-ADMIN-39` | SECURITY: Old-address shared access: revoked, wrong value, wrong role | no screen | - |

### platform

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-PLATFORM-19` | SECURITY: public inputs (sign-up, login discovery, metrics) leak nothing | no screen | - |
| `BP-PLATFORM-43` | Registration form: an empty hostname becomes the short name, a dot and the first allowed suffix (owner D-270) | web screen | My tasks: the form of the task tenant_data (hostname field and its hint, web/src/pages/tasks/taskMessages.ts); admin/onboarding/new |
| `BP-PLATFORM-68` | A reference dictionary (countries, document types, state organizations, education levels) is read by every user and extended by the tenant administrator | web screen | the DictionaryPicker component (web/src/components/ui/DictionaryPicker.tsx, BP-PLATFORM-69); the settings screen admin/dictionaries (BP-PLATFORM-69) |

### hr

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-HR-26` | Approve an order by process roles | web screen | hr_order_approval/approve; order screen: Execute |
| `BP-HR-73` | The Chief HR Officer sees and continues own open HR processes from the home page | web screen | home page (tenant dashboard), panel My open processes; H3 screens |
| `BP-HR-81` | Make a transfer order (an employee to another unit or position) | web screen | register: New order, the kind transfer; the transfer form in the panel of the one orders ListDetail (admin/hr/orders/new?kind=transfer) |
| `BP-HR-83` | Cancel a transfer order by a cancelling order | web screen | the order in the panel: Cancel by order; the cancelling order form (the reason and the ground) |

### maintenance

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-MAINTENANCE-12` | Problem-report export for the PM handoff (platform) | no screen | - |
| `BP-MAINTENANCE-13` | Import the owner list into the platform company | no screen | - |
| `BP-MAINTENANCE-20` | Security: credentials of the problem-report export and the owner-list import | no screen | - |
| `BP-MAINTENANCE-27` | Daily sweep: the system makes the due orders (scheduled start path) - M-7 C | no screen | - |

### mes

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-MES-02` | Security: the install of mes_core is refused without its dependencies and does not leak to another company | no screen | - |
| `BP-MES-06` | Stock causes batch_consume and batch_produce: a batch takes ingredients out of and puts product into the stock ledger (MES-S1) | no screen | - |
| `BP-MES-09` | Hold a lot in quarantine until quality releases or rejects it (MES-L1) | no screen | - |
| `BP-MES-10` | Refuse to move a lot that quality has not released: the composed posting guard, freeze first and then the lot rule, behind the stock setting lot_hold_enabled (MES-S2) | web screen | Modules screen -> stock settings (web/src); NOT VERIFIED that the screen lists the new key: the settings form is generated from the module settings schema, read at build time; stock document forms (issue, hand-over, transfer) -> web/src stock documents; the batch consume is started by the mes_core batch process (MES-S1), not by a form |
| `BP-MES-11` | Recipe: create a recipe, make a version, add ingredient lines, approve the version (the approval freezes it), change by a new version (MES M2) | no screen | - |
| `BP-MES-12` | Work order: make a work order from an approved recipe version, release it, run it, record batches, complete or cancel it (MES M3) | no screen | - |
| `BP-MES-13` | Batch event register and the cross-module posting line: a mes_core definition posts one batch event next to the stock batch line (MES M4a) | no screen | - |
| `BP-MES-14` | Consume and produce of a batch: ingredients leave stock and the output lot enters it in quarantine (MES M4b) | no screen | - |
| `BP-MES-15` | Installing mes_core switches the lot hold on (MES M5) | no screen | - |

### master

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-MASTER-20` | Convert an amount between units of measure (read only) | no screen | - |

### procurement

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-PROCUREMENT-11` | SECURITY: token and tenant lookup (no token, wrong, expired, other realm) | no screen | - |
| `BP-PROCUREMENT-19` | Edit my draft purchase request before submit | no screen | - |

### designer

| Row | Title | Screen the row names | The screen named by the row |
|---|---|---|---|
| `BP-DESIGNER-32` | SECURITY: scripts are sandboxed and can be switched off | no screen | - |

## Method

**What was read.** The row files of the map: one JSON list per area under `docs/bp/`, and
the rows whose `status` is `implemented`. The support files of the folder (`dead-code.json`,
`dead-code-allow.json`, `dead-code-baseline.json`, `public-routes.json`) are not area
catalogs and were skipped.

**The three corpora.** A browser walk is a file of `test/uat/browser/`, a process (API)
scenario is a file of `test/uat/processes/`, a chain is a file of `test/uat/chains/`. Every
`*.json` of the three folders was read. A draft file (a name that ends in `.draft`) is not a
scenario and was not read.

**How a row id is found in a file.** The whole text of a file is scanned for a row id: a
token of the shape `BP-<AREA>-<nn>`. A token counts only when no letter and no digit follow
it, so a wildcard (BP-HR-9x) is not a row, and a compound token (BP-STOCK-09-10) is read as
the two rows it names. The id is looked for in every field of the file: the `bp_entry` and the
`id` key, the `description`, the text of the steps, the `process` entry of a chain, the
`catalogue`, the inputs, the outputs and the cleanup.

**The name of a file is not evidence.** A walk file is named by one or several ids, and the
file `test/uat/browser/BP-PLATFORM-01-register-tenant-ui.json` declares another row in its
own `bp_entry` (the platform registration row). Only what a file says inside counts here.

**The three buckets.** A row is in (a) when a browser walk file names it, in (b) when a
process or chain file names it and no walk file does, and in (c) when no file of the three
corpora names it.

**The screen of a row.** The map's own vocabulary decides: a row names a screen when one of
its tasks carries a form, or when one of its code refs points into `web/`. A form that names a
Dart file of the mobile tier is a mobile screen: the browser walk walks the web app, so such
a row is not a walk candidate.

**Known limits.**

- The `browser_scenario` field of a row is the map's own claim about a walk. It is not used
  as evidence here, and in two rows it names a file whose own `bp_entry` names another row.
- The screen judgement reads the map, not the web router: a screen that exists in the web app
  but that no row names is invisible here, and a screen that several rows name is counted once
  per row.
- A chain names the processes it plays. Most of them it names by the row id, but a few it
  names by the slug of the process file; every row reached that way is also named by its own
  process file, so no row changes its bucket.
- The corpus holds fifteen files that name no row at all: the teardown of the HR walk block
  and the fourteen chain files of the security processes and of the old stock chains.
- A row that names a screen another row of the same area also names stays a candidate: one
  walk of that screen would cover both rows, and this page counts the row without a walk.
