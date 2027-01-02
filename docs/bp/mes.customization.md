# Customization audit, area mes (T-3994)

Docs only. Read against `origin/main` of 3 Dec 2026 (`git show origin/main:<path>`); no product checkout, nothing run on QA.
Follows `docs/bp/mes.md` (5 processes, BP-MES-01..05), `docs/bp/backlog-sharpened-mes.md` (T-3932) and `docs/design/mes/13-phase1-plan.md`.
Rule applied: D-251/D-252: the CORE is the functionality as in the books; tenant customization is the PREFERRED way, not absolute; a deviation that cannot live in a tenant is stated with the reason and flagged for the owner.
Sources (two at least, all clause numbers UNVERIFIED, none quoted): (S1) ANSI/ISA-95 = IEC 62264 (enterprise-control integration; the model separates master data, such as material definitions and units, from transactions) and (S2) ANSI/ISA-88 = IEC 61512 (batch control; recipe, equipment and procedure are separate, version-controlled definitions); both known here from `docs/design/mes/06-market-and-standards-scan.md` sections 5 and 6, which cite search snippets only, so edition and clauses are UNVERIFIED. (S3) ISO 9001:2015, documented information and traceability (clauses from memory, UNVERIFIED). (S4) 21 CFR Part 211 / EU GMP Part I (release of lots, batch records), clauses UNVERIFIED; used only where a quality hold is named.

## 1. The honest summary

`mes_core` is an empty shell at version 0.1.0: `permissions: []`, `role_grants: %{}`, `settings_schema: nil`, `route_policies: []`, `manages_entity_types: []` (`lib/letflow/modules/mes_core/mes_core.ex`; pack `priv/modules/mes_core/pack.json` is empty per T-3932). So the area has **no MES-specific customization point today**. Every point a tenant has is a platform point that is reachable for any module. Section 2 lists them per process; section 3 lists the gaps with the books.

## 2. Customization points per process

Legend: **Who** = who may change it. **Cannot** = what it does not allow.

### BP-MES-01 -- Install mes_core (partial)

| # | Point | Where (file:line) | Who | Cannot |
|---|---|---|---|---|
| 1 | Whether the company has the module at all (install, a written reason, dependencies checked) | `lib/letflow/routers/tenant_modules.ex` (`authz_post "/", :ModulesManage`); rationale rule `lib/letflow/modules/installs.ex`; dependencies `lib/letflow/modules/mes_core/mes_core.ex` | tenant administrator (`ModulesManage`: no explicit role grant exists, `lib/letflow/api/authorization.ex`; PLATFORM_ADMIN by its unconditional clause, TENANT_ADMIN by the computed tenant-scope catch-all, as the map of BP-MES-03 records) | pick a subset of dependencies (all four, `catalog_items`, `locations`, `org`, `stock`, must be installed); install for another company |
| 2 | Module settings (`PUT /tenant/modules/:id/settings`) | route `lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules`; validation `lib/letflow/modules/installs.ex`; message `lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules/:module_id/ensure-seeds` | same | **set anything**: with `settings_schema: nil` (`lib/letflow/modules/mes_core/mes_core.ex`) only an empty map is accepted || 3 | Uninstall and reactivate | `lib/letflow/routers/tenant_modules.ex::GET /api/v1/tenant/modules/:module_id/settings`; flag `config/config.exs` `modules_uninstall_enabled false`, read at `lib/letflow/modules/installs.ex` | nobody today (flag off, a deployment setting, not a tenant one) | be used on QA or production until the flag is turned on |

### BP-MES-02 -- Refusal without dependencies / no leak to another company

No customization point: the dependency check and the per-company prefix are core rules (`installs.ex`, INV-1). A tenant cannot waive a dependency. This is correct (isolation is not a tenant choice).

### BP-MES-03 -- Who may install or remove (permission matrix)

| # | Point | Where | Who | Cannot |
|---|---|---|---|---|
| 4 | Which role holds `ModulesManage` | `lib/letflow/api/authorization.ex`, `endpoint_policy_key` rows `:1371,1592-1609` | platform: the matrix is code; the tenant administrator can only assign users to the built-in roles (`docs/roles.md`) | give the permission to STOREKEEPER or a new tenant role: the permission has no grant row to edit (`lib/letflow/modules/mes_core/mes_core.ex` `role_grants: %{}`) |

### BP-MES-04 -- MES data paths (planned, not buildable)

