# Why does HR change the core? What a module must edit outside itself today (design)

Written 16 Dec 2026 by the business analyst (task T-4640), for the owner's question: "Why does HR change tenants, permissions and
other things related to the core? Wrong architecture?"

**Design only. No code is changed and no build task is queued.** Every statement about the code and the git history was read or
measured on the trunk at commit `242d859fa`. How each number was made is in section 7.

## The short answer

- **Partly wrong architecture, yes.** A part of what a module needs is already declared by the module itself: stock names its own
  permissions and the permission of each of its routes. HR cannot, so its lines are written into the central file
  `lib/letflow/api/authorization.ex`.
- **Why is the list of permissions in the code and not in data?** Because the platform can read only one kind of module permission:
  one that the company administrator gets automatically. HR needs the other kind: nobody gets it until the administrator gives it to a
  role (D-276). That kind exists only as names written into core code, in three files.
- **The answer (D-286): each module gets a data file.** It lists the module's permissions, the kind of each one, and the permission of
  each route. The core reads the file. What each kind means, and who may be given what, stays in the core. Section 3.
- **When?** Right after this page is merged. Section 5 is a chain of six slices, each mergeable on its own. Slice 1 is the permissions.
- **The PM's facts are right, with one number corrected.** `authorization.ex` was touched by 20 of the 30 commits that built HR:
  two commits out of three, not almost every one. 17 of those 20 only added a route line. One commit touched `instances.ex`. The
  role-model fix `23df6cfa1` touched exactly the six core files named.
- **HR changes permissions. It does not change tenants.** No HR commit touched tenant provisioning or the table of installed modules.
- **The slow check has two causes, not one.** A change to `authorization.ex` adds up to 48 guard test files (a rule of 16 Dec). And a change
  to a big module's manifest adds 8 slow route tests, even when no core file is touched: stock commits paid about 30 minutes for that
  on 16 Dec. So moving the permissions is not enough. Slice 3 changes the test selection too. Section 4.

## 1. As built, and 2. which is which

Six modules: HR, stock, assets, maintenance, catalog items, and as the sixth MES (`mes_core`, built 4 to 6 Dec). A cell is the number
of commits on the trunk that changed the module's own folder **and** this core file. The number under the module's name is how many
commits changed the module's folder.

"Registry" means: a list that every module must add a line to, or a file generated from such lists. Nothing about the platform
became different. "Core" means: a real extension of the platform. It would be a core change in any design.

| Core file, and why it had to be edited | Where the edit is | HR (30) | Stock (118) | Assets (53) | Maint. (13) | Catalog (18) | MES (6) | All | Which is which |
|---|---|---:|---:|---:|---:|---:|---:|---:|---|
| Permission matrix golden. A generated snapshot of role x permission; its header lists the version of every module, so even a version bump changes it | `priv/permission_matrix/modules/hr.golden` | 11 | 30 | 34 | 10 | 9 | 5 | **99** | Registry |
| Central permission list: only a route-to-permission line or a permission name was added | `lib/letflow/api/authorization.ex` (the HR lines), `:679` (`:HrAccess` in the list) | 17 | 2 | 1 | 0 | 0 | 0 | **20** | Registry |
| The roles document. A test compares it with the permissions | `docs/roles.md` | 1 | 7 | 8 | 9 | 2 | 2 | **29** | Registry |
| Route scope list: one line per route of a scoped role | `lib/letflow/api/route_scope.ex` | 0 | 4 | 1 | 0 | 0 | 0 | **5** | Registry |
| Module list and per-module switches in the configuration | `config/config.exs`, `config/test.exs` | 1 | 3 | 3 | 2 | 1 | 1 | **11** | Registry |
| The process map of the platform area (the bp json hot spot) | `docs/bp/platform.json`, `docs/bp/platform.md` | 9 | 0 | 0 | 0 | 0 | 0 | **9** | Registry |
| Central lists of the web application: menu words, query keys, access fixtures, module list | `web/src/components/layout/navMessages.ts`, `web/src/api/queryKeys.ts`, `web/src/auth/access/fixtures.ts`, `web/src/modules/registry.ts` | 4 | 5 | 1 | 0 | 0 | 0 | **10** | Registry |
| The list of print forms on the admin page: one line per template of a module | `web/src/pages/admin/official-forms/officialFormsModel.ts` | 5 | 1 | 0 | 0 | 0 | 0 | **6** | Registry |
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

