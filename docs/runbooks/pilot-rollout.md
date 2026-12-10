# Runbook: rolling out a pilot company (assets and stock counting)

Spec: REQ-786. This page is the order of work for the day the owner starts a pilot. It starts nothing itself.

## Status

- No pilot company or dealer is named yet. The brief is `ai-dala-portfolio/architectures/assets.md`, section "Customers and rollout".
- Production is not approved (D-086, "Not lifted: production"). The set-up of production is in `docs/runbooks/production-readiness.md`.
- This page creates no tenant, installs no module and changes no setting. It is a plan to read, not a script to run.
- Numbers the owner has not given (support hours, response times, pilot length, data volumes, number of users) are not invented here; they are listed under "Open owner questions".

## Before the pilot starts

All four must hold. If one does not, the pilot does not start.

1. Production is approved and set up as `docs/runbooks/production-readiness.md` describes. Source: that file (link above) and D-086.
2. The PILOT GATE row of `docs/migration/decisions/0073-domain-neutral-ledger-primitive.md` is met (slices L6 and L7 done). The record says: "The stock module is NOT enabled for a customer tenant until L6 AND L7 are done". Source: decision 0073, Consequences table, row PILOT GATE.
3. Serial-tracked goods stay out of the pilot until OQ-23 of the same record (decision 0073) is resolved. Source: decision 0073, PILOT GATE row.
4. The owner has passed the gate of phase F (D-063: each phase ends with the owner's check). Source: portfolio decision D-063.

## Onboarding

Ordered steps. Each step is done once the one before it is done.

1. Create the tenant and its realm by the steps of `docs/runbooks/onboarding-new-tenant-realm.md`, section "Ordered steps". Those steps are not repeated here.
2. Set the tenant type to `production` as the same runbook says in its section "Tenant type (REQ-469)". Only a platform administrator of the platform tenant can change it.
3. Install the modules, in the order of the next subsection.
4. Create the first users. Options: one by one on the Users screen, or the xlsx users import (`POST /identity/users/import`, permission `UsersManage`). Roles used by the pilot company are `TENANT_ADMIN` (the company administrator), `STOREKEEPER` (the storekeeper) and `TENANT_AUDITOR` (read-only). No user of the pilot company or of a dealer is given PLATFORM_ADMIN: platform authority belongs to the platform tenant only (`docs/roles.md`).
5. Sign-in per company: T-1359 resolves the company's onboarding hostname to its own realm and branding at `https://<company>.ai-letflow.com`; production DNS, Keycloak configuration and the real sign-in walk remain infra/UAT work (owner token O-016, infra). Read `docs/runbooks/production-readiness.md`, section "Sign-in per company", and `docs/runbooks/pilot-first-month.md`, section "Interim sign-in path for created users".
6. Four eyes, decided per company before its opening documents are issued: **every rule of a new tenant is OFF by default** (owner decision D-165, 2026-11-20), so one person may issue and approve the document and a one-administrator company works out of the box. A company that wants a second person switches the rule ON, per document kind: `stock_opening / approve` and `stock_quick_count / approve` (the quick count, and an Excel load that creates one), each with its own reason. A tenant created before D-165 has the opposite default (ON, a second person must approve), and a company where one person both issues and approves needs the four-eyes rules switched off for **both** stock approvals. **A one-person client that switches off only the opening cannot confirm a count (or an Excel load) alone**: the quick count approval is refused as the same person until its own rule is switched off, with its own reason. The company administrator switches it, through the tenant-wide permission `ApprovalRulesManage` (`docs/design/four-eyes-switch.md`), and gives a reason; afterwards check the audit log for one `approval_rule.changed` entry for every switch that changed the value, and, for each opening the same person approved, one entry with the note "self-approved, four-eyes off". Stock-only companies: see `docs/status/qoimeks-migration-readiness.md`, section 1.4.

   **For Client 1 (sss) the count rule is OFF: owner decision D-164 (2026-11-20).** The storekeeper counts from the phone at the warehouse and the company has one administrator, so the count posts at once: with the count switch OFF the storekeeper's count posts at once on the phone and on the web (a count issued while the rule was ON stays pending until an administrator approves it, T-2410). The company administrator checks the count rule (`stock_quick_count / approve`) before the first count, on Admin > Approval rules: for a tenant created after D-165 it is already OFF, and a tenant created before D-165 switches it OFF once, with the reason "Client 1, storekeeper counts from the phone, one administrator, owner decision D-164". A switch that changes the value writes one `approval_rule.changed` audit entry, and every count the same person approves writes one `task.self_approved` entry with the note "self-approved, four-eyes off". The opening rule (`stock_opening / approve`) is **not** part of that decision: it is OFF by default like every other rule of a new tenant (D-165), and a company that wants a second person either gets a second administrator or switches the opening rule ON with its own reason. The step, the route and the readiness check that shows the value are in `docs/runbooks/production-tenant-onboarding.md`, step 20.

   Stock approve, post and reverse tasks also require `StockApprove` (stock 0.23.0, decision 0093), held by TENANT_ADMIN, not STOREKEEPER. In a one-person company the tenant admin is the approver. Four eyes OFF permits that admin's self-approval; it does not let a storekeeper approve. Routing or reassignment cannot grant this permission. Delegation to a tenant-defined permission role is not available yet; the intended owner procedure and current limitation are in `docs/roles.md`, "Delegating stock approval". Check the approver's `GET /api/v1/modules/stock/approval-access` answers 200 with `can_approve: true`; the storekeeper gets 403. For pre-0.23.0 installed definitions, follow `docs/runbooks/stock-counts.md`, "Who may approve, post and reverse": running instances keep their pinned definitions.

### Module install order

Every module comes after each id in its manifest's `depends_on`. The test `test/letflow/pilot_rollout_runbook_test.exs` checks this against the manifests.

1. `org`
2. `catalog_items`
3. `codes`
4. `locations`
5. `stock`
6. `assets`

## Data load

Load in the order of the table. Use the xlsx import (Admin > Import data) with a dry run first, then the real run; see `docs/assets/asset-xlsx.md` and `docs/runbooks/qoimeks-rehearsal.md`. A record type with File import `no` has no xlsx import function and is entered by hand in the generic entity screens or the API. The column File import is checked against `Letflow.Modules.Catalog.import_function/2` by the test.

| Order | Record type | Module | File import | How it comes in | Source |
|---|---|---|---|---|---|
| 1 | `org_legal_entity` | `org` | no | by hand in the generic entity screens | `lib/letflow/modules/org/org.ex` |
| 2 | `org_site` | `org` | no | by hand in the generic entity screens | `lib/letflow/modules/org/org.ex` |
| 3 | `org_unit` | `org` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/org/org.ex` |
| 4 | `org_unit_membership` | `org` | no | by hand in the generic entity screens | `lib/letflow/modules/org/org.ex` |
| 5 | `org_position` | `org` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/org/org.ex` |
| 6 | `org_employee` | `org` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/org/org.ex` |
| 7 | `catalog_uom` | `catalog_items` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/catalog_items/catalog_items.ex` |
| 8 | `catalog_item` | `catalog_items` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/catalog_items/catalog_items.ex` |
| 9 | `catalog_counterparty` | `catalog_items` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/catalog_items/catalog_items.ex` |
| 10 | `catalog_lot` | `catalog_items` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/catalog_items/catalog_items.ex` |
| 11 | `catalog_uom_conversion` | `catalog_items` | no | by hand in the generic entity screens, after `catalog_uom` (and `catalog_item` for an item-specific row) | `lib/letflow/modules/catalog_items/catalog_items.ex` |
| 12 | `code_tag` | `codes` | yes | xlsx import (Admin > Import data), dry run first; columns value, kind (barcode, qr, epc, tid) and the external ref pair; codes arrive not assigned, a known value is unchanged | `lib/letflow/modules/codes/codes.ex` |
| 13 | `code_assignment` | `codes` | yes | xlsx import (Admin > Import data), dry run first, after `code_tag` and after the masters it names; columns code_id (the code value), target_type, target_id (external id of the item, lot or place) and the external ref pair | `lib/letflow/modules/codes/codes.ex` |
| 14 | `code_value_change` | `codes` | no | by hand in the generic entity screens, after the module is installed | `lib/letflow/modules/codes/codes.ex` |
| 15 | `location_node` | `locations` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/locations/locations.ex` |
| 16 | `location_org_unit_link` | `locations` | no | by hand in the generic entity screens | `lib/letflow/modules/locations/locations.ex` |
| 17 | `stock_opening_line` | `stock` | yes | xlsx import (Admin > Import data), dry run first | `lib/letflow/modules/stock/stock.ex` |
| 18 | `assets_card` | `assets` | yes | xlsx import (Admin > Import data), dry run first | `docs/assets/asset-xlsx.md` section 1 |
| 19 | `assets_opening_line` | `assets` | yes | xlsx import (Admin > Import data), dry run first | `docs/assets/asset-xlsx.md` section 5a |

Rules for the opening balances:

- Opening documents post at their posting time. The real receipt or acquisition date is kept as a field, not as a backdated posting (decision 0079 D1 and decision 0083 D1, both "No backdating").
- Asset cards are imported before the asset opening lines that place them (`docs/assets/asset-xlsx.md`, section 5a).
- Old assets arrive by the xlsx import (D-097 item 3). The Qoimeks conversion tooling `scripts/pilot/qoimeks_convert.py` exists and is only linked here, not changed.

## Printed forms

The pilot company is shown these forms:

- Z-1, Z-2, Z-3, Z-4, Z-5, Z-6, Z-7
- Inv-1, Inv-3, Inv-7, Inv-10, Inv-18
- DA-1, DA-2, DA-3, DA-4
- Inv-8, Inv-16

What each form prints and what is still missing is in `docs/assets/kz-forms-mapping.md`, section 4. No form text is copied here. The layouts follow the 2026 draft forms of the KZ Ministry of Finance. If the final order text differs from the drafts, the operator is asked (the caveat in section 0 of that file).

## Old Qoimeks app address

QA only. Production is not approved: enabling this for a real tenant is the owner's decision (decision 0091, section 3). The phones of the old Qoimeks app keep working against Letflow when only their base address changes (REQ-859 reads, REQ-860 writes; decision 0091 sections 5 to 7 and 11a, 11b).

1. Setting: list the tenant slug in the deployment setting `LETFLOW_SHARED_STOCK_ACCESS_TENANTS` (comma-separated slugs; a change needs a redeploy). The tenant must be active and have the `stock` module installed, with its org unit, a place linked to it, an active employee and the items (`docs/runbooks/qoimeks-rehearsal.md`).
2. Value: the tenant administrator creates the shared stock access through the API (`POST /api/v1/identity/shared-stock-access`, with an empty body for a generated value, or `{"value": "<the old Qoimeks token>"}` to keep the value the phones already hold). The value never expires; the administrator revokes it with `DELETE /api/v1/identity/shared-stock-access`. There is no screen for it.
3. Address: set the phone's base address to `https://<letflow-host>/qoimeks/<tenant-slug>`; the paths (`/catalog`, `/balances`, `/movements`, `POST /movements`, `POST /movements/:id/reverse`) and the `Authorization: Bearer <value>` header stay as they are; the real old app sends every path with `/api` in front (`/api/catalog`, `/api/balances`, `/api/movements`, `POST /api/movements`, `POST /api/movements/:id/reverse`), and the address answers both forms alike (REQ-907, decision 0091 section 11c). The phone keeps the value and the operator name. The two writes now REQUIRE the client operation id (T-2282, decision 0091 section 9, "Retry by client id"): the JSON body field `id`, a UUID string the phone makes once per operation (`Uuid().v4`) and sends unchanged on every retry, including from its offline queue; `POST /movements/:id/reverse` takes its own new `id` for the reversal (`{"id": "<new UUID>", "operator": "..."}`). A missing or non-UUID `id` is 400 `{"error": "id is required"}`. The first post answers 201; a repeat of the same `id` with the same kind, item, place, destination place and quantity answers 200 with the stored movement and posts nothing; the same `id` with other data (or an `id` that belongs to a reversal) answers 409 `{"error": "this operation was already posted with different data"}`. The operator, source and transcript are not compared.
4. Operator name: every write carries the name of the person, in the body field `operator` or the `X-Operator` header; it is trimmed and must be 1 to 200 characters, else the call is refused with 400 and nothing is written. Letflow stores it with the stock document and the stock reads show it as `posted_by_label` / `reversed_by_label` with `posted_via_shared_access` / `reversed_via_shared_access` true; a document made by a personal account is unchanged.
5. What a write does: one document of kind `receipt`, `issue` or `transfer` is saved, issued and posted in one call, under the ledger rules of a personal account (append-only, one reversal, master checks, freeze guard, the tenant's negative-balance setting). The old app names no org unit and no responsible employee: Letflow uses the first active org unit linked to the place and the first active employee of the tenant (a pilot tenant has exactly one). Untouched module-owned process definitions of the kinds are activated on first use (`Posting.ensure_active/3`); a tenant-created, changed or deprecated definition is refused 409 `definition_not_active`.
6. The old app's count (`adjustment`, REQ-912) follows the tenant's four-eyes switch for counts (the approval rule of process `stock_quick_count`, step `approve`, set by the tenant administrator): with the switch OFF the count posts at once (the balance becomes the counted number, 0 allowed; the audit records `task.self_approved`, "self-approved, four-eyes off", with the shared access as actor); with it ON (the administrator switched the rule on, REQ-913; a rule with no row is OFF in a new tenant, D-165) the count is issued and waits: the phone answers 400 «Подсчёт принят и ждёт подтверждения администратора» and keeps the form filled, one administrator approves the count in My Tasks (the counter is the shared access, so one person is enough and no `task.self_approved` is written), and the phone's repeat of the same id answers the waiting 400 until the count is posted (200 with the movement row) or the administrator cancels the count document (400 «Подсчёт отменён. Посчитайте ещё раз»; if the stock moved before the approval, the approval is refused and the administrator cancels it). Every refusal of a count is a 400 with the old server's Russian text, never 409 or 422. A balance below zero is refused (409 `insufficient_stock`) as for a personal account.
7. Not served at this address: codes, feedback, voice, parse, count orders, imports, users, tokens, approvals and tasks. The value is refused (401) on every `/api/v1` route, so it cannot complete a task or an approval; the one approval the shared access completes is the approve task of its own count, inside the count call, when the switch is OFF (item 6).

## Support

A problem the pilot company finds reaches the register as a GitHub issue of `tvolodi-org/letflow`, filed by the operator. This is a proposal, to be confirmed by the owner. No support hours and no response time are given: they are open owner questions.

## Open owner questions

No answer is given to any of these, and no number is proposed.

1. Which company is the pilot, and which dealer?
2. Does the dealer have its own tenant, and what may it see of the pilot company's data?
3. Support hours and response times.
4. The channel the pilot company uses to report a problem.
5. The pilot's length and the end condition.
6. Data volumes per record type.
7. Which printed forms the pilot needs first.
8. Production sign-in setup and walk for the company's hostname (task T-1359), see Onboarding step 5.