None exist: no types, routes or handlers on main (T-3932 grep for `uom_conversion|quality_status|set_lot_status|"consume"|mes_recipe` in `lib/ priv/`: no hit). What the plan will give a tenant is listed in section 3 as target state, not as today.

### BP-MES-05 -- Unknown module id answered with one 404

No customization point (an error rule, INV-5: not-found and forbidden are the same answer). Correct as core.

### Platform points a MES tenant already has, outside any MES process

These are used by MES later; today a tenant can use them on its own data:

| # | Point | Where | Who | Cannot |
|---|---|---|---|---|
| 5 | Own entity types (tenant-defined record types and fields) | `lib/letflow/routers/entities.ex::POST /api/v1/entities/definitions` (`authz_post "/definitions", :EntitiesDefinitionsWrite, scope: :tenant_wide`) | TENANT_ADMIN (`lib/letflow/api/authorization.ex` list of tenant-admin atoms) | change a type a module manages (`manages_entity_types`); a field of a catalog type is not added by a tenant |
| 6 | Own process definitions (approval or exception flows with human tasks) | `lib/letflow/routers/definitions.ex::POST /api/v1/definitions` (`authz_post "/", :DefinitionsCreate`) | tenant roles with `DefinitionsCreate` (not re-read for its role list here: UNVERIFIED which roles) | change a posting path of the stock ledger |
| 7 | Stock module setting `count_freeze_limit_minutes` (1..5760, default 120) | `lib/letflow/modules/stock/stock.ex`, doc `:248` | the module-settings route above (point 2), for module `stock` | affect MES: it is a stock setting |
| 8 | Stock document numbering (prefix, year, pad) | `lib/letflow/modules/stock/stock.ex` (assumptions "owner may change at GATE B") | **nobody in a tenant**: fixed in the module registration | choose the series: hard-coded, see gap G7 |

## 3. Gaps: hard-coded in core, but the books treat it as configurable

For each gap: the behaviour, the books, three options (a) customization point (tenant data, no code), (b) module setting (`settings_schema`, an upgrade of the module), (c) core change; a recommendation. Everything is a PLAN row: it is not on main.

**G1. mes_core has no setting at all.** The plan wants none for MES itself (`docs/design/mes/13-phase1-plan.md` "no new environment variable. The only new setting is `lot_hold_enabled`", and that one belongs to `stock`). Books: S1 treats site and enterprise parameters (units, work centres, shifts) as master data of the site, not as constants. Options: (a) tenant entity types for site parameters; (b) a `mes_core` `settings_schema` with the few switches; (c) core constants. Recommend **(b) for switches, (a) for lists**. Flag: none yet; decide when M2 (recipes) arrives.

**G2. Lot quality hold is planned as a core status table with a stock switch.** Plan: `quality_status` (`quarantine | released | rejected`) fixed, move table fixed (`backlog-sharpened-mes.md` note T-3819), enforcement behind the stock setting `lot_hold_enabled` default false (`docs/design/mes/13-phase1-plan.md`). Books: S4 (a lot is held until the quality unit releases it) and S3 (control of nonconforming output) fix the principle (hold, release, reject, reason, audit) and leave the **list of states and who releases** to the site's quality procedure. Options: (a) tenant-defined status list, (b) setting for the switch (planned) plus fixed three states, (c) core table (planned). Recommend **(b) as planned**: three states are the minimum that every book names; a tenant that needs "conditional release" asks for a core change. **Flag for the owner:** the move table and the three states stay in core; whether a tenant may add states is an owner decision.

**G3. Who releases a lot.** One new permission, one writer (T-3819 note). Books (S4): release authority belongs to the quality unit, independent of production. A tenant must be able to give it to its own QA role. Options: (a) tenant role holding the new permission (works if the role editor exists: UNVERIFIED for custom roles; today `role_grants` live in the manifest, `lib/letflow/modules/mes_core/mes_core.ex`), (b) setting naming a role, (c) core grants. Recommend **(c) grant to a QA role in the manifest plus (a) assignment of users**. Flag: independence of QA from production is a rule of S4, so a tenant must not be able to give release to the operator role by accident: the grant stays in code.

**G4. Units and conversion (U2/U3).** Planned: tenant rows for conversions (`catalog_uom_conversion`), density as an item field (`priv/modules/catalog_items/entity_definitions/catalog_item.json`), converter in core, nine-decimal rounding fixed, posting takes the base unit only (`lib/letflow/modules/catalog_items/catalog_items.ex`). Books: S1 (a material has one base unit, others derived), the ISO quantities standard / UCUM (no cross-dimension conversion without a factor; UNVERIFIED clauses). This is **already right**: rows are tenant data, the algorithm is core. Gap: the scale of nine decimals is a ledger rule, not a tenant choice. Recommend keep. No flag.