- **The router.** A module's routes are mounted by one generic line that asks the catalog (`lib/letflow/routers/modules.ex`).
- **The table of installed modules** (`tenant_modules`). Installing writes a row of data. No code changes.
- **Tenant provisioning, for HR.** No HR commit touched `lib/letflow/tenant_provisioning.ex`.

## 3. The standard way

### 3.1 The practice, and the choice between a file and a table

A module is a package. It declares what it brings: its permissions, the permission of each of its routes, its menu items. The platform
reads the declarations of all modules and builds its lists from them.

Sources for this practice. They are named from professional knowledge and were **not opened for this page, so both are UNVERIFIED**:

1. Odoo, developer documentation: a module's manifest and its own data files for access rights and menus. UNVERIFIED.
2. Django documentation, "Applications" and "Permissions and authorization": each app declares its own permissions and the framework
   collects them; the project only lists the installed apps. UNVERIFIED.

D-286 allows two forms. **Pick: a data file in the module, read by the core when the product is built.** For example
`priv/modules/hr/access.json`, next to the `pack.json` that HR already has.

| | Data file in the module (picked) | Table filled when a company installs the module |
|---|---|---|
| Who can change what a permission is | Only a change to the product, with a diff, a review and the checks | Anything that can write to the table, with no diff |
| Is it the same for every company | Yes, by construction | Only as long as every company's copy is kept in step at each upgrade |
| Is it known before any company installed the module | Yes | No |
| Cost on a request | None: the file is read at build time | A database read, or a cache to keep correct |
| Database migration | None | A new table and a fill for every existing company |

The table remains the right place for the other half, the company's own choice of which role gets a permission. That is stored per
company today and stays there.

### 3.2 Who declares and who decides

| The module's data file says | The core decides, in code, the same for all modules |
|---|---|
| The names of its permissions | That a module permission is valid only inside a company, never a platform permission |
| For each permission, its **kind**, from a closed list the core owns: `ordinary` or `restricted`, and optionally `concealed` | What a kind means. `ordinary`: the company administrator has it, as for stock today. `restricted`: nobody has it at the start, the administrator too; the administrator may give it to a role of the company. `concealed`: a refused caller is told "not found" |
| For each of its routes, the permission it needs | That only its own routes and its own permissions can be named; anything else stops the build |
| Nothing about roles | The roles, who may be given what, the limits on a company's grants, the scope rules, the refusal of an unknown route |

A module cannot invent a kind, name a role or mark another module's permission. One exception exists today and is owner decision 1:
the manifests of stock, codes and exam say that a built-in role (the storekeeper, the exam candidate) gets some of their permissions from
the start (`lib/letflow/modules/stock/stock.ex`, `lib/letflow/modules/codes/codes.ex`, `lib/letflow/modules/exam/exam.ex`).

**The permission set stays reviewable.** Every declared permission, its module and what each role gets are already printed into the generated
permission matrix, `priv/permission_matrix/effective.golden`, by `mix letflow.permission_matrix --write`, and the check compares it on
every change. The matrix does not show today which permissions can be given to a role. Slice 1 adds the kind of each permission to it,
so a new permission, or a permission that changes kind, is a visible line in the diff.

### 3.3 What the platform already has for this

Two existing mechanisms were compared, item by item. A: the **module registry**, that is the manifest and the catalog. B: the **menu
records** of the side-menu design (`docs/bp/platform-side-menu.md`, designed, not built). Two modules were compared for how they use
A: **stock** and **HR**.

A. The module registry, manifest and catalog:

- A module names its own permissions (`priv/modules/stock/access.json`) and the core adds them to the list of all
  permissions (`lib/letflow/api/authorization.ex`). **Reused.** Only the place they are written changes, from Elixir code to the data file.
- A module says which permission each of its routes needs (`priv/modules/stock/access.json`) and the core finds it when a request comes
  (`lib/letflow/api/authorization.ex`). **Reused.** Stock has 118 commits and only 2 of them added a route line to the central file.
