# Why does HR change the core? What a module must edit outside itself today (design)

Written 16 Dec 2026 by the business analyst (task T-4640), for the owner's question: "Why does HR change tenants, permissions and
other things related to the core? Wrong architecture?"

**Design only. No code is changed and no build task is queued.** Every statement about the code and the git history was read or
measured on the trunk at commit `242d859fa`. How each number was made is in section 7.

## The short answer

- **Partly wrong architecture, yes.** The platform already lets a module declare its own permissions and the permission of each of
  its routes, in its manifest. Stock and assets do that. HR does not.
- **HR does not, because of two missing words in the manifest.** A module cannot say "this permission is kept from the company
  administrator" and cannot say "the administrator may give this permission to a role". HR needs both. So its permission was made
  a core permission (D-276 option A), and then every HR route needs a line in the central file
  `lib/letflow/api/authorization.ex`.
- **The PM's facts are right, with one number corrected.** `authorization.ex` was touched by 20 of the 30 commits that built HR:
  two commits out of three, not almost every one. 17 of those 20 only added a route line. One commit touched `instances.ex`. The
  role-model fix `23df6cfa1` touched exactly the six core files named.
- **HR changes permissions. It does not change tenants.** No HR commit touched tenant provisioning or the table of installed modules.
- **The slow check has a second half.** `authorization.ex` sits in the folder `lib/letflow/api/`. Since 16 Dec a change in that
  folder adds up to 48 guard test files to the standard check. That is why the same one-line edit became expensive this week.
- **The fix is small:** add the two words to the manifest and move the HR lines into the HR manifest. Section 5.

## 1. As built, and 2. which is which

Six modules: HR, stock, assets, maintenance, catalog items, and as the sixth MES (`mes_core`, built 4 to 6 Dec). A cell is the number
of commits on the trunk that changed the module's own folder **and** this core file. The number under the module's name is how many
commits changed the module's folder.

"Registry" means: a list that every module must add a line to, or a file generated from such lists. Nothing about the platform
became different. "Core" means: a real extension of the platform. It would be a core change in any design.

| Core file, and why it had to be edited | Where the edit is | HR (30) | Stock (118) | Assets (53) | Maint. (13) | Catalog (18) | MES (6) | All | Which is which |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| Permission matrix golden. A generated snapshot of role x permission; its header lists the version of every module, so even a version bump changes it | `priv/permission_matrix/effective.golden:4` | 11 | 30 | 34 | 10 | 9 | 5 | **99** | Registry |
| Central permission list: only a route-to-permission line or a permission name was added | `lib/letflow/api/authorization.ex:1629-1714` (the HR lines), `:679` (`:HrAccess` in the list) | 17 | 2 | 1 | 0 | 0 | 0 | **20** | Registry |
| The roles document. A test compares it with the permissions | `docs/roles.md:297` | 1 | 7 | 8 | 9 | 2 | 2 | **29** | Registry |
| Route scope list: one line per route of a scoped role | `lib/letflow/api/route_scope.ex:137` | 0 | 4 | 1 | 0 | 0 | 0 | **5** | Registry |
| Module list and per-module switches in the configuration | `config/config.exs:72`, `config/test.exs:316` | 1 | 3 | 3 | 2 | 1 | 1 | **11** | Registry |
| The process map of the platform area (the bp json hot spot) | `docs/bp/platform.json`, `docs/bp/platform.md` | 9 | 0 | 0 | 0 | 0 | 0 | **9** | Registry |
| Central lists of the web application: menu words, query keys, access fixtures, module list | `web/src/components/layout/navMessages.ts:20`, `web/src/api/queryKeys.ts`, `web/src/auth/access/fixtures.ts`, `web/src/modules/registry.ts:26` | 4 | 5 | 1 | 0 | 0 | 0 | **10** | Registry |
| The list of print forms on the admin page: one line per template of a module | `web/src/pages/admin/official-forms/officialFormsModel.ts:31` | 5 | 1 | 0 | 0 | 0 | 0 | **6** | Registry |
| Central permission list: a rule of access itself changed (a new role, what an administrator may grant, a permission kept from the administrator) | `lib/letflow/api/authorization.ex::grantable`, `::core_role_allows?` | 3 | 2 | 3 | 0 | 0 | 0 | **8** | Core: the role model |
| The module framework: a new thing a manifest can say, a new catalog check | `lib/letflow/modules/catalog.ex::validate`, other `lib/letflow/modules/*.ex` | 0 | 12 | 5 | 1 | 2 | 0 | **20** | Core |
| The print and document engine: for example "hide this field on some documents" | `lib/letflow/documents/form_print.ex::visible`, other `lib/letflow/documents/**` | 2 | 14 | 6 | 0 | 0 | 0 | **22** | Core |
| Ledger, records, process engine, tasks, numbering, instances: for example "read the plain number of a document", "read the names of the people behind an action" | `lib/letflow/number_sequences.ex::number_value`, `lib/letflow/instances.ex::actor_labels_by_id` | 4 | 17 | 4 | 0 | 2 | 0 | **27** | Core |
| Any other platform code: request plugs, core routers, export, admin screens | for example `lib/letflow/plugs/authorize.ex`, `lib/letflow/routers/me.ex`, `lib/letflow/api/tenant_grants.ex` | 6 | 39 | 13 | 2 | 2 | 0 | **62** | Core |
| **Registry touches** | | **48** | **52** | **48** | **21** | **12** | **8** | **189** | |
| **Core touches** | | **15** | **84** | **31** | **3** | **6** | **0** | **139** | |