**G5. Recipes, versions and procedures (M2/M3, planned).** Books (S2): the recipe, the equipment requirements and the procedure are definitions the site edits and versions; the standard fixes the structure, not the content. Plan: recipe and version records are tenant data (`mes_recipe` types, not on main). Options: (a) tenant data with versioning (planned), (b) setting per recipe type, (c) core fixed procedure model. Recommend **(a)**; the core carries only the structure. Gap to watch: the version rule (who approves a version, whether a released version is immutable) must not be a tenant switch because S3 (documented information) needs control of changes. Flag for the owner: "released version is immutable" is a core rule, deviation from "tenant first" stated.

**G6. Consume and produce causes (S1).** Core in the stock ledger (`stock/ledger_policy/declare.ex` (`@one_leg`), the `causes` map of the stock registration in `stock.ex`), decision 0087 D1/D1a. The books would let MES own its ledger (S1 separates MES transactions from ERP inventory); one registration per ledger forbids it. **Deviation, flagged for the owner (already decided):** options (a) not possible for a tenant, (b) a separate ledger cannot consume stock lots, (c) a core change letting a manifest name another module's registration, a larger blast radius. Recommend keep the decision.

**G7. Document numbering and prefixes (stock documents, inherited by MES documents).** Hard-coded in the registration: year numbering, prefix `RCP`, pad 6 (`lib/letflow/modules/stock/stock.ex`). Books (S3: documented information is identified; the format is the organisation's choice) treat the series as configurable. Options: (a) a tenant number-series record read by the document numbering (needs a core reader), (b) module setting prefix and pad, (c) leave in core. Recommend **(b)** for MES documents when they exist (cheapest, same mechanism as `count_freeze_limit_minutes`). Flag: changing a series after postings exist must not renumber old documents (an audit rule), so it needs a core guard.

**G8. Statuses and routing of an MES document (start, complete, approve).** Planned as handlers and a process (BP-MES-04). Books (S1: activity states are defined by the standard, the routing of approvals is the site's). Recommend **(a)**: the approval flow is a tenant process definition (point 6), the states are core. Not yet on main.

**G9. Uninstall is off (point 3).** A module that cannot be removed is not a customization the tenant can undo; ISA-95 integration practice expects a site to enable and disable functions (S1, UNVERIFIED). Options: (a) none possible in a tenant, (b) per-tenant flag, (c) turn the deployment flag on after the child-start hole of `lib/letflow/engine.ex` is settled. Recommend **(c)**, owner's decision (it also blocks the walkthrough of BP-MES-01). The child-start hole is settled: a SUB_PROCESS child of a definition whose module is uninstalled is refused the way a direct start is refused (`lib/letflow/modules/start_gate.ex::Letflow.Modules.StartGate`, `lib/letflow/engine/sub_process.ex::Letflow.Engine.SubProcess`); the flag itself stays off until an operator turns it on.

**G10. Shift calendar, work centres, equipment (planned ISA-95 objects).** Not in the 5 processes, not on main; the plan puts equipment in the register family (`docs/base-simple-document.md`, D-225: not ledgers). Recommend tenant data (a) when designed; no core constant.

## 4. What cannot live in a tenant (owner list)

1. Tenant isolation, not-found equals forbidden, the dependency check (INV-1, INV-5): core, correct.
2. The posting rules of the stock ledger, including consume and produce and the nine-decimal scale (G4, G6).
3. The released-recipe-version immutability and the lot-status move table (G2, G5): they hold quality records.
4. Release authority of QA (G3).
5. The deployment flag `modules_uninstall_enabled` (G9): not a tenant setting by design.

## 5. Checks and limits of this note

- Every `file:line` above was read on `origin/main` today; the lines of `authorization.ex` that list `:ModulesManage` show no explicit tenant-role grant (`grep -n ModulesManage`: 287-296 prose, 399, 488, 586, 694, 1371, 1592-1609, 1921).
- UNVERIFIED: all clause numbers of S1..S4; which tenant roles hold `DefinitionsCreate` (point 6); whether a tenant can create a custom role (G3). Open questions go to the owner, not decided here.
- Planned items (G1..G10 targets) are marked planned: none is on main.