- The catalog refuses a manifest that names a permission of the core or a permission it does not own
  (`lib/letflow/modules/catalog.ex`, `:840`). **Reused** unchanged. It is also the reason HR could not list its routes while
  `:HrAccess` is a core permission (the comment at `lib/letflow/api/authorization.ex` says so).
- A module already ships a data file that the platform reads (`priv/modules/hr/pack.json`). **Reused** as the pattern for `access.json`.
- Every permission of a module goes to the company administrator automatically (`lib/letflow/api/authorization.ex`). **Deviates because** HR data
  must not be open to the administrator by default (owner, D-276). Today the exception is written by name in the core:
  `lib/letflow/api/authorization.ex`, `:2331`, `:2358`, `:2359`. It becomes the kind `restricted`.
- Which permissions can be given to a role, and where a company's grant is stored, are constants of the core
  (`lib/letflow/api/authorization.ex`, `lib/letflow/api/tenant_grants.ex` and `:54`), and so is the list of concealed permissions
  (`lib/letflow/plugs/authorize.ex`). **Deviates because** each names HR, even `HrOrdersSignRead`, which the HR manifest already
  declares. The rules stay in the core; the names are read from the data files.

B. The menu records of the side-menu design:

- A module declares its menu items and the core draws them (`docs/bp/platform-side-menu.md`, section 2.3). **Reused:** permissions and
  routes follow the same split, the module declares and the core acts. Slice 6 puts the menu items on the same footing.
- An incomplete or wrong record is refused when the catalog checks the module (same page, section 5, slice 1). **Reused:** a wrong
  `access.json` is refused in the same place.
- A company's own changes are kept beside the defaults and never edit them (same page, section 2.3). **Reused:** a company's grants of
  a permission to a role already work so, and nothing changes there.
- The menu needs a new endpoint, because the browser draws it (same page, section 5). **Deviates because** permissions are decided on
  the server. No endpoint and no table are needed for them.

CORE (as in the practice): the declaration by the module, and the platform reading it. TENANT CUSTOMIZATION: unchanged. A company
decides which of its roles gets a permission that may be given, on the groups page, and that is kept at upgrade.

### 3.4 Baseline check (`project/skills/letflow-standard-practice.md`)

- baseline: 1 (access only through roles and permissions) followed. Only the place where a permission is declared moves. Who holds what
  stays identical.
- baseline: 4 (sensible defaults for a new company) followed. A new company gets the same grants as today.
- baseline: 6 (audit of changes) followed. Grants to a role keep their audit. No new kind of change appears.
- baseline: 7 (one way to do a thing) followed. This removes a second way: today stock declares route permissions in its manifest and
  HR in the core.
- baseline: 2, 3, 5, 8, 9, 10 do not apply: no new screen, list, approval, setting or printed form is designed.

On the rule "a human = a process, no human = a function": reading permissions from data files is a system function. No business process
and no register or ledger posting is involved.

## 4. Effect on the tests

