# Item audit L-01..L-04: what of the item outcome is not built

Written 2 Jan 2027 (T-5706) for the PM's question of 2 Jan 2027: the dashboard items look out of
date. Each item was checked against the **code of the product's trunk**, not against task counts
and not against the dashboard status. This page changes no code and no status.

**Revision read:** the product's trunk at `8920e5234` (origin/main; this branch was cut from
`d5af685ab`, merged with it before the audit, merged with it again after the rework, and merged with
it once more when the trunk moved under the last round — every claim below was re-read at that
revision). Every `path::NAME` below is a name that file defines at that revision.

**What the trunk moved under the last round.** The four commits the branch took in re-read the two
defects this audit had named on the update path: F-617-2 (an orphaned override suppressed the
pre-existing base-conflict refusal) and F-617-3 (a stored patch that is not a map raised and
answered 500) are fixed in the trunk, so the part "an update does not break the override" is now
**built** and its two slices are gone from the list below. The trunk also amended decision 0069 D3
for `property_gone` (F-617-1, closed by the same commit). Everything else the trunk brought (the
audit pages of L-05, L-07 and L-15, the requirement entry of REQ-617) touches no part of the four
items below.

**Update (T-5737, 2 Jan 2027).** Slice L02-C is built: the journal's `kind` column carries the
kinds `uninstall` and `reactivate`, an uninstall and a reactivate each write one row with the
rationale, and the journal read (`GET /api/v1/tenant/modules/:module_id/journal`) shows them. The
row "The uninstall leaves a trace in the upgrade journal" below reads BUILT, the L02-C row of the
slices table is delivered and the `Left over:` line of L02-C is gone; everything else of this page
stands as it was read at `8920e5234`.

**Update (T-5737, 2 Jan 2027, after the merge of the trunk).** The trunk brought slice L02-A
(`dba967549`, T-5735): a SUB_PROCESS child of an uninstalled module's definition is refused the way
a direct start is refused, and the moduledoc of `lib/letflow/engine.ex::Letflow.Engine` no longer
calls it a known hole. The row "the children of the module's definitions are blocked too" below
reads BUILT, the L02-A row of the slices table is delivered and its `Left over:` line is gone; the
`Left over:` line of L02-D stays, because the entry of REQ-629 still reads `status: in_progress`
(the AC8 verdicts are open).

**Method.** For each item: the outcome sentence was split into its parts; each part was read in
the code (the route, the module behind it, the screen behind it), in `docs/requirements.yaml`, in
the area map under `docs/bp/`, and in the UAT/browser scenarios that would exercise it. A part
counts as **built** only when a code path exists that a user can reach; a part that exists in a
requirement entry, in a decision record or in a map row without a code path behind it is **NOT
built**. The status vocabulary is the dashboard's: idea, designed, building, on_qa, accepted,
in_production — and `on_qa` only when a user can use the outcome on the QA environment.

Commands a reader can re-run are named in the last section.

## Summary

| Item | Dashboard status now | True status | Why in one line |
|---|---|---|---|
| L-01 Tenant provisioning from the front door | on_qa | **building** | The whole route set is in the code, but the front door cannot be used on QA: `/admin/v1` answers 404 until infra deploys the provisioner credential, and the remaining parts of the outcome need the owner. |
| L-02 Install and uninstall modules per tenant | building | **building** | Install is in use; the uninstall half cannot be exercised at all: the server flag is `false` in every configuration (the runtime switch of slice L02-B is not built). |
| L-03 Solution packs with per-tenant overrides | building | **building** | The model, the routes, the permission, the update path and the screen are merged, but the tenant cannot complete an adjustment from the screen (no activate control) and the walk on QA is not written. |
| L-04 Automation after save: record triggers and the outbox | building | **building** | The machinery is merged and sound, but it is off in every configuration, there is no screen at all, and a dead trigger can never be requeued. |

None of the four items is `accepted` or `in_production`: no item has a sign-off that records the
owner accepting the outcome, and none of them is in a production deployment (the provisioner mount
is QA-only by decision 0072 D6; the rest are behind flags that are off).

---

## L-01 — Tenant provisioning from the front door

**Outcome:** "A new customer is created and is ready to use".
**Dashboard status now:** on_qa. **True status:** building.

### Parts of the outcome

