# Cross-check of docs/bp/backlog-sharpened-mes.md (T-4019)

DOCS ONLY. Read on origin/main f90d5d26a (4 Dec 2026) with `git show` / `git grep`; no clone, nothing run on QA (D-194).
Reviewed: the MES page (9 notes: T-3793, T-3794, T-3819, T-3820, T-3795, T-3796, T-3797, T-3798, T-3800) against the nine other
`backlog-sharpened-*.md` pages (assets, designer, exam, maintenance, master, platform, procurement, stock, tenant-admin).
Rule D-251/D-252: core as in the books, tenant customization preferred (not absolute), two recognised sources, UNVERIFIED marked, no invented clause numbers.
Note: `docs/backlog-candidates-mes.md` is not on main (`git ls-tree origin/main docs/backlog-candidates-mes.md`: empty); the page says so itself. `docs/design/mes/13-phase1-plan.md` exists.

## 1. Sources: exist, and cited the same way?

| Source on the MES page | Check | Result |
|---|---|---|
| 21 CFR Part 211 (211.22, .84, .165, .186, .188, .192) and Part 11 (11.10(e), .50, .70) | named, clauses marked UNVERIFIED | OK, same form as the rest. The MES page is the only page citing Part 211 and Part 11, so nothing to compare; the second recognised source (EU GMP Part I / Annex 11, ICH Q7) is always present: two sources per note. |
| ISA-95 / IEC 62264-1:2013, 62264-2:2013; ISA-88 / IEC 61512-1:1997 | standard named, clause UNVERIFIED | OK. T-3793 says "ISA-95 / IEC 62264-1:2013", T-3794 says only "IEC 62264-1:2013": use the T-3793 form everywhere (also T-3819, T-3820 say "ISA-95" with no IEC number: add it). |
| ISO 80000-1 / ISO 80000-4, UCUM | named; 80000-4 clause UNVERIFIED | OK. Do not confuse with ISO 8000 (data quality) cited by the master page. UCUM has no clause; fine. |
| ISO 9001:2015 8.6, 8.7 | clauses UNVERIFIED | Inconsistent marking: "8.6/8.7" appear as numbers, followed by "clauses UNVERIFIED" in T-3819, but T-3798 writes "ISO 9001:2015 8.7" with no mark. Add "(UNVERIFIED)" in T-3798. |
| ISO/IEC 17025:2017 clause 7.8, ISO 2859-1 | marked UNVERIFIED | OK. |
| "ICH Q7 section on master production instructions" | section UNVERIFIED | OK (not invented), but name it by title only: "ICH Q7 (GMP for active pharmaceutical ingredients), section UNVERIFIED". |
| Decision 0087 "Status ACCEPTED (2026-11-13, T-1838)" at line 3 | read | CONFIRMED: line 3 of `docs/migration/decisions/0087-mes-posting-without-third-copy.md` says so. D1/D1a are cited; header of the file confirms D1a was added in T-1838. |
| "grep G11: only docs/assets/kz-forms-mapping.md, unrelated" (page head) | re-run `git grep -n G11 origin/main -- test lib scripts` | **WRONG.** Hits: `test/letflow/security_probe/g11_route_inventory_probe_test.exs` (module `G11RouteInventoryProbeTest`), `test/letflow/security_probe/g11_secret_scan_probe_test.exs` (named at line 22), `test/letflow/ci_select_tests_test.exs`, plus assets-owned "G11" labels (`lib/letflow/modules/assets/form_count_inv8.ex`, `test/letflow/modules/assets/storekeeper_assets_test.exs`: different meaning). So "G11 inventory" = the route-inventory security probe. Replace the sentence with: "G11 inventory = `test/letflow/security_probe/g11_route_inventory_probe_test.exs` (the tagged probe set, run in the checks step); a new route moves it." The assets page (lines 113, 152) uses "G11" too and should say the same file. |
| UAT assumption markers (M2 four-eyes approval, M6 releaser independence) | read | Correct form "UAT assumption, to be confirmed by the process owner". Consistent with the stock page. |

UNVERIFIED lines per page (grep -c): exam 6, master 6, designer 7, platform 7, procurement 8, maintenance 9, mes 11, stock 14,
tenant-admin 15, assets 17. MES is mid-range, matching its 9 regulated-industry notes.

## 2. CORE vs TENANT CUSTOMIZATION: one rule?

The rule used on the other pages: "Core = the engine rule or state list; Tenant = the setting, list, field or file the tenant owns; a knob is deliberately absent where it would weaken isolation or a security limit, and then the absence is named."

