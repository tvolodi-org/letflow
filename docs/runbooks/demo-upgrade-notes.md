# Demo instance: does the data survive an upgrade? (T-1471, D-108)

The demo instance keeps its database and is moved build by build. `promote-demo.sh` (infra) runs the module upgrade
chain on every promote: the read-only plan `POST /api/v1/tenant/modules/:module_id/upgrade/plan` (REQ-768), the
administrator's apply `POST /api/v1/tenant/modules/:module_id/upgrade` (REQ-770), the 409 `upgrade_required` that a
module write answers while a module is older than the build (REQ-771), and upgrade on deploy
(`LETFLOW_MODULE_UPGRADE_ON_BOOT`, default off, REQ-772). This page says what has been proved about the showroom
tenant (`docs/runbooks/demo-showroom.md`), what has not, which builds break it, and how infra checks every promote.

## The smoke check for infra

`scripts/demo/demo_upgrade_check.sh` (bash, curl, jq, cksum; the tenant's own HTTP API only; it never writes and never
calls the apply route).

```
export BASE_URL=https://demo.example.org TENANT_SLUG=showroom
export ADMIN_USERNAME=... ADMIN_PASSWORD=... ADMIN_REALM=...      # or ACCESS_TOKEN (an interactive admin, not an API token)
bash scripts/demo/demo_upgrade_check.sh snapshot /var/tmp/demo-before.json    # 1. BEFORE promote
./promote-demo.sh                                                              # 2. infra's promote (module upgrade chain)
bash scripts/demo/demo_upgrade_check.sh verify   /var/tmp/demo-before.json    # 3. AFTER promote
bash scripts/demo/demo_showroom_seed.sh                                        # 4. fill in what the new build needs (idempotent)
```

| Exit | Meaning | What to do |
|---|---|---|
| 0 | every checked count and checksum equals the snapshot, and every installed module's plan says `up_to_date` | done |
| 1 | a difference: the line `DIFF  <check>: before [..] after [..]` names it | stop the demo, restore the database backup taken before promote, report with the output |
| 2 | missing tool or bad input, nothing was requested | fix the call |
| 3 | data equal, but a module is still pending (`pending <module>: pending A -> B (path available: false ...)`) | see "Breakage list": an administrator must apply the plan, or the build needs a declared step or window; until then writes to that module answer 409 `upgrade_required` |
| 4 | a request failed, the check cannot judge | look at the `STOP:` line (sign-in, tenant, network) |

What is compared (exact, not floating point): the installed module ids; for every active entity type, the record count and
a checksum of every record id with its field values; the stock documents, counts, balances (the per-item and location
rows) and movements, as row count plus a checksum of every row; that the Inv-10 print of the first count answers 200 and a
PDF. A float total of the balance quantities is logged for the human (`info:`) and is not compared. Module versions and
manifest hashes are **not** compared: an upgrade is meant to change them. The output holds names, counts and checksums only,
no record content and no token. The snapshot file holds the same.

## Apply the chain: `scripts/demo_upgrade_chain.sh` (T-1480)