**Count: 189 of the 328 touches are registry edits, 58%.** They are the part that a better design removes. The other 139 are real
platform work and stay.

Besides the rows above, four test files hold snapshots of all routes of the product
(`test/fixtures/route_scope/tenant_wide_default_routes.txt` and three tests in `test/letflow/api/` that read or count it). 63 of the
module commits had to edit at least one of them. They are a registry too. They are not in the 328, because they are tests.

Three things a module does **not** have to edit, in case they were suspected:

- **The router.** A module's routes are mounted by one generic line that asks the catalog (`lib/letflow/routers/modules.ex:124`).
- **The table of installed modules** (`tenant_modules`). Installing writes a row of data. No code changes.
- **Tenant provisioning, for HR.** No HR commit touched `lib/letflow/tenant_provisioning.ex`.

## 3. The standard way

### 3.1 The practice

A module is a package. It declares what it brings: its permissions, the permission of each of its screens and routes, its menu items.
The platform reads the declarations of all modules and builds its lists from them. Adding a module, or a screen to a module, edits
no file of the platform.

Sources for this practice. They are named from professional knowledge and were **not opened for this page, so both are UNVERIFIED**:

1. Odoo, developer documentation: a module's manifest and its own data files for access rights and menus. UNVERIFIED.
2. Django documentation, "Applications" and "Permissions and authorization": each app declares its own models' permissions and the
   framework collects them; the project only lists the installed apps. UNVERIFIED.

CORE (as in the practice): the declaration in the manifest and the platform reading it. TENANT CUSTOMIZATION: nothing changes. A
company still decides which of its roles gets which permission, on the groups page, and that is kept at upgrade.

### 3.2 What the platform already has for this

Two existing mechanisms were compared, item by item. A: the **module registry**, that is the manifest and the catalog. B: the **menu
records** of the side-menu design (`docs/bp/platform-side-menu.md`, designed, not built). Two modules were compared for how they use
A: **stock** and **HR**.

A. The module registry, manifest and catalog:

- A module names its own permissions (`lib/letflow/modules/stock/stock.ex:475`) and the core adds them to the list of all
  permissions (`lib/letflow/api/authorization.ex:788`). **Reused** as it is.
- A module says which permission each of its routes needs (`stock.ex:514`) and the core reads it from the manifest when a request
  comes (`authorization.ex:1851`). **Reused** as it is. Stock has 118 commits and only 2 of them added a route line to the central file.
- A module says which built-in roles get its permissions from the start (`stock.ex:488`, read at `authorization.ex:2245`).
  **Reused** as it is.
- The catalog refuses a manifest that names a permission of the core or a permission it does not own
  (`lib/letflow/modules/catalog.ex:794`, `:850`). **Reused** unchanged. It is also the reason HR could not list its routes while
  `:HrAccess` is a core permission (the comment at `authorization.ex:1636-1638` says so).