1. **T-3793, T-3794, T-3800: consistent.** Rows, density, layout are tenant data; code is core. T-3794 "Tenant: none beyond who may read" matches the stock page's wording for pure read paths.
2. **T-3819 (L1): one inconsistency.** It lists the move table as core and "who holds the permission" as tenant, but says the `lot_hold_enabled` setting "belongs to S2". That is a tenant knob that is promised and not placed in any note on this page (S2 is not in this page's nine rows). Corrected text: "Tenant: who holds the permission; the hold setting `lot_hold_enabled` (default off, UNVERIFIED name: the plan names it, no code on main) comes with S2, not in this task. This task adds no setting." Checked: `git grep -n lot_hold_enabled origin/main -- lib priv` gives no hit.
3. **T-3795 (M2): inconsistent with stock/assets.** There, a four-eyes switch is a module setting with a real `settings_schema` entry and a stated default. Here "approval by a different person is a TENANT setting" but `mes_core` has `settings_schema: nil` (`lib/letflow/modules/mes_core/mes_core.ex`). Corrected text: "Tenant setting `approval_four_eyes` (default off, as in stock) needs a `settings_schema` for `mes_core`: that is a manifest change and part of this task's pins; name it in the acceptance list." Same for T-3797 (setting "releaser must not be the batch's producer", default on): it also needs the `settings_schema`; state which task adds it (first one to merge: M2).
4. **Default direction differs:** M2 four-eyes default off, M6 releaser independence default on. Not wrong (the books treat independence of QC as stronger than recipe approval; 21 CFR 211.22 UNVERIFIED), but say so in one sentence in T-3797 or the reader sees an inconsistency.
5. **T-3820 (S1):** states the deviation (core change not taken, 0087 D1/D1a) with options a/b/c, as D-252 asks. Same pattern as the stock page. OK.
6. **T-3798 (M9):** states the e-signature deviation with options. Good. Its "customization point for a tenant signature provider" is listed as an option only: consistent with D-251 (preferred, not absolute).
7. **T-3796 (M3):** numbering as a tenant `DocumentType` row is the pattern the assets page uses (`lib/letflow/modules/assets/assets.ex`: prefixes ACM, ACH, AHO, AWO, AKC) and maintenance uses (WR, WO). The page names only the maintenance collision: add that assets holds `ACM ACH AHO AWO AKC` too; MES must pick prefixes outside `WR WO ACM ACH AHO AWO AKC`.

## 3. file:line places on origin/main (each read)

| Cited place | On origin/main now | Verdict |
|---|---|---|
| `lib/letflow/modules/catalog_items/catalog_items.ex` `@types` | `@types [` is at line **57** (`lib/letflow/modules/catalog_items/catalog_items.ex` is the "must stay equal" comment) | moved by 1: say  |
| `lib/letflow/modules/catalog_items/catalog_items.ex` version 0.5.0 | line 71 `version: "0.5.0"` | OK |
| `lib/letflow/modules/catalog_items/catalog_items.ex` permissions | `permissions: [:CatalogLotsWrite],` | OK |
| `lib/letflow/modules/catalog_items/catalog_items.ex` route_policies | `route_policies: [` at 80, entries 81-83 | OK (80-84) |
| `lib/letflow/modules/catalog_items/catalog_items.ex` "scope_declarations" | line 79 is `settings_schema: nil`; `manages_entity_types` 85, `scope_declarations` **91**, `import_functions` 97 | imprecise: write `manages_entity_types :85`, `scope_declarations :91`, `import_functions :97` |
| `lib/letflow/modules/catalog_items/catalog_items.ex` `active?` `item_uom_valid?` | `def active?` and `def item_uom_valid?` both exist near these lines; the grep of the two names gave lines 159 (ReadApi.active? body) and the defs on 158 / 170 | OK |
| `lib/letflow/modules/catalog_items/router.ex`, moduledoc line 5 "no read routes" | moduledoc says "no read routes (screens read through `POST /entities/query`)"; three lot routes only | OK |
| `lib/letflow/modules/catalog_items/lots.ex` `@create_keys`/`@update_keys` | lines 31 and 32 | OK |
| `lib/letflow/ledger.ex` `hold_exclusive!(prefix, ledger_id)` | `@spec` at 196, `defdelegate` at 197 | OK (+1) |
| `declare.ex` `@one_leg` | line 44 `@one_leg %{` | OK |
| `lib/letflow/modules/stock/stock.ex` version 0.27.0 | line 456 | OK |
| `lib/letflow/modules/stock/stock.ex::stock.post_batch_consume` causes | `causes: %{` is at 737, `receipt` first at 738 | OK |
| `handlers.ex` `post_document` `post_kind_change_out` | both defs at those lines | OK |
| `lib/letflow/modules/mes_core/mes_core.ex` depends_on catalog_items | version 0.1.0, `depends_on: ["catalog_items", "locations", "org", "stock"]`, `permissions: []`, `manages_entity_types: []` | OK. Note depends_on already holds `stock`; the page's T-3797 says only catalog_items direction is declared: say both. |
| `lib/letflow/modules/maintenance/maintenance.ex` DocumentType pattern | `@types` 56, `@document_types` 58-77, prefixes WR and WO | OK (58-77) |
| `priv/modules/catalog_items/entity_definitions/catalog_item.json` `density_kg_per_l` | name at line 66 | OK |
| `scripts/uat/README.md` `present` | the `present` bullet is at 111-112 | OK |
| `priv/print_forms/messages.json` has only ru and kk | 0 hits for `"en"`; entries carry `ru`, `kk`, `kk_status` | CONFIRMED |
| `lib/letflow/modules/stock/form_z6.ex` print module | exists | OK |
| `mix letflow.check_boundaries` | `lib/mix/tasks/letflow.check_boundaries.ex` | exists |
| Plan version `0.17.0` stale | `docs/design/mes/13-phase1-plan.md` say 0.17.0; main is 0.27.0 | CONFIRMED, the page's correction is right |
| "Nothing of U2, U3, L1, S1, M2..M9 exists on main" | no `mes_work_order` in `lib/letflow/modules` (only maintenance has `"WO"`); `mes_core` manifest has no types | CONFIRMED |

Not moved: everything except the three line numbers above (`@types` 58 to 57, `scope_declarations` 79-100 to 91, G11 claim).

## 4. Verdicts: agree?

| Item | Page verdict | Agree? | Corrected text |
|---|---|---|---|
| T-3793 U2 | READY | **Agree**, with one addition | Add: "`import_functions` row is NOT optional if the tenant is to load conversion rows by file (owner examples are tenant data entered by import or screen): decide it in the task, default yes." Reason: page says "only if importable (decide in the task)" while note 2 says rows come "by import or screen". |
| T-3794 U3 | NEEDS A CHANGE | **Agree** | Also: the route returns the converter answer, so it needs the same `CatalogLotsWrite`-free read permission; say the role grants are decided by the BA with the PM, not here. Its moduledoc line to update is `router.ex`. |
| T-3819 L1 | READY | **Disagree: NEEDS A CHANGE** | The row must say what holds the exclusive stock lock: `lots.ex` calling `Ledger.hold_exclusive!(prefix, "stock")` (`lib/letflow/ledger.ex`) is a boundary risk the note itself says may need moving the writer into `stock`. A task whose acceptance has an "if the boundary lint fails, move the writer" branch is not READY. Corrected verdict: "NEEDS A CHANGE OF THE ROW: run `mix letflow.check_boundaries` first (design step); if it fails the writer lives in `stock` and the permission/route belong to `stock`, version `0.27.0` bump, one-writer lock of S1." Also add the `lot_hold_enabled` point of section 2. |
| T-3820 S1 | READY | **Agree** | Add that it blocks every other stock task (one-writer lock). Already in the note; fine. |
| T-3795 M2 | NEEDS A CHANGE | **Agree** | Add the `settings_schema` need of section 2 point 3. |
| T-3796 M3 | READY | **Agree**, row correction | Add prefix collision list (section 2 point 7): `WR WO ACM ACH AHO AWO AKC`. |
| T-3797 M6 | READY | **Disagree: NEEDS A CHANGE** | Three open points make it unbuildable as written: (1) tenant setting for releaser independence needs `settings_schema` (module has none); (2) it needs L1, which is itself not READY; (3) "the decision and status change are one transaction" while the status writer holds the exclusive stock lock: the acceptance must test that a decision does not deadlock with a concurrent posting. Corrected verdict: "NEEDS A CHANGE OF THE ROW: add setting, settings_schema, and the concurrency test; after L1 and M3." |
| T-3798 M9 | READY | **Agree** | Make the Part 11 sentence a stated deviation in the row: "no legal e-signature; nobody may claim 21 CFR Part 11 or Annex 11 compliance (UNVERIFIED clauses)". |
| T-3800 M8 | NEEDS A CHANGE | **Agree** | Also ensure the print form is registered in the print-form catalog test; keep ru/kk only unless the owner extends `messages.json`. |

Tally: page says 6 READY, 3 NEEDS A CHANGE; this review: 4 READY, 5 NEEDS A CHANGE (L1 and M6 changed).

## 5. Fixes the writer of the page should make

1. Replace the G11 sentence (section 1).
2. Three line numbers (section 3).
3. Add `settings_schema` need to M2 and M6; add the `lot_hold_enabled` wording to L1 (section 2).
4. Align IEC 62264 citation form and the ISO 9001 UNVERIFIED mark (section 1).
5. Change verdicts of L1 and M6 (section 4).

Commands: `git -C product show origin/main:<path> | sed -n 'N,Mp'` for every line; `git grep -n G11 origin/main -- test lib scripts`; `git grep -c UNVERIFIED` per page in the worktree.
Not checked: the exact clause numbers of any standard (all UNVERIFIED on the page, none opened here either).