`scripts/demo_upgrade_chain.sh` (bash, curl, jq; HTTP only) is what infra's `promote-demo.sh` runs between the snapshot and
the verify. For every tenant in `TENANT_SLUG` (comma or space separated, default `showroom`) and every installed module
(dependency order: org, locations, catalog_items, codes, stock, assets, then the rest) it asks the read-only plan
(`POST /tenant/modules/:module_id/upgrade/plan`, REQ-768); when the plan is pending and a path is available it applies it
(`POST /tenant/modules/:module_id/upgrade`, REQ-770, with the plan's `plan_hash` and a rationale); it asks the plan again and
requires `up_to_date`. It never sends `ack_destructive`: a class B step stays an administrator's decision and shows as pending.

```
export BASE_URL=https://demo.example.org TENANT_SLUG=showroom
export ACCESS_TOKEN=...                       # or ADMIN_USERNAME + ADMIN_PASSWORD + ADMIN_REALM (password grant)
bash scripts/demo/demo_upgrade_check.sh snapshot /var/tmp/demo-before.json
bash scripts/demo_upgrade_chain.sh                                             # DRY_RUN=1 plans only
bash scripts/demo/demo_upgrade_check.sh verify   /var/tmp/demo-before.json
```

Which admin: both routes are tenant routes (`:ModulesManage`), reached through the caller's own tenant. The token must be one
the demo tenant accepts: the demo tenant's administrator (TENANT_ADMIN). An OIDC token resolves its tenant from its issuer and
ignores `X-Tenant-Slug`, so a PLATFORM_ADMIN token minted through the platform tenant's issuer reaches the platform tenant, not
`showroom`, and an API token is refused on these routes. The script supports both input forms (`ACCESS_TOKEN`, or admin
credentials) and does not guess: when the token is not accepted the first call ends with `STOP: ... HTTP 401/403/404`; then
infra must supply a demo-tenant administrator's token. One token serves every slug (one demo realm).

One line per tenant and module on stderr, then `RESULT:`; only slugs, module ids, versions, status codes and the answer's
`code` field are printed, no token and no record content:

```
applied showroom/stock: 0.3.0 -> 0.4.0
ok      showroom/org: up_to_date 0.5.0
pending showroom/assets: 0.1.0 -> 0.2.0 (path available: false, no_upgrade_path)
```

| Exit | Meaning | What to do |
|---|---|---|
| 0 | every module upgraded or already current | done |
| 1 | `DIFF <slug>/<module>`: after the apply the plan still says pending | stop, as for exit 1 of the check |
| 2 | missing tool or bad input, nothing requested | fix the call |
| 3 | a module is still pending (no path, apply refused with 409/422, or `DRY_RUN=1`) | see "Breakage list"; an administrator acts |
| 4 | a request failed: `STOP:` line (sign-in, tenant, network, 5xx) | look at the line |

Idempotent: the second run sees `up_to_date` everywhere, sends no apply, prints only `ok` lines and exits 0. Optional inputs:
`UPGRADE_RATIONALE` (default `demo promote: module upgrade chain`), `DRY_RUN=1`. Proved by `test/scripts/demo_upgrade_chain_test.exs`
(real HTTP; the password grant and an apply refused with `ack_required` or a stale `plan_hash` are not exercised there).

## Rolling back an upgrade

`POST /api/v1/tenant/modules/<module_id>/rollback` (T-1549, decision 0055 D9) takes one tenant's module back to the version it
had before its last applied upgrade. Tenant admin only (`ModulesManage`), one tenant per call. Body:
`{"rationale": "<why>", "target_version": "<the previous version>", "dry_run": true|false}`. `target_version` must equal the
previous applied version (the `from_version` of the last upgrade that was not already rolled back), so one click cannot walk
back by accident. Send `dry_run: true` first: it writes nothing and answers `200` with `rollback_possible`, the `refusal` code if
any, a `point_of_no_return` text, the entity types that would be re-activated (with the names of fields and indexes the
target definition lacks) and the count of process drafts that stay.

What a rollback does: re-activates the entity definitions the upgrade replaced, puts the version and manifest hash back, adds the
hash it held to the accepted list, writes one `kind: rollback` journal row and one `module.rollback` audit entry. What it does
not do: drop anything. Types the upgrade created, process drafts it created, records written on the newer version and
constraints already promoted all stay.

Refusals (`409`, nothing is written): `no_previous_version` (never upgraded, or already rolled back); `rollback_not_recorded`
(the upgrade ran before rollback existed, so its journal row has no undo record: such a tenant cannot be rolled back, it can still
upgrade); `module_version_ahead` (an older build is running); `rollback_target_mismatch`; `rollback_below_min_data_version` (the target is below the running build's `min_data_version`, when the manifest declares one); `no_upgrade_path_from_target`;
`rollback_forbidden` with a `step_id` (a step is lossy, `irreversible` or declares no `down`: the upgrade plan names that step
under `point_of_no_return` before the upgrade is applied, so the admin knows it was a point of no return); `rollback_needs_runner`
(declared `down` steps cannot run yet); `rollback_refused` with `reason: decimal_strict_change` (data would be lost); and
`upgrade_running` (try again).

**Order for a bad release: roll the tenants back first (this route), then redeploy the previous build.** The running build still
has the newer manifest hash, so the module's writes answer `409 upgrade_required` until a new upgrade is applied or the previous
build is deployed; the reverse order is refused (`module_version_ahead`). After a rollback upgrade-on-deploy
(`LETFLOW_MODULE_UPGRADE_ON_BOOT`) leaves that module alone until an admin applies an upgrade again, but
`scripts/demo_upgrade_chain.sh` will upgrade it again on its next run.

## What the test proves, and its limit

`test/scripts/demo_upgrade_check_test.exs` runs both scripts through a real HTTP listener (`Bandit` + `curl`), signed in
with minted tokens, on a committed tenant:

- U1: the seed script builds the tenant (every kind of stock document posted, a signed count, asset documents); `snapshot`;
  every installed module is aged; plan and apply of every installed module over HTTP, all `200`; `verify` exits 0; the row
  count of every data table and the ledger count and quantity sum per cause are identical before and after.
- U2: `verify` before the apply exits 3 and names every pending module. U3: the seed script run again after the upgrade
  exits 0 and changes no table count. U4: a changed ledger quantity is found (exit 1). U5: upgrade on deploy leaves the data
  equal. U6: a post task completed in the window answers 409 `upgrade_required`, then completes after the apply. U8: a module
  with no declared upgrade window is refused `409 no_upgrade_path` and nothing changes.

**Limit.** One checkout holds one build, so a test cannot run the previous build's code. "Seeded with the previous manifest
versions" is simulated the way `test/letflow/modules/stock/upgrade_http_test.exs` does it: the tenant is seeded by the current
build, then each module's `tenant_modules` row gets an older version (stock: `0.10.0`, the lower end of its window) or, for a
module without a window, only a foreign manifest hash, and the stamps on that module's process definitions get the same hash.
So the test proves what the chain does to data, not what an older build's pack looked like. What can differ between real builds
(a renamed field, a new required field) is the breakage list below, and the real promote plus `verify` covers it on the actual
instance. If a field of the demo's stored records changed meaning between two builds, only that instance run can show it.

## Breakage list

Source: `git log -G'^ +version: "[0-9]' -- lib/letflow/modules/<m>/<m>.ex` at main `f870f0f81` (2026-11-07), and the upgrade
path rule `Letflow.Modules.Catalog.upgrade_path/3`.

**The rule that decides everything** (`upgrade_path/3`, REQ-640 / REQ-770, decision 0055 D1): an installed version `from` can be
upgraded to the build's version `to` only if the manifest declares contiguous migration steps from `from`, or, for a module with
no steps, declares `min_upgradable_from` and `from` lies in `[min_upgradable_from, version]`. A module with neither has
`min_upgradable_from == version`, so **every older version has no path**: plan answers `upgrade_path_available: false`,
`path_error: "no_upgrade_path"`, apply answers `409 no_upgrade_path`, the module stays on its old version, and its writes answer
`409 upgrade_required` (REQ-771) while the module's hash differs from the build's. Reads keep working, data is untouched
(test U8).

| Module (now) | Window today | Versions that upgrade in place | A promote from any other version | Demo effect |
|---|---|---|---|---|
| `stock` 0.36.0 | `min_upgradable_from: "0.10.0"` | 0.10.0 .. 0.36.0 | 0.1.0 .. 0.9.0: no path | stock writes refused (409) until the demo is re-seeded on a rebuilt database |
| `org` 0.4.0 | `min_upgradable_from: "0.1.0"` | 0.1.0 .. 0.4.0 | none below 0.1.0 | 0.4.0 (T-5357) adds four optional requisite fields to the legal entity; class A, no `min_data_version`. A tenant still on the 0.3.0 definition already sees the four inputs, and a save that carries a requisite is refused until the tenant is upgraded |
| `org` 0.6.0 | `min_upgradable_from: "0.1.0"` | 0.1.0 .. 0.6.0 | none below 0.1.0 | 0.6.0 (T-5364) adds seven optional fields to the legal entity (full name and legal address in kk and ru, country, post code, bank BIK); class A, no `min_data_version`. A save that carries a new field is refused until the tenant is upgraded. 0.5.0 (T-5367) adds three optional fields to the position; class A, no `min_data_version`. A save that carries one of them is refused until the tenant is upgraded. `hr` 0.16.0 (the contract register row carries the mark) has `min_data_version`, so an un-upgraded tenant's HR routes answer 503 |
| `org` 0.7.0 | `min_upgradable_from: "0.1.0"` | 0.1.0 .. 0.7.0 | none below 0.1.0 | 0.7.0 (T-5528) adds two optional fields to the legal entity (the city of the contracts in Kazakh and Russian); class A, no `min_data_version`. A save that carries a new field is refused until the tenant is upgraded. The older versions are in the rows above |
| `locations` 0.5.0 | `min_upgradable_from: "0.1.0"` (T-1860, was 0.4.0 from T-1840) | 0.1.0 .. 0.5.0 | none below 0.1.0 | none |
| `catalog_items` 0.3.0 | none | 0.3.0 only | 0.1.0, 0.2.0: no path | same |
| `codes` 0.4.0 | `min_upgradable_from: "0.1.0"` (T-1485) | 0.1.0 .. 0.4.0 | none below 0.1.0 | none: a QA tenant on 0.3.0 (gate-b5) now plans and applies |
| `assets` 0.39.0 | `0.1.0` (T-1860) | 0.1.0 .. 0.39.0 | (0.39.0, L-15 S4: `assets_card.acquisition_cost`, `assets_card.accumulated_depreciation` and `assets_card.book_value` carry `queried: true`, so a saved report may total them; definition only, class A (no stored value changes and nothing has to be created: an installed-earlier tenant reads the three fields through the JSONB path, its table is never altered); 0.38.0, REQ-760: `post_kind_change` also writes `asset_card_id` on the change of kind lines, handler registration only, no definition change: class A; 0.37.0, REQ-754 (GH #3888): the expiry reminder setting `expiry_reminder_days` (the key before it, `expiry_reminder_lead_days`, is still read) and the recipient lookup of the reminder, class A; 0.36.0, REQ-760 part 3B: the pair reversal of a change of kind, a new process definition, class A; 0.35.0, T-5350, REQ-777: the commission of the asset write-off (form DA-3) - the record type `assets_writeoff_commission_member` and three optional fields on `assets_writeoff`; additive definition, class A, an existing tenant gets the new type by the in-place upgrade; 0.34.0, T-5065, the packed approval task nodes carry `approval_route`: class A; a tenant with no route for the module `assets` sees no change; 0.33.0, T-3663, new permission `AssetsWithdraw` and route `POST /documents/:id/withdraw`, code and route only, no definition change: class A; 0.32.0, T-2849, adds the composite process `assets_acquire` and the commission flag `acquisition`; class A, existing tenants get the definition as a module-stamped draft by the in-place upgrade; 0.31.0, T-2506, `AssetsApprove` required by the packed post/reverse/approve task nodes plus the read-only `GET /approval-access` route; class A, existing pinned definitions unchanged until re-created; 0.30.0, T-2041, card photo routes, code and routes only, class A; 0.29.0, T-2017, eleven optional ДА-2 card attributes, additive definition via in-place upgrade, no card backfill or SQL migration: class A; 0.28.0, T-1932, asset count K6: route `GET /counts/:id/print/sheet`, code and route only, no definition change: class A; 0.27.0, T-1931, asset count K3: route `POST /counts/:id/scan`, `depends_on` gains `codes`, `assets_count_entry` gets `line_no` optional and three optional fields: class A; 0.26.0, T-1930, asset count K4: five optional fields on `assets_count_order`, three `/counts/:id/result` routes: class A; 0.25.0, T-1924, card print route `GET /cards/:id/print` (ДА-2): code and route only, no definition change, class A; 0.24.0, T-1929, asset count K5: four optional freeze fields on `assets_count_order`, issue refused `count_in_progress` inside the freeze: class A; 0.23.0, T-1928, asset count K2: three new record types `assets_count_line`, `assets_count_entry`, `assets_count_signature`, nine optional fields on `assets_count_order`, eight `/counts/:id` routes: class A; 0.22.0, T-1927, asset count order K1: three new record types, three document types, two permission atoms, three optional settings (`count_enabled` default off): class A; 0.21.0, T-1915, document print route `GET /documents/:id/print`: code and route only, no definition change, class A; 0.20.0, T-1897, C4 directory-based currency check: code only, no definition change, class A; 0.19.0, T-1896, currency migration release task: code only, no definition change, class A; 0.18.0, T-1876, adds the process `assets_opening` and the cause `opening`: class A; 0.17.0, T-1871, depreciation method from a list: write-path check only, no definition change, class A; 0.16.0, T-1570, adds the optional setting `storekeeper_grants`; no data change, existing tenants stay off; 0.15.0, T-1530, adds optional `depreciation_method` and `depreciation_rate` to `assets_card`: definition only, class B; 0.14.0, T-1489, adds `updates` and the `assets_card` target to two handlers, so the manifest hash changes; 0.13.0, T-1490, adds the card lock route and refusals only; 0.12.0, T-1488, makes `assets_card.org_unit_id` optional: class B, no in-place upgrade; G6 bumped 0.10.0 > 0.11.0 and G5 part 1 bumped 0.9.0 > 0.10.0, both without a window) | same: re-seed |

Every version bump below is therefore a build that breaks an in-place promote of a demo that sits on the version before it,
unless a window or step was declared with it. Builds that bumped (commit, date, step, subject):

| Module | Commit | Date | Step | Change (commit subject) |
|---|---|---|---|---|
| stock | `08cd23332` | 2026-11-04 | new 0.1.0 | module, ledger registration, balance and movement views |
| stock | `f1402b7fd` | 2026-11-04 | 0.1.0 > 0.2.0 | stock document foundation (types, life cycle, posting handler) |
| stock | `bc21755c4` | 2026-11-04 | 0.2.0 > 0.3.0 | count order and commission documents |
| stock | `c3045e674` | 2026-11-04 | 0.3.0 > 0.4.0 | receipt document with lot capture |
| stock | `8d9e6e955` | 2026-11-04 | 0.4.0 > 0.5.0 | count sheet with book quantities |
| stock | `6efba7c17` | 2026-11-04 | 0.5.0 > 0.6.0 | differences sheet posted as ledger entries |
| stock | `0990b8f93` | 2026-11-05 | 0.6.0 > 0.7.0 | count paperwork as xlsx |
| stock | `73291d24f` | 2026-11-05 | 0.7.0 > 0.8.0 | keyboard-scanner input on the count sheet |
| stock | `82acd6404` | 2026-11-05 | 0.8.0 > 0.9.0 | opening balance document and workflow |
| stock | `8e8658e3a` | 2026-11-05 | 0.9.0 > 0.10.0 | xlsx import of opening lines (**start of the window**) |
| stock | `de158019a` | 2026-11-05 | 0.10.0 > 0.11.0 | count differences posted to the ledger (cause `count_difference`) |
| stock | `583435d12` | 2026-11-05 | 0.11.0 > 0.12.0 | printed count paperwork as PDF |
| stock | `c3f875e6a` | 2026-11-05 | 0.12.0 > 0.13.0 | printed hand-over documents as PDF |
| stock | `7b8f4346a` | 2026-11-05 | 0.13.0 > 0.14.0 | voice routes |
| stock | `a131f14e5` | 2026-11-05 | 0.14.0 > 0.15.0 | storekeeper role permissions |
| assets | `cd6ddfd22` .. `6df6fc632` | 2026-11-05 .. 2026-11-07 | 0.1.0 > 0.8.0, seven bumps | card write path, expiry reminder, xlsx import, ledger registration, asset documents, `kind_change` document type |
| assets | G5 part 1 (GH #4037, T-1492) | 2026-11-08 | 0.9.0 > 0.10.0 | `opening` document kind (drafts, `POST /documents/:id/check`), record types `assets_opening` and `assets_opening_line` |
| assets | G6 (GH #4037, T-1493) | 2026-11-09 | 0.10.0 > 0.11.0 | xlsx import of opening lines (`assets_opening_line` import function), optional `external_ref_system` / `external_ref_id` pair on the opening header and line |
| assets | T-1488 (GH #3893) | 2026-11-08 | 0.11.0 > 0.12.0 | card holder from the register: `org_unit_id` optional on the card, refused on the card routes |
| assets | T-1490 (GH #3893) | 2026-11-09 | 0.12.0 > 0.13.0 | card locks: `GET /cards/:id/lock`, `inventory_number` and `kind` read-only after the first posted document |
| assets | T-1489 (GH #3893) | 2026-11-09 | 0.13.0 > 0.14.0 | the card follows a posted hand over: `post_document` and `reverse_document` update `assets_card.org_unit_id` (new `updates` field of the handler registration) |
| assets | T-1530 (GH #3893) | 2026-11-09 | 0.14.0 > 0.15.0 | depreciation method and rate on the card (information only, typed or imported) |
| assets | T-1570 | 2026-11-09 | 0.15.0 > 0.16.0 | per-tenant storekeeper grant (D-097): setting `storekeeper_grants`, `PUT /tenant/role-grants`. A tenant that installs `assets` now gets `AssetsRead` + `AssetsPost` for the STOREKEEPER; **a demo tenant installed earlier has no key and stays off** until its tenant administrator switches it on in Users and groups > Roles (or by `PUT /tenant/role-grants`). Reverse, reconcile and card write are never grantable |
| assets | T-1871 | 2026-11-13 | 0.16.0 > 0.17.0 | depreciation method from a list (D-134): `straight_line`, `reducing_balance`, `units_of_production`; write-path check only, no definition change, class A; stored free text is kept and flagged |
| assets | T-1876 (GH #4037) | 2026-11-13 | 0.17.0 > 0.18.0 | opening posts: process `assets_opening` (submit, approve), ledger cause `opening`; 409 `register_unreadable` without a tenant-wide ledger read |
| assets | T-1896 | 2026-11-13 | 0.18.0 > 0.19.0 | currency directory C3 (REQ-825): release task `Letflow.Release.Currencies.normalize/1` maps the legacy `currency` setting and card texts to ISO codes; code only, pack unchanged, class A. QA only; the operator runs it after the PM announcement (dry run first) |
| assets | T-1897 | 2026-11-14 | 0.19.0 > 0.20.0 | currency directory C4 (REQ-826): `currency/1` reads from the directory with legacy setting fallback; card writes and import refuse `currency_unknown`; check applies to the body, not the stored value; code only, pack unchanged, class A |
| assets | T-1915 | 2026-11-14 | 0.20.0 > 0.21.0 | document print: `GET /documents/:id/print` (`AssetsRead`), the plain act of an issued commission, change, hand over or write-off; code and route only, pack unchanged, class A |
| assets | T-1927 | 2026-11-14 | 0.21.0 > 0.22.0 | asset count order K1 (REQ-816): types `assets_count_order`, `assets_count_scope`, `assets_count_member`, document types ACO ACS ACR, `AssetsCountOrder` and `AssetsCountRecord`, settings `count_enabled` (off), `count_signer_role`, `count_freeze_limit_minutes`; six `/counts` routes; class A |
| assets | T-1928 | 2026-11-14 | 0.22.0 > 0.23.0 | asset count K2 (REQ-817): types `assets_count_line`, `assets_count_entry`, `assets_count_signature`, nine optional order fields, eight `/counts/:id` routes (open, lines, surplus-lines, close, sheet-signatures, reads); no new permission or setting; class A |
| assets | T-1929 | 2026-11-14 | 0.23.0 > 0.24.0 | asset count K5 (REQ-820): four optional order fields (`freeze_started_at`, `freeze_until`, `freeze_whole_unit`, `freeze_location_ids`); no new permission, route or setting; class A |
| assets | T-1924 | 2026-11-14 | 0.24.0 > 0.25.0 | card print route `GET /cards/:id/print` (`AssetsRead`, official form ДА-2): code and route only, no definition change, no new permission or setting; class A |
| assets | T-1930 | 2026-11-14 | 0.25.0 > 0.26.0 | asset count K4 (REQ-819): five optional order fields (`result_decisions`, `result_document_id`, `result_number`, `signed_at`, `signed_by`) and the routes `GET /counts/:id/result`, `PUT /counts/:id/result/lines/:line_no`, `POST /counts/:id/result/sign` (`AssetsRead` plus the configured signer role, behind the flag `count_enabled`); no new permission, setting or migration; class A |
| assets | T-1931 | 2026-11-14 | 0.26.0 > 0.27.0 | asset count K3 (REQ-818): route `POST /counts/:id/scan` (`AssetsCountRecord`, behind the flag `count_enabled`), `depends_on` gains `codes`, `assets_count_entry` gets `line_no` optional and three optional fields (`scanned_text`, `scan_outcome`, `location_id`); no new permission, setting or migration; class A |
| assets | T-2849 | 2026-12-04 | 0.31.0 > 0.32.0 | composite `assets_acquire` (request, decide, `assets_commission` child, receive) in the pack; header flag `acquisition` on the commission; no SQL migration; class A. Existing tenants get the draft by the upgrade and it is activated lazily at the first flagged issue. |
| assets | T-3663 | 2026-12-08 | 0.32.0 > 0.33.0 | permission `AssetsWithdraw` and route `POST /documents/:id/withdraw` (the author withdraws their own pending posting request, stage 1 of D-224); no definition or SQL change; class A. Nobody is granted it by the upgrade beyond the admin catch-alls. |
| assets | T-5350 (GH #3996) | 2026-12-28 | 0.34.0 > 0.35.0 | the commission of the asset write-off (form DA-3, REQ-777): the record type `assets_writeoff_commission_member` (one row per member) and three optional fields on `assets_writeoff` (`commission_order_number`, `commission_order_date`, `commission_chair_id`); no route, permission, setting or SQL migration; class A. Existing tenants get the new type by the in-place upgrade; no write-off is changed. |
| assets | REQ-760 part 3B (GH #3901) | 2026-12-28 | 0.35.0 > 0.36.0 | the pair reversal of a change of kind: process `assets_kind_change_reversal` in the pack, `reverse_document` also updates `assets_card.active`; no SQL migration, permission or route; class A |
| assets | REQ-754 (GH #3888) | 2026-12-30 | 0.36.0 > 0.37.0 | the expiry reminder setting `expiry_reminder_days` (integer, minimum 1; 30 days when the company sets none) and the recipient lookup of the reminder (the to side of the card's latest posted, not reversed commission, change or hand over; a card that is not in the register gets no reminder); no SQL migration, permission or route; class A. A tenant that stored the key before (`expiry_reminder_lead_days`) keeps its value |
| assets | REQ-760 AC1 (GH #3901) | 2027-01-01 | 0.37.0 > 0.38.0 | `post_kind_change` also targets `assets_kind_change_line` and updates its `asset_card_id`; no definition change, SQL migration, permission or route; class A |
| assets | L-15 S4 | 2027-01-02 | 0.38.0 > 0.39.0 | `assets_card.acquisition_cost`, `assets_card.accumulated_depreciation` and `assets_card.book_value` carry `queried: true`, so a saved report may filter, group by and sum them; the shipped "Asset list" report groups by `kind` and sums the three; the pack is 0.6.0 > 0.7.0; no SQL migration, permission or route; class A, reason `queried_promoted` (no stored value changes and nothing has to be created: an installed-earlier tenant reads the three fields through the JSONB path, its table is never altered) |
| stock | L-15 S4 | 2027-01-02 | 0.35.0 > 0.36.0 | `stock_receipt_line.quantity`, `stock_receipt_line.unit_price` and `stock_receipt_line.line_value` carry `queried: true`, so a saved report may filter, group by and sum them; the pack is 0.2.0 > 0.3.0; no SQL migration, permission or route; class A, reason `queried_promoted` (no stored value changes and nothing has to be created: an installed-earlier tenant reads the three fields through the JSONB path, its table is never altered) |
| stock | REQ-760 part 3B (GH #3901) | 2026-12-28 | 0.34.0 > 0.35.0 | `reverse_document` takes the pair reversal of a change of kind; code only, no definition change; class A |
| assets | T-5065 | 2026-12-23 | 0.33.0 > 0.34.0 | every packed assets approval task (`post`, `reverse`, `approve`, `decide`) carries `approval_route: true` (REQ-918 part 2C): a route saved for the module `assets` decides who approves; no SQL migration, permission or route change; class A. Running instances finish on their pinned drawing. |
| assets | T-2506 | 2026-11-21 | 0.30.0 > 0.31.0 | `AssetsApprove` guards every packed assets post, reverse and approve task node; read-only `GET /approval-access` route; no SQL migration or role-grant widening; class A. Existing tenants keep their pinned process definitions until re-created from the pack. |
| assets | T-2041 | 2026-11-16 | 0.29.0 > 0.30.0 | card photos P2: eight routes under `/cards/:id/photos` (`AssetsRead`; writes need core `PhotosAdd` / `PhotosDelete`); no definition, setting or migration; class A. Existing tenants need no data change; the routes answer after the same in-place module-row upgrade as K6. |
| assets | T-2017 | 2026-11-16 | 0.28.0 > 0.29.0 | ДА-2 card attributes: eleven optional fields, additive managed-definition upgrade (class A), no SQL migration/backfill. Existing cards unchanged; plan/apply before using the new fields. UI/issue validation, document and lifecycle sources, post-CD QA walk remain follow-ups. |
| assets | T-1932 | 2026-11-15 | 0.27.0 > 0.28.0 | asset count K6 (REQ-821): route `GET /counts/:id/print/sheet` (`AssetsRead`, behind the flag `count_enabled`), layout priv/print_forms/inv8.json; no new permission, setting or migration; class A |
| locations | `c1ce8cc22`, `95b2a7ef8`, `b6d91d665`, `cb002500b` | 2026-10-30 .. 2026-11-03 | 0.1.0 > 0.5.0 | location tree, org unit links, write permission, customer_location marker |
| org | `12ae85d3d`, `eaa1f1e49`, `acf6be347` | 2026-10-19 .. 2026-11-03 | 0.1.0 > 0.3.0 | employees as records, routes and write permissions |
| org | T-5357 | 2026-12-27 | 0.3.0 > 0.4.0 | legal address, bank, account and contact e-mail of a company (optional fields) |
| org | T-5367 | 2026-12-28 | 0.4.0 > 0.5.0 | names of a position in Kazakh and Russian, material liability mark (optional fields) |
| org | T-5364 | 2026-12-28 | 0.5.0 > 0.6.0 | full name and legal address in kk and ru, country, post code, bank BIK of a company (optional fields); class A |
| org | T-5528 | 2026-12-31 | 0.6.0 > 0.7.0 | the city of the contracts of a company in Kazakh and Russian (optional fields); class A |
| hr | T-5364 | 2026-12-28 | 0.16.0 > 0.17.0 | the employee's bank BIK on the card (optional field); class A, `min_data_version` 0.17.0: hr answers 503 until the tenant is upgraded |
| catalog_items | `e6650bb86`, `83589a94e`, `e77837a71` | 2026-10-19 .. 2026-11-03 | 0.1.0 > 0.3.0 | routes, item tracking policy (none, lot, serial, expiry) |
| codes | `d9f967f71`, `94d21b5e4`, `e8df61e8f`, `e38844c84` | 2026-11-02 .. 2026-11-08 | 0.1.0 > 0.4.0 | routes, scan lookup route `POST /resolve`, label route `POST /labels` |

Classes of decision 0055 D2 (A optional field or new type survives; B required field without a covering step needs the
administrator's acknowledgement; C rename or removal is refused): the class of a given pair is computed by the plan route at
promote time (`entity_types[].class` in the plan report) from the stored definitions, not guessed here. The commit subjects
above are mostly additions (new type, new optional field, new permission), which the plan reports as A. The one subject that
adds a rule to existing records is catalog_items `e77837a71` (item tracking policy): if the demo's items were stored before it,
that is a B candidate; read the plan.

What breaks the demo, as a standing list:

1. **A version bump of `org`, `locations`, `catalog_items` or `assets` in a build** (`codes` has had a window since T-1485). No window, so the promote of an
   existing demo is refused for that module (`409 no_upgrade_path`, exit 3 of the check). Fix in the same change that bumps:
   declare `min_upgradable_from` (a step-less module with only class A changes) or a migration step (REQ-773); otherwise the
   demo needs a database rebuild and a fresh seed. A task that bumps a module version should say so in its PR.
2. **A `stock` build that raises `min_upgradable_from` above the demo's version**, or a demo still below `0.10.0`.
3. **A change of the stored shape of a document or record** (a required field, a rename, a removed field) without a covering
   step: plan class B or C. The apply needs the administrator's acknowledgement (B) or is refused (C).
4. **A change of the seed script's expectation** (a document body shape): the seed script fails loudly with
   `STOP: <step>: HTTP 422 <reason>` after the promote (step 4 above). Fix the script in the same change.
5. **Handlers or stamp rules.** The apply moves the stamps of the module's process definitions
   (`owner_manifest_hash`) only if they carry the hash the tenant row had; a hand-edited definition keeps its stamp and its
   module writes answer `409 upgrade_required` (REQ-769 accepted hashes, REQ-771). Removing a write handler from a module breaks
   the running instances that call it.
6. **A promote that skips the chain.** With `LETFLOW_MODULE_UPGRADE_ON_BOOT` off (default) and no administrator apply, every
   changed module stays old, reads work, writes answer 409. `verify` exits 3 and names them.

Standing rules for infra: take a database backup before promote; run `snapshot` before and `verify` after; exit 1 means restore;
exit 3 means the chain is not complete, not that data is lost; run the seed script after every promote (it is idempotent and
fails loudly when a document shape changed). Keep `LETFLOW_MODULE_UPGRADE_ON_BOOT` as the owner decides: on, it applies only
what needs no administrator (class A, no data steps) and leaves the rest as `left_for_admin` (`Letflow.ModuleUpgrade.Boot.list_outcomes/0`).

7. **A version bump without `min_upgradable_from` strands every tenant** (T-1860: catalog_items 0.3.0 -> 0.4.0 and assets 0.9.0 -> 0.16.0 answered `no_upgrade_path`). Every manifest above 0.1.0 now declares a window (catalog_items, assets, locations, org declare `0.1.0`), and `test/letflow/modules/upgrade_window_test.exs` (G1) fails the build when one does not. (The assets caveat that stood here, `step_required` on `assets_card`, is closed by item 8.)

8. **Upgrades from the previous pack, with a test behind each (T-1882, PM D-139).** Two defects made a tenant on an older version unable to take the build although the plan said a path exists:
   - **catalog_items 0.3.0 -> 0.4.0** answered 409 `upgrade_failed` / `activation_refused`: U1 adds three strict decimals to `catalog_item`, and the `decimal_strict` activation gate refused any change of the strict set once the type had a record. A strict field the active version does not declare cannot be held by any record, so the gate now ignores it (flipping or removing a declared strict field stays refused).
   - **assets 0.9.0 -> 0.19.0** was read as class B (`assets_card.org_unit_id` loses `required`) with no covering step, so the apply answered `upgrade_forbidden` / `step_required`. Dropping `required` (nothing else of the field changed) is now class A, reason `required_relaxed` (`UpgradePlan.classify_entity/2`): every stored card holds the value and `required` is enforced by record validation, not by a column. No reinstall, no data step: a tenant with cards upgrades in place. Any other change of an existing field stays B.
   - Turning `queried` on (and nothing else of the field changed) is class A too, reason `queried_promoted` (L-15 S4, module `assets` 0.39.0 and module `stock` 0.36.0): the field is not new and every stored record already holds its value; `queried` decides that the field is allowlisted for a query and that a table created with the flag set carries a column for it. No data step, no reinstall. An installed-earlier tenant keeps the table it has: the upgrade creates no column for the field and runs no backfill, so the allowlist resolves it as a JSON field and the report reads it from the record's own `field_values`. Any other change of an existing field, including a field that loses `queried`, stays B.

   The 409 answers of apply and rollback (when they fail with `activation_refused`; the apply route is covered by a router-level test, `UpgradeFrom030Test` U3) now carry `entity` (the module-owned definition) and `reason` (a closed token such as `decimal_strict_change`) next to `error_code`; the plan answers 200 and never 409.

   Result per module and version pair (all through the real routes as a tenant admin; "records" = a test with data in the tenant):

   | module | from -> to | test | result |
   |---|---|---|---|
   | catalog_items | 0.3.0 -> 0.4.0 | `catalog_items/upgrade_from_030_test.exs` U1 (items, units) | upgrades (was refused) |
   | catalog_items | 0.2.0 -> 0.4.0 | `module_upgrade/previous_pack_test.exs` P1 (no records) | upgrades; window `0.1.0` holds |
   | locations | 0.4.0 -> 0.5.0 | P2 (no records) | upgrades |
   | stock | 0.10.0 -> 0.19.0, 0.14.0 -> 0.19.0 | P3, P4 (no records) | upgrades; window `0.10.0` holds |
   | codes | 0.3.0 -> 0.4.0 | P5 | upgrades |
   | org | 0.2.0 -> 0.3.0 | P6 | upgrades |
   | assets | 0.9.0 -> 0.19.0 | `assets/upgrade_from_090_test.exs` A1..A3 (cards; a commission and its balances after the upgrade) | upgrades in place (was `step_required`) |

   Limits, stated: only entity definitions are rolled back to the old shape in these tests (process definitions and settings stay current), and documents/balances cannot be written in the 0.9.0 shape by the current code, so the assets test proves that no document, register or balance type changes in the plan and that posting works on the upgraded cards. Stock and locations carry no records in P2..P4.

9. **Guard rule: no module version bump merges without an end-to-end upgrade test from the PREVIOUS pack** (PM D-139). Keep the replaced pack under `test/fixtures/previous_packs/`, add a case to `previous_pack_test.exs` (and, where the module holds records, an upgrade test with real records: items, lots, cards, documents) and move the pin of `previous_pack_test.exs` G1, which fails when a module's version differs from the last tested one. The same rule is in `docs/design/mes/13-phase1-plan.md` section 12 (C4).
