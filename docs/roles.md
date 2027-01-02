# Letflow role charter

Decision record: `docs/migration/decisions/0046-admin-scopes-and-role-charter.md` (cite as "0046 D<n>").
This is the current state after REQ-446..448. Thirteen built-in roles, in the order of
`Letflow.Api.Authorization.roles/0` (the six existing roles, then TENANT_ADMIN, TENANT_AUDITOR, STOREKEEPER, MES_OPERATOR, MES_SHIFT_LEAD, MES_QC_ANALYST, MES_QA_RELEASER).
The platform role set is closed: a module cannot create a role (0046 D10). A tenant may define named permission bundles from a closed list of grantable permissions (see Custom roles). STOREKEEPER (D-093) was added by a human decision, see `docs/migration/decisions/0081-storekeeper-role.md`. The four roles of the plant (MES_OPERATOR, MES_SHIFT_LEAD, MES_QC_ANALYST, MES_QA_RELEASER, shown as "operator", "shift lead", "QC analyst", "QA releaser") were opened to the closed set by the owner GO for MES phase 1 (plan row M10; PM portfolio DECISIONS D-290), see `docs/migration/decisions/0095-mes-roles.md`; they are built by REQ-936 (plan task M10): the four names are in the role list since part 1 (BP-MES-21), and none of them holds a core permission yet.

Two scopes. Platform scope = the organisation operating Letflow. Tenant scope = one customer
organisation, inside its own tenant only. The platform tenant is the one tenant named by server
configuration; if that is missing, no tenant is the platform tenant (0046 D1, D2).

UAT and agents map each login actor to its built-in roles in one place only:
`test/fixtures/uat/actors.yaml`. Do not derive a role from a seed script, an e2e test or a
scenario file. A tenant-side actor holds TENANT_ADMIN or a tenant role, never PLATFORM_ADMIN.

## PLATFORM_ADMIN
- Scope: platform. Honoured only in the platform tenant; not seeded or issuable anywhere else.
- Who holds it: the staff of the organisation operating Letflow.
- Does: everything, including create, change and deactivate tenants, platform migrations, event retention. The exceptions are `TasksWorkInScope` (scoped task work, roles stage 0 S0-2): it is TASK_WORKER's alone, `TenantSecurityManage` (the two admin-only switches, roles stage 0 S0-3), and `TasksReassignRouted` (taking a ROLE- or GROUP-routed task away without being in the routing role or group, roles stage 0 S0-4); T-1986 adds a fourth, `ApprovalRulesManage` (the four-eyes switch per process step), and REQ-835 adds a fifth, `LedgerSettingsManage` (the negative balance switch per ledger registration): the last four are TENANT_ADMIN's alone (security ruling 2 of `docs/design/roles-stage0-security-rulings.md`).
- Must not: act inside a customer tenant or read a customer's business data.

## PROCESS_DESIGNER
- Scope: tenant.
- Who holds it: people who model processes and entities for their organisation.
- Does: create and change definitions and entity definitions, start instances, create process-routing role bindings (`POST /roles` with `kind: "process_routing_role"` and a name that is not built-in; a `platform_role` binding, built-in or custom, grants permissions and needs `UsersGroupsRolesManage`). Re-posting an existing role name with a different group is refused; moving a role to another group is the TENANT_ADMIN's rebind action (PR #2537).
- Must not: cancel instances, complete tasks, manage users or tokens, read the audit log.

## PROCESS_OPERATOR
- Scope: tenant.
- Who holds it: people who run live processes day to day.
- Does: start, cancel and watch instances, assign and complete tasks, handle the dead-letter queue, webhooks, audit and metrics.
- Must not: change definitions, manage users, tokens or roles.