- Every permission of a module goes to the company administrator automatically (`authorization.ex:2366`). **Deviates because** HR data
  must not be open to the administrator by default (owner, D-276). This is the first missing word. Today it is said by name in the
  core: `authorization.ex:2358`, `:2359`, `:2327`, `:2331`.
- Which permissions an administrator may give to a role is a constant in the core (`authorization.ex:2279`). **Deviates because** that
  is the gap itself: a module cannot add to it. This is the second missing word.

B. The menu records of the side-menu design:

- A module declares its menu items as one more optional part of its manifest (`docs/bp/platform-side-menu.md`, section 2.3).
  **Reused:** the permissions follow the same pattern, two more optional parts of the same manifest.
- The catalog refuses an incomplete or wrong record when it checks the manifest (same page, section 5, slice 1). **Reused:** a
  "private" or "grantable" permission that the module does not own is refused in the same place.
- A company's own changes are kept beside the defaults and never edit them (same page, section 2.3). **Reused:** a company's grants of
  a permission to a role already work so, and nothing changes there.
- The menu needs a new endpoint, because the browser draws it (same page, section 5). **Deviates because** permissions are decided on
  the server, which already reads the manifests. No endpoint, no table, no screen is needed here.

### 3.3 Baseline check (`project/skills/letflow-standard-practice.md`)

- baseline: 1 (access only through roles and permissions) followed. Only the place where a permission is declared moves. Who holds what
  stays identical.
- baseline: 4 (sensible defaults for a new company) followed. A new company gets the same grants as today.
- baseline: 6 (audit of changes) followed. Grants to a role keep their audit. No new kind of change appears.
- baseline: 7 (one way to do a thing) followed. This removes a second way: today stock declares route permissions in its manifest and
  HR in the core.
- baseline: 2, 3, 5, 8, 9, 10 do not apply: no screen, list, approval, setting or printed form is designed.

On the rule "a human = a process, no human = a function": reading permissions from manifests is a system function. No business process
and no register or ledger posting is involved.

## 4. Effect on the tests