The standard check picks test files from the list of changed files (`project/scripts/lf.sh`, function `collect_mapped_sets`, in the
team's repository). The "mapped" chunk is the part that is slow. All file counts were measured by running that selection on the trunk.

| The commit changes | Test files in the mapped chunk | Minutes of work in the mapped chunk |
|---|---:|---|
| `authorization.ex` alone | **53** | **29** (median of 22 real runs of 6 tasks that changed this file, 16 Dec) |
| Today's typical HR route commit: `authorization.ex` + HR router + HR manifest | **54** | **29** (the same runs) |
| A module file: the HR manifest `hr.ex` alone | **5** | **0.7** (timed for this page: 41 seconds, with start-up) |
| A module file: the HR router alone | **1** | **0.5** (timed for this page: 28 seconds, with start-up) |
| The same kind of commit in a big module, today: the stock manifest `stock.ex` alone | **12**, among them 8 slow route tests | **about 32** (median of 4 real runs of 3 stock tasks on 16 Dec that changed the stock manifest and not `authorization.ex`; their chunks held 8 or 9 files with those route tests; 29.5 to 36) |

Three things follow.

1. **For HR today, taking its lines out of `authorization.ex` takes a route commit from 54 files to a handful, and from about half an
   hour to about a minute.** The "about a minute" is the two measured module rows. No run of a finished slice exists yet.
2. **That alone would not hold.** When HR's routes are as many as stock's, an edit of its route list would pull in the same kind of
   slow route tests, and stock shows the price: about 30 minutes with no core file touched. This is why the routes go into `access.json`
   with one fast access test per module (slice 2), and why the selection learns to run that test for them (slice 3).
3. **The 48 guard files are new.** Before the rule of 16 Dec (team commit `1ebdb890`), the same measurement gave 2.4 minutes for tasks
   that changed `authorization.ex` (93 runs, 25 tasks) and 0.7 minutes for tasks that changed only module code (20 runs, 5 tasks), 10 to 15 Dec.
   That is why the same edits became expensive this week.

These are minutes of work. Waiting for a free test slot on the machine comes on top and is not counted.

## 5. The slices, in order

No feature flag, no new security rule (D-277), no database change. Each slice merges on its own and leaves the product working. Line
numbers are those of `242d859fa`; line counts are estimates.

| Slice | Files and lines | Stays unchanged | How it is tested |
|---|---|---|---|
| **1. Permissions are read from the module's data file.** After it, a new permission of a module edits no core code. | New the HR data file (`access.json` in the HR folder under `priv/modules`) (a short file, about fifteen lines). `lib/letflow/modules/catalog.ex`: read and check the files, about a hundred and twenty lines more. `lib/letflow/api/authorization.ex`: delete `:HrAccess` at `:455`, `:679`, `:2080`; replace the by-name clauses `:2327`, `:2331`, `:2358`, `:2359` by one rule on the kind; build the HR part of `grantable` `:2279` from the kind. `lib/letflow/api/tenant_grants.ex`, `:54`: store and owner from the file. `lib/letflow/plugs/authorize.ex`: concealed from the file. `lib/letflow/modules/hr/hr.ex`: the permission moves out. `lib/letflow/api/permission_matrix.ex`: print the kind. About +220, -60 | The names `HrAccess` and `HrOrdersSignRead`, so every grant a company made keeps working. Every cell of role x permission. Stock and assets | The matrix check: every cell equal before and after. With a real token: a company administrator without the grant is refused on an HR route and let in after giving the permission to a role they hold; same pair for a task worker; `HrOrdersSignRead` still answers "not found". A fixture module with a made-up kind, a core permission or another module's permission is refused |
| **2. Routes are read from the same file.** After it, a new route of a module edits no core code. | the HR data file (`access.json` in the HR folder under `priv/modules`): the HR routes, about sixty lines more. `lib/letflow/api/authorization.ex`: delete the `/modules/hr/...` clauses (about ninety lines go); `:1851` reads the catalog's list. `lib/letflow/modules/hr/hr.ex`: its three route lines move. New test `test/letflow/modules/hr/access_test.exs`, about a hundred and twenty lines | Every address and its permission. The counter route of a number series stays at `:1628`: it is a core route that asks for the HR permission | Written first, on the old code: every HR route with the permission it needs today. It must pass unchanged after. It also asserts that every route the HR router serves is in the file, and that an unlisted route is refused |
| **3. The test selection follows the module.** After it, the minutes are saved for every module. | Team repository, `project/scripts/lf.sh`, `collect_mapped_sets` and its own tests: a change of `priv/modules/<id>/access.json` or of a module's router maps that module's `access_test.exs` and the matrix check, instead of the slow route tests. About +80. Stock and assets get their `access.json` routes and access test in the same way as slice 2, one task each | A change to the core request path still runs the 48 guard files. A module without an access test keeps today's selection | Selection tests with fixed file lists: HR route commit, stock route commit, core edit, module without an access test. Then one timed run of each, quoted in the pull request |
| **4. The route snapshot is per module.** | `test/fixtures/route_scope/tenant_wide_default_routes.txt` (about three hundred and seventy lines) split into a core file and one file per module. The three total counts go: `test/letflow/api/route_scope_resolver_test.exs`, `route_scope_self_service_test.exs`, `tasks_route_classes_test.exs`. About ninety lines added, forty removed | Which routes exist and their scope | The union of the new files equals the old file line by line. A route missing from its module's file fails |
| **5. Generated and documented lists are per module.** | `lib/letflow/api/permission_matrix.ex`, `:424`: one matrix file for the core and one per module under `priv/permission_matrix/`, so a version bump of one module rewrites only its own file. `test/letflow/api/roles_matrix_parity_test.exs` and `docs/roles.md`: module permissions are listed from the matrix, not by hand. New rows of a module's process map go to `docs/bp/<module>.json`, not `platform.json`. About +180, -60 | All cells, the module versions, and the rule that a widening of access must be declared | The split files joined equal the old golden. The existing widening tests pass unchanged. One command still lists and diffs every declared permission |
| **6. Menu items and screen lists come from the module.** Starts after the first build slice of the side-menu design. | The module's menu items, permission labels and print forms move into the module's folder: `web/src/components/layout/navMessages.ts`, `web/src/pages/admin/roleGrantMessages.ts`, `web/src/pages/admin/official-forms/officialFormsModel.ts`, `web/src/api/queryKeys.ts`, `web/src/auth/access/fixtures.ts`. About +200, -200 | What every user sees, in all three languages. One line per **new** module stays, on purpose: switching a module on in `config/config.exs` and `web/src/modules/registry.ts` | The existing menu walk per role gives the same items. The groups page shows the same labels in ru, kk and en. A fixture module appears without an edit outside its folder |

**Follow-up 2 of 4 (T-4685): the manifests of the registered modules, read 18 Dec 2026 at `origin/main`.** assets, maintenance, stock, codes, locations, org and catalog_items declared permissions and routes in Elixir and now have `priv/modules/<id>/access.json` (hr had one since slice 2). `exam` (`lib/letflow/modules/exam/exam.ex`, `permissions:` and `route_policies:`) and `procurement` (`lib/letflow/modules/procurement/procurement.ex`, the same two keys) still declare them in Elixir: they are the follow-ups that remain. `mes_core` declares none (`permissions: []`, `route_policies: []`, no router), so it needs no file. `runtime_demo` (a QA-build module) declares one permission and one route and is a follow-up with them.

After the chain, adding a route or a permission to HR changes: files in the HR folders, and generated files. Real platform work (the 139
core touches of the table) stays core work.

## 6. Owner decisions

D-286 already settles the rest: data declared by the module, rules in the core, built now. One question is left, and slices 1 to 6 do
not wait for it.

**1. May a new module say which built-in role gets its permissions from the start?** Today three modules do: stock and codes say "the storekeeper gets these"
(`lib/letflow/modules/stock/stock.ex`, `lib/letflow/modules/codes/codes.ex`) and exam says the same for the candidate (`lib/letflow/modules/exam/exam.ex`). D-286 says a module only declares and never decides who gets it.
*Recommendation: no.* The data file has no roles in it. A new module's `ordinary` permission starts with the company administrator only,
and the administrator gives it on. What the three modules give today stays exactly as it is, as a list owned by the core: nobody loses
access.
*Cost of yes:* a new module works for a storekeeper on its first day without an administrator's click, but a module's own file can then
hand out access by itself, and the security review has to catch it each time.

## 7. How the numbers were made

- **Commits of a module:** `git log --first-parent 242d859fa -- lib/letflow/modules/<module>`. Every change lands as one squashed commit,
  so one commit is one task. Commits that changed three or more modules' folders at once are platform-wide sweeps and are left out (15 in all).
- **A touch:** the commit's diff against its first parent (`git diff --name-only <commit>^1 <commit>`) contains a file of the row. A commit
  is counted once per row, however many files of the row it changed. A commit that changed two of the six modules counts for both.
- **The two rows of `authorization.ex`:** a commit is in the registry row when every added line of code in that file is a route-to-permission
  clause, plus the one commit that only added two permission names (photos, `6ebe41f1b`). Every other commit is in the "rule of access" row.
- **Test files mapped:** `collect_mapped_sets` of `project/scripts/lf.sh` run on the trunk with the list of changed files given to it.
- **Minutes from real runs:** the column "work" (waiting excluded) of the lines `test chunk mapped` in the files `lf-timings-checks-*.tsv`
  of the check runs from 10 Dec to 16 Dec 16:00 UTC. A run belongs to "changed `authorization.ex`" or "changed only module code" by the files
  of its task's change. Runs whose task could not be matched to a change (18) are left out. The groups of 16 Dec are small; read them as sizes.
- **Minutes timed for this page:** `mix test --exclude slow` on exactly the mapped files of the two HR rows, once each, on this machine on 16 Dec.