## TASK_WORKER
- Scope: tenant.
- Who holds it: ordinary staff who do assigned tasks.
- Does: read and complete their tasks (own, group and role tasks only: it does not hold `TasksReadAll`), read definitions, query entity data they may see. Its grants count for scoped task work (`TasksWorkInScope`, roles stage 0 S0-2).
- Exam records (REQ-629 AC2): on the generic entity read routes (query, aggregate, export, record history and attachments) a caller without `TasksReadAll` (this role, the storekeeper) reads only their own `session` records; `session_answer`, `session_event`, `session_question`, `session_question_score` and `certificate` answer like an absent type, and none of the six can be a join target. A `user_entity_type_grants` row does not widen this. Holders of `TasksReadAll` read as before.
- Instance reads (GH #2932): `GET /instances/:id` and `/instances/:id/history` answer 404 unless the caller started the instance or holds one of its tasks (assigned to the user, one of their groups or one of their roles). Operators, designers, admins and auditors read tenant-wide.
- Must not: start or cancel instances, assign tasks, change anything else.

## AGENT_RUNNER
- Scope: tenant.
- Who holds it: machine accounts for the (deferred) runtime-agent subsystem; no human.
- Does: read help and its memberships.
- Must not: touch processes, tasks or data.

## CANDIDATE
- Scope: tenant.
- Who holds it: external people sitting an exam.
- Does: list the tenant's installed modules; exam-session actions come from the exam module's own grants. It can list its own finished sessions and certificate flags with `GET /modules/exam/exam-sessions/mine` (`:ExamSessionRead`, GH #3321).
- Must not: hold any core permission beyond that, so it cannot query entities.

## TENANT_ADMIN
- Scope: tenant. The owner role of one customer organisation.
- Who holds it: the customer's administrators (existing tenant admins are migrated here, 0046 D8).
- Does: every tenant-scope permission in its own tenant, except `TasksWorkInScope` (a scoped TENANT_ADMIN grant never counts for task work; security ruling of T-1859, `docs/design/roles-stage0-security-rulings.md`): users, groups, role bindings, API tokens, settings, modules and solutions, audit log. Only this role rebinds an existing role to another group: `POST /roles/:id/rebind` with `{group_id, reason}` (`:UsersGroupsRolesManage`). It needs a mandatory reason and writes one `role.rebound` audit entry with the old and new group. PROCESS_DESIGNER gets 403 (PR #2537, GH #2524). Minting API tokens (`POST /identity/tokens`, GH #2552): only an active user who holds TENANT_ADMIN through a group may mint. The token's roles must be held through groups by both the minter and the target user, and the issuer is recorded. Roles held only through a token never count, so a user whose only admin source is a token cannot mint. In the platform tenant, a PLATFORM_ADMIN may also mint, but only for themself, with an expiry of at most 90 days (advisor-confirmed exception to 0051 M2).
- Pending grant: the first administrator can be named by e-mail address at onboarding (`POST /onboarding` with `admin_email`). The grant is a pending record, not a membership. The person becomes TENANT_ADMIN, through a membership in the tenant's own `TENANT_ADMIN` group, at their first login through the tenant's own realm, only when the e-mail claim matches and `email_verified` is `true`. It binds once and is `TENANT_ADMIN` only (database CHECK); the operator has no route to add or replace an administrator afterwards (decision 0048).
- Number sequences (REQ-575): `:NumberSequencesManage` lets it define the human number of a record type (`POST` and `GET /number-sequences`); no other tenant role holds it. Editing the counter of a series (`PUT /number-sequences/:key/counter`, T-4374) needs `:HrAccess` instead, not this permission. `:HrAccess` is a `restricted` permission of module `hr`, declared in `priv/modules/hr/access.json` (T-4645), so it is not a row of the core matrix below.
- Tenant `x_` extensions (REQ-609): `:EntitiesExtensionsManage` lets it add and retire `x_` fields on module-managed entity types (`POST`, `GET` and `DELETE /entity-type-extensions`); no other tenant role holds it.
- Import of any entity type (roles stage 0 S0-1): `:EntitiesRecordsImportAnyType`; no other tenant role holds it.
- Stock approvals (stock 0.23.0, decision 0093): `StockApprove` is a tenant-scope permission held by TENANT_ADMIN through its tenant-scope catch-all. Claiming and completing stock approve, post and reverse tasks requires it in addition to normal task access and routing. STOREKEEPER does not hold it, even though it holds `StockPost` and `StockReverse`; reassignment or renaming the routing role cannot grant it. Four eyes is a separate same-person rule: switching it off does not grant `StockApprove`. In a one-person company the tenant admin is the approver. The four-eyes rule itself is OFF by default in a new tenant (owner decision D-165, 2026-11-20): the same person may issue and approve, and a company that wants a second person switches the rule ON per document kind, with a reason, on Admin > Approval rules (`ApprovalRulesManage`). A tenant created before D-165 keeps the old default (ON) until its administrator switches a rule off. See [stock approval access](runbooks/stock-counts.md#who-may-approve-post-and-reverse-stock-0230-decision-0093-f2).
- Delegating stock approval: decision 0093 D2/D4 intends an owner to give `StockApprove` to a tenant-defined role, such as warehouse manager, and bind that role to the approver's group. This is not available yet: tenant-defined permission roles are not built and `Authorization.grantable/0` does not include `StockApprove`. Creating or rebinding a routing role grants no approval permission. Until delegation is delivered, use a company tenant administrator as approver; never grant PLATFORM_ADMIN in a customer tenant. See [stock approval access](runbooks/stock-counts.md#who-may-approve-post-and-reverse-stock-0230-decision-0093-f2) for existing pinned definitions.
- Must not: hold any platform-scope permission, or bypass the deactivated-tenant gate.

## TENANT_AUDITOR
- Scope: tenant, read-only.
- Who holds it: compliance officers, auditors, managers.
- Does: read definitions, instances, all tasks (`TasksReadAll`), audit, metrics, attachments, entity data, record history of a record (`GET /entities/records/:entity_type/:record_id/history`, restricted fields masked; REQ-516 S2, GH #2701), promotion reads (`PromotionsRead`, own-tenant, read-only; the stored-tenant check of ISS-1029 applies as for a tenant admin).
- Must not: write, export, import, issue attachment links, manage tokens, users, roles, modules or settings.

Record history consequence (REQ-516 S2, decision 0059 D2): the history route masks `field_values` with the caller's CURRENT restriction rows and grants, at read time. Restrictions are not stored per event. So if a restriction is removed later, the history written while it applied shows those values to an auditor who holds no grant. Restricted values in history follow the caller's current restrictions and grants, not the restrictions in force when each event was written. The history route reads the live events table only; archived or retention-removed events are not shown.

## STOREKEEPER
- Scope: tenant. Assignable to a user or a group; a node-scoped grant (0051, D-067) limits it to a unit and below.
- Who holds it: warehouse clerks (D-093).
- Does: the stock module (`StockRead`, `StockPost`, `StockReverse`, `StockCountOrder`, `StockCountRecord`, since stock 0.22.0 `StockQuickCount` and since stock 0.25.0 `StockWithdraw`: documents, counts, the quick count, the withdrawal of its own pending posting request, balances, movements, print and xlsx of stock), the scan lookup and label print of the codes module (`CodesRead`, since codes 0.7.0; the mobile count and document forms resolve every scan through it), its own tasks (tasks addressed to the user, one of its groups or one of its roles; it does not hold `TasksReadAll`, so My Tasks does not show other people's tasks; roles stage 0 S0-5, ruling T-1850), reads of reference data (`EntitiesDefinitionsRead`, `EntitiesQuery`), and the xlsx import of opening lines (`stock_opening_line`): it holds `EntitiesRecordsImport` but not `EntitiesRecordsImportAnyType`. Where the tenant's `storekeeper_grants` overlay enables them, it also reads and posts assets (`AssetsRead`, `AssetsPost`, D-097; `lib/letflow/api/authorization.ex` (`grantable/0`)). It is granted the stock atoms through the `stock` manifest `role_grants`, not through a core rule; the asset atoms are a per-tenant overlay, not a manifest grant.
- Must not: write org, locations, codes or catalog, administer users, groups, roles, tokens, modules or settings, read audit, export records, import any other type, use `StockReconcile` (withheld, one line in the stock manifest to grant), load a balances workbook (`StockWorkbookApply`, the Excel load is an administrator function), claim or complete stock approve, post or reverse tasks (`StockApprove` is withheld, with four eyes on or off), write codes (`CodesWrite`), reverse, reconcile or approve assets, write asset cards, or create or record asset counts. `AssetsReverse`, `AssetsReconcile`, `AssetsApprove`, `AssetsCardWrite`, `AssetsCountOrder` and `AssetsCountRecord` are not overlay-grantable (`lib/letflow/api/authorization.ex` (`grantable/0`)).

## MES_OPERATOR
- Scope: tenant. Assignable to a user or a group (decision 0095).
- Who holds it: operators on the shop floor ("operator").
- Does: holds no core permission; its module grants are `MesRecipeRead`, `MesWorkOrderRead`, `MesWorkOrderManage`, `MesBatchPost`, `MesDeviationRead` and `MesDeviationManage` (mes_core 0.18.0), and `StockPost` (stock), which guards every stock write.
- Must not: anything outside those grants; no administration of users, groups, roles, tokens, modules or settings.

## MES_SHIFT_LEAD
- Scope: tenant. Assignable to a user or a group (decision 0095).
- Who holds it: shift leads ("shift lead").
- Does: holds no core permission; its module grants are `MesRecipeRead`, `MesRecipeManage`, `MesWorkOrderRead`, `MesWorkOrderManage`, `MesQcRead`, `MesTraceRead`, `MesBatchReportRead`, `MesDeviationRead`, `MesDeviationManage` and `MesCertificateRead` (mes_core 0.19.0), and `StockRead` (stock).
- Must not: anything outside those grants; no administration of users, groups, roles, tokens, modules or settings.

## MES_QC_ANALYST
- Scope: tenant. Assignable to a user or a group (decision 0095).
- Who holds it: quality control analysts ("QC analyst").
- Does: holds no core permission; its module grants are `MesQcRead`, `MesQcManage`, `MesBatchReportRead`, `MesDeviationRead` and `MesTraceRead` (mes_core 0.18.0), and `StockRead` (stock); without `CatalogLotQuality` it draws and records but cannot decide a sample.
- Must not: anything outside those grants; no administration of users, groups, roles, tokens, modules or settings.

## MES_QA_RELEASER
- Scope: tenant. Assignable to a user or a group (decision 0095).
- Who holds it: the person who decides the release of a lot ("QA releaser").
- Does: holds no core permission; its module grants are `MesQcRead`, `MesQcManage`, `MesWorkOrderRead`, `MesTraceRead`, `MesBatchReportRead`, `MesDeviationRead`, `MesDeviationManage` and `MesCertificateRead` (mes_core 0.19.0), `StockRead` (stock) and `CatalogLotQuality` (catalog_items), so it decides a sample.
- Must not: anything outside those grants; no administration of users, groups, roles, tokens, modules or settings.

## The provisioner is a credential, not a role
The tenant provisioner (REQ-572, decision 0072 D6, QA only) is NOT one of the thirteen roles and adds no role, permission or `auth_context`. It is a hash-configured credential class
(`LETFLOW_PROVISIONER_CREDENTIAL_SHA256`, and a read-only class `LETFLOW_PROVISIONER_READONLY_CREDENTIAL_SHA256`) accepted only by the `/admin/v1` routes, outside `/api/v1`: create, get, suspend,
resume and expire a tenant. It cannot call any other route, read tenant data, act as an administrator or create a credential. The role count and the names above are unchanged. A PLATFORM_ADMIN outside the
platform tenant stays refused (0046 D1). Operating the credential: `docs/runbooks/tenant-provisioner-credential.md`.

## Known limitation: scoped approvers (stage 2)

Each task carries the scope node of the instance it was created for: `tasks.scope_node_id` is copied from `instance_projections.scope_node_id` when the task is created, and existing tasks were backfilled from their own instance (REQ-532 / GH #3091). A task of an instance with no scope node keeps NULL, which is fail-closed: a scoped caller never sees it, and a tenant-wide holder sees it as before. Scoped approvers therefore see the tasks of their scope, and the flip to `on` is no longer refused for scoped approvers.

Under scope enforcement a user who holds a task route only through scoped grants may see, claim or complete a task only if the user is in the task's routing role and holds a TASK_WORKER grant whose subtree covers the task's scope node. A grant of another role (PROCESS_OPERATOR, TENANT_ADMIN) never substitutes for the TASK_WORKER grant, and a task without a scope node is invisible to a scoped caller. Assigning and reassigning a task follow the route permission itself. Taking a ROLE- or GROUP-routed task away (reassign) also needs the routing role or group membership, or `TasksReassignRouted` (TENANT_ADMIN only; GH #2931, roles stage 0 S0-4). The same holds after the task is claimed: the rule follows the process step (for an approval route, its current stage), not the claim. A task-worker-only caller reads, adds or removes the attachments of an instance only when it started it or holds a task of it (otherwise 404).

The RA-13 exemption is separate: a principal who holds the permission a task route is classified under tenant-wide (any role, a token principal, a platform admin) is exempt from the TASK_WORKER grant requirement, because tenant-wide on that permission is already tenant-wide authority over the route. The test is exactly whether the principal is allowed the route permission tenant-wide, never a role name. The routing-role checks stay in force for the exempt principal. A scoped TASK_WORKER whose grant does not cover the task is also exempt when the same user holds the permission tenant-wide through another role. In code the rule asks for the permission `TasksWorkInScope`, which only TASK_WORKER holds (roles stage 0 S0-2).

## Creating role bindings while scope enforcement is on

While a tenant's scope enforcement is `on`, no binding writer creates a tenant-wide grant row (REQ-519).

- `POST /roles` that would create a platform-role binding (a new binding, or a routing-role binding converted to a platform role) answers 409 `scope_required` and writes nothing except one `binding.refused` audit entry. Remedy: create the binding before enforcement is turned on, or set enforcement to off with a reason, create it, narrow its scope (stage-2 grants), and enable it again through the gate.
- Some writers still run but write NO grant row and say so: a repair of an existing binding that has no row, a rebind where no row moved, the platform-role seeding of a missing binding (the audit entry carries `rows = skipped_enforced`), the tenant-admin migration (the whole tenant is reported `skipped_enforced`), and the grant-row backfill (`skipped_enforced`, not an error). `POST /roles` and `POST /roles/:id/rebind` add `"grant_rows": "skipped_enforced"` to the body in that case only.
- Such a binding has no grant row, so its holders are denied until an admin grants scope. The integrity report (`GET /api/v1/tenant/scope-enforcement/integrity`, `bindings_without_row`) shows it, and it blocks a later flip to `on`.
- If the tenant's enforcement mode cannot be read, a binding write fails with a server error and writes nothing (it never proceeds as `off`).

## IdP role-claims sync while scope enforcement is on

While a tenant's scope enforcement is `on`, the login-time sync of IdP role claims never widens a user (REQ-519). A claimed role resolves to the group that binds it; if adding the user to that group would make the user tenant-wide for a role the user is not already tenant-wide for, the membership is withheld and login still succeeds.

- The WHOLE group is withheld when ANY platform role it binds would widen the user: a membership cannot be split by role, so the user does not receive the group's other roles either. The audit entries list only the widening roles. A group bound only as a process-routing role is never withheld.
- One audit entry per user and role records it, written in the sync's own transaction with the keys `user`, `group`, `role`, `trace_id` only (no IdP claim value): `grant.sync_suppressed` when the user already holds scoped grants for the role, `binding.pending_scope` when the user holds none. Repeated logins add no further entry for the same user, role and action.
- The user does not hold the withheld role (the coarse role check answers the existing 403). Remedy: an admin adds the user to a group whose grants for the role are scoped, and the user then holds exactly that scope.
- Admin `POST /groups/:id/members` and `DELETE /groups/:id/members/:user_id` write `group_member.added` / `group_member.removed` with a `scope_delta` (per role: from and to, at most 50 org-unit ids plus a count) in every mode.

## Turning scope enforcement on and off (operator procedure)

`PUT /api/v1/tenant/scope-enforcement` with `{"mode": "off" | "shadow" | "on", "reason": string?}` (REQ-519). Only an interactive (OIDC) user who holds TENANT_ADMIN tenant-wide can call it (in code: it holds `TenantSecurityManage` tenant-wide, which only TENANT_ADMIN holds; roles stage 0 S0-3). API tokens, scoped admins, and a platform-tenant PLATFORM_ADMIN without TENANT_ADMIN get the uniform 403, for every transition (earlier releases let tokens and a platform admin move `off` to `shadow`; that is closed). The flag route for ANOTHER tenant from the platform scope is not built.

| From to | Result |
|---|---|
| `off` to `shadow` | the three stage-1 facts must hold (no binding without a grant row, scope tree consistent, no token above its owner) |
| `shadow` to `on` | the six gate facts below must hold |
| `off` to `on` | 409 `shadow_required`: `on` is reached only from `shadow` |
| `on` to `shadow` | no precondition; a `reason` is mandatory |
| `shadow` to `off`, `on` to `off` | no precondition; a `reason` is mandatory |

A refusal is a 409 `enforcement_precondition_failed` whose `failed` array lists every failing code, with the counts (`report`) and the evidence summary (`evidence`); a refused flip to `on` writes one `scope.enforcement_refused` audit entry. A successful flip writes `scope.enforcement_enabled` (the mode went up: off < shadow < on) or `scope.enforcement_disabled` (it went down) in the same transaction as the change.

The gate for `shadow` to `on`, stable codes: `bindings_without_row`, `org_inconsistent`, `tokens_exceed_owner` (tokens of a flagged service principal still count; the flagged-service-principal exemption covers only the mint subset check), `zero_tenant_wide_admins` (at least one active, interactive human with an explicit tenant-wide TENANT_ADMIN grant is required: token owners and flagged service principals do not count, because only such a user can turn enforcement off), `shadow_evidence_insufficient` (the tenant has been in `shadow` for at least `scope_shadow_min_days` days, default 7; at least `scope_shadow_min_requests` requests, default 100, over the window; requests on every date of the window; no `no_grant_rows` or `grants_unavailable` would-deny). The thresholds are server configuration only. `GET /api/v1/tenant/scope-enforcement/integrity` shows the same facts as a lock-free snapshot in its `on_gate` block (`findings` is the older informational list; `on_gate.blocking` is what the `on` flip will check).

The shadow period proves only the denials of tenant-wide and admin-plane routes; denials on the data path (compiler predicate, 404 equivalence, writes, bulk and import, F1) are proven by the REQ-518 tests and the end-to-end suite, not by shadow.

The flip request itself counts as a shadow request, and request counts include every authorized request of any principal, the flipping admin's own included, so the evidence rule is an operator-safety control, not an adversarial one.

## What `on` means in production today

Read this before flipping any tenant. Only pilot tenants may be flipped, and pilot use must wait for the open items: the tenant-level metadata reads for scoped users (RA-6, REQ-525..527, filed in #2862); the last-admin gap (#2869: a tenant stored `on` can end with nobody able to turn it off; the operator break-glass is built, GH #2883, and the guard that prevents the gap is built, GH #2869 part (a), 0051 A12); and the writer of `tasks.scope_node_id` (W3b, #2870), which REQ-532 (GH #3091) delivers, so it is no longer open. The decision-record amendment is 0051 A8-A10 (PR #2871); A11 records the GH #2883 break-glass; A12 records the GH #2869 last-admin guard.

1. A tenant that passes the gate can be set to `on` by an interactive tenant-wide TENANT_ADMIN, only from `shadow`, with an audit trail.
2. `on` delivers: the admin plane is closed to scoped admins, scoped users get a uniform 403 on every tenant-wide route, binding writers and IdP sync no longer widen anyone, and the grant tables fail closed.
3. `on` delivers data-level scoping for the declared types, and only for them. A module declares scope in its manifest (`scope_declarations`): the stock module declares its types since 4 November 2026, the assets module declares every managed type by `org_unit_id` since 5 November 2026, the maintenance module declares its work requests and work orders since 19 November 2026, the org module declares its positions and employees and the locations module declares its org-unit link since 2 November 2026; the exam module declares nothing, so a scoped user reads none of its types (its routes stay tenant-wide, so a scoped CANDIDATE gets 403). The types declared `:tenant_wide` stay readable in full: `catalog_items`, `codes`, `org` and `locations` declare their master data `:tenant_wide`, `hr` and `mes_core` declare every one of their types `:tenant_wide`, and the types of `maintenance` and `stock` that are not narrowed to an org unit are declared `:tenant_wide` as well. A scoped user therefore sees the rows of its own subtree of the declared types and nothing of the undeclared ones. A task is visible to a scoped task worker only when its instance's scope node is in the worker's scope (`tasks.scope_node_id`, REQ-532); a task of an unscoped instance is visible only to tenant-wide holders.
4. The shadow period proves only the denials of tenant-wide and admin-plane routes (the sentence above).
5. Scoped users keep `GET /definitions`, `GET /definitions/search`, `GET /definitions/:id` and `GET /definitions/active/:name`; Of the entity-definition reads they keep `GET /entities/definitions/active/:name` for a type they may query (every other type answers 404, like an absent one). They still lose the other definition reads, the other entity-definition reads (`by-name`, `:id` and the list), instance and service reads until the tenant-level metadata follow-up (RA-6) ships. (The other definition reads are export, validation and delta.)
6. Do not scope the CANDIDATE binding: the exam routes stay tenant-wide, so a scoped CANDIDATE gets 403 and exam sessions break.
7. To turn `on` off: an interactive tenant-wide TENANT_ADMIN, with a mandatory reason. Tokens cannot. When no such admin can log in, use the platform-operator break-glass command `Letflow.Release.ScopeBreakGlass` (`mix letflow.scope_enforcement.break_glass`), which has no HTTP route and needs a mandatory reason and an operator label.
8. A platform tenant stored as `on` does not restrict its PLATFORM_ADMIN on platform-scope routes; grants never decide platform scope.

The scoped-approver count (`scoped_approvers`) is informational and never refuses the flip: it is shown in the `on_gate` counts of the integrity report, and a scoped task worker who holds no routing role is shown in `information`.

**Conditions and cautions for any flip** (they are not numbered items above and not limitations):

**Service accounts, several nodes, window restart.** They are the last three items of the section "Known limitations of an enforced tenant" below, and they are conditions for any flip.

**Refusal audit.** The `scope.enforcement_refused` entry is best-effort, written in its own transaction after the rollback. A refusal can therefore go unrecorded (the 409 is still returned and one constant log line `scope_enforcement_refusal_not_recorded` is written). A successful flip is audited in the same transaction and cannot go unrecorded.

**Gate #2869 (last admin).** In a tenant stored `on`, Letflow refuses (409 `last_interactive_tenant_wide_admin`) the removal, demotion, deactivation, rebinding, grant revocation or service-flagging of the last interactive explicit tenant-wide TENANT_ADMIN, counted exactly as gate fact `zero_tenant_wide_admins` counts. Token owners, flagged service principals and zero-row members do not count, because they cannot flip. The guard cannot see an administrator who exists in Letflow but can no longer log in at the identity provider; for that case see the operator break-glass (item 7). The other half, a platform-operator break-glass with no HTTP route, a mandatory reason and an audit entry, is delivered by GH #2883, and 0051 A11 and A12 record that the 0051 A7 token break-glass covers grant writes only.

## Known limitations of an enforced tenant

These hold for a tenant stored as `on` (REQ-519). The operator runbook `docs/runbooks/scope-enforcement-on.md` repeats them.

- LIMIT-IDP-SYNC-WHOLE-GROUP: in an `on` tenant the IdP role-claims sync adds NO membership to a group that binds a platform role which would make the user tenant-wide for that role. A membership cannot be split by role, so the non-widening roles of that group are withheld too (SEC A-7). The audit entry is `grant.sync_suppressed` when the user already holds scoped rows for the role and `binding.pending_scope` when the user holds none. Login still succeeds.
- LIMIT-POST-ROLES-409: `POST /roles` answers 409 `scope_required` in an enforced tenant for a new platform-role binding (or a routing-role binding converted to a platform role). Remedy: create the binding before enabling enforcement, or set enforcement to off with a reason, create it, narrow its scope, and enable again.
- LIMIT-IMPORT-UPSERT-404: a scoped caller's import in `upsert_by external_ref` mode is refused with the generic 404 (the generic not-found answer), even for rows inside its scope, because the upsert primitive (`Records.upsert_record_by_external_ref`) is not scope-aware. The refusal is in the entities router (`import_scope_check/6`, `lib/letflow/routers/entities/record_import.ex`, which does not match `create` for it and falls through to `:scope_refused`, mapped to the 404), not in the Records primitive, so tenant-wide callers are unchanged. Only `create` mode imports are offered to a scoped caller. A scope-aware upsert is not built.
- LIMIT-ON-FLAG: `on` is settable only from `shadow`, by an interactive tenant-wide TENANT_ADMIN, after the gate passes (REQ-519 2f-b); `off` to `on` is refused as `shadow_required`. The three limitations above still hold once `on` is settable.
- LIMIT-MULTI-NODE-SHADOW-FLUSH: the evidence flush before an `on` flip (`ShadowWindow.flush_evidence/0`) flushes only the local node's in-memory counters. With several nodes, the other nodes' unflushed would-deny counters are invisible to the gate (a failed flush only makes the gate stricter on that node). CONDITION: a multi-node deployment needs a cross-node flush of ShadowWindow counters before an `on` flip.
- LIMIT-IDP-SERVICE-ACCOUNT-ADMIN: "interactive" means the credential is `:oidc`. An unflagged IdP service account holding TENANT_ADMIN passes the flip PUT and is counted by gate fact 4 (`zero_tenant_wide_admins`) as an interactive admin. Flag every such account as a service principal (`PUT /users/:id/service-principal`) before any pilot.
- LIMIT-EMERGENCY-RESHADOW: the shadow window starts at the latest flip entry (both `scope.enforcement_enabled` and `scope.enforcement_disabled`), so an emergency `on` to `shadow` makes the shadow window restart: a full new window is needed before `on` can be set again. This is safe by design.
- LIMIT-DEFINITION-UNDECLARED-404: in an `on` tenant `GET /entities/definitions/active/:name` answers a scoped user 404 for every entity type that has no scope declaration (neither an installed module's `scope_declarations` nor the tenant's own, REQ-635), for a `{:column, c}` declaration whose column cannot be applied, and for a type a module's read permission refuses the caller. Tenant-wide holders are unaffected.

## Custom roles (tenant-defined)

The platform role set above stays closed. On top of it a tenant may define **custom roles**:
named permission bundles (owner decision 15 Dec 2026, standard RBAC; amendment of 0046 D10).

- **What it is.** A name and a list of permissions. It is not one of the built-in roles and never
  becomes one. The tenant administrator manages them with `GET/POST /tenant/custom-roles`,
  `PUT/DELETE /tenant/custom-roles/:name` and reads the choices from `GET /tenant/custom-roles/grantable`.
  The permission is `UsersGroupsRolesManage` held tenant-wide by an interactive credential.
- **What may be in a bundle.** Only the closed list of grantable permissions
  (`Authorization.grantable_custom/0`: the permissions a tenant may already add to a built-in role,
  such as the module-restricted ones like `HrAccess`). Anything else is refused with 422 naming it.
- **How it is assigned.** By group binding: a group is bound to the custom role's name with the
  ordinary `POST /roles` and `POST /roles/:id/rebind`, and every member of the group holds the bundle.
  Both need `UsersGroupsRolesManage`: a PROCESS_DESIGNER cannot bind a custom role.
  A custom role cannot be deleted while a group is bound, unless the delete asks to unbind (the audit
  line says so).
- **Where the administrator does it.** On Users and groups: the card "Custom roles" (create with permission
  checkboxes grouped by module, edit, delete with the unbind choice) and the role picker in the members dialog of a
  group; the user page lists the custom roles the user holds through groups, read only (T-4821). The HR permissions in
  a role apply to every member of the groups bound to it.
- **What it cannot do.** It carries no administrator permission and no platform permission, it
  cannot change a built-in role, its name may not be a built-in role name or a process-routing role
  name, and it is never visible to another tenant. Every write is audited.

## Matrix

Format, parsed by the REQ-448 parity test: one row per permission; first column the permission atom
without the colon; then one column per role in `roles/0` order (eight columns); cells `yes` or `no`;
final column `scope` (`platform` or `tenant`); whitespace-separated, first line is the header.
PLATFORM_ADMIN `yes` means as evaluated in the platform tenant. The rows cover every core permission of
`Authorization.core_permissions/0` (REQ-446 names, `TenantSettingsManage` split, `PlatformServicesManage`,
REQ-448's `AttachmentLinksIssue`, which gates `POST /instances/:id/attachments/:attachment_id/link`, and REQ-536's `DocumentHold` and `DocumentsRetentionManage`, which gate the document hold and retention-policy routes, and REQ-551's `LabelsManage`, which gates the tenant label-override write routes `PUT` and `DELETE /labels/:message_id`, T-1955's `DataExport`, which gates `GET /data-export/datasets` and `POST /data-export` (TENANT_ADMIN only), REQ-824's `CurrenciesManage`, which gates `PUT /currencies/:code` (switch a currency on or off, make it the tenant currency; TENANT_ADMIN only, the read `GET /currencies` is role-agnostic), REQ-565's `IntegrationMappingsManage`, which gates the tenant integration-mapping routes, REQ-555's `EntitiesViewsManage`, which gates the create, update and delete routes of saved list views, REQ-563's `NotificationTemplatesManage`, which gates the tenant notification-template routes under `/notification-templates` and the delivery log read `GET /notification-deliveries`, REQ-579's `DocumentPrintTemplatesManage`, which gates the tenant print-template override routes under `/documents/print-overrides` (TENANT_ADMIN only), REQ-596's `SolutionOverridesManage`, which gates the three tenant solution-pack override write routes under `/solution-packs/:pack_id/overrides` (TENANT_ADMIN only; the read route needs `DefinitionsRead`; also required by update-apply when the plan holds an override_conflict entry), REQ-561's `ScheduledJobsManage`, which gates the tenant scheduled-job routes under `/scheduled-jobs`, and REQ-575's `NumberSequencesManage`, which gates `POST` and `GET /number-sequences` (tenant number sequence definitions; TENANT_ADMIN only, the other tenant roles are refused), and REQ-609's `EntitiesExtensionsManage`, which gates the tenant `x_` extension routes under `/entity-type-extensions` (TENANT_ADMIN only), and roles stage 0 S0-1's `EntitiesRecordsImportAnyType`, the in-handler check of the import route for types other than `stock_opening_line` (TENANT_ADMIN only; a holder of `EntitiesRecordsImport` without it, the STOREKEEPER, imports only opening lines), and roles stage 0 S0-2's `TasksWorkInScope`, the in-handler F1 check of the task routes (TASK_WORKER only: the one tenant-scope permission TENANT_ADMIN does not hold, and the one permission the platform tenant's PLATFORM_ADMIN does not hold), and roles stage 0 S0-3's `TenantSecurityManage`, the in-handler check of `PUT /tenant/scope-enforcement` and `PUT /users/:id/service-principal` (TENANT_ADMIN only, tenant-wide; the platform tenant's PLATFORM_ADMIN does not hold it), and roles stage 0 S0-4's `TasksReassignRouted`, the in-handler check of `POST /tasks/:id/reassign` for a ROLE- or GROUP-routed task (TENANT_ADMIN only; the platform tenant's PLATFORM_ADMIN does not hold it), and T-1986's `ApprovalRulesManage`, which gates `GET /approval-rules` and `PUT /approval-rules/:definition_name/:node_id`, the four-eyes switch per process step (TENANT_ADMIN only, tenant-wide, interactive sign-in; the platform tenant's PLATFORM_ADMIN does not hold it), and REQ-835's `LedgerSettingsManage`, which gates `GET /ledger-settings` and `PUT /ledger-settings/:registration`, the per-tenant negative balance switch of a ledger registration (TENANT_ADMIN only, tenant-wide, interactive sign-in; the platform tenant's PLATFORM_ADMIN does not hold it), and T-2003's `OfficialFormTemplatesManage`, which gates the nine company-template routes of the official forms under `/documents/official-form-templates` (TENANT_ADMIN and PLATFORM_ADMIN; not assignable), and T-2041's `PhotosAdd` and `PhotosDelete`, the in-handler write checks of the asset-card photo gallery (TENANT_ADMIN and the platform tenant's PLATFORM_ADMIN; not assignable), and T-2597's `OutboundDestinationsManage`, which gates the three routes of the per-tenant outbound allow-list under `/outbound-destinations` (TENANT_ADMIN and PLATFORM_ADMIN; never a PROCESS_DESIGNER: the person who draws the process is not the person who opens the door), and roles stage 0 S0-5's `TasksReadAll`, read by `GET /tasks`, `GET /tasks/inbox` and `GET /tasks/:id`: a `TasksRead` holder without it sees only tasks addressed to the user, one of its groups or one of its roles (PLATFORM_ADMIN, PROCESS_DESIGNER, PROCESS_OPERATOR, TENANT_ADMIN, TENANT_AUDITOR hold it)).
REQ-446 classified `GET /promotions/platform-events` as tenant scope under `PromotionsRead`
(see the correction note appended to decision 0046); no platform promotion permission exists.
Module (Catalog) permissions are all tenant scope and are not listed in the matrix below. They are
listed from the generated permission matrix, not by hand: `priv/permission_matrix/modules/<id>.golden`
holds every permission of module `<id>`, what each role gets and the kind of a permission declared in
the module's `access.json` (`MIX_ENV=dev mix letflow.permission_matrix --write` writes the files,
`--check` compares all of them; the core permissions are in `priv/permission_matrix/core.golden`).
A new permission of a module needs no edit of this file. The paragraphs below explain rules of some
modules; they are not the list.

Module permissions. Module `procurement` (GH #3162, REQ-544) declares `ProcurementRequestWrite`,
`ProcurementRequestRead`, `ProcurementRequestDecide` (records an approve, reject or return of a
purchase request version) and `ProcurementLineRecord` (REQ-558 / GH #3188: records the officer, supplier and PO or contract reference of a line of an approved request), tenant scope. It declares no `role_grants`, so in this slice only
TENANT_ADMIN and PLATFORM_ADMIN hold them; a requester never decides their own request (the module
refuses it), and giving requesters write access or approvers the decide permission is a later
widening that needs per-tenant grant snapshots. The effective rows are in
`priv/permission_matrix/modules/procurement.golden`. REQ-626 / GH #3503 part A: the four attachment routes of a purchase request use the existing Write (attach, replace) and Read (list, download) permissions and widen nobody.
Module `org` (GH #3613, REQ-665) declares `OrgStructureWrite` (legal companies, sites, org units: create, change, move, retire) and `OrgEmployeesWrite` (positions and employees: create, change, transfer, retire), tenant scope. It declares no `role_grants`, so only
TENANT_ADMIN and PLATFORM_ADMIN hold them; giving either to another role is a later widening that needs per-tenant grant snapshots.
Module `catalog_items` (GH #3610, REQ-668) declares `CatalogLotsWrite` (create, change and retire lots), `CatalogConversionRead` (T-3794, MES U3: the unit conversion read, `GET /convert`) and `CatalogLotQuality` (MES-L1, T-4169/T-4170: set the quality status of a lot, `POST /lots/:id/quality`), tenant scope. It declares no `role_grants`, so only From 0.9.0 (REQ-936 part 4, D-290) `role_grants` gives `CatalogLotQuality` to MES_QA_RELEASER only (a signed `grants_widening` entry); the atom stays ordinary in `access.json`, so the two administrators keep it.
TENANT_ADMIN and PLATFORM_ADMIN hold all three; an installation grants `CatalogLotQuality` to its own QC role by role grant (no code fork).
Module `codes` (GH #3611, REQ-667; GH #3797, REQ-730) declares `CodesWrite` (receive, assign, release, retire and rewrite codes) and `CodesRead` (scan lookup, `POST /resolve`; code labels as PDF, `POST /labels`, GH #4017, REQ-779), tenant scope. TENANT_ADMIN and PLATFORM_ADMIN hold both; STOREKEEPER holds `CodesRead` only (`role_grants` since codes 0.7.0, T-2239, PM decision D-161: the phone scan resolves through it; the storekeeper may therefore also print labels, accepted). `CodesWrite` stays with the administrators. The web screen `admin/codes`, its menu item, the ticks and the label button need `CodesRead` (REQ-780); the write actions on the screen need `CodesWrite`.

Module `stock` (GH #3707, REQ-687) declares `StockInspect` (T-3453, owner D-222 option B: record the inspection of an issued receipt, `POST /inspections`; TENANT_ADMIN and PLATFORM_ADMIN only, the storekeeper does not hold it), `StockPost`, `StockReverse`, `StockRead`, `StockReconcile`, `StockQuickCount` (REQ-854, the quick count) and `StockWorkbookApply` (T-2239, the Excel load of a balances workbook, REQ-885) and `StockApprove` (stock 0.23.0, T-2329, decision 0093 F2: the guard of the stock approve, post and reverse task nodes, which name it as `required_permission`; the storekeeper does not hold it, so a task addressed or reassigned to a storekeeper is still refused), tenant scope. TENANT_ADMIN and PLATFORM_ADMIN hold them all; STOREKEEPER holds all but `StockInspect`, `StockReconcile`, `StockWorkbookApply` and `StockApprove` (D-093, `role_grants` since stock 0.14.0; `StockQuickCount` joined it in stock 0.22.0, T-2239, PM decision D-161, through the signed `grants_widening` exception of decision 0055 D7). `StockWithdraw` (stock 0.25.0, T-3459, owner decision D-224 stage 1) is the permission of `POST /documents/:id/withdraw`: TENANT_ADMIN, PLATFORM_ADMIN and STOREKEEPER hold it (STOREKEEPER through the same signed exception, D-224), and the route serves only the person who started the pending request. From 0.32.0 (REQ-936 part 4, D-290) `role_grants` gives `StockPost` to MES_OPERATOR and `StockRead` to MES_SHIFT_LEAD, MES_QC_ANALYST and MES_QA_RELEASER (signed `grants_widening` entries); the operator therefore holds every stock write `StockPost` guards.
Module `mes_core` (T-1841, MES M1; REQ-926, MES M2; REQ-927, MES M3; REQ-928, MES M4a; REQ-929, MES M4b; REQ-931, MES M6 part 1 and 2; REQ-932, MES M7; REQ-933, MES M8 part 1; REQ-934, MES M8b2; REQ-937, MES M11; T-5505, MES M11b, version 0.21.0) declares `MesRecipeRead` (list and read recipes, their versions and lines) and `MesRecipeManage` (create a recipe, a version and a line, approve a version: `POST /recipes`, `/recipes/:id/versions`, `.../lines`, `.../approve`), `MesWorkOrderRead` (list and read work orders with their batch records) and `MesWorkOrderManage` (create a work order, move its status, record a batch: `POST /work-orders`, `/work-orders/:id/transition`, `/work-orders/:id/batches`) and `MesBatchPost` (complete a batch event posting of the `mes_core` batch event register; the completing principal also needs the `stock` post permission `StockPost`; its routes are `POST /work-orders/:id/consume` and `/produce`; `GET /work-orders/:id/batch-movements` needs `MesWorkOrderRead` or `MesRecipeRead` (REQ-929 AC7), and `StockRead`), `MesQcRead` (read the QC samples of a batch and one sample with its result lines: `GET /batches/:batch_id/samples`, `/samples/:sample_id`) and `MesQcManage` (draw a sample, record a result line and decide a sample: `POST /batches/:batch_id/samples`, `/samples/:sample_id/results`, `/samples/:sample_id/decide`; deciding also needs `CatalogLotQuality`) and `MesTraceRead` (the backward and forward trace of a lot over the stock ledger: `GET /trace/backward/:lot_id`, `/trace/forward/:lot_id`; the caller also needs `StockRead`, a refusal of that read is the uniform 404) and `MesBatchReportRead` (the report of one batch record as one document: `GET /batches/:batch_id/report`, and its print `GET /batches/:batch_id/report/print`), `MesDeviationRead` (read one deviation with its signatures and the deviations of a work order: `GET /deviations/:id`, `GET /work-orders/:id/deviations`) and `MesDeviationManage` (raise a deviation on a work order that is in progress: `POST /work-orders/:id/deviations`; sign a deviation: `POST /deviations/:id/signatures`; close it: `POST /deviations/:id/close`; REQ-935 parts 2 and 3, version 0.17.0) and `MesCertificateRead` (the certificate of quality of one lot: `GET /lots/:lot_id/certificate`, and its print `GET /lots/:lot_id/certificate/print`; held by MES_QA_RELEASER and MES_SHIFT_LEAD; REQ-937, version 0.19.0; the print route T-5505, version 0.21.0), tenant scope, each named in `route_policies`, and granted to the four roles of the plant by `role_grants` since version 0.18.0 (REQ-936 part 5, BP-MES-21, D-290; each pair a signed `grants_widening` entry): MES_OPERATOR, MES_SHIFT_LEAD, MES_QC_ANALYST and MES_QA_RELEASER, shown as operator, shift lead, QC analyst and QA releaser. TENANT_ADMIN and PLATFORM_ADMIN hold all twelve, as before; every other role is refused. The effective rows are in `priv/permission_matrix/modules/mes_core.golden`. The table below gives the `mes_core` permissions role by role; the grants of `StockPost`, `StockRead` and `CatalogLotQuality` are in the role sections above.

| mes_core permission | MES_OPERATOR | MES_SHIFT_LEAD | MES_QC_ANALYST | MES_QA_RELEASER |
|---|---|---|---|---|
| MesRecipeRead | allowed | allowed | refused | refused |
| MesRecipeManage | refused | allowed | refused | refused |
| MesWorkOrderRead | allowed | allowed | refused | allowed |
| MesWorkOrderManage | allowed | allowed | refused | refused |
| MesBatchPost | allowed | refused | refused | refused |
| MesQcRead | refused | allowed | allowed | allowed |
| MesQcManage | refused | refused | allowed | allowed |
| MesTraceRead | refused | allowed | allowed | allowed |
| MesBatchReportRead | refused | allowed | allowed | allowed |
| MesDeviationRead | allowed | allowed | allowed | allowed |
| MesDeviationManage | allowed | allowed | refused | allowed |
| MesCertificateRead | refused | allowed | refused | allowed |


Module `maintenance` (REQ-893, CMMS slice 1 part 1; REQ-894, part 2; REQ-895, part 3; REQ-896, part 4; REQ-897, part 5; M-6, REQ-914, version 0.7.0; M-7 B, REQ-916, version 0.8.0; M-8, REQ-923, version 0.9.0; behind the release flag `:maintenance_enabled`, off by default) declares the five tenant-scope atoms `MaintenanceRequestCreate` (`POST /requests`: report a fault on one asset card, numbered WR; `POST /requests/:id/photos`: add a photo while the request is new, at most 5), `MaintenanceRead` (`GET /orders`, `GET /orders/:id`, `GET /requests`, `GET /requests/:id`, `GET /requests/:id/photos`, the photo `original` and `thumbnail` bytes, `GET /classes`, `GET /classes/:id`, `GET /cards/:card_id/class`, `GET /cards/:card_id/plan` and `GET /settings`), `MaintenanceOrderManage` (`POST /requests/:id/reject`, `POST /orders`, `POST /orders/:id/assign`) and `MaintenancePlanManage` (`POST /classes`, `PUT /classes/:id`, `PUT /cards/:card_id/class`, `PUT /settings`: equipment classes with work-type periods, the card link and the company combine mode absorb or add up; M-8: `POST /meters` sets up a meter of a card) and `MaintenanceMeterReadingEnter` (the narrow atom of M-8: `POST /meters/:id/readings`, a hand-entered reading of a meter; no other atom gives it, a plan or order manager does not enter readings by that right; it is held today only through the two administrator catch-alls, and how a non-admin technician gets it is an open owner decision: a signed grants widening, a per-tenant overlay, or tenant-defined roles), all under `/api/v1/modules/maintenance`. It declares no `role_grants`, so only TENANT_ADMIN and PLATFORM_ADMIN hold them through their catch-alls (decision 0055 D7); every other role is refused 403, and any other grant is a later widening that needs per-tenant grant snapshots. The routes also require an interactive, tenant-wide holder: an API token or an org-scoped grant gets the 404 of an unknown request (an empty list on `GET /requests`). With the flag off every route answers 404. The module also declares its two record types and two document types (WR, WO). A technician is any user holding TASK_WORKER. Work orders (REQ-896): `POST /orders` makes a work order (WO number) for one asset card from a new request (`request_id`) or directly (`asset_card_id`, `description`, `urgency`), with an optional `assignee_user_id`; it starts the pack process `maintenance_work_order` (tasks `maintenance_work` and `maintenance_close`, both routed to the role label TENANT_ADMIN, so an open order sits in the inbox of every TENANT_ADMIN). The status (open, in_work, done, closed, cancelled) is never stored: it is read from the process. Who moves it: open to in_work by `POST /orders` or `POST /orders/:id/assign` (the `task_assigned` mail and bell are sent), or by a TENANT_ADMIN readdressing the task through the core task routes; in_work to done only by the addressed user, who completes `maintenance_work` through the core `POST /tasks/:id/complete` with `work_done` (1 to 2000 characters) and needs no maintenance permission; done to closed by a TENANT_ADMIN completing `maintenance_close`. The assigned user reads the instance of the task and so the six variables (order id and number, the card's inventory number and name, description, urgency), never a cost field. What was done (REQ-897): the work order keeps the done and close record on itself. Completing `maintenance_work` stores `work_done` (the text of the completion), `done_by` (the completer) and `done_at`; completing `maintenance_close` stores `closed_by` and `closed_at`. Both are written by the module's own two write handlers. From version 0.6.0 (D-204, pack process 2.0.0) the handlers are called by two `module_call` steps that follow the two tasks (`maintenance.record_done` reads the saved `work_done` of `maintenance_work`; the context names the completing person), in the transaction of the completion; an open instance of the 1.1.0 shape still finishes through the `module_writes` line of its task; neither posts to a ledger, so the completion needs no maintenance permission and no role grant was added. `GET /orders/:id` and `GET /orders` show the five fields (null until they are set). A closed order is never changed: there is no route that updates or deletes an order (assign on a closed order is 409 `order_not_assignable`), and a correction is a new order.
Module `assets` (GH #3892, REQ-750; GH #3893, REQ-749; REQ-816, asset count K1) declares the nine tenant-scope permissions `AssetsCardWrite` (asset cards: create, change, retire), `AssetsPost`, `AssetsReverse`, `AssetsRead`, `AssetsReconcile`, `AssetsCountOrder`, `AssetsCountRecord`, `AssetsApprove` and `AssetsWithdraw` (`lib/letflow/modules/assets/assets.ex::permissions`). Its manifest has `role_grants: %{}` (`lib/letflow/modules/assets/assets.ex::role_grants`), so it gives no unconditional Catalog grant. TENANT_ADMIN and PLATFORM_ADMIN hold every assets permission through their core catch-alls (`lib/letflow/api/authorization.ex::core_role_allows?`). The only additional grant the code permits is the per-tenant STOREKEEPER overlay of exactly `AssetsRead` and `AssetsPost`: `Authorization.grantable/0` closes that list (`lib/letflow/api/authorization.ex` (`grantable/0`)), and `role_allows?/3` adds only its sanitized value (`lib/letflow/api/authorization.ex` (`role_allows?/3`)).

| Role | AssetsCardWrite | AssetsPost | AssetsReverse | AssetsRead | AssetsReconcile | AssetsCountOrder | AssetsCountRecord | AssetsApprove | AssetsWithdraw |
|---|---|---|---|---|---|---|---|---|---|
| PLATFORM_ADMIN | yes | yes | yes | yes | yes | yes | yes | yes | yes |
| PROCESS_DESIGNER | no | no | no | no | no | no | no | no | no |
| PROCESS_OPERATOR | no | no | no | no | no | no | no | no | no |
| TASK_WORKER | no | no | no | no | no | no | no | no | no |
| AGENT_RUNNER | no | no | no | no | no | no | no | no | no |
| CANDIDATE | no | no | no | no | no | no | no | no | no |
| TENANT_ADMIN | yes | yes | yes | yes | yes | yes | yes | yes | yes |
| TENANT_AUDITOR | no | no | no | no | no | no | no | no | no |
| STOREKEEPER | no | overlay | no | overlay | no | no | no | no | no |

The overlay is per ROLE (T-4555, owner D-276 point 1, 14 Dec 2026): the tenant administrator grants a permission to a role on the groups page (`PUT /tenant/role-grants`, body `{"role": "TASK_WORKER", "permissions": ["HrAccess"]}`), and every user who holds that role gets it. `:HrAccess` (the HR module) is grantable to every tenant-assignable role (TENANT_ADMIN, TENANT_AUDITOR, STOREKEEPER, PROCESS_DESIGNER, PROCESS_OPERATOR, TASK_WORKER) and to no platform role; no built-in role holds it by itself, so the tenant administrator gets no HR access until he grants it to a role he holds himself. The Chief HR Officer list (a parallel list of people, T-4405) is gone. `overlay` means the STOREKEEPER holds that permission only when the tenant's assets setting `storekeeper_grants` lists it; otherwise the cell is `no`. A fresh assets install seeds both overlay permissions (`lib/letflow/api/tenant_grants.ex::default_storekeeper`, called by `lib/letflow/modules/assets/assets.ex::on_install`). An existing tenant without that setting has no overlay (`lib/letflow/api/tenant_grants.ex::stores`) until its TENANT_ADMIN switches it on through `PUT /tenant/role-grants`. This is the delivered D-097 grant, not a pending widening. The table describes permission grants only: the asset-card routes also require an interactive, tenant-wide caller.

`AssetsApprove` (assets 0.31.0, T-2506, following decision 0093 F1/F2) guards the packed post, reverse and approve task nodes as `required_permission`; only TENANT_ADMIN and PLATFORM_ADMIN hold it by default, it is never in the storekeeper overlay, and `GET /modules/assets/approval-access` is its read-only probe (`lib/letflow/modules/assets/router.ex::AssetsApprove`).

`AssetsWithdraw` (assets 0.33.0, T-3663, stage 1 of owner decision D-224) means "may withdraw one's OWN pending posting request" (`POST /modules/assets/documents/:id/withdraw`); only TENANT_ADMIN and PLATFORM_ADMIN hold it, it is never in the storekeeper overlay, and the route refuses everybody who did not start the request, an administrator included.

`AssetsCountRecord` guards the K2 sheet routes (open, typed input, surplus lines, close, sheet marks); the chair or commission member rule is checked inside the call. The count routes are 404 unless the tenant setting `count_enabled` is on (default off). Signing a count (K4) is `AssetsRead` plus the tenant's configured routing role.
Module `locations` (GH #3612, REQ-666) declares `LocationsWrite` (location nodes: create, change, move, retire; links of org units to locations: link, unlink), tenant scope. It declares no `role_grants`, so only
TENANT_ADMIN and PLATFORM_ADMIN hold it; giving it to another role is a later widening that needs per-tenant grant snapshots.
Conditional cells: the 0046 D3 binding condition (source-tenant ownership proven) is met by REQ-446
(`lib/letflow/routers/tenants.ex::authorize_target_tenant`, `lib/letflow/api/tenant_target.ex::authorize_target_tenant`); the TENANT_ADMIN `yes`
cells for PromotionsRead and PromotionsManage stand. The TENANT_AUDITOR `PromotionsRead` cell is `yes`
(0046 D6; the stored-tenant check of Q-1011 / ISS-1029 has merged, see the closure note of 0046).

```
permission                      PLATFORM_ADMIN PROCESS_DESIGNER PROCESS_OPERATOR TASK_WORKER AGENT_RUNNER CANDIDATE TENANT_ADMIN TENANT_AUDITOR STOREKEEPER MES_OPERATOR MES_SHIFT_LEAD MES_QC_ANALYST MES_QA_RELEASER scope
DefinitionsWrite                yes            yes              no               no          no           no        yes          no             no  no  no  no  no  tenant
DefinitionsRead                 yes            yes              yes              yes         no           no        yes          yes            no  no  no  no  no  tenant
InstancesStart                  yes            yes              yes              no          no           no        yes          no             no  no  no  no  no  tenant
InstancesCancel                 yes            no               yes              no          no           no        yes          no             no  no  no  no  no  tenant
InstancesRead                   yes            yes              yes              yes         no           no        yes          yes            no  no  no  no  no  tenant
TasksRead                       yes            yes              yes              yes         no           no        yes          yes            yes  no  no  no  no  tenant
TasksComplete                   yes            no               yes              yes         no           no        yes          no             yes  no  no  no  no  tenant
TasksAssign                     yes            no               yes              no          no           no        yes          no             no  no  no  no  no  tenant
UsersGroupsRolesManage          yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
TokensManage                    yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
AuditRead                       yes            no               yes              no          no           no        yes          yes            no  no  no  no  no  tenant
DlqOperate                      yes            no               yes              no          no           no        yes          no             no  no  no  no  no  tenant
MetricsRead                     yes            no               yes              no          no           no        yes          yes            no  no  no  no  no  tenant
WebhooksManage                  yes            no               yes              no          no           no        yes          no             no  no  no  no  no  tenant
TenantsManage                   yes            no               no               no          no           no        no           no             no  no  no  no  no  platform
RolesManage                     yes            yes              no               no          no           no        yes          no             no  no  no  no  no  tenant
AttachmentsManage               yes            no               yes              no          no           no        yes          no             no  no  no  no  no  tenant
AttachmentsRead                 yes            yes              yes              yes         no           no        yes          yes            no  no  no  no  no  tenant
InstancesAdvanceTimer           yes            no               yes              no          no           no        yes          no             no  no  no  no  no  tenant
EntitiesDefinitionsRead         yes            yes              yes              yes         no           no        yes          yes            yes  no  no  no  no  tenant
EntitiesDefinitionsWrite        yes            yes              no               no          no           no        yes          no             no  no  no  no  no  tenant
EntitiesRecordsWrite            yes            no               yes              no          no           no        yes          no             no  no  no  no  no  tenant
EntitiesQuery                   yes            yes              yes              yes         no           no        yes          yes            yes  no  no  no  no  tenant
EntitiesAggregate               yes            yes              yes              yes         no           no        yes          yes            no  no  no  no  no  tenant
EntitiesRecordsExport           yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
EntitiesRecordsExportUnredacted yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
EntitiesRecordsImport           yes            no               no               no          no           no        yes          no             yes  no  no  no  no  tenant
EntitiesRecordsImportAnyType    yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
TasksWorkInScope                no             no               no               yes         no           no        no           no             no  no  no  no  no  tenant
TenantSecurityManage            no             no               no               no          no           no        yes          no             no  no  no  no  no  tenant
TasksReassignRouted             no             no               no               no          no           no        yes          no             no  no  no  no  no  tenant
TasksReadAll                    yes            yes              yes              no          no           no        yes          yes            no  no  no  no  no  tenant
EntitiesAttachmentsManage       yes            no               yes              no          no           no        yes          no             no  no  no  no  no  tenant
EntitiesAttachmentsRead         yes            yes              yes              yes         no           no        yes          yes            no  no  no  no  no  tenant
PublicReadHandlesIssue          yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
HelpRead                        yes            yes              yes              yes         yes          no        yes          yes            yes  no  no  no  no  tenant
MembershipsRead                 yes            yes              yes              yes         yes          no        yes          yes            yes  no  no  no  no  tenant
ModulesManage                   yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
MyModulesRead                   yes            yes              yes              yes         yes          yes       yes          yes            yes  yes yes yes yes tenant
MyAccessRead                    yes            yes              yes              yes         yes          yes       yes          yes            yes  yes yes yes yes tenant
MyPreferencesSet                yes            yes              yes              yes         yes          yes       yes          yes            yes  yes yes yes yes tenant
EntitiesRestrictionsManage      yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
PromotionsRead                  yes            no               no               no          no           no        yes          yes            no  no  no  no  no  tenant
PromotionsManage                yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
DefinitionsRollback             yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
TenantSettingsManage            yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
PlatformServicesManage          yes            no               no               no          no           no        no           no             no  no  no  no  no  platform
ModuleRolloutsManage            yes            no               no               no          no           no        no           no             no  no  no  no  no  platform
ProblemReportsManage             yes            no               no               no          no           no        no           no             no  no  no  no  no  platform
AttachmentLinksIssue            yes            yes              yes              yes         no           no        yes          no             no  no  no  no  no  tenant
ScriptsWrite                    yes            yes              no               no          no           no        yes          no             no  no  no  no  no  tenant
ScriptsPublish                  yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
DocumentHold                    yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
DocumentsRetentionManage        yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
IntegrationMappingsManage       yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
LabelsManage                    yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
DataExport                      yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
CurrenciesManage                yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
ApprovalRulesManage            no             no               no               no          no           no        yes          no             no  no  no  no  no  tenant
ApprovalRoutesManage            no             no               no               no          no           no        yes          no             no  no  no  no  no  tenant
TimeCodesManage                 no             no               no               no          no           no        yes          no             no  no  no  no  no  tenant
ProcessBindingsManage           no             no               no               no          no           no        yes          no             no  no  no  no  no  tenant
LedgerSettingsManage            no             no               no               no          no           no        yes          no             no  no  no  no  no  tenant
EntitiesViewsManage            yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
NotificationTemplatesManage     yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
NumberSequencesManage           yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
ScheduledJobsManage             yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
DocumentPrintTemplatesManage      yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
OfficialFormTemplatesManage      yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
PhotosAdd                        yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
PhotosDelete                     yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
SolutionOverridesManage          yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
EntitiesExtensionsManage         yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
OutboundDestinationsManage      yes            no               no               no          no           no        yes          no             no  no  no  no  no  tenant
```