The standard check picks test files from the list of changed files (`project/scripts/lf.sh`, function `collect_mapped_sets`, in the
team's repository). One rule matters here: a change under `lib/letflow/api/`, `plugs/` or `routers/` adds the query-count and scope
guard tests of the request path, up to 48 files. That rule was added on 16 Dec (team commit `1ebdb890`), after a role-model change
broke those tests on the trunk.

Measured by running that selection on the trunk, with the changed files given:

| The commit changes | Files in the "mapped" chunk | Files in the "targeted" chunk (besides the commit's own tests) |
|---|---:|---:|
| `authorization.ex` alone | **53** | 1 |
| Today's typical HR route commit: `authorization.ex` + HR router + HR manifest | **54** | 4 |
| The same commit after the change: HR router + HR manifest, no core file | **1** | 3 |

So yes: after the change a typical HR commit is module-local for the test selection. The three module lifecycle tests keep running.

Minutes. From the timing files of the check runs on this machine:

| Mapped chunk, median of the real runs | Runs | Wall time, with waiting for a slot | Work time |
|---|---:|---:|---:|
| 10 to 15 Dec, before the 48-file rule | 147 | 10 min | 2.5 min |
| 16 Dec, with the rule | 44 | 33 min | 29 min |

**Estimate for a typical HR commit: the mapped chunk goes from about 29 minutes of work to about 2 or 3.** This is an estimate: the
"after" is the measured level of runs without the 48 files. No run of the new design exists yet.

How many HR commits this would have helped: of the 17 that only added a route line to `authorization.ex`, 16 touched nothing else in
the three folders of the rule. The one exception also changed `lib/letflow/routers/tasks.ex` (`ce6de01ef`) and would still run the guards.

## 5. The smallest first slice: the HR permissions read from the HR manifest

One change task. No feature flag, no new security rule (D-277), no database change, no screen change.

| File | Change | Lines, about |
|---|---|---:|
| `lib/letflow/modules/module.ex` (type `manifest`) | two optional keys: `private_permissions` (kept from the administrator's catch-all) and `grantable_permissions` (may be given to a role by the administrator) | +15 |
| `lib/letflow/modules/catalog.ex` (`validate`) | refuse either key when it names a permission the module does not own; two read functions | +50 |
| `lib/letflow/api/authorization.ex` (`core_role_allows?`, `grantable`) | ask the catalog instead of naming `:HrAccess` and `:HrOrdersSignRead` | +25, -10 |
| `lib/letflow/api/authorization.ex:1629-1714`, `:455`, `:679`, `:2080` | delete the `/modules/hr/...` route lines and `:HrAccess` from the core list | -90 |
| `lib/letflow/modules/hr/hr.ex:162-166` | `:HrAccess` into `permissions`, both permissions into the two new keys, the same routes into `route_policies`; version bump | +55 |
| `priv/permission_matrix/effective.golden` | regenerated. The only real difference: the owner of `HrAccess` reads `module:hr` instead of `core` | generated |
| `docs/roles.md` | the line that says where `HrAccess` is declared | about 5 |

What stays unchanged:

- The names `HrAccess` and `HrOrdersSignRead`. Every grant a company has already made keeps working, with no migration.
- Who may do what, for every role and every company, including "the administrator has no HR access until a role he holds gets it".
- Every address and every route. The counter route of a number series stays a line in the core (`authorization.ex:1628`): it is a core
  route that asks for the HR permission.
- Stock, assets and the other modules. They do not use the two new keys.

How it is tested:

1. **Nothing moved in access.** The permission matrix check compares every role x permission cell before and after. Every cell must be
   equal. A test written first, on the old code, lists every HR route with the permission it needs today; it must pass unchanged after.
2. **The administrator stays out.** A test with a real token: a company administrator without the grant is refused on an HR route, and
   let in after granting `HrAccess` to a role they hold. The same pair for a task worker.
3. **A module cannot misuse the keys.** A test fixture module that names a core permission, or another module's permission, as private
   or grantable is refused by the catalog.
4. **The effect is real.** After it, a commit that adds one HR route changes no file under `lib/` outside `lib/letflow/modules/hr/`.

## 6. Owner decisions

**1. May a module say in its own manifest "this permission is kept from the administrator" and "the administrator may give this
permission to a role"?** Today only an edit of the central file can say it (D-276 option A).
*Recommendation: yes, and build the slice of section 5.* The review point stays: every such change shows in the permission matrix diff
and goes through the security review. *Cost of no:* every HR route keeps editing the central file and keeps paying about 25 extra
minutes of check, and the next module with sensitive data (payroll is the likely one) needs the same core edits again.

**2. After that slice, should the permission matrix golden stop listing the module versions in its header?** It is the most frequent
registry edit: 99 of the 189.
*Recommendation: yes, as a second small task, after slice 1 has landed.* The role x permission cells stay in the file and stay checked.
*Cost of no:* every module version bump keeps regenerating a shared file, and two modules worked on at the same time keep colliding in it.

**3. Until slice 1 is built, should we narrow the 48-file guard rule, so that a change that only adds a route line does not run it?**
*Recommendation: no. Leave the rule as it is.* It was added because such tests broke on the trunk, and slice 1 removes the cause without
weakening it. *Cost of yes:* minutes are saved today, but "only a route line" must be recognised by a script, and a wrong recognition
lets a broken access or scope check reach the trunk.

## 7. How the numbers were made

- **Commits of a module:** `git log --first-parent 242d859fa -- lib/letflow/modules/<module>`. Every change lands as one squashed commit,
  so one commit is one task. Commits that changed three or more modules' folders at once are platform-wide sweeps and are left out (15 in all).
- **A touch:** the commit's diff against its first parent (`git diff --name-only <commit>^1 <commit>`) contains a file of the row. A commit
  is counted once per row, however many files of the row it changed. A commit that changed two of the six modules counts for both.
- **The two rows of `authorization.ex`:** a commit is in the registry row when every added line of code in that file is a route-to-permission
  clause, plus the one commit that only added two permission names (photos, `6ebe41f1b`). Every other commit is in the "rule of access" row.
- **Test files mapped:** `collect_mapped_sets` of `project/scripts/lf.sh` run on the trunk with the list of changed files given to it.
- **Minutes:** the lines `test chunk mapped` of the files `lf-timings-checks-*.tsv` of the check runs from 10 Dec to 16 Dec 16:00 UTC.