| Part | Built? | Evidence | What is missing |
|---|---|---|---|
| A front door can ask for a tenant (server to server, on a credential) | **BUILT** | `lib/letflow/routers/admin_v1.ex::Letflow.Routers.AdminV1` (`post "/tenants"`), `lib/letflow/tenant_provisioner.ex::Letflow.TenantProvisioner.create/2`, `lib/letflow/plugs/provisioner_auth.ex::Letflow.Plugs.ProvisionerAuth.call/2` (credential class, constant-time compare, no user and no role), `lib/letflow/router.ex::Letflow.Router` (the `/admin/v1` mount) | Nothing in the code. The mount answers 404 when no credential is configured, so the part is unreachable in every deployment that has none. |
| The credential that opens the front door | **BUILT, NOT CONFIGURED** | the `LETFLOW_PROVISIONER_CREDENTIAL_SHA256` variable of `config/runtime.exs`, `lib/letflow/tenant_provisioner/config.ex::Letflow.TenantProvisioner.Config.parse/2` | The hash is a real key that only infra can deploy. The row BP-PLATFORM-06 of `docs/bp/platform.json` records the state in its `uat` field: "NOT RUN, documented reason: blocked_by qa-provisioner-config (infra has not confirmed the QA provisioner configuration; /admin/v1 answered 404 on QA when last seen)". The scenario file itself is written (`test/uat/processes/BP-PLATFORM-06-provisioner.json` holds the platform-route steps) and plays as soon as infra confirms. |
| The new tenant is provisioned and usable (schema, migrations, role groups, script HMAC, active) | **BUILT** | `lib/letflow/tenant_onboarding.ex::Letflow.TenantOnboarding.provision_and_migrate/1`, `lib/letflow/tenant_provisioner.ex::Letflow.TenantProvisioner.ensure_provisioned/1`, `lib/letflow/tenant_provisioning.ex::Letflow.TenantProvisioning.replay_migrations/2` | Nothing. |
| The tenant gets the default modules | **BUILT** | `lib/letflow/platform_functions/impl/tenant_install_default_modules.ex::Letflow.PlatformFunctions.Impl.TenantInstallDefaultModules.ensure_default_modules/1`, `lib/letflow/tenant_provisioner.ex::Letflow.TenantProvisioner.ensure_default_modules/2` | Nothing. |
| The first administrator becomes an administrator | **BUILT** | `lib/letflow/identity/pending_admin_grants.ex::Letflow.Identity.PendingAdminGrants.create_provisioned/2` and `::bind_on_login/5` (TENANT_ADMIN at the first sign-in through the tenant's own realm); the operator's door: `lib/letflow/tenant_first_admin_reset.ex::Letflow.TenantFirstAdminReset.run/3` | Nothing in the code. Letflow issues no password on this path: the one-time password comes from the realm provisioner of infra. |
| The tenant's realm is bound once | **BUILT** | `lib/letflow/tenant_provisioner.ex::Letflow.TenantProvisioner.ensure_realm/3`, `lib/letflow/tenant_provisioner/request.ex::Letflow.TenantProvisioner.Request.realm_for/1`, `lib/letflow/oidc/realm_probe.ex::Letflow.Oidc.RealmProbe.verify/1` | Nothing in the code. Two things outside it: the realm itself is made by infra (portfolio D-016/D-018), and the name is not free — it must be `t-` plus the first 20 hex digits of the tenant id, so the front door cannot name a realm of its own choosing. |
| The platform administrator can do it without the front door | **BUILT, and it runs on QA** | `web/src/pages/admin/onboarding/RegisterTenantPage.tsx::RegisterTenantPage` (`POST /api/v1/onboarding`), `web/src/pages/admin/tenants/TenantsPage.tsx::TenantsPage`, `lib/letflow/routers/onboarding.ex::Letflow.Routers.Onboarding.handle_create/1`; the scenario `test/uat/processes/BP-PLATFORM-01-register-tenant.json` is in `test/uat/pilot-scenarios.txt`, so the smoke plays it on QA | Nothing. This is the path that makes the outcome true on QA today: the tenant is created, its realm is bound, the first administrator signs in, installs the stock module and makes a stock call. |
| The front door that calls the API | **NOT BUILT** (outside the product) | The team's own landing page (`front-door/signup.html` in the team repository) carries a demo form (`action="#"`, `data-lf-demo`) that posts nowhere; there is no `/admin/v1` client in `web/` or `apps/` | The caller is the portfolio's landing-page project, not this repository. It has to exist before "from the front door" is a fact. |
| A production tenant | **NOT BUILT, by decision** | `lib/letflow/tenant_provisioner/request.ex::Letflow.TenantProvisioner.Request.parse/2` (only the tier `demo` is accepted; every other tier is refused with `tier`), `lib/letflow/tenant_provisioner.ex::Letflow.TenantProvisioner.delete/1` (a `production` tier is refused with `:conflict`), `docs/migration/decisions/0072-*.md` (Status: PROPOSED; the sign-off sections read pending) | The owner approved QA only (portfolio D-019). Production needs a fresh decision. |

Other parts of the requirement that the outcome does not name, for the reader's completeness: the
lifecycle (suspend, resume, expire, delete → purge) is built
(`lib/letflow/routers/admin_v1.ex::Letflow.Routers.AdminV1`, `lib/letflow/tenant_provisioner.ex::Letflow.TenantProvisioner.transition/2`,
`lib/letflow/tenant_purge.ex::Letflow.TenantPurge.purge/3`) and the limits are settings with the
agreed defaults (demo cap 30, alarm at 25, expiry after 14 days, data kept 30 days:
`lib/letflow/tenant_provisioner/config.ex::Letflow.TenantProvisioner.Config.demo_cap/0` and
`lib/letflow/tenant_provisioner/config.ex::Letflow.TenantProvisioner.Config.demo_alarm_threshold/0`,
`lib/letflow/tenant_provisioner/request.ex::Letflow.TenantProvisioner.Request.lifetime_days/0`,
`lib/letflow/tenant_provisioner/config.ex::Letflow.TenantProvisioner.Config.retention_days/0`).
The purge has no button in the screen
(`web/src/api/tenants.ts::tenantsApi` has no purge client), but the outcome does not ask for one.

### Why the status is `building`, not `on_qa`

Everything the product owes is in the code, and the outcome "a new customer is created and is ready
to use" is **true on QA** — through the platform administrator's registration path, which the pilot
smoke plays on every QA build (`test/uat/pilot-scenarios.txt`, `BP-PLATFORM-01`). What is not true
on QA is the half the item is named after: the front-door interface answers 404, because the
provisioner credential is not deployed there. The rest of the gap is the owner's, not the team's:
a real key, a realm made by infra, the landing page that calls the API, and the production tier
that decision 0072 refuses.

### The slices

| Slice | Title | Acceptance criteria | What it needs | Who |
|---|---|---|---|---|
| L01-A | Deploy the provisioner credential on QA and play the front-door scenario | `GET /admin/v1/tenants/:id` answers 200 for the tenant of `test/uat/processes/BP-PLATFORM-06-provisioner.json` (the read credential), and the file's create/suspend/resume/expire/delete steps play green with no `blocked_by` marker left | The write and read credential hashes, deployed by infra; the scenario file is already written (13 platform-route steps) and needs no change | **needs the owner** (a real key) |
| L01-B | Decide the production tier of decision 0072 | A recorded decision that says whether a `production` tenant may be provisioned and what changes in the tier clause of `lib/letflow/tenant_provisioner/request.ex::Letflow.TenantProvisioner.Request.parse/2` and in the delete guard of `lib/letflow/tenant_provisioner.ex::Letflow.TenantProvisioner.delete/1` when it may | The owner's answer to the open question of decision 0072 (QA only so far, D-019) | **needs the owner** (a decision) |
| L01-C | The front door calls the provisioner | The landing page of the portfolio sends `POST /admin/v1/tenants` with the write credential and shows the tenant it got back | The landing-page project and the credential of L01-A | **needs the owner** (a real key and a project outside this repository) |

No buildable slice is left for L-01: every remaining part of its outcome is an owner or infra
step, not a code change.

- Left over: none - every remaining part of L-01 is an owner or infra step (L01-A, L01-B and L01-C above), so no slice of this item is buildable.

---

## L-02 — Install and uninstall modules per tenant

**Outcome:** "An admin can install a module and uninstall it safely".
**Dashboard status now:** building. **True status:** building.

### Parts of the outcome

| Part | Built? | Evidence | What is missing |
|---|---|---|---|
| An admin installs a module | **BUILT, in use** | `lib/letflow/routers/tenant_modules.ex::Letflow.Routers.TenantModules.handle_install/1` (`POST /api/v1/tenant/modules`, `:ModulesManage`), `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.install/3` (one transaction: the definitions of the pack, the `tenant_modules` row, the ledger storage, the module's own `on_install`), `web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx::ModuleUninstallPage` (the install section), `web/src/components/layout/AppShell.tsx::AppShell` (the nav entry), the browser scenario `test/uat/browser/BP-TENANT-ADMIN-19-first-admin-installs-module.json` | Nothing. No flag stands in front of the install. |
| An admin uninstalls a module | **BUILT, unreachable** | `lib/letflow/routers/tenant_modules.ex::Letflow.Routers.TenantModules.handle_transition/3` (`POST /api/v1/tenant/modules/:module_id/uninstall`), `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.uninstall/3` | The route answers like an unknown path: `config/config.exs` holds `:modules_uninstall_enabled, false` and no environment file overrides it. The screen hides the section for the same reason (`web/src/config/modulesUninstallFlag.ts::isModulesUninstallEnabled/0`, `VITE_MODULES_UNINSTALL_ENABLED=false` in `web/.env.example`). No deployment can uninstall today. |
| An admin brings it back | **BUILT, unreachable** | `lib/letflow/routers/tenant_modules.ex::Letflow.Routers.TenantModules.handle_transition/3` (`POST .../reactivate`), `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.reactivate/3` | The same flag. |
| The uninstall is safe: soft (no tenant data is deleted) | **BUILT** | `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.transition/8` (the transaction writes the status column and unbinds the module's process keys — `maybe_unbind_step` calls `lib/letflow/definitions/bindings.ex::Letflow.Definitions.Bindings.remove_keys/4` — and deletes no tenant data), `lib/letflow/modules/tenant_module.ex::Letflow.Modules.TenantModule.status_changeset/2` | Nothing. |
| The uninstall is safe: the module stops answering | **BUILT** | `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.list_installed/1`, `::installed?/2`, `::installed_manifest_hash/2`; `lib/letflow/routers/modules.ex::Letflow.Routers.Modules` (the module router answers 404); `lib/letflow/definitions/module_writes.ex::Letflow.Definitions.ModuleWrites.stamp_codes/5` (a write handler of an uninstalled module is refused) | Nothing. |
| The uninstall is safe: no new instance of the module's definitions starts | **BUILT** | `lib/letflow/modules/start_gate.ex::Letflow.Modules.StartGate.uninstalled?/2` and `::lock_live_for_share/3`, `lib/letflow/engine.ex::Letflow.Engine.gate_uninstalled_owner/2` | Nothing for a direct start. |
| The uninstall is safe: a start and an uninstall cannot cross | **BUILT** | `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.lock_row/4` (`FOR UPDATE`) against `lib/letflow/modules/start_gate.ex::Letflow.Modules.StartGate.lock_live_for_share/3` (`FOR SHARE`), the rule written in `lib/letflow/engine.ex::Letflow.Engine` (decision 0061) | Nothing. |
| The uninstall is safe: the open work of the module stops it | **BUILT** | `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.check_no_open_work/2`, `lib/letflow/api/response.ex::Letflow.Api.Response.module_open_work_exists/3` | Nothing. |
| The uninstall is safe: the reads of the removed data answer as before | **PARTIAL** | `test/letflow/modules/uninstall_orphaned_read_test.exs::Letflow.Modules.UninstallOrphanedReadTest` (the proof is a test, by design: decision 0066 D3 forbids an orphan-read path) | One criterion of REQ-629 does not hold and the requirement still reads `status: in_progress` in `docs/requirements.yaml`: the reply of a session query does not carry the row of another user. |
| The uninstall leaves a trace in the upgrade journal | **BUILT** (T-5737) | `lib/letflow/modules/tenant_module_upgrade.ex::Letflow.Modules.TenantModuleUpgrade` — `field(:kind, Ecto.Enum, values: [:upgrade, :rollback, :uninstall, :reactivate])`; `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.transition/8` (one journal row per transition, with the actor and the rationale, in the same transaction); `lib/letflow/modules/upgrade_journal.ex::Letflow.Modules.UpgradeJournal.list/2` and `lib/letflow/routers/tenant_modules.ex::Letflow.Routers.TenantModules` (`GET /:module_id/journal`, the read) | Nothing in the code. |
| The uninstall is safe: a second approver | **NOT BUILT, by decision** | `docs/migration/decisions/0066-module-uninstall-soft-uninstall-and-reactivate.md` (one actor and a non-blank rationale; a second approver is in no slice) | An owner decision. |
| The uninstall is safe: the data of the module is purged | **NOT BUILT, by decision** | The same record (soft uninstall keeps the data; the purge needs the owner's answer to its open question) | An owner decision. |
| The uninstall is safe: the decision record is ratified | **NOT BUILT** | `docs/migration/decisions/0066-module-uninstall-soft-uninstall-and-reactivate.md` (Status: PROPOSED; the SECURITY-REVIEWER and REVIEWER sign-off sections read pending) | The owner (a sign-off). |
| The uninstall is safe: the children of the module's definitions are blocked too | **BUILT** (the trunk, `dba967549`) | `lib/letflow/engine/sub_process.ex::Letflow.Engine.SubProcess` (the child path refuses a definition stamped with an uninstalled module the way a direct start is refused: `{:error, {:definition_not_found, :owner_module_uninstalled}}`), `lib/letflow/modules/start_gate.ex::Letflow.Modules.StartGate`, `lib/letflow/engine.ex::Letflow.Engine` (the moduledoc no longer calls it a known hole), the proof `test/letflow/engine/sub_process_uninstalled_module_child_test.exs::Letflow.Engine.SubProcessUninstalledModuleChildTest` | Nothing in the code. |

### Why the status is `building`

The install half of the outcome is in use on QA. The uninstall half cannot be exercised anywhere:
the server flag is `false` in `config/config.exs` and no deployment file overrides it and the
screen hides the section. The reason the record gave for not turning the flag on — the sub-process
children of an uninstalled module's definitions were not blocked — is closed (the trunk, `dba967549`);
what is left is the runtime switch of slice L02-B and the owner's answer on the open questions of
the record. Until the flag is switched, "an admin can uninstall a module" is not true anywhere.

### The slices

| Slice | Title | Acceptance criteria | What it needs | Who |
|---|---|---|---|---|
| L02-A | Block the sub-process children of an uninstalled module's definitions (delivered by T-5735, `dba967549`) | A SUB_PROCESS child of a definition whose `owner_module` is uninstalled is refused the way a direct start is refused (`lib/letflow/modules/start_gate.ex::Letflow.Modules.StartGate` + the child path of `lib/letflow/engine/sub_process.ex::Letflow.Engine.SubProcess`), and the moduledoc of `lib/letflow/engine.ex::Letflow.Engine` no longer calls it a known hole | The code; no new decision (decision 0066 D8 asks for it) | **buildable** — delivered |
| L02-B | A runtime switch for the module uninstall | `config/runtime.exs` reads `LETFLOW_MODULES_UNINSTALL_ENABLED` and passes it to `lib/letflow/modules/installs.ex::Letflow.Modules.Installs.uninstall_enabled?/0`, so a deployment can turn the uninstall on without a rebuild; the screen reads the same switch (`web/src/config/modulesUninstallFlag.ts::isModulesUninstallEnabled/0`) | The code. Turning it on in a given environment stays the owner's step | **buildable** |
| L02-C | The kinds `uninstall` and `reactivate` in the upgrade journal (delivered by T-5737) | `lib/letflow/modules/tenant_module_upgrade.ex::Letflow.Modules.TenantModuleUpgrade` carries the two kinds, an uninstall and a reactivate each write one row with the rationale, and the journal screen (or the journal read) shows them | The code; decision 0066 D8 slice 4 | **buildable** — delivered |
| L02-D | The orphaned-read proof that does not hold | The reply of the session query of REQ-629 AC2 carries no row of another user, and the entry of REQ-629 in `docs/requirements.yaml` reads `status: done` with the criterion proven by a test | The code; the entry's status flip belongs to the change that delivers it | **buildable** |
| L02-E | Ratify decision 0066 and settle its open questions | The sign-off sections of `docs/migration/decisions/0066-module-uninstall-soft-uninstall-and-reactivate.md` carry the SECURITY-REVIEWER and REVIEWER verdicts, and the record says whether a second approver and a purge of the module's data are in or out | The owner (a sign-off and a decision) | **needs the owner** |

The buildable slices of L-02, each of which needs a task of its own:

- Left over: L02-B A runtime switch for the module uninstall
- Left over: L02-D The orphaned-read proof that does not hold

---

## L-03 — Solution packs with per-tenant overrides

**Outcome:** "A tenant can adjust a solution pack without breaking updates".
**Dashboard status now:** building. **True status:** building.

### Parts of the outcome

| Part | Built? | Evidence | What is missing |
|---|---|---|---|
| The tenant holds overrides of a pack, each in versions | **BUILT** | `lib/letflow/definitions/solution_pack_overrides.ex::Letflow.Definitions.SolutionPackOverrides.create/5`, `::new_version/6`, `::retire/4`, `::history/2`, `::closed_list/0`; the table `priv/repo/migrations/20261029100001_create_solution_pack_overrides.exs::Letflow.Repo.Migrations.CreateSolutionPackOverrides` (registered in `lib/letflow/tenant_provisioning.ex::Letflow.TenantProvisioning`), the status widened by `priv/repo/migrations/20261030100001_allow_orphaned_override_status.exs::Letflow.Repo.Migrations.AllowOrphanedOverrideStatus` | Nothing. No row is ever updated or deleted: every outcome is a new version. |
| The tenant reaches the overrides over routes | **BUILT** | `lib/letflow/routers/solution_packs.ex::Letflow.Routers.SolutionPacks`: `GET /api/v1/solution-packs/:pack_id/overrides`, `POST .../overrides`, `POST .../overrides/:override_id/versions`, `POST .../overrides/:override_id/retire`, `POST .../overrides/:override_id/activate` | Nothing. |
| The right tenant role may do it | **BUILT** | `lib/letflow/api/authorization.ex::Letflow.Api.Authorization.endpoint_policy_key/2` (`:SolutionOverridesManage`), `priv/permission_matrix/core.golden` (TENANT_ADMIN and PLATFORM_ADMIN hold it; no other role) | Nothing. |
| An override changes the tenant's definition | **BUILT** | `lib/letflow/definitions/solution_pack_override_merge.ex::Letflow.Definitions.SolutionPackOverrideMerge.merge/3`, `lib/letflow/definitions/solution_pack_override_activation.ex::Letflow.Definitions.SolutionPackOverrideActivation.activate/8` (the merge, the new version `1.0.0+ov2`, the activation, one audit entry) | Nothing, with two declared gaps: a `settings.<key>` threshold override is stored and ignored (the merge skips it), and a `variable_schema` override cannot be created at all (the closed list for that artefact type is empty). |
| An update does not break the override | **BUILT** | `lib/letflow/definitions/pack_update_plan.ex::Letflow.Definitions.PackUpdatePlan.compute_pack_update_plan/5` and `::blocking_conflict?/1`; `lib/letflow/definitions/solution_pack.ex::Letflow.Definitions.SolutionPack.apply_pack_update/6`; `lib/letflow/definitions/solution_pack_overrides.ex::Letflow.Definitions.SolutionPackOverrides.apply_update_outcomes/4` (a `kept` override is carried forward as a new version; a conflict must be resolved) | Nothing. The two defects this audit named on this path in its first round are fixed in the trunk (`f66aab9c2`): an orphaned override no longer suppresses the pre-existing base conflict (`blocking_conflict?/1` reads `not entry.resolved and (entry.classification == :conflict or outcome == :override_conflict)`), and a stored patch that is not a map is read as an `override_conflict` and raises nothing (`lib/letflow/definitions/pack_update_overrides.ex::Letflow.Definitions.PackUpdateOverrides.evaluate/5`). `docs/status/after-merge-review-t5650.md` records them as closed. |
| The tenant does it from a screen | **PARTIAL** | `web/src/pages/solution-packs/SolutionPackOverridesPage.tsx::SolutionPackOverridesPage` (list, create, new version, retire, the four outcomes of the update report), `web/src/router.tsx::appRoutes` (`solution-packs/:packId/overrides`), `web/src/i18n/solutionOverridesMessages.ts::solutionOverridesMessages` (en, ru, kk), the nav entry `web/src/components/layout/AppShell.tsx::AppShell` and the exception `docs/design-system/navigation-exceptions.md` | The screen has no activate control and the web client has no call for it (`web/src/api/solutionPacks.ts::solutionPacksApi` carries `listOverrides`, `createOverride`, `newOverrideVersion`, `retireOverride` and nothing for the activate route). The tenant can write an override and read it, but cannot make it take effect from the browser. |
| The whole walk is exercised on QA | **NOT BUILT** | `test/uat/processes/BP-DESIGNER-05-solution-pack.json` (the description says the override lifecycle with a real pack "stays planned"); there is no browser scenario under `test/uat/browser/` for the overrides screen | Nothing plays the override lifecycle; no pack artefact is a committed fixture for a scenario to point at. |

Other parts of the requirement that the outcome does not name: there is no read-only route that
returns the effective definition (the merge only runs inside the activation — a deliberate scope
decision of REQ-610), and the requirement entries of REQ-610 and REQ-617 still read
`status: in_progress` because no review verdict is recorded for them
(`docs/requirements.yaml`; the trunk closed their findings and left the recorded verdicts, AC10,
as the only thing open).

### Why the status is `building`

The model, the routes, the permission, the activation and the update path are all merged, and a
tenant administrator can write and read an override today; the update path no longer carries the
two defects this audit named in its first round (the trunk fixed them). The outcome is not reached:
the adjustment cannot be completed from the screen (no activate control), and the walk on QA is not
written.

### The slices

| Slice | Title | Acceptance criteria | What it needs | Who |
|---|---|---|---|---|
| L03-A | An activate control on the overrides screen | The screen calls `POST /api/v1/solution-packs/:pack_id/overrides/:override_id/activate` (the client gains the call in `web/src/api/solutionPacks.ts::solutionPacksApi`), the reply's refusals are shown as they are (`override_already_activated`, `override_version_clash`, `property_not_overridable`), and the button is hidden for a role without `SolutionOverridesManage`; the strings are in en, ru and kk | The code; the route is already there | **buildable** |
| L03-D | A threshold override takes effect, or the field is refused | A `settings.<key>` override either reaches the effective definition or is refused at write time with a typed error; the closed list of `lib/letflow/definitions/solution_pack_overrides.ex::Letflow.Definitions.SolutionPackOverrides.closed_list/0` and the merge of `lib/letflow/definitions/solution_pack_override_merge.ex::Letflow.Definitions.SolutionPackOverrideMerge.merge/3` agree | The owner's answer to the open question of decision 0069 that the requirement itself calls "a gap, not a settled point" — until then, the field must at least be refused instead of stored and ignored | **needs the owner** (a decision), with a buildable half once the answer is recorded |
| L03-E | The walk on QA | A UAT scenario plays the override lifecycle with a pack that is a committed fixture, and a browser scenario drives the overrides screen | A committed pack artefact for the scenario to point at, and the two scenario files | **buildable** |
| L03-F | Ratify decision 0069 | The sign-off section of the record of the solution-pack overrides carries the SECURITY-REVIEWER and REVIEWER verdicts, and the REQ-610 and REQ-617 entries of `docs/requirements.yaml` carry their verdicts too | The owner (a sign-off) | **needs the owner** |

The buildable slices of L-03, each of which needs a task of its own:

- Left over: L03-A An activate control on the overrides screen
- Left over: L03-E The walk on QA

---

## L-04 — Automation after save: record triggers and the outbox

**Outcome:** "Saving a record can start follow-up work reliably".
**Dashboard status now:** building. **True status:** building.

### Parts of the outcome

| Part | Built? | Evidence | What is missing |
|---|---|---|---|
| An administrator binds a script to a record event | **BUILT, unreachable** | `lib/letflow/routers/record_trigger_bindings.ex::Letflow.Routers.RecordTriggerBindings` (`GET /api/v1/record-trigger-bindings`, `PUT` and `DELETE .../:entity_type/:event`), `lib/letflow/record_triggers.ex::Letflow.RecordTriggers.bind/5`, `::rebind/5`, `::unbind/4`, `::enabled?/0`; the permission: `lib/letflow/api/authorization.ex::Letflow.Api.Authorization.required_permission/1` (`:ScriptsWrite` to list, `:ScriptsPublish` to bind) | The router answers 404 for every caller while the flag is off: `config/config.exs` holds `:record_triggers_enabled, false` and `config/runtime.exs` has no switch for it, so no deployment can turn it on without a rebuild. |
| The save writes the outbox row in its own transaction | **BUILT** | `lib/letflow/entities/records.ex::Letflow.Entities.Records.append_command/4` (the enqueue is a step of the same `Ecto.Multi` as the write), `lib/letflow/record_triggers/outbox.ex::Letflow.RecordTriggers.Outbox.run/4`; the table `priv/repo/migrations/20261029200001_create_record_trigger_outbox.exs::Letflow.Repo.Migrations.CreateRecordTriggerOutbox` | Nothing. |
| The worker picks the row up and keeps it | **BUILT** | `lib/letflow/record_triggers/worker.ex::Letflow.RecordTriggers.Worker.claim_next/1` (`FOR UPDATE SKIP LOCKED`), `::lease_ms/0`, `::sweep_expired_leases/2` (the recovery of an abandoned lease), `::backoff_ms/1`, `::run_tick/2`; the worker starts: `lib/letflow/supervisor/pollers.ex::Letflow.Supervisor.Pollers.record_trigger_worker_children/0` | Nothing in the worker itself. |
| The work runs once and its result is written | **BUILT** | `lib/letflow/record_triggers/runner.ex::Letflow.RecordTriggers.Runner.run_with_facts/2`, `lib/letflow/record_triggers/apply.ex::Letflow.RecordTriggers.Apply.apply_result/3` (one transaction: the row lock, the lines, the compare-and-set to done) | Nothing. The idempotency key is `record_trigger:<row id>:<line index>` (`lib/letflow/record_triggers/apply.ex::Letflow.RecordTriggers.Apply.apply_line/3`) and the prefix is reserved against forgery (`lib/letflow/idempotency.ex::Letflow.Idempotency.server_prefixes/0`). |
| A failure is seen and can be recovered | **PARTIAL** | The dead row and its dead-letter entry are written in one transaction (`lib/letflow/record_triggers/apply.ex::Letflow.RecordTriggers.Apply.finish_dead/4`), the tenant reads it over `lib/letflow/routers/dlq.ex::Letflow.Routers.Dlq` and `web/src/pages/dlq/DlqPage.tsx::DlqPage` | The list, count and requeue routes of REQ-638 Part B were never built, although the entry of REQ-638 in `docs/requirements.yaml` reads `status: done`: a dead trigger can never be requeued, and the dead-letter screen offers no `record_trigger` source to filter by (`web/src/pages/dlq/DlqPage.tsx::DlqPage` lists `event`, `timer`, `webhook` only). |
| The follow-up work is reliable in the tenant's sense | **PARTIAL** | The delivery machinery is sound (same-transaction outbox, a claim no two workers can take, a lease sweep, a compare-and-set on every status change) | Three things: the feature is off in every configuration (no `LETFLOW_*` switch for it in `config/runtime.exs`); a save through a **module** handler raises no trigger at all, because a binding on a managed type is refused (`lib/letflow/record_triggers.ex::Letflow.RecordTriggers.require_unmanaged/2` — the repository's own finding F-606-1 of `docs/status/after-merge-review-t5650.md`, and the refusal is the rule of decision 0067 D4, whose relaxation is under "Not decided here"); and the `done` and `dead` rows are never pruned (decision 0067 left the retention out of scope). |
| The tenant sees it in a screen | **NOT BUILT** | Nothing in `web/` names a record trigger (no page, no API client, no route, no strings) | The whole surface: a screen that binds a script to a record event and one that shows the tenant's own failed triggers. |
| The follow-up work is more than a record write | **NOT BUILT, by decision** | `lib/letflow/record_triggers/apply.ex::Letflow.RecordTriggers.Apply.apply_line/3` writes records only; `docs/migration/decisions/0067-after-commit-trigger-outbox.md` ("Not decided here") | What a trigger may do beyond writing a record (start a process, call out) was never decided. |

### Why the status is `building`

The machinery is merged and well made, and the map row says so
(the row BP-DESIGNER-11 of `docs/bp/designer.json`, status `implemented`). The outcome is not reachable: the
feature is off in every configuration, so no save raises a trigger anywhere; there is no screen at
all; and the route that would let a tenant requeue a dead trigger was never built, although the
register says the requirement is done.

### The slices

| Slice | Title | Acceptance criteria | What it needs | Who |
|---|---|---|---|---|
| L04-A | The list, count and requeue routes of the trigger outbox | `lib/letflow/routers/` carries a router with `GET /api/v1/record-trigger-outbox` (the tenant's dead rows, cursor-paged), `GET /api/v1/record-trigger-outbox/count` and `POST /api/v1/record-trigger-outbox/:id/requeue`; a requeued row runs again and its attempt count grows; the entry of REQ-638 in `docs/requirements.yaml` reads `status: done` only when all three exist | The code; REQ-638 Part B as it was written | **buildable** |
| L04-B | A runtime switch for the record triggers | `config/runtime.exs` reads `LETFLOW_RECORD_TRIGGERS_ENABLED` and passes it to `lib/letflow/record_triggers.ex::Letflow.RecordTriggers.enabled?/0`, so a deployment can turn the feature on without a rebuild of the release; the flag's two other settings (depth cap, backlog cap) are read the same way | The code. Turning it on for a given environment is the owner's step | **buildable** |
| L04-C | A screen for the bindings and for the failures | A screen binds a published script to a record event and lists the tenant's own bindings and failed triggers; the strings are in en, ru and kk; the screen is in the menu or on the documented list of exceptions; the captures of the design system are taken | The code; the bindings API is already there (`lib/letflow/routers/record_trigger_bindings.ex::Letflow.Routers.RecordTriggerBindings`) | **buildable** |
| L04-D | A save through a module handler raises a trigger too | A binding on a module-managed entity type is accepted and the handler write of that type raises the trigger, with the module's own restriction checks still in force | The owner's answer, not the code: decision 0067 D4 refuses exactly this — "Binding to a type with a `managed_by` stamp is refused at bind (`entity_type_managed`) ... relaxing it so that a tenant may observe module-owned data is under 'Not decided here'" — and F-606-1 of `docs/status/after-merge-review-t5650.md` says the criterion of REQ-606 cannot be met as it stands | **needs the owner** (a decision to relax 0067 D4 and amend the record), with a buildable half once the answer is recorded |
| L04-E | What a trigger may do beyond writing a record | The decision record says whether a trigger may start a process or call out, and the code follows it | The owner (a decision: decision 0067 left it open) | **needs the owner** |
| L04-F | The retention of the outbox rows | The `done` and `dead` rows are pruned by a rule the record states | The owner (decision 0067 left the retention out of scope) | **needs the owner** |

The buildable slices of L-04, each of which needs a task of its own:

- Left over: L04-A The list, count and requeue routes of the trigger outbox
- Left over: L04-B A runtime switch for the record triggers
- Left over: L04-C A screen for the bindings and for the failures

---

## What the reader can re-run

```
git log origin/main --oneline -1                     # the revision this page was read at
grep -n "modules_uninstall_enabled\|record_triggers_enabled" config/config.exs
grep -n "config :letflow" config/runtime.exs | grep -i "record_trigger\|uninstall"   # no switch exists
grep -rn "admin/v1" web/src/                          # no client for the front door
grep -rn "record_trigger\|RecordTrigger" web/src/     # no screen for the triggers
grep -rn "activate" web/src/api/solutionPacks.ts       # no call for the activate route
grep -n "kind" lib/letflow/modules/tenant_module_upgrade.ex
grep -n "blocking_conflict?" -A6 lib/letflow/definitions/pack_update_plan.ex
grep -n "defp tier" lib/letflow/tenant_provisioner/request.ex   # only the tier "demo" is a tier
grep -n 'row.tier == "production"' lib/letflow/tenant_provisioner.ex   # the delete guard
grep -n "entity_type_managed" lib/letflow/record_triggers.ex     # the managed-type refusal at bind
python3 scripts/uat/check_routes.py --root .          # ROUTES 674: 674 declared, 0 with a gap
python3 scripts/uat/check_catalog.py --root .         # the map rows of the four areas
```

The map rows this page leans on, by file and row id: `docs/bp/platform.json` — BP-PLATFORM-01 (the
registration process; the scenario that plays on QA) and BP-PLATFORM-06 (the provisioner interface
and the reason it is not run); `docs/bp/tenant-admin.json` — BP-TENANT-ADMIN-19 (install, upgrade,
uninstall, reactivate); `docs/bp/designer.json` — BP-DESIGNER-05 (install, update and override a
solution pack) and BP-DESIGNER-11 (the record trigger).

Every buildable slice of the four items is named under its item with the prefix `Left over:` (the
marker the engine reads for a remainder), so the operator can queue each of them as a task of its
own: L02-B, L02-D, L03-A, L03-E, L04-A, L04-B and L04-C. The
slices marked **needs the owner** are not buildable and wait for the owner's answer first: L01-A,
L01-B, L01-C, L02-E, L03-D, L03-F, L04-D, L04-E and L04-F.
