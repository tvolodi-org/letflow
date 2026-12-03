# MES area: runner scenarios designed for the processes that have none (T-3729, 3 Dec 2026)

DESIGN ONLY. Nothing here was run on QA (D-194). Source: `docs/bp/mes.md` "Gaps of the area": three processes have no
runner scenario (BP-MES-01, BP-MES-02, BP-MES-04). BP-MES-03 and BP-MES-05 already have scenarios
(`test/uat/processes/SEC-MES-03-module-management-per-role.json`, `SEC-MES-01-unknown-module-uniform-404.json`).
The runner draft is a `.draft.txt` so it stays out of the dry-run selection and of `check_catalog`; it passes
`check_processes.py --strict` on a `.json` copy (1 file, 0 problems).

## Table

| Process | Playable by the runner | File / walk | Status |
|---|---|---|---|
| BP-MES-01 install mes_core | refusals only (no rationale, blank, not text, no module id: 422; storekeeper 403) | `BP-MES-01-install-refusals.draft.txt` | READY (design). The refusals write nothing |
| BP-MES-01 install success, 409 already installed, 422 missing dependency | NO | manual walk A below | WAITING FOR a disposable company or the uninstall flag on QA (owner: operator/PM) |
| BP-MES-02 missing dependency, no leak to another company | NO | manual walk B below | WAITING FOR two disposable companies, one lacking `stock` (owner: PM) |
| BP-MES-04 MES data paths | NO (nothing to refuse: mes_core has no routes, screens, handlers or permissions on main) | none | WAITING FOR MES plan tasks M2..M11 (docs/design/mes/13-phase1-plan.md); no requirement exists yet (PM to queue) |

## Grounding (read from code at main)

- Install request: `authz_post "/", :ModulesManage` (`lib/letflow/routers/tenant_modules.ex:63`); handler `handle_install` (line 331-373):
  422 "rationale is required", 404 unknown module, 409 "module already installed", 422 "missing dependency: <id>",
  422 `request body must include a string "module_id"`.
- Rule order in `Installs.install/3` (`lib/letflow/modules/installs.ex:395-416`): rationale, module lookup, already installed,
  dependencies, pack, insert. A blank rationale (`installs.ex:1040-1050`) is refused first, so the refusal steps hold even where
  mes_core is already installed.
- mes_core: id `mes_core`, version 0.1.0, depends_on `catalog_items, locations, org, stock`
  (`lib/letflow/modules/mes_core/mes_core.ex:21-23`); registered in `config/config.exs:81`.
- Uninstall is off: `config/config.exs:198` `modules_uninstall_enabled false`; `Installs.uninstall_enabled?/0` (`installs.ex:159`).
  Hence a real install cannot be undone on the shared QA company.
- Roles: ModulesManage is held by the tenant administrator only (see SEC-MES-03); the storekeeper answer is 403 "insufficient permissions".
- Existing machine proof for the install paths: `test/letflow/modules/mes_core/install_test.exs` (I-01..I-03).

## Manual walk A: BP-MES-01 install (on a disposable company with stock, org, locations and catalog_items installed)

Actor: the tenant administrator of that company. Precondition: the four dependency modules are installed; mes_core is not.
1. List the company's modules (Modules screen). Expect: no mes_core row. Record the row count.
2. Install mes_core with a written reason. Expect 201; the list gains one mes_core row, version 0.1.0; no new screen, route or permission appears for any role (the module is an empty shell).
3. Install it again with a reason. Expect 409 "module already installed"; the row count stays.
4. Refusals as the storekeeper: the install request answers 403; the list is unchanged.
Cleanup: none possible while the uninstall flag is off, which is why the company must be disposable.

## Manual walk B: BP-MES-02 dependency and isolation (two disposable companies, A with all four dependencies, B without stock)

1. As B's administrator install mes_core with a reason. Expect 422 "missing dependency: stock" (the first missing id the check meets; read the id from the answer, do not assume the order); B's module list has no mes_core.
2. As A's administrator install mes_core. Expect 201.
3. As B's administrator list modules. Expect still no mes_core (schema-per-tenant, INV-1).
4. Send the install with a `tenant` key in the body from A's administrator naming B. Expect it has no effect: the row appears only in A (tenant_modules.ex moduledoc: tenant is never read from the body).

## Left

BP-MES-04 only (not buildable). Both manual walks wait for a disposable company; the runner has no tenant-create step for them.
