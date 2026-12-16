defmodule Letflow.Api.Authorization do
  @moduledoc """
  PROVENANCE (historical, not current decision authority):
  Role/permission authorization matrix and 403 decision contract — ports
  `src/api/authorization.zig` (281 lines, R-Co). Pure module: no `Plug.Conn`,
  no I/O, never raises on any input. See
  `lib/letflow/design/req069-authorization.md` for the full design.

  ## Nine roles (REQ-448, D-093)

  `role/0` has nine members: `PLATFORM_ADMIN`, `PROCESS_DESIGNER`,
  `PROCESS_OPERATOR`, `TASK_WORKER`, `AGENT_RUNNER`, `CANDIDATE`,
  `TENANT_ADMIN` (REQ-447) and `TENANT_AUDITOR` (REQ-448). `TENANT_ADMIN` is
  allowed a permission iff `permission_scope/1` of it is `:tenant`; never a
  platform-scope permission, never `:Unknown` (see the `TENANT_ADMIN` clause
  of `core_role_allows?/2`). `TENANT_AUDITOR` is read-only: a closed explicit
  list of 13 core atoms plus the role-agnostic `:MyModulesRead` and
  `:MyAccessRead` (15 effective grants, decision 0046 D6). `:PromotionsRead` is granted since ISS-1109 (the
  stored-tenant check of Q-1011 / ISS-1029 has merged), and the link-issue
  route is denied through `:AttachmentLinksIssue`.

  ## Untrusted input: roles are caller-influenced strings, not R-Co's enum

  `Letflow.Plugs.AuthPipeline` populates `conn.assigns[:auth_context][:roles]`
  from `Letflow.Oidc.ClaimMapping.resolve_roles/2`, whose contract is
  `[String.t()]` — an arbitrary list of strings taken from the bearer token's
  own claims. `roles_from_strings/1` converts that untrusted list into the
  closed `role/0` atom set: an unrecognized string is silently dropped (never
  raises, never widens to any role), and an all-unrecognized or empty input
  list both correctly yield `[]`, which `evaluate_access/2` treats identically
  to "the caller holds no role at all." `String.to_existing_atom/1` is
  deliberately NOT used for this conversion — it would let attacker-controlled
  token content reach the atom table, an unbounded-atom-creation vector.

  ## SECURITY (INV-2, INV-5)

  * **INV-2** — every decision `evaluate_access/2` returns is a pure function
    of its two arguments (`AccessContext.t()`, `endpoint_policy_key()`). There
    is no third parameter through which request-derived data (a query string,
    a body field, an `assignee_id` filter) could reach this function, so
    `AllowWithRowFilter`'s row scope can only ever be the `AccessContext`'s own
    `user_id` — never anything a caller supplies elsewhere in the same
    request. This is structural, not merely tested.
  * **INV-5** — this module answers only "is this action allowed," never
    "does this resource exist." A cross-tenant resource lookup must be
    resolved to 404 by REQ-072's request-context/scoping layer BEFORE
    `evaluate_access/2` is ever called with that resource in scope — routing a
    cross-tenant lookup through this module and returning its `Deny403` to the
    caller would let a prober distinguish "exists, not yours" from "never
    existed," which is exactly what INV-5 forbids. Wrong role, right tenant is
    correctly `Deny403`; any resource outside the caller's own tenant is
    REQ-072's 404, never this module's `Deny403`.

  ## Ported-but-currently-unreachable entries

  `AGENT_RUNNER` (role) and `DlqOperate`/`WebhooksManage` (permissions) have no
  S4 route consumer today — runtime agent orchestration, the DLQ, and webhook
  dispatch are all deferred subsystems. Ported anyway so the matrix matches
  R-Co's exactly, and so a later reader doesn't have to rediscover the gap.

  ## `AttachmentsManage`/`AttachmentsRead` (REQ-212) — genuinely new, not pre-ported

  Unlike `DlqOperate`/`WebhooksManage` above (ported ahead of their consuming
  routes, matching R-Co's matrix exactly even before any route consumed them),
  `AttachmentsManage` and `AttachmentsRead` have **no R-Co counterpart at
  all** — `instance_attachments` (REQ-211) is new functionality this
  migration invents, not a ported R-Co subsystem. Added *for*
  `Letflow.Routers.Instances`'s four `/instances/:id/attachments...` routes,
  immediately consumed, never in a "ported but currently unreachable" state.
  Two permissions, not one collapsed permission, is also a deliberate split
  (unlike `DlqOperate`/`WebhooksManage`'s single-permission precedent):
  `AttachmentsManage` gates upload/delete (mutation), `AttachmentsRead` gates
  list/download (read) — REQ-212's own acceptance criteria require the split
  kept, not collapsed. See design
  `lib/letflow/design/req212-instance-attachments-routes.md` §6.

  ## `Entities*` (REQ-309) — added ahead of their consuming router

  `:EntitiesDefinitionsRead`, `:EntitiesDefinitionsWrite`,
  `:EntitiesRecordsWrite` and `:EntitiesQuery` (plus their identically-named
  `endpoint_policy_key/0` values and the ten `endpoint_policy_key/2` clauses for
  `/entities/...`) are added by REQ-309 **before** `Letflow.Routers.Entities`
  exists — REQ-310 creates that router and mounts it. This is a compile-time
  precondition, not an oversight: `Letflow.Api.AuthorizedRouter`'s `authz_*`
  macros take the policy key as a literal and
  `test/letflow/api/authorization_enforcement_test.exs` asserts every declared
  route resolves to a real, non-`:Unknown` key, so a router declaring
  `:EntitiesDefinitionsRead` before that clause exists would fail immediately.
  Same "added ahead of its consuming route" state `:DlqOperate`/
  `:WebhooksManage` above already sat in. There is deliberately **no**
  `:EntitiesRecordsRead` atom — `Letflow.Entities.Records` exposes no read
  function and record reads happen only through `POST /entities/query`, so an
  `:EntitiesRecordsRead` would be dead vocabulary. See
  `lib/letflow/design/req308-entity-http-surface.md` §1 and §3.

  ## `EntitiesRecordsExport`/`EntitiesRecordsExportUnredacted`/`EntitiesRecordsImport` (REQ-318) — added ahead of their consuming routes

  Three more atoms, minted ahead of REQ-319/REQ-320's routes, the same
  "ported/added ahead of its consuming route" state `:DlqOperate`/
  `:WebhooksManage` and REQ-309's four `Entities*` atoms above already sat in
  — see `lib/letflow/design/req314-entity-record-bulk-export-import.md` §5.

  * `:EntitiesRecordsExport` — route-level, gates
    `POST /entities/records/:entity_type/export` (REQ-319). Real
    `endpoint_policy_key/2` clause.
  * `:EntitiesRecordsExportUnredacted` — **deliberately NOT route-level**.
    No `(method, path)` pair resolves to it via `endpoint_policy_key/2` — no
    route exists whose method+path maps to it, since it is checked a SECOND
    time, in-handler, only when an export request body carries
    `unredacted: true` (design §6 INV-2's two-tier mechanism). It still has a
    `required_permission/1` identity clause and a place in `permission()`/
    `endpoint_policy_key()`/`@permissions`, because REQ-319's handler calls
    `evaluate_access/2` against it directly, positionally, exactly as this
    module's own INV-2 moduledoc section above already establishes nothing
    requires the atom passed to `evaluate_access/2` to be one
    `endpoint_policy_key/2` itself resolves.
  * `:EntitiesRecordsImport` — route-level, gates
    `POST /entities/records/:entity_type/import` (REQ-320). Real
    `endpoint_policy_key/2` clause. Deliberately a genuinely separate grant
    from `:EntitiesRecordsWrite` — not a policy-key-only divergence mapped
    back onto it the way `:DefinitionsImport` maps back onto
    `:DefinitionsWrite` above (design §5 states why bulk record import is
    materially riskier than a single `create_record/2` call). GH #2659: with
    the optional request member `upsert_by: "external_ref"` this one grant
    also covers UPDATING existing records by external ref within the type;
    there is no second permission check. That is only free of escalation
    while every role holding Import also holds `:EntitiesRecordsWrite`, which
    `test/letflow/api/gh2659_import_implies_write_test.exs` pins over the
    effective-permission golden.
  * `:EntitiesRecordsImportAnyType` (roles stage 0 S0-1) — **not** route-level.
    `Letflow.Routers.Entities.RecordImport` checks it in-handler: a caller who holds
    `:EntitiesRecordsImport` without it imports only the module-managed type `stock` /
    `stock_opening_line` (decision 0081 D4), and the scope set of every other type is computed
    for this permission, so a tenant-wide grant of a role without it never widens a scoped
    import. Held by TENANT_ADMIN and PLATFORM_ADMIN only.
  * `:TasksWorkInScope` (roles stage 0 S0-2) — **not** route-level. Read in-handler by
    `Letflow.Tasks.f1_allowed?/3`, `Letflow.Api.ScopeGate.scope_set_for_holders/3` and
    `Letflow.Identity.ScopedApprovers`: a scoped caller works on a task only through a grant, covering
    the task's scope node, of a role holding it. Held by TASK_WORKER only. Two explicit `false` clauses
    keep PLATFORM_ADMIN and TENANT_ADMIN out, so a scoped TENANT_ADMIN grant never counts for task work
    (ruling 1 of `docs/design/roles-stage0-security-rulings.md`); stage 2 turns them into exclusions
    from `grants = all` (decision 0088 D9).
  * `:TenantSecurityManage` (roles stage 0 S0-3) — **not** route-level. Read in-handler by
    `Letflow.Api.Scope.require_interactive_tenant_admin/1` (`PUT /tenant/scope-enforcement`,
    `PUT /users/:id/service-principal`), tenant-wide. Held by TENANT_ADMIN only; an explicit `false`
    clause keeps the platform tenant's PLATFORM_ADMIN out (ruling 2 of
    `docs/design/roles-stage0-security-rulings.md`); non-assignable (0088 D4): not in `grantable/0`,
    modules cannot grant core permissions.
  * `:ApprovalRulesManage` (T-1986, four-eyes switch) — route-level on `GET /approval-rules` and
    `PUT /approval-rules/:definition_name/:node_id`, and also read in-handler with
    `Letflow.Api.Scope.require_tenant_wide/2` so a scoped TENANT_ADMIN grant never counts in any
    scope-enforcement mode. Held by TENANT_ADMIN only (derived tenant-scope rule); an explicit `false`
    clause keeps the platform tenant's PLATFORM_ADMIN out; non-assignable: not in `grantable/0`,
    modules cannot grant core permissions.
  * `:ApprovalRoutesManage` (T-4219, BP-PLATFORM-39, D-253) — route-level on `GET /approval-routes` and
    `PUT /approval-routes/:module`, also read in-handler with `Letflow.Api.Scope.require_tenant_wide/2`.
    Held by TENANT_ADMIN only (derived tenant-scope rule); an explicit `false` clause keeps the platform
    tenant's PLATFORM_ADMIN out; non-assignable: not in `grantable/0`.
  * `:TimeCodesManage` (T-4401, HR build slice 5, D-276) — route-level on `GET /time-codes` and
    `PUT|DELETE /time-codes/:kind`, also read in-handler with `Letflow.Api.Scope.require_tenant_wide/2`.
    Held by TENANT_ADMIN only (derived tenant-scope rule); an explicit `false` clause keeps the platform
    tenant's PLATFORM_ADMIN out; non-assignable: not in `grantable/0`.
  * `:HrAccess` (T-4373, HR build slice 1 P-1, D-276 option A; T-4555, owner D-276 point 1,
    14 Dec 2026) — the HR permission for HR data and HR routes. Route-level since T-4374 only on
    `PUT /number-sequences/:key/counter` (the personnel counter edit); the other HR routes follow.
    Tenant scope; held by NO built-in role: explicit `false` clauses keep both TENANT_ADMIN and
    PLATFORM_ADMIN out of their catch-alls (the second carve-out after `:TasksWorkInScope`), so a tenant
    administrator has no HR access by default. He grants it to a ROLE: `grantable/0` lists it under
    EVERY tenant-assignable role, so the per-tenant overlay (`role_allows?/3`,
    `has_permission_in_scope?/4`) can add it to any of them (T-4555: the HR module follows the
    normal model, there is no parallel list of people).
  * `:OfficialFormTemplatesManage` (T-2003, decision 0089 D5) — route-level on the nine routes
    under `/documents/official-form-templates`; TENANT_ADMIN by the derived tenant-scope rule,
    PLATFORM_ADMIN by the catch-all (no false clause, unlike `:ApprovalRulesManage`); not in
    `grantable/0` (the tenant-defined roles of 0088 are not built).
  * `:LedgerSettingsManage` (REQ-835, decision 0090) — route-level on `GET /ledger-settings` and
    `PUT /ledger-settings/:registration`, and also read in-handler with
    `Letflow.Api.Scope.require_tenant_wide/2` (as `:ApprovalRulesManage`). Held by TENANT_ADMIN only
    (derived tenant-scope rule); an explicit `false` clause keeps the platform tenant's PLATFORM_ADMIN
    out; non-assignable: not in `grantable/0`, modules cannot grant core permissions.
  * `:PhotosAdd` and `:PhotosDelete` (T-2041, photos P2) — **not** route-level. Read in-handler by
    `Letflow.Modules.Assets.CardPhotos`; the gallery routes themselves are keyed `AssetsRead`.
    Tenant scope; TENANT_ADMIN by the derived rule and the platform tenant's PLATFORM_ADMIN by the
    catch-all. Non-assignable: not in `grantable/0`; other owner kinds reuse the atoms in P4.
  * `:TasksReassignRouted` (roles stage 0 S0-4) — **not** route-level. Read in-handler by
    `Letflow.Tasks.authorize_reassign/3` (`POST /tasks/:id/reassign` of a ROLE- or GROUP-routed task).
    Held by TENANT_ADMIN only; an explicit `false` clause keeps the platform tenant's PLATFORM_ADMIN
    out (ruling 2); non-assignable (0088 D4): not in `grantable/0`, modules cannot grant core
    permissions.
  * `:TasksReadAll` (roles stage 0 S0-5) — **not** route-level. Read by `evaluate_access/2` for
    `:TasksList` and by `Letflow.Routers.Tasks` for the inbox and by-id reads, through
    `reads_all_tasks?/2`: a `:TasksRead` holder without it sees only tasks addressed to the user, one
    of its groups or one of its roles. Held by PLATFORM_ADMIN and TENANT_ADMIN (catch-alls),
    PROCESS_DESIGNER, PROCESS_OPERATOR and TENANT_AUDITOR; non-assignable (0088 D4): not in
    `grantable/0`, modules cannot grant core permissions.

  Per design §5, this requirement deliberately adds **no** new
  `role_allows?/2` clause for `PROCESS_DESIGNER`, `PROCESS_OPERATOR`, or
  `TASK_WORKER` against any of the three — only `PLATFORM_ADMIN`'s existing
  catch-all grants them today. A future REVIEWER-led role-matrix pass decides
  wider role assignment once REQ-319/REQ-320 ship; `:EntitiesRecordsExportUnredacted`
  in particular is flagged (design §5) as reserved for a break-glass/
  platform-administrative role, never bundled into an ordinary tenant role's
  default grant set.

  ## `EntitiesAttachmentsManage`/`EntitiesAttachmentsRead` (REQ-317) — genuinely new, not pre-ported

  Added *for* `Letflow.Routers.Entities`'s four
  `/entities/records/:entity_type/:record_id/attachments...` routes, per
  design `lib/letflow/design/req313-entity-record-attachments.md` §3/§4. Two
  NEW atoms, not a reuse of `:AttachmentsManage`/`:AttachmentsRead` (those
  gate `Letflow.Repository.Attachments`' instance_id-scoped table only) nor
  of `:EntitiesRecordsWrite` (that gates the record's own `field_values`
  payload, a different capability). Create/delete (mutation) map to
  `:EntitiesAttachmentsManage`; list/get-content (read) map to
  `:EntitiesAttachmentsRead`, matching REQ-212's own manage/read split. See
  design §7 (OQ-2) for the role matrix.

  ## `ExamSession*` (REQ-335) — genuinely new, not pre-ported, and CANDIDATE-reachable

  Five new atoms for `Letflow.Modules.Exam.Router`'s five routes
  (`:ExamSessionStart`, `:ExamSessionRead`, `:ExamSessionSave`,
  `:ExamSessionSubmit`, `:ExamSessionReportEvent`), each with a real
  `endpoint_policy_key/2` clause and an identity `required_permission/1`
  clause, the same shape as `Entities*` above.

  `CANDIDATE` (added by ISS-0646, see decision 0013's addendum) is a new,
  dedicated role holding exactly these five permissions and nothing else;
  `TASK_WORKER` no longer holds them. A candidate sitting an exam is an
  ordinary authenticated tenant user reaching their OWN session (every
  delegate call is additionally ownership-checked inside
  `Letflow.Modules.Exam.Session`/`Letflow.Modules.Exam.AntiCheat` themselves, ownership never
  being a function of role). `:PROCESS_DESIGNER`/`:PROCESS_OPERATOR`
  continue to not hold them, for the same reason as before — sitting an exam
  is not part of either role's existing grant shape; `PLATFORM_ADMIN`'s
  catch-all still covers an operator who also needs to probe a session.

  ## `PublicReadHandlesIssue` (REQ-352) — genuinely new, not pre-ported

  One new atom for `Letflow.Routers.PublicReadHandles`'s single
  `POST /public-read-handles` route (design
  `lib/letflow/design/req352-unauthenticated-read-platform.md` §13.1). Names
  the generic registry table (`public_read_handles`) and the one write
  operation it exposes (`issue`) — no vertical named, per that design's own
  vocabulary rule (§14/§15). Minted here, in the same diff as the route
  consuming it, since decision 0028's standing prohibition already places
  the writer this permission gates on this requirement's side of the
  read/write split. **Deliberately no `role_allows?/2` clause added for it
  against any non-`PLATFORM_ADMIN` role** — only `PLATFORM_ADMIN`'s existing
  catch-all grants it today; which role(s) beyond that hold it is left to
  the requirement that authors the first concrete issue path consuming this
  permission (REQ-355, per the design's §13.1).

  ## `HelpRead` (REQ-366 §1) — genuinely new, CANDIDATE deliberately excluded

  One new atom for `Letflow.Routers.Help`'s single `GET /help/resolved`
  route (design `lib/letflow/design/req366-help-display-panel.md` §1.3).
  Real `endpoint_policy_key/2` clause and identity `required_permission/1`
  clause, same shape as `Entities*`/`ExamSession*` above.

  Design §1.3 states this permission is "granted to all six roles...
  unconditionally on any recognized role" and flags that as its own **OQ-2**,
  explicitly inviting REVIEWER to judge a narrower grant instead. This
  module implements a **deliberate, flagged deviation** from that literal
  instruction: `role_allows?/2` grants `:HelpRead` to `PLATFORM_ADMIN`,
  `PROCESS_DESIGNER`, `PROCESS_OPERATOR`, `TASK_WORKER`, and `AGENT_RUNNER`
  (and, since REQ-447/REQ-448, `TENANT_ADMIN` and `TENANT_AUDITOR`),
  but **not** `CANDIDATE`. Reason: `test/letflow/api/authorization_test.exs`'s
  ISS-0646 closed-set invariant test ("CANDIDATE must hold exactly its six
  ExamSession*/ExamCertificateIssue permissions and nothing else",
  decision 0013's addendum) already settled that `CANDIDATE`'s permission
  set is closed — silently widening it here would be exactly the "don't
  silently re-decide what a decision record already settled" case this
  project's core directives forbid. Flagged for SECURITY-REVIEWER/REVIEWER
  (this run's own next two gates) to make the actual call between keeping
  `CANDIDATE` excluded (this implementation) and widening ISS-0646's closed
  set for `:HelpRead` specifically (design §1.3's literal instruction). See
  `Letflow.Routers.Help`'s own moduledoc for the same note.

  ## `MembershipsRead` (REQ-384 Part A) — genuinely new, CANDIDATE excluded for the same reason as `HelpRead`

  One new atom for `Letflow.Routers.Identity`'s `GET /me/memberships` route
  (design `lib/letflow/design/req384-tenant-switcher-cache-isolation.md`
  §2.2). Real `endpoint_policy_key/2` clause and identity
  `required_permission/1` clause, same shape as `HelpRead`/`Entities*` above.

  Design §2.2 states this is "any authenticated user, no extra role gate —
  a user reading their own membership list is not a privileged operation."
  This module implements that as widely as `HelpRead`'s own precedent
  allows: `role_allows?/2` grants `:MembershipsRead` to `PLATFORM_ADMIN`,
  `PROCESS_DESIGNER`, `PROCESS_OPERATOR`, `TASK_WORKER`, and `AGENT_RUNNER`,
  but **not** `CANDIDATE` — for the identical reason `HelpRead` excludes it
  (see that section above): `test/letflow/api/authorization_test.exs`'s
  ISS-0646 closed-set invariant ("CANDIDATE must hold exactly its six
  ExamSession*/ExamCertificateIssue permissions and nothing else") already
  settled `CANDIDATE`'s permission set as closed, so widening it here would
  silently re-decide that closed-set invariant rather than route it through
  REVIEWER/SECURITY-REVIEWER, which is exactly the deviation `HelpRead`
  already flags and defers to those two gates. A candidate account
  switching tenants was not named by any of REQ-384's acceptance criteria
  either. Flagged the same way as `HelpRead`'s section above, not silently
  narrowed.

  ## `:ModulesManage` (REQ-401) — same non-pattern as `:TenantsManage`

  One new core permission, added by REQ-401 to implement
  `docs/migration/decisions/0039-platform-module-solution-layering.md` D5.
  It gates module install (REQ-403, now wired — see `endpoint_policy_key/2`'s
  `"POST", "/tenant/modules"` clause and `required_permission/1`'s
  `:ModulesManage` identity clause below), solution install (REQ-415), and
  module-settings writes (REQ-414) — the latter two do not exist yet.
  Granted only via `PLATFORM_ADMIN`'s existing unconditional `true` clause —
  there is no explicit `role_allows?(some_role, :ModulesManage)` clause
  anywhere, exactly the way `:TenantsManage` is granted (its own total
  absence from every other role's clause, not a positive grant to imitate).

  ## `:MyModulesRead` (REQ-403) — role-agnostic, granted to every role including CANDIDATE

  One new core permission for `Letflow.Routers.Me`'s `GET /me/modules`
  route (design `lib/letflow/design/req403-module-install-route.md` §5.2,
  decided by ORCH 2026-09-24). Unlike `:MembershipsRead`/`:HelpRead` above,
  this permission is deliberately granted to **every** role, including
  `CANDIDATE` — it grows CANDIDATE's ISS-0646 closed permission set by
  exactly this one atom rather than leaving CANDIDATE excluded the way
  `:MembershipsRead` does. The grant is a single new **public**
  `role_allows?/2` clause — wildcard first argument, literal
  `:MyModulesRead` second argument, unconditional `true` body (see the real
  clause itself, below, for the exact text; not reproduced verbatim here so
  this doc paragraph itself does not count as a second grep hit for AC6's
  contract) — placed as the very first `def role_allows?/2` clause in this
  module —
  above the existing generic `role, permission` clause — so it short-
  circuits before `core_role_allows?/2`'s five per-role `defp` clauses (and
  before the Catalog `role_grants/1` fallback) are ever consulted for this
  one permission. No per-role list in `core_role_allows?/2` gains
  `:MyModulesRead` — this is intentional, not an oversight (AC6's grep
  contract checks exactly this).

  ## `:MyAccessRead` (REQ-449) — role-agnostic, granted to every role including CANDIDATE

  One new core permission for `Letflow.Routers.Me`'s `GET /me/access`
  route (the caller's own effective roles and permissions). Granted exactly
  the way `:MyModulesRead` above is: a public wildcard-role `role_allows?/2`
  clause with an unconditional `true` body, placed second (right after the
  `:MyModulesRead` one, which must stay first for REQ-403 AC6's grep
  contract), plus the matching `role_allows_without_module_grants?/2` clause.
  No per-role list in `core_role_allows?/2` names it. `evaluate_access/2` also
  allows the key unconditionally (like `:MetricsRead`), so a caller whose
  effective role list is empty (no groups, or only a dropped `PLATFORM_ADMIN`)
  still gets its own, empty, answer instead of a 403.

  ## `:MyPreferencesSet` (T-1389) — role-agnostic, granted to every role including CANDIDATE

  The write of `PUT /me/preferences` (the caller's own display settings, rows keyed by the
  authenticated user id). Granted like `:MyAccessRead`. The name deliberately does not end in
  `Write`/`Manage`: a TENANT_AUDITOR may set its own layout, and the auditor test that refuses
  every write-class permission does not apply. The read of the same path reuses `:MyAccessRead`.

  ## Catalog-sourced permissions and role grants (REQ-401, D4)

  `permissions/0` and `role_allows?/2` are both widened by REQ-401 to also
  recognize permissions declared by `Letflow.Modules.Catalog`'s registered
  modules (REQ-400) — atoms typed `atom()` at that boundary, never members
  of this module's own closed `permission()` union. `core_permissions/0`
  keeps returning the closed, core-only list `permissions/0` itself used to
  return before this requirement. See `core_permissions/0`, `permissions/0`,
  and the public `role_allows?/2` (which delegates to the renamed private
  `core_role_allows?/2`) below for the mechanics.
  """

  @type role ::
          :PLATFORM_ADMIN
          | :PROCESS_DESIGNER
          | :PROCESS_OPERATOR
          | :TASK_WORKER
          | :AGENT_RUNNER
          | :CANDIDATE
          | :TENANT_ADMIN
          | :TENANT_AUDITOR
          | :STOREKEEPER

  @type permission ::
          :DefinitionsWrite
          | :DefinitionsRead
          | :InstancesStart
          | :InstancesCancel
          | :InstancesRead
          | :TasksRead
          | :TasksComplete
          | :TasksAssign
          | :UsersGroupsRolesManage
          | :TokensManage
          | :AuditRead
          | :DlqOperate
          | :MetricsRead
          | :WebhooksManage
          | :TenantsManage
          | :RolesManage
          | :AttachmentsManage
          | :AttachmentsRead
          | :InstancesAdvanceTimer
          | :EntitiesDefinitionsRead
          | :EntitiesDefinitionsWrite
          | :EntitiesRecordsWrite
          | :EntitiesQuery
          | :EntitiesAggregate
          | :EntitiesRecordsExport
          | :EntitiesRecordsExportUnredacted
          | :EntitiesRecordsImport
          | :EntitiesAttachmentsManage
          | :EntitiesAttachmentsRead
          | :EntitiesRestrictionsManage
          | :PublicReadHandlesIssue
          | :HelpRead
          | :MembershipsRead
          | :ModulesManage
          | :MyModulesRead
          | :MyAccessRead
          | :MyPreferencesSet
          | :PlatformServicesManage
          | :ModuleRolloutsManage
          | :ProblemReportsManage
          | :TenantSettingsManage
          | :PromotionsRead
          | :PromotionsManage
          | :DefinitionsRollback
          | :AttachmentLinksIssue
          | :ScriptsWrite
          | :ScriptsPublish
          | :DocumentHold
          | :DocumentsRetentionManage
          | :LabelsManage
          | :NotificationTemplatesManage
          | :NumberSequencesManage
          | :ScheduledJobsManage
          | :DocumentPrintTemplatesManage
          | :SolutionOverridesManage
          | :EntitiesExtensionsManage
          | :IntegrationMappingsManage
          | :EntitiesViewsManage
          | :EntitiesRecordsImportAnyType
          | :TasksWorkInScope
          | :TenantSecurityManage
          | :TasksReassignRouted
          | :TasksReadAll
          | :CurrenciesManage
          | :DataExport
          | :ApprovalRulesManage
          | :OfficialFormTemplatesManage
          | :LedgerSettingsManage
          | :PhotosAdd
          | :PhotosDelete
          | :OutboundDestinationsManage
          | :ApprovalRoutesManage
          | :HrAccess
          | :TimeCodesManage

  @type access_decision_kind :: :Allow | :Deny403 | :AllowWithRowFilter

  @type endpoint_policy_key ::
          :DefinitionsCreate
          | :DefinitionsUpdate
          | :DefinitionsPatch
          | :DefinitionsActivate
          | :DefinitionsDeprecate
          | :DefinitionsArchive
          | :DefinitionsDelete
          | :DefinitionsImport
          | :DefinitionsRead
          | :InstancesStart
          | :InstancesCancel
          | :InstancesRead
          | :TasksList
          | :TasksGetById
          | :TasksComplete
          | :TasksAssign
          | :TasksReassign
          | :UsersManage
          | :GroupsManage
          | :TokensManage
          | :AuditRead
          | :DlqReadRetryDiscard
          | :MetricsRead
          | :WebhookSubscriptionsManage
          | :ServicesRead
          | :AdminServicesManage
          | :AdminServicesRead
          | :TenantsManage
          | :RolesManage
          | :RolesRebind
          | :AttachmentsManage
          | :AttachmentsRead
          | :InstancesAdvanceTimer
          | :EntitiesDefinitionsRead
          | :EntitiesDefinitionsWrite
          | :EntitiesRecordsWrite
          | :EntitiesQuery
          | :EntitiesAggregate
          | :EntitiesRecordsExport
          | :EntitiesRecordsExportUnredacted
          | :EntitiesRecordsImport
          | :EntitiesAttachmentsManage
          | :EntitiesAttachmentsRead
          | :EntitiesRestrictionsManage
          | :PublicReadHandlesIssue
          | :HelpRead
          | :MembershipsRead
          | :ModulesManage
          | :MyModulesRead
          | :MyAccessRead
          | :MyPreferencesSet
          | :ScopeNodePathsConsistencyRead
          | :ScopeEnforcementRead
          | :ScopeEnforcementManage
          | :ScopeGrantsIntegrityRead
          | :ScopeEnforcementTokensRead
          | :RoleScopeGrantsRead
          | :RoleScopeGrantsManage
          | :RoleGrantsRead
          | :RoleGrantsManage
          | :ServicePrincipalManage
          | :TenantSettingsManage
          | :PromotionsRead
          | :PromotionsManage
          | :DefinitionsRollback
          | :AttachmentLinksIssue
          | :ScriptsWrite
          | :ScriptsPublish
          | :DocumentHold
          | :DocumentsRetentionManage
          | :LabelsManage
          | :NotificationTemplatesManage
          | :NumberSequencesManage
          | :ScheduledJobsManage
          | :DocumentPrintTemplatesManage
          | :OfficialFormTemplatesManage
          | :LedgerSettingsManage
          | :PhotosAdd
          | :PhotosDelete
          | :SolutionOverridesManage
          | :EntitiesExtensionsManage
          | :IntegrationMappingsManage
          | :EntitiesViewsManage
          | :ScriptRulesList
          | :ScriptRulesRead
          | :ScriptRulesAuditRead
          | :ScriptPolicyRead
          | :ScriptPolicyManage
          | :ScriptRulesConfirm
          | :EntityTypeHooksList
          | :EntityTypeHooksManage
          | :EntityTypeHooksDryRun
          | :RecordTriggerBindingsList
          | :RecordTriggerBindingsManage
          | :UnmatchedPlatformPath
          | :UnmatchedRoute
          | :Unknown

  @type task_row_scope :: :all | {:own_user_and_groups, String.t()}

  @roles [
    :PLATFORM_ADMIN,
    :PROCESS_DESIGNER,
    :PROCESS_OPERATOR,
    :TASK_WORKER,
    :AGENT_RUNNER,
    :CANDIDATE,
    :TENANT_ADMIN,
    :TENANT_AUDITOR,
    :STOREKEEPER
  ]

  @permissions [
    :DefinitionsWrite,
    :DefinitionsRead,
    :InstancesStart,
    :InstancesCancel,
    :InstancesRead,
    :TasksRead,
    :TasksComplete,
    :TasksAssign,
    :UsersGroupsRolesManage,
    :TokensManage,
    :AuditRead,
    :DlqOperate,
    :MetricsRead,
    :WebhooksManage,
    :TenantsManage,
    :RolesManage,
    :AttachmentsManage,
    :AttachmentsRead,
    :InstancesAdvanceTimer,
    :EntitiesDefinitionsRead,
    :EntitiesDefinitionsWrite,
    :EntitiesRecordsWrite,
    :EntitiesQuery,
    :EntitiesAggregate,
    :EntitiesRecordsExport,
    :EntitiesRecordsExportUnredacted,
    :EntitiesRecordsImport,
    :EntitiesAttachmentsManage,
    :EntitiesAttachmentsRead,
    :PublicReadHandlesIssue,
    :HelpRead,
    :MembershipsRead,
    :ModulesManage,
    :MyModulesRead,
    :MyAccessRead,
    :MyPreferencesSet,
    :EntitiesRestrictionsManage,
    # ISS-0993 (design iss0993-platform-scope-separation.md section 5)
    :PlatformServicesManage,
    # RU-S6 (T-1594, decision 0055): the platform fleet driver. PLATFORM scope.
    :ModuleRolloutsManage,
    # T-1949: owner inbox, PLATFORM scope.
    :ProblemReportsManage,
    :TenantSettingsManage,
    :PromotionsRead,
    :PromotionsManage,
    :DefinitionsRollback,
    # REQ-448 (design req448-tenant-auditor-role.md section 2.6, item L1)
    :AttachmentLinksIssue,
    # GH 2534 PR 7b-1 (decision 0053 D6): tenant-script registry. Both tenant scope.
    :ScriptsWrite,
    :ScriptsPublish,
    # REQ-536 (decision 0063 S7, S8): document legal hold and retention policy. Both tenant scope.
    :DocumentHold,
    :DocumentsRetentionManage,
    # REQ-551 (GH #3180): tenant label overrides write. Tenant scope; TENANT_ADMIN through the derived rule.
    :LabelsManage,
    # REQ-565 (GH #3201): tenant integration mappings. Tenant scope.
    :IntegrationMappingsManage,
    # REQ-555 (decision 0066 D4): create, update and delete of saved list views. Tenant scope.
    :EntitiesViewsManage,
    # REQ-563 (GH #3199): tenant notification templates. Tenant scope; TENANT_ADMIN through the derived rule.
    :NotificationTemplatesManage,
    # REQ-575 (GH #3263): tenant number sequence definitions. Tenant scope; TENANT_ADMIN through the derived rule.
    :NumberSequencesManage,
    # REQ-561 (GH #3194): tenant scheduled jobs. Tenant scope; TENANT_ADMIN through the derived rule.
    :ScheduledJobsManage,
    # REQ-579 (GH #3289): tenant print-template overrides. Tenant scope; TENANT_ADMIN through the derived rule.
    :DocumentPrintTemplatesManage,
    # REQ-596 (GH #3353): tenant solution-pack overrides. Tenant scope; TENANT_ADMIN through the derived rule.
    :SolutionOverridesManage,
    # REQ-609 (GH #3417): tenant x_ extension layer. Tenant scope; TENANT_ADMIN through the derived rule.
    :EntitiesExtensionsManage,
    # Roles stage 0 S0-1 (decision 0088, docs/design/roles-stage0-slices.md): import of any entity type. Tenant scope; TENANT_ADMIN through the derived rule.
    :EntitiesRecordsImportAnyType,
    # Roles stage 0 S0-2 (decision 0088, docs/design/roles-stage0-slices.md): scoped task work (F1). Tenant scope; TASK_WORKER only (explicit false clauses for PLATFORM_ADMIN and TENANT_ADMIN).
    :TasksWorkInScope,
    # Roles stage 0 S0-3 (decision 0088, docs/design/roles-stage0-slices.md): the two admin-only switches. Tenant scope; TENANT_ADMIN only (explicit false clause for PLATFORM_ADMIN, ruling 2).
    :TenantSecurityManage,
    # Roles stage 0 S0-4 (decision 0088, docs/design/roles-stage0-slices.md): take a routed task away. Tenant scope; TENANT_ADMIN only (explicit false clause for PLATFORM_ADMIN, ruling 2).
    :TasksReassignRouted,
    # Roles stage 0 S0-5 (decision 0088, docs/design/storekeeper-task-visibility-ruling.md): read every task of the tenant. Tenant scope; PLATFORM_ADMIN, TENANT_ADMIN (catch-alls), PROCESS_DESIGNER, PROCESS_OPERATOR, TENANT_AUDITOR.
    :TasksReadAll,
    # Currency directory C2 (REQ-824, GH #4393, D-134): switch a currency on or off, make it the tenant currency. Tenant scope; PLATFORM_ADMIN and TENANT_ADMIN through the derived rule, no role grants.
    :CurrenciesManage,
    # T-1955 data export: tenant scope, admin catch-alls; dataset read authority is checked separately.
    :DataExport,
    # T-1986 four-eyes switch (docs/design/four-eyes-switch.md, D-144): switch the four-eyes rule of a process step on or off. Tenant scope; TENANT_ADMIN only (explicit false clause for PLATFORM_ADMIN, ruling 2); non-assignable.
    :ApprovalRulesManage,
    # T-2003 official-form templates S4b (decision 0089 D5): tenant scope; TENANT_ADMIN and PLATFORM_ADMIN through the derived rule and the catch-all; non-assignable.
    :OfficialFormTemplatesManage,
    # REQ-835 (decision 0090 section 5.3): switch negative balances per registration. Tenant scope; TENANT_ADMIN only (explicit false clause for PLATFORM_ADMIN); non-assignable.
    :LedgerSettingsManage,
    # T-2041 photos P2 (docs/design/photos.md 5.5): tenant scope; TENANT_ADMIN and PLATFORM_ADMIN by the derived rule and the catch-all; read in-handler by Letflow.Modules.Assets.CardPhotos; non-assignable.
    :PhotosAdd,
    :PhotosDelete,
    # T-2597 (pilot gap G14): the per-tenant outbound allow-list (the channels a tenant may
    # use to reach outside itself and the destinations it may reach). Tenant scope; TENANT_ADMIN
    # and PLATFORM_ADMIN through the derived rule and the catch-all; NOT a PROCESS_DESIGNER
    # permission (decision record G2 (c): the person who draws the process is not the person
    # who opens the door).
    :OutboundDestinationsManage,
    # T-4219 approval route (BP-PLATFORM-39, D-253): set who and how many approve per module. Tenant scope; TENANT_ADMIN only (explicit false clause for PLATFORM_ADMIN); non-assignable.
    :ApprovalRoutesManage,
    # T-4373 (HR build slice 1, P-1, D-276 option A): the Chief HR Officer permission. Tenant scope; held by no built-in role (explicit false clauses for TENANT_ADMIN and PLATFORM_ADMIN); the tenant administrator may grant it through the overlay (`grantable/0`).
    :HrAccess,
    # HR build slice 5 B2 (T-4401, D-276): the tenant's time-code table. Tenant scope; TENANT_ADMIN only (explicit false clause for PLATFORM_ADMIN); non-assignable.
    :TimeCodesManage
  ]

  # ISS-0993 section 5: every core permission has exactly one scope. A test
  # asserts this map's key set equals core_permissions/0, so a new core
  # permission without a scope fails the suite. :MetricsRead is TENANT scope
  # (OQ-13, ratified: /health and /metrics routes are global-public and stay
  # outside the pin; only the permission atom is classified).
  @platform_permissions [
    :TenantsManage,
    :PlatformServicesManage,
    :ModuleRolloutsManage,
    :ProblemReportsManage
  ]

  @permission_scope Map.new(
                      @permissions,
                      fn permission ->
                        {permission,
                         if(permission in @platform_permissions, do: :platform, else: :tenant)}
                      end
                    )

  @doc "All nine `Role` values, R-Co's exact names plus ISS-0646's `CANDIDATE`, REQ-447's `TENANT_ADMIN` (every tenant-scope permission except `TasksWorkInScope`, never a platform-scope one) and REQ-448's read-only `TENANT_AUDITOR` and D-093's `STOREKEEPER` (decision 0081). See `roles_from_strings/1` for untrusted-input conversion."
  @spec roles() :: [role()]
  def roles, do: @roles

  @doc """
  All seventy-four core `Permission` values — R-Co's fourteen, plus REQ-075's
  `:TenantsManage`, plus REQ-076's `:RolesManage`, plus REQ-212's
  `:AttachmentsManage`/`:AttachmentsRead`, plus ISS-0389's
  `:InstancesAdvanceTimer`, plus REQ-309's four entity-subsystem permissions
  (`:EntitiesDefinitionsRead`, `:EntitiesDefinitionsWrite`,
  `:EntitiesRecordsWrite`, `:EntitiesQuery`), plus REQ-315's
  `:EntitiesAggregate`, plus REQ-318's three entity-record export/import
  permissions (`:EntitiesRecordsExport`, `:EntitiesRecordsExportUnredacted`,
  `:EntitiesRecordsImport`), plus REQ-317's `:EntitiesAttachmentsManage`/
  `:EntitiesAttachmentsRead`, plus REQ-352's `:PublicReadHandlesIssue`, plus
  REQ-366's `:HelpRead`, plus REQ-384's `:MembershipsRead`, plus REQ-401's
  `:ModulesManage`, plus REQ-403's `:MyModulesRead`, plus REQ-449's `:MyAccessRead`, plus ISS-0935's
  `:EntitiesRestrictionsManage` (the new `POST /entities/restrictions/import`
  bulk write path for `entity_field_restrictions`/`user_entity_grants`/
  `entity_type_restrictions`/`user_entity_type_grants` — a distinct
  permission from `:EntitiesDefinitionsWrite`, per
  `lib/letflow/design/iss0935-vortex-entity-seed.md` §1.3's own
  justification for not reusing it), plus ISS-0993's `:PlatformServicesManage`,
  `:TenantSettingsManage`, `:PromotionsRead`, `:PromotionsManage` and
  `:DefinitionsRollback`, plus REQ-448's `:AttachmentLinksIssue` (the
  `POST .../attachments/:attachment_id/link` route, split from
  `:AttachmentsRead` so the read-only `TENANT_AUDITOR` can be denied it), plus GH 2534's
  `:ScriptsWrite` (PROCESS_DESIGNER, TENANT_ADMIN) and `:ScriptsPublish` (TENANT_ADMIN), the
  tenant-script registry permissions of decision 0053 D6, plus REQ-536's `:DocumentHold` and
  `:DocumentsRetentionManage` (decision 0063 S7, S8; TENANT_ADMIN through the derived rule), plus
  REQ-551's `:LabelsManage` (tenant label overrides), REQ-565's `:IntegrationMappingsManage` (the tenant
  integration-mapping routes), REQ-555's `:EntitiesViewsManage` (decision 0066 D4; saved list views),
  REQ-563's `:NotificationTemplatesManage` (tenant notification templates), REQ-575's
  `:NumberSequencesManage` (tenant number sequence definitions) and
  REQ-561's
  `:ScheduledJobsManage` (the tenant scheduled-job routes under `/scheduled-jobs`) and
  REQ-579's `:DocumentPrintTemplatesManage` (tenant print-template overrides under
  `/documents/print-overrides`) and REQ-596's `:SolutionOverridesManage` (tenant solution-pack
  overrides under `/solution-packs/:pack_id/overrides`), each TENANT_ADMIN through the derived rule,
  plus T-1949's platform-scope `:ProblemReportsManage` (owner inbox),
  plus RU-S6's platform-scope `:ModuleRolloutsManage` (the fleet driver, PLATFORM_ADMIN only), plus
  roles stage 0 S0-1's `:EntitiesRecordsImportAnyType` (import of any entity type; TENANT_ADMIN through the
  derived rule; STOREKEEPER does not hold it), plus roles stage 0 S0-2's `:TasksWorkInScope` (scoped task
  work, TASK_WORKER only: the first exception to both admin catch-alls, security ruling 1 of
  `docs/design/roles-stage0-security-rulings.md`), plus roles stage 0 S0-3's `:TenantSecurityManage`
  (the two admin-only switches, TENANT_ADMIN through the derived rule; explicit false clause for
  PLATFORM_ADMIN, ruling 2), plus roles stage 0 S0-4's `:TasksReassignRouted` (taking a routed task
  away, TENANT_ADMIN through the derived rule; explicit false clause for PLATFORM_ADMIN, ruling 2), plus roles stage 0 S0-5's `:TasksReadAll`
  (read every task of the tenant; the five roles that saw all tasks before), plus REQ-824's `:CurrenciesManage`
  (the tenant currency switches under `/currencies`, TENANT_ADMIN through the derived rule).
  Plus T-1955's `:DataExport`, gating discovery and download under `/data-export`, plus T-1986's
  `:ApprovalRulesManage` (the four-eyes switch under `/approval-rules`, TENANT_ADMIN only),
  plus T-2003's `:OfficialFormTemplatesManage` (company templates of the official forms under
  `/documents/official-form-templates`), plus REQ-835's `:LedgerSettingsManage` (the negative balance
  switch under `/ledger-settings`, TENANT_ADMIN only), plus T-2041's `:PhotosAdd` and `:PhotosDelete`
  (card photo gallery writes, read in-handler by `Letflow.Modules.Assets.CardPhotos`), plus
  T-2597's `:OutboundDestinationsManage` (the per-tenant outbound allow-list under
  `/outbound-destinations`; TENANT_ADMIN and PLATFORM_ADMIN, never a PROCESS_DESIGNER), plus
  T-4373's `:HrAccess` (the HR permission, held by no built-in role, grantable to every
  tenant-assignable role through the overlay since T-4555), plus T-4401's `:TimeCodesManage` (the tenant's time-code table
  under `/time-codes`, TENANT_ADMIN only).
  Each has exactly one scope, see `permission_scope/1`.

  The stated core count is asserted against `length(core_permissions())` by
  `test/letflow/api/authorization_test.exs` (REQ-309 AC1), computed rather than
  hardcoded, so it cannot go stale again the way "eighteen" did (the list held
  nineteen entries before REQ-309).
  """
  @spec core_permissions() :: [permission()]
  def core_permissions, do: @permissions

  @doc """
  Every permission the platform recognizes: the core
  `Permission` values above (`core_permissions/0`), followed by every
  registered module's own declared permissions
  (`Letflow.Modules.Catalog.permissions/0`, REQ-400/REQ-401, D4) — computed,
  not a second hardcoded list. A module's own permission atoms are typed
  `atom()` at the Catalog boundary, never members of this module's closed
  `permission()` union, hence the widened `@spec`. No dedup is performed
  between the two halves here — `Letflow.Modules.Catalog.validate/1`'s
  `{:core_permission_collision, _}` rule (checked against
  `core_permissions/0`, not this function) is what keeps them disjoint.
  """
  @spec permissions() :: [permission() | atom()]
  def permissions, do: core_permissions() ++ Letflow.Modules.Catalog.permissions()

  @doc """
  The scope of a permission, `:platform` or `:tenant` (ISS-0993 section 5; pure
  and total). A core permission is looked up in the compile-time table; an atom
  in `Letflow.Modules.Catalog.permissions/0` is `:tenant` (every module
  permission is tenant scope, REQ-445 D3); ANY OTHER term is `:platform`
  (fail closed: an unclassified permission is never honoured outside the
  platform tenant).
  """
  @spec permission_scope(permission() | atom() | term()) :: :platform | :tenant
  def permission_scope(permission) do
    case Map.fetch(@permission_scope, permission) do
      {:ok, scope} ->
        scope

      :error ->
        if is_atom(permission) and permission in Letflow.Modules.Catalog.permissions(),
          do: :tenant,
          else: :platform
    end
  end

  @doc "The permissions of `:platform` scope, derived from the scope table."
  @spec platform_permissions() :: [permission()]
  def platform_permissions, do: @platform_permissions

  defmodule AccessContext do
    # PROVENANCE (historical, not current decision authority):
    @moduledoc """
    Ports `authorization.zig`'s `AccessContext` struct. ISS-0993 adds
    `platform_tenant?` (default `false`, not enforced, so every existing
    construction stays valid and fails closed): whether the caller's
    database-resolved tenant is the configured platform tenant.
    """
    @enforce_keys [:user_id, :roles]
    defstruct [:user_id, :roles, platform_tenant?: false, role_overlay: %{}]

    @type t :: %__MODULE__{
            user_id: String.t(),
            roles: [Letflow.Api.Authorization.role()],
            platform_tenant?: boolean(),
            role_overlay: Letflow.Api.Authorization.role_overlay_input()
          }
  end

  defmodule AccessDecision do
    # PROVENANCE (historical, not current decision authority):
    @moduledoc "Ports `authorization.zig`'s `AccessDecision` struct."
    @enforce_keys [:kind]
    defstruct kind: nil, task_scope: nil

    @type t :: %__MODULE__{
            kind: Letflow.Api.Authorization.access_decision_kind(),
            task_scope: Letflow.Api.Authorization.task_row_scope() | nil
          }
  end

  @doc """
  Converts an untrusted list of role strings (as read from
  `conn.assigns[:auth_context][:roles]`) into the closed `role/0` atom set.
  An unrecognized string is silently dropped — never raises, never widens to
  any role. `String.to_existing_atom/1` is deliberately not used (see
  moduledoc). An empty or all-unrecognized input list both correctly yield
  `[]`.
  """
  @spec roles_from_strings([String.t()]) :: [role()]
  def roles_from_strings(role_strings) when is_list(role_strings) do
    Enum.reduce(role_strings, [], fn s, acc ->
      case role_from_string(s) do
        nil -> acc
        role -> [role | acc]
      end
    end)
    |> Enum.reverse()
    |> Enum.uniq()
  end

  @doc """
  REQ-447 PR 2 (design section 3.5): the ONE shared resolution of a caller's
  roles. Parses `role_strings` with `roles_from_strings/1` and, unless
  `platform_tenant?` is exactly `true`, removes `:PLATFORM_ADMIN`, so a stored
  row, a token claim or a hand-built context confers nothing of `PLATFORM_ADMIN`
  outside the platform tenant (0046 D2/D4). A non-list input is `[]`.
  """
  @spec effective_roles([String.t()] | term(), boolean() | term()) :: [role()]
  def effective_roles(role_strings, platform_tenant?) when is_list(role_strings) do
    roles = roles_from_strings(role_strings)

    if platform_tenant? == true,
      do: roles,
      else: List.delete(roles, :PLATFORM_ADMIN)
  end

  def effective_roles(_other, _platform_tenant?), do: []

  @doc """
  ISS-0993 hardening H1 (design section 10): true iff `name` is, or could be
  mistaken for, the `PLATFORM_ADMIN` role name. ONE predicate for the
  `POST /roles` guard: it is built on `roles_from_strings/1` (the parser that
  turns stored and token role strings into roles, so any alias the parser later
  accepts is covered by construction) OR a deliberately stricter fold
  (`String.trim/1` + `String.upcase/1`) so a later loosening of the parser
  cannot open a bypass. A non-binary `name` is `false` (the handler 422s it
  before this check).
  """
  @spec platform_admin_name?(term()) :: boolean()
  def platform_admin_name?(name) when is_binary(name) do
    :PLATFORM_ADMIN in roles_from_strings([name]) or
      name |> String.trim() |> String.upcase() == "PLATFORM_ADMIN"
  end

  def platform_admin_name?(_other), do: false

  @doc """
  REQ-447 H2 (design section 3.6): true iff `name` is the name of ANY role of
  `roles/0` (so `TENANT_ADMIN`, `PLATFORM_ADMIN` and any later built-in), compared
  after the same stricter trim + upcase fold as `platform_admin_name?/1`, or when
  `platform_admin_name?/1` is true. A non-binary `name` is `false`. ONE predicate
  for the `POST /roles` built-in-name guard.
  """
  @spec builtin_role_name?(term()) :: boolean()
  def builtin_role_name?(name) when is_binary(name) do
    folded = name |> String.trim() |> String.upcase()

    platform_admin_name?(name) or
      Enum.any?(@roles, &(Atom.to_string(&1) == folded))
  end

  def builtin_role_name?(_other), do: false

  defp role_from_string("PLATFORM_ADMIN"), do: :PLATFORM_ADMIN
  defp role_from_string("PROCESS_DESIGNER"), do: :PROCESS_DESIGNER
  defp role_from_string("PROCESS_OPERATOR"), do: :PROCESS_OPERATOR
  defp role_from_string("TASK_WORKER"), do: :TASK_WORKER
  defp role_from_string("AGENT_RUNNER"), do: :AGENT_RUNNER
  defp role_from_string("CANDIDATE"), do: :CANDIDATE
  defp role_from_string("TENANT_ADMIN"), do: :TENANT_ADMIN
  defp role_from_string("TENANT_AUDITOR"), do: :TENANT_AUDITOR
  defp role_from_string("STOREKEEPER"), do: :STOREKEEPER
  defp role_from_string(_other), do: nil

  @doc """
  PROVENANCE (historical, not current decision authority):
  Maps an HTTP method + path template to an `endpoint_policy_key/0`. Ports
  `endpointPolicyKey/2` (authorization.zig L77-112) exactly, including the
  SVC-04 service-catalog entries.
  """
  @spec endpoint_policy_key(String.t(), String.t()) :: endpoint_policy_key() | atom()
  def endpoint_policy_key(method, path_template)

  def endpoint_policy_key("POST", "/definitions"), do: :DefinitionsCreate
  def endpoint_policy_key("PUT", "/definitions/:id"), do: :DefinitionsUpdate
  def endpoint_policy_key("PATCH", "/definitions/:id"), do: :DefinitionsPatch
  def endpoint_policy_key("POST", "/definitions/:id/activate"), do: :DefinitionsActivate
  def endpoint_policy_key("POST", "/definitions/:id/reactivate"), do: :DefinitionsActivate

  # PROVENANCE (historical, not current decision authority):
  # REQ-082 -- deprecate/archive/delete/import. authorization.zig has NO
  # entries for these four (confirmed by grep against that source, zero hits) --
  # same "no endpoint_policy_key clause, not permission-gated" pattern REQ-078/079
  # already established for rebind-pins/reconstruct. REQ-082's own acceptance
  # criterion 7 ("a caller without DefinitionsWrite receives 403 on all eight
  # endpoints") is a DELIBERATE Letflow-side divergence from that R-Co gap, not an
  # oversight -- these four route-local mutations are exactly the kind of state
  # change REQ-131's future policy work is meant to generalize, but REQ-082's own
  # acceptance criteria require the gate now rather than deferring it, so these four
  # get real endpoint_policy_key clauses (all mapping to :DefinitionsWrite, same as
  # the four R-Co-sourced ones above) instead of joining the rebind-pins/reconstruct
  # no-clause precedent.
  def endpoint_policy_key("POST", "/definitions/:id/deprecate"), do: :DefinitionsDeprecate
  def endpoint_policy_key("POST", "/definitions/:id/archive"), do: :DefinitionsArchive
  def endpoint_policy_key("DELETE", "/definitions/:id"), do: :DefinitionsDelete
  def endpoint_policy_key("POST", "/definitions/import"), do: :DefinitionsImport

  def endpoint_policy_key("GET", path) when path in ["/definitions", "/definitions/:id"],
    do: :DefinitionsRead

  # T-2588 (pilot gap G2): the compiled platform function catalogue. Read only: the
  # catalogue has no write route (an entry exists only if it is compiled into the build),
  # and the permission is the platform atom the platform family itself requires.
  def endpoint_policy_key("GET", "/platform-functions"), do: :TenantsManage

  # REQ-081 -- same permission, three more path templates, no new atom.
  # REQ-125 adds a fourth (/definitions/delta), same permission, still no
  # new atom.
  def endpoint_policy_key("GET", path)
      when path in [
             "/definitions/active/:name",
             "/definitions/search",
             "/definitions/:id/export",
             "/definitions/delta"
           ],
      do: :DefinitionsRead

  # T-3297 (START-2a): the startable menu entries. Role-agnostic: the handler applies the
  # checks of `POST /instances` and hides what the caller may not start.
  def endpoint_policy_key("GET", "/definitions/startable"), do: :MyAccessRead

  def endpoint_policy_key("POST", "/instances"), do: :InstancesStart
  def endpoint_policy_key("POST", "/instances/:id/cancel"), do: :InstancesCancel

  # ISS-0389 -- a genuine new permission, fully wired (not the
  # rebind-pins/reconstruct ad-hoc route-declared-atom pattern; see
  # lib/letflow/design/iss0389-advance-timer-endpoint.md Decision 2).
  def endpoint_policy_key("POST", "/instances/:id/advance-timer"),
    do: :InstancesAdvanceTimer

  def endpoint_policy_key("GET", path)
      when path in [
             "/instances",
             "/instances/:id",
             "/instances/:id/history",
             "/instances/:id/timeline",
             "/instances/:id/pins"
           ],
      do: :InstancesRead

  def endpoint_policy_key("GET", "/tasks"), do: :TasksList

  # PROVENANCE (historical, not current decision authority):
  # REQ-083 (OQ-8) -- GET /tasks/inbox maps to the same :TasksList policy key
  # as GET /tasks, because there is only one evaluateAccess call site for
  # this whole flow: handleInbox (tasks.zig L960-982) builds a
  # ListTasksParams and calls handleList itself, which is where that ONLY
  # evaluateAccess call happens -- handleInbox performs no authorization
  # call of its own. Additive-only: changes no existing clause's behavior, since every
  # endpoint_policy_key/2 call site is matched by exact string.
  def endpoint_policy_key("GET", "/tasks/inbox"), do: :TasksList

  def endpoint_policy_key("GET", "/tasks/:id"), do: :TasksGetById
  def endpoint_policy_key("POST", "/tasks/:id/complete"), do: :TasksComplete

  # REQ-085 (design doc §2) -- claim is gated by the SAME :TasksComplete
  # permission /complete uses, not :TasksAssign (same as handleClaim's own
  # evaluateAccess(..., .TasksComplete) call): TASK_WORKER holds
  # :TasksComplete but not :TasksAssign, and a task worker claiming a
  # group/role-assigned task before completing it is exactly the caller this
  # endpoint exists for. Additive-only, no existing clause's behavior changes.
  def endpoint_policy_key("POST", "/tasks/:id/claim"), do: :TasksComplete
  def endpoint_policy_key("POST", "/tasks/:id/assign"), do: :TasksAssign
  def endpoint_policy_key("POST", "/tasks/:id/reassign"), do: :TasksReassign

  def endpoint_policy_key("POST", "/users"), do: :UsersManage
  def endpoint_policy_key("POST", "/users/import"), do: :UsersManage
  def endpoint_policy_key("GET", "/users/import-template"), do: :UsersManage
  def endpoint_policy_key("GET", path) when path in ["/users", "/users/:id"], do: :UsersManage
  def endpoint_policy_key("PATCH", "/users/:id"), do: :UsersManage
  def endpoint_policy_key("POST", "/users/:id/reset-password"), do: :UsersManage
  def endpoint_policy_key("POST", "/users/:id/sign-in"), do: :UsersManage
  def endpoint_policy_key("POST", "/users/:id/status"), do: :UsersManage

  # ISS-1030 PR 2 (design 5.3): the tenant's own administrator READS its pending
  # administrator grants, under the existing user-management permission. No write verb.
  def endpoint_policy_key("GET", "/pending-admin-grants"), do: :UsersManage

  def endpoint_policy_key(method, "/groups" <> _rest)
      when method in ["POST", "DELETE", "GET"],
      do: :GroupsManage

  def endpoint_policy_key(method, "/tokens" <> _rest)
      when method in ["POST", "GET", "DELETE"],
      do: :TokensManage

  # REQ-858 (decision 0091): the tenant's shared stock access, under the existing permission.
  def endpoint_policy_key(method, "/shared-stock-access")
      when method in ["POST", "GET", "DELETE"],
      do: :TokensManage

  def endpoint_policy_key("GET", "/audit"), do: :AuditRead
  def endpoint_policy_key("GET", "/process-metrics/cycle-time"), do: :AuditRead

  def endpoint_policy_key(method, "/dlq" <> _rest) when method in ["GET", "POST"],
    do: :DlqReadRetryDiscard

  def endpoint_policy_key("GET", "/metrics"), do: :MetricsRead

  def endpoint_policy_key(method, "/webhooks/subscriptions")
      when method in ["POST", "GET"],
      do: :WebhookSubscriptionsManage

  def endpoint_policy_key("GET", "/webhooks/subscriptions/:id/deliveries"),
    do: :WebhookSubscriptionsManage

  # REQ-182 -- the PATCH route this requirement adds
  # (Letflow.Routers.Webhooks) was, until now, the one confirmed real gap in
  # this endpoint-policy-key table: no clause existed for
  # PATCH "/webhooks/subscriptions/:id" even though GET/POST on the
  # collection and DELETE on the member route were already mapped below and
  # above. Same policy key as the other three /webhooks/subscriptions...
  # clauses -- no new permission atom, no new required_permission/1 clause.
  def endpoint_policy_key("PATCH", "/webhooks/subscriptions/:id"),
    do: :WebhookSubscriptionsManage

  def endpoint_policy_key("DELETE", "/webhooks/subscriptions/:id"),
    do: :WebhookSubscriptionsManage

  def endpoint_policy_key("GET", "/services"), do: :ServicesRead
  def endpoint_policy_key("GET", "/admin/services"), do: :AdminServicesRead

  def endpoint_policy_key(method, "/admin/services" <> _rest)
      when method in ["POST", "PATCH", "DELETE"],
      do: :AdminServicesManage

  # REQ-075 — tenant administration (Letflow.Routers.Tenants), a top-level
  # sibling router, NOT under Letflow.Routers.Identity's own /identity mount
  # (see that router's own moduledoc for why). One permission
  # (:TenantsManage), granted to PLATFORM_ADMIN only via the existing
  # catch-all clause in role_allows?/2 — no new role clauses added anywhere.
  def endpoint_policy_key("POST", "/tenants"), do: :TenantsManage

  def endpoint_policy_key("GET", path) when path in ["/tenants", "/tenants/:slug"],
    do: :TenantsManage

  def endpoint_policy_key("PATCH", "/tenants/:slug"), do: :TenantsManage
  def endpoint_policy_key("POST", "/tenants/:slug/deactivate"), do: :TenantsManage
  def endpoint_policy_key("POST", "/tenants/:slug/reactivate"), do: :TenantsManage
  def endpoint_policy_key("POST", "/tenants/:slug/purge"), do: :TenantsManage

  # GH 2534 PR 7b-2a (decision 0053 D7): the operator's view of a tenant's script policy and
  # its PLATFORM kill-switch latch (Letflow.Routers.Tenants). Platform scope.
  def endpoint_policy_key("GET", "/tenants/:slug/script-policy"), do: :TenantsManage
  def endpoint_policy_key("PUT", "/tenants/:slug/script-policy/kill-switch"), do: :TenantsManage

  # GH 2534 PR 7b-2b (decision 0053 D6): the platform flag allowing the tenant's solo_audited
  # separation-of-duties mode. Platform scope.
  def endpoint_policy_key("PUT", "/tenants/:slug/script-policy/solo-audited"), do: :TenantsManage

  # T-2184: existing-tenant hostname registration is platform scope.
  def endpoint_policy_key("PUT", "/tenants/:slug/hostname"), do: :TenantsManage
  def endpoint_policy_key("DELETE", "/tenants/:slug/hostname"), do: :TenantsManage
  # T-4483: platform admin resets the first administrator's one-time password.
  def endpoint_policy_key("POST", "/tenants/:slug/first-admin/reset"), do: :TenantsManage

  # REQ-382 / ISS-0993 -- authenticated write path onto the caller's OWN
  # tenant.settings (Letflow.Routers.TenantSettings), mounted at /tenant/settings
  # (no target-tenant parameter: the tenant patched is always the caller's own,
  # from conn.assigns.auth_context.tenant_id). Own-tenant, TENANT scope: the
  # dedicated :TenantSettingsManage permission (it was :TenantsManage, which is
  # now the PLATFORM-scope registry permission).
  def endpoint_policy_key("PATCH", "/tenant/settings"), do: :TenantSettingsManage
  # T-2403 -- the effective app_name and timezone, same permission as the write.
  def endpoint_policy_key("GET", "/tenant/settings"), do: :TenantSettingsManage
  # T-4218 (BP-PLATFORM-36) -- the country data pack of the caller's own tenant.
  def endpoint_policy_key("GET", "/tenant/settings/country-pack"), do: :TenantSettingsManage
  def endpoint_policy_key("POST", "/tenant/settings/country-pack/load"), do: :TenantSettingsManage

  # REQ-552 -- tenant configuration bundle (Letflow.Routers.TenantConfigBundle), own tenant only.
  def endpoint_policy_key("GET", "/tenant/config-bundle"), do: :TenantSettingsManage
  def endpoint_policy_key("POST", "/tenant/config-bundle/import"), do: :TenantSettingsManage

  # REQ-590 / GH #3338 -- tenant logo upload (Letflow.Routers.TenantLogo), own tenant only.
  def endpoint_policy_key("PUT", "/tenant/logo"), do: :TenantSettingsManage
  def endpoint_policy_key("DELETE", "/tenant/logo"), do: :TenantSettingsManage

  # REQ-076 -- onboarding (Letflow.Routers.Onboarding), a top-level sibling
  # router mounted at /onboarding (not under Letflow.Routers.Identity's own
  # /identity mount). Reuses the existing :TenantsManage permission -- same
  # risk class and same PLATFORM_ADMIN-only intent as Letflow.Routers.Tenants
  # (design doc §8.3). No new permission added for onboarding.
  def endpoint_policy_key("POST", "/onboarding"), do: :TenantsManage
  def endpoint_policy_key("GET", "/onboarding/:id"), do: :TenantsManage
  def endpoint_policy_key("GET", "/onboarding"), do: :TenantsManage
  # ISS-1030 -- bind-once realm route; same gate as the three above.
  def endpoint_policy_key("POST", "/onboarding/:id/bind-realm"), do: :TenantsManage
  # ISS-1030 PR 2 -- the operator list and revoke of pending administrator grants.
  def endpoint_policy_key("GET", "/onboarding/:id/pending-admins"), do: :TenantsManage

  def endpoint_policy_key("DELETE", "/onboarding/:id/pending-admins/:grant_id"),
    do: :TenantsManage

  # REQ-374 -- platform-wide tenant-migration fanout runner
  # (Letflow.Routers.PlatformMigrations), a top-level sibling router mounted
  # at /platform-migrations (not under Letflow.Routers.Identity's own
  # /identity mount). Reuses the existing :TenantsManage permission -- same
  # risk class and same PLATFORM_ADMIN-only intent as Letflow.Routers.Tenants
  # and Letflow.Routers.Onboarding (design doc §7). No new permission added.
  def endpoint_policy_key("POST", "/platform-migrations/rollouts"), do: :TenantsManage
  def endpoint_policy_key("GET", "/platform-migrations/rollouts/:id"), do: :TenantsManage

  def endpoint_policy_key("POST", "/platform-migrations/rollouts/:id/resume"),
    do: :TenantsManage

  # T-1607 -- backup-status line for the platform operator (Letflow.Routers.PlatformStatus).
  # Reuses :TenantsManage (platform scope), same risk class as the routers above. No new atom.
  def endpoint_policy_key("GET", "/platform-status/backup"), do: :TenantsManage
  # RU-S6 -- the platform fleet driver (Letflow.Routers.PlatformModuleRollouts), PLATFORM scope.
  def endpoint_policy_key("POST", "/platform-module-rollouts"), do: :ModuleRolloutsManage
  def endpoint_policy_key("GET", "/platform-module-rollouts"), do: :ModuleRolloutsManage
  def endpoint_policy_key("GET", "/platform-module-rollouts/:id"), do: :ModuleRolloutsManage

  def endpoint_policy_key("POST", "/platform-module-rollouts/:id/resume"),
    do: :ModuleRolloutsManage

  # REQ-377 -- platform-wide event-history retirement screen
  # (Letflow.Routers.EventRetention), a top-level sibling router mounted at
  # /event-retention (not under Letflow.Routers.Identity's own /identity
  # mount). Reuses the existing :TenantsManage permission -- same risk
  # class and same PLATFORM_ADMIN-only intent as Letflow.Routers.Tenants,
  # Letflow.Routers.Onboarding, and Letflow.Routers.PlatformMigrations
  # (design doc §2.3). No new permission added.
  def endpoint_policy_key("GET", "/event-retention/summary"), do: :TenantsManage
  def endpoint_policy_key("POST", "/event-retention/retirements"), do: :TenantsManage
  def endpoint_policy_key("GET", "/event-retention/retirements/:id"), do: :TenantsManage

  # ISS-0993 -- the twelve routes that used to be declared with plain
  # get/post macros (no policy key -> :Unknown) now carry explicit keys, all
  # TENANT scope (design iss0993-platform-scope-separation.md section 7.2, rows
  # 23-34). Cross-tenant naming (a source/target tenant other than the caller's)
  # is separately operator-only (Letflow.PlatformTenant.cross_tenant_promotion_operator_only?/0,
  # OQ-2); own-tenant review lifecycle and definition rollback stay tenant scope.
  def endpoint_policy_key("POST", path) when path in ["/promotions", "/promotions/plan"],
    do: :PromotionsManage

  def endpoint_policy_key("POST", path)
      when path in [
             "/promotions/:id/approve",
             "/promotions/:id/reject",
             "/promotions/:id/apply",
             "/promotions/:review_id/run-assertions"
           ],
      do: :PromotionsManage

  def endpoint_policy_key("GET", path)
      when path in [
             "/promotions",
             "/promotions/platform-events",
             "/promotions/:id",
             "/promotions/:id/context"
           ],
      do: :PromotionsRead

  def endpoint_policy_key("POST", "/definitions/:process_key/rollback"),
    do: :DefinitionsRollback

  def endpoint_policy_key("POST", "/tenants/:test_tenant_id/promote/:process_key"),
    do: :PromotionsManage

  # REQ-076 -- role registry routes (Letflow.Routers.Identity, mounted
  # relative to /identity, matching the "/tokens" convention above). A new,
  # distinct :RolesManage permission -- see role_allows?/2's PROCESS_DESIGNER
  # clause below for why :UsersGroupsRolesManage cannot be reused here
  # (design doc §4 point 2).
  def endpoint_policy_key("GET", "/roles"), do: :RolesManage
  def endpoint_policy_key("POST", "/roles"), do: :RolesManage
  # GH 2524: moving an existing role binding to another group is a separate, audited
  # action for the tenant admin permission (see required_permission(:RolesRebind)).
  def endpoint_policy_key("POST", "/roles/:id/rebind"), do: :RolesRebind

  # REQ-212 — instance-attachment routes (Letflow.Routers.Instances), mounted
  # under /instances/:id/attachments... See design §6.3.
  def endpoint_policy_key("POST", "/instances/:id/attachments"), do: :AttachmentsManage

  def endpoint_policy_key("DELETE", "/instances/:id/attachments/:attachment_id"),
    do: :AttachmentsManage

  def endpoint_policy_key("GET", "/instances/:id/attachments"), do: :AttachmentsRead

  def endpoint_policy_key("GET", "/instances/:id/attachments/:attachment_id"),
    do: :AttachmentsRead

  # REQ-386 — signed, time-limited attachment links. Issuing a link persists
  # state (the lazy signing-key write) and mints a bearer capability, so since
  # REQ-448 (design req448-tenant-auditor-role.md section 2.6, item L1) it has
  # its own :AttachmentLinksIssue permission, granted to exactly the roles that
  # reached it through :AttachmentsRead before (never the read-only
  # TENANT_AUDITOR). The sibling GET .../link-content stays :AttachmentsRead.
  def endpoint_policy_key("POST", "/instances/:id/attachments/:attachment_id/link"),
    do: :AttachmentLinksIssue

  def endpoint_policy_key("GET", "/instances/:id/attachments/:attachment_id/link-content"),
    do: :AttachmentsRead

  # REQ-392 — tenant-wide storage-usage figure (Letflow.Routers.Instances),
  # design lib/letflow/design/req392-attachment-management-ui.md §1.2. Reuses
  # :AttachmentsRead (attachment-adjacent read, no new permission class) —
  # same reasoning as the /link-content route above.
  def endpoint_policy_key("GET", "/instances/storage-usage"), do: :AttachmentsRead

  # REQ-309 — entity-subsystem routes (the future `Letflow.Routers.Entities`,
  # mounted at `/entities`), per design
  # `lib/letflow/design/req308-entity-http-surface.md` §1's route table and §3's
  # permission vocabulary. Path templates are the FULL external paths as seen
  # after the `/api/v1` prefix is stripped — the same convention every clause
  # above uses ("/instances/:id/attachments", not a router-local
  # "/:id/attachments").
  #
  # These four atoms are minted AHEAD of the router that consumes them
  # (REQ-310 creates `lib/letflow/routers/entities.ex`), the same
  # "ported/added ahead of its consuming route" state `:DlqOperate` and
  # `:WebhooksManage` sat in — see this module's moduledoc. Until that router
  # exists, `authorization_enforcement_test.exs` simply never walks these
  # clauses (it iterates the routers that exist), which is the deliberate,
  # temporary end state of REQ-309.
  #
  # One policy key per permission (no `:DefinitionsCreate`/`:DefinitionsUpdate`-
  # style split collapsing into one permission), so the endpoint_policy_key
  # names and the permission names are identical — required_permission/1's four
  # identity clauses below, same shape as `:AttachmentsManage`/`:AttachmentsRead`.
  def endpoint_policy_key("GET", path)
      when path in [
             "/entities/definitions",
             "/entities/definitions/:id",
             "/entities/definitions/active/:name",
             "/entities/definitions/by-name/:name"
           ],
      do: :EntitiesDefinitionsRead

  def endpoint_policy_key("POST", "/entities/definitions"), do: :EntitiesDefinitionsWrite

  def endpoint_policy_key("POST", "/entities/definitions/:name/activate"),
    do: :EntitiesDefinitionsWrite

  def endpoint_policy_key("POST", "/entities/records/:entity_type"), do: :EntitiesRecordsWrite

  def endpoint_policy_key("PUT", "/entities/records/:entity_type/:record_id"),
    do: :EntitiesRecordsWrite

  def endpoint_policy_key("DELETE", "/entities/records/:entity_type/:record_id"),
    do: :EntitiesRecordsWrite

  # Non-mutating read declared on POST because the query DSL's request shape
  # needs a body (design §4), so :EntitiesQuery is classified read (design §3)
  # despite gating a POST. NOTE: an earlier draft of this comment cited POST
  # /definitions/:id/validate as precedent for a POST carrying a read
  # permission. That is wrong and was corrected here — that route has no
  # endpoint_policy_key/2 clause at all and resolves to :Unknown (asserted in
  # authorization_test.exs). This clause is the first POST-with-read-permission
  # in this module, justified on design §4's own reasoning, not on precedent.
  def endpoint_policy_key("POST", "/entities/query"), do: :EntitiesQuery

  # REQ-315 — aggregation/reporting query route (design
  # lib/letflow/design/req312-query-aggregation.md §3). A distinct atom, not
  # :EntitiesQuery reused — see that design's §3 for why (an aggregate can
  # disclose tenant-wide statistical information a row-level, individually
  # redactable read does not, so the two capabilities stay independently
  # grantable). Classified read, same POST-with-a-body reasoning as
  # :EntitiesQuery immediately above.
  def endpoint_policy_key("POST", "/entities/query/aggregate"), do: :EntitiesAggregate

  # REQ-318 — entity-record bulk export/import routes (REQ-319/REQ-320
  # implement the routers that consume these; see this module's moduledoc and
  # design `lib/letflow/design/req314-entity-record-bulk-export-import.md` §4/§5).
  # `:EntitiesRecordsExportUnredacted` deliberately gets NO clause here — no
  # (method, path) pair resolves to it; it is checked a second time, in-handler,
  # only when the export request body carries `unredacted: true`.
  def endpoint_policy_key("POST", "/entities/records/:entity_type/export"),
    do: :EntitiesRecordsExport

  def endpoint_policy_key("POST", "/entities/records/:entity_type/import"),
    do: :EntitiesRecordsImport

  # ISS-0935 — bulk-import write route for the four restriction/grant
  # tables (design `lib/letflow/design/iss0935-vortex-entity-seed.md` §1.3).
  # A NEW, distinct atom — not a reuse of `:EntitiesDefinitionsWrite` — see
  # that design doc's §1.3 for the full "why a new permission" reasoning.
  def endpoint_policy_key("POST", "/entities/restrictions/import"),
    do: :EntitiesRestrictionsManage

  # REQ-317 — record-attachment routes (Letflow.Routers.Entities), per
  # design `lib/letflow/design/req313-entity-record-attachments.md` §3's
  # route table and §4's permission vocabulary. Two NEW atoms
  # (`:EntitiesAttachmentsManage`/`:EntitiesAttachmentsRead`), not a reuse of
  # `:AttachmentsManage`/`:AttachmentsRead` (those gate
  # Letflow.Repository.Attachments' instance_id-scoped table only) nor of
  # `:EntitiesRecordsWrite` (that gates the record's own field_values
  # payload, a different capability) — see design §4 for the full
  # not-reused reasoning. Create/delete (mutation) map to
  # :EntitiesAttachmentsManage; list/get-content (read) map to
  # :EntitiesAttachmentsRead, matching REQ-212's own manage/read split.
  def endpoint_policy_key(
        "POST",
        "/entities/records/:entity_type/:record_id/attachments"
      ),
      do: :EntitiesAttachmentsManage

  def endpoint_policy_key(
        "GET",
        "/entities/records/:entity_type/:record_id/attachments"
      ),
      do: :EntitiesAttachmentsRead

  def endpoint_policy_key(
        "GET",
        "/entities/records/:entity_type/:record_id/attachments/:attachment_id"
      ),
      do: :EntitiesAttachmentsRead

  def endpoint_policy_key(
        "DELETE",
        "/entities/records/:entity_type/:record_id/attachments/:attachment_id"
      ),
      do: :EntitiesAttachmentsManage

  # REQ-516 S2 (GH #2701): record history reads the record's create/update events, so it is
  # gated by the same permission as entity query (TENANT_AUDITOR holds it).
  def endpoint_policy_key("GET", "/entities/records/:entity_type/:record_id/history"),
    do: :EntitiesQuery

  # REQ-352 — the generic, kind-agnostic authenticated issue route
  # (Letflow.Routers.PublicReadHandles), mounted at /public-read-handles.
  # See design lib/letflow/design/req352-unauthenticated-read-platform.md §13.1.
  def endpoint_policy_key("POST", "/public-read-handles"), do: :PublicReadHandlesIssue

  # REQ-366 §1 — Letflow.Routers.Help's single route, mounted at /help. See
  # this module's moduledoc "HelpRead" section and
  # lib/letflow/design/req366-help-display-panel.md §1.1/§1.3.
  def endpoint_policy_key("GET", "/help/resolved"), do: :HelpRead

  # REQ-384 Part A — Letflow.Routers.Me's single route, mounted at /me by
  # Letflow.Plugs.ApiPipeline (full path /api/v1/me/memberships, per design
  # §2.2's explicit route). See this module's moduledoc "MembershipsRead"
  # section.
  def endpoint_policy_key("GET", "/me/memberships"), do: :MembershipsRead

  # REQ-403 — Letflow.Routers.TenantModules' single route, mounted at
  # /tenant/modules. See this module's moduledoc "MyModulesRead" section and
  # lib/letflow/design/req403-module-install-route.md §5.3.
  def endpoint_policy_key("POST", "/tenant/modules"), do: :ModulesManage

  # GH 2534 PR 7b-1 (decision 0053 D6): tenant-script registry (Letflow.Routers.ScriptRules,
  # mounted at /script-rules). Reads and writes need :ScriptsWrite; publish, retire and revoke
  # need :ScriptsPublish.
  def endpoint_policy_key("GET", "/script-rules"), do: :ScriptRulesList
  def endpoint_policy_key("GET", "/script-rules/:key/versions/:version"), do: :ScriptRulesRead

  def endpoint_policy_key("GET", "/script-rules/:key/versions/:version/audit"),
    do: :ScriptRulesAuditRead

  def endpoint_policy_key("POST", "/script-rules/:key/versions"), do: :ScriptsWrite
  def endpoint_policy_key("PUT", "/script-rules/:key/versions/:version"), do: :ScriptsWrite
  def endpoint_policy_key("DELETE", "/script-rules/:key/versions/:version"), do: :ScriptsWrite

  def endpoint_policy_key("POST", "/script-rules/:key/versions/:version/" <> action)
      when action in ["publish", "retire", "revoke"],
      do: :ScriptsPublish

  def endpoint_policy_key("POST", "/script-rules/:key/dry-run"), do: :ScriptsWrite
  def endpoint_policy_key("POST", "/script-rules/:key/form-validation-dry-run"), do: :ScriptsWrite

  # GH 2534 PR 7b-2b (decision 0053 D6): confirming a self-published version. A distinct key
  # over :ScriptsPublish; 0051 (GH #2533) classifies it admin-plane.
  def endpoint_policy_key("POST", "/script-rules/:key/versions/:version/confirm"),
    do: :ScriptRulesConfirm

  # REQ-567 part 2 (GH #3217, decision 0065 D4, D7): entity pre-write hook bindings
  # (Letflow.Routers.EntityTypeHooks). List needs :ScriptsWrite; bind, rebind and unbind
  # need :ScriptsPublish.
  def endpoint_policy_key("GET", "/entity-type-hooks"), do: :EntityTypeHooksList

  # REQ-633 (GH #3530, decision 0065 D9 E-5): dry-run of the bound script against a draft record.
  def endpoint_policy_key("POST", "/entity-type-hooks/:entity_type/dry-run"),
    do: :EntityTypeHooksDryRun

  def endpoint_policy_key(method, "/entity-type-hooks/:entity_type")
      when method in ["PUT", "DELETE"],
      do: :EntityTypeHooksManage

  # REQ-570 part 2 (GH #3248, decision 0067 D9): record trigger bindings
  # (Letflow.Routers.RecordTriggerBindings). List needs :ScriptsWrite; bind, rebind and
  # unbind need :ScriptsPublish.
  def endpoint_policy_key("GET", "/record-trigger-bindings"), do: :RecordTriggerBindingsList

  def endpoint_policy_key(method, "/record-trigger-bindings/:entity_type/:event")
      when method in ["PUT", "DELETE"],
      do: :RecordTriggerBindingsManage

  # GH 2534 PR 7b-2a (decision 0053 D5, D7): the tenant's script policy
  # (Letflow.Routers.ScriptPolicy, mounted at /script-policy). Distinct route keys over
  # existing permissions (design P3): reads -> :ScriptsWrite, writes -> :ScriptsPublish. 0051
  # D11 (GH #2533) classifies the two :ScriptPolicyManage writes as admin-plane.
  def endpoint_policy_key("GET", path)
      when path in [
             "/script-policy",
             "/script-policy/readable-masters",
             "/script-policy/pending-review"
           ],
      do: :ScriptPolicyRead

  # GH 2534 PR 7b-2b (decision 0053 D6): the tenant's declared sod; admin-plane under 0051.
  def endpoint_policy_key("PUT", "/script-policy/sod"), do: :ScriptPolicyManage

  def endpoint_policy_key("PUT", "/script-policy/kill-switch"), do: :ScriptPolicyManage

  def endpoint_policy_key("PUT", "/script-policy/readable-masters/:entity_type"),
    do: :ScriptPolicyManage

  def endpoint_policy_key("POST", "/script-policy/readable-masters/:entity_type/clear"),
    do: :ScriptPolicyManage

  # REQ-536 (decision 0063 S7): the first document routes; each key names its permission.
  def endpoint_policy_key("PUT", "/documents/types/:key/retention"),
    do: :DocumentsRetentionManage

  def endpoint_policy_key("POST", "/documents/:document_id/hold"), do: :DocumentHold
  def endpoint_policy_key("POST", "/documents/:document_id/hold/release"), do: :DocumentHold

  # REQ-579 (GH #3289): tenant print-template overrides, one key for all five routes.
  def endpoint_policy_key("GET", "/documents/print-overrides"), do: :DocumentPrintTemplatesManage

  def endpoint_policy_key("GET", "/documents/print-overrides/:id"),
    do: :DocumentPrintTemplatesManage

  def endpoint_policy_key("POST", "/documents/print-overrides"), do: :DocumentPrintTemplatesManage

  def endpoint_policy_key("POST", "/documents/print-overrides/:id/activate"),
    do: :DocumentPrintTemplatesManage

  def endpoint_policy_key("POST", "/documents/print-overrides/:id/retire"),
    do: :DocumentPrintTemplatesManage

  # T-2003 (decision 0089 S4b): company templates of the official forms, one key for all nine routes (T-1983 adds the starter download).
  def endpoint_policy_key("GET", "/documents/official-form-templates"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("GET", "/documents/official-form-templates/starter/:form"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("GET", "/documents/official-form-templates/fields/:form"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("GET", "/documents/official-form-templates/:id"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("GET", "/documents/official-form-templates/:id/download"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("GET", "/documents/official-form-templates/:id/preview"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("POST", "/documents/official-form-templates"),
    do: :OfficialFormTemplatesManage

  # T-4218 (BP-PLATFORM-38) -- copy a shipped default into the company's own draft.
  def endpoint_policy_key("POST", "/documents/official-form-templates/defaults/:form/copy"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("POST", "/documents/official-form-templates/:id/activate"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("POST", "/documents/official-form-templates/:id/retire"),
    do: :OfficialFormTemplatesManage

  def endpoint_policy_key("POST", "/documents/official-form-templates/:id/rollback"),
    do: :OfficialFormTemplatesManage

  # REQ-596 (GH #3353): tenant solution-pack overrides; reads need :DefinitionsRead, writes the Manage key.
  def endpoint_policy_key("GET", "/solution-packs/:pack_id/overrides"), do: :DefinitionsRead

  def endpoint_policy_key("POST", "/solution-packs/:pack_id/overrides"),
    do: :SolutionOverridesManage

  def endpoint_policy_key("POST", "/solution-packs/:pack_id/overrides/:override_id/versions"),
    do: :SolutionOverridesManage

  def endpoint_policy_key("POST", "/solution-packs/:pack_id/overrides/:override_id/retire"),
    do: :SolutionOverridesManage

  # REQ-610 (GH #3419): activation of an override as a new definition version; Manage key only (Q2).
  def endpoint_policy_key("POST", "/solution-packs/:pack_id/overrides/:override_id/activate"),
    do: :SolutionOverridesManage

  # REQ-609 (GH #3417): tenant x_ extension layer; one permission for all three routes.
  def endpoint_policy_key("POST", "/entity-type-extensions"), do: :EntitiesExtensionsManage
  def endpoint_policy_key("GET", "/entity-type-extensions"), do: :EntitiesExtensionsManage
  def endpoint_policy_key("DELETE", "/entity-type-extensions/:id"), do: :EntitiesExtensionsManage

  def endpoint_policy_key("PUT", "/entity-scope-declarations/:entity_type"),
    do: :EntitiesRestrictionsManage

  def endpoint_policy_key("GET", "/entity-scope-declarations"), do: :EntitiesRestrictionsManage

  # REQ-565 (GH #3201): tenant integration mappings; one permission for all five routes.
  def endpoint_policy_key("POST", "/integration-mappings"), do: :IntegrationMappingsManage
  def endpoint_policy_key("GET", "/integration-mappings"), do: :IntegrationMappingsManage
  def endpoint_policy_key("GET", "/integration-mappings/:id"), do: :IntegrationMappingsManage
  def endpoint_policy_key("PUT", "/integration-mappings/:id"), do: :IntegrationMappingsManage
  def endpoint_policy_key("DELETE", "/integration-mappings/:id"), do: :IntegrationMappingsManage
  # REQ-551 (GH #3180): tenant label overrides. The read reuses the role-agnostic :MyAccessRead.
  def endpoint_policy_key("GET", "/labels"), do: :MyAccessRead
  def endpoint_policy_key("PUT", "/labels/:message_id"), do: :LabelsManage
  def endpoint_policy_key("DELETE", "/labels/:message_id"), do: :LabelsManage
  # T-1955: dataset discovery and download, each also checks dataset read authority.
  def endpoint_policy_key("GET", "/data-export/datasets"), do: :DataExport
  def endpoint_policy_key("POST", "/data-export"), do: :DataExport

  # REQ-824 (GH #4393): the currency directory. The read reuses the role-agnostic :MyAccessRead.
  def endpoint_policy_key("GET", "/currencies"), do: :MyAccessRead
  def endpoint_policy_key("PUT", "/currencies/:code"), do: :CurrenciesManage

  # T-2597 (pilot gap G14): the per-tenant outbound allow-list -- the channels and the
  # destinations the tenant's own definitions may reach. Only the holder of the narrow atom
  # may change it (never a PROCESS_DESIGNER).
  def endpoint_policy_key("GET", "/outbound-destinations"), do: :OutboundDestinationsManage
  def endpoint_policy_key("POST", "/outbound-destinations"), do: :OutboundDestinationsManage
  def endpoint_policy_key("DELETE", "/outbound-destinations"), do: :OutboundDestinationsManage

  # T-4219: the approval route per module (BP-PLATFORM-39).
  def endpoint_policy_key("GET", "/approval-routes"), do: :ApprovalRoutesManage
  def endpoint_policy_key("PUT", "/approval-routes/:module"), do: :ApprovalRoutesManage

  # T-4401: the tenant's time-code table (HR build slice 5).
  def endpoint_policy_key("GET", "/time-codes"), do: :TimeCodesManage
  def endpoint_policy_key("PUT", "/time-codes/:kind"), do: :TimeCodesManage
  def endpoint_policy_key("DELETE", "/time-codes/:kind"), do: :TimeCodesManage

  # T-1986: the four-eyes switch (docs/design/four-eyes-switch.md).
  def endpoint_policy_key("GET", "/approval-rules"), do: :ApprovalRulesManage

  def endpoint_policy_key("PUT", "/approval-rules/:definition_name/:node_id"),
    do: :ApprovalRulesManage

  # REQ-835 (decision 0090): the negative balance switch.
  def endpoint_policy_key("GET", "/ledger-settings"), do: :LedgerSettingsManage
  def endpoint_policy_key("PUT", "/ledger-settings/:registration"), do: :LedgerSettingsManage

  # REQ-563 (GH #3199): tenant notification templates.
  def endpoint_policy_key("GET", "/notification-templates"), do: :NotificationTemplatesManage

  # T-2600 (pilot gap G5b): the COMPILED catalogue of registered template keys the designer's
  # template picker reads. Platform data (a key and its placeholder names), no tenant text: the
  # read permission of a definition is enough, the same one the validation route uses.
  def endpoint_policy_key("GET", "/notification-templates/catalogue"), do: :DefinitionsRead

  def endpoint_policy_key("PUT", "/notification-templates/:template_key"),
    do: :NotificationTemplatesManage

  def endpoint_policy_key("DELETE", "/notification-templates/:template_key"),
    do: :NotificationTemplatesManage

  def endpoint_policy_key("POST", "/notification-templates/:template_key/preview"),
    do: :NotificationTemplatesManage

  # REQ-584 part 2 (GH #3310): the delivery log read reuses the notification-template permission.
  def endpoint_policy_key("GET", "/notification-deliveries"), do: :NotificationTemplatesManage

  # REQ-575 (GH #3263): tenant number sequence definitions.
  def endpoint_policy_key("POST", "/number-sequences"), do: :NumberSequencesManage
  def endpoint_policy_key("GET", "/number-sequences"), do: :NumberSequencesManage
  # T-4374 (HR build slice 3, P-3): the counter edit is the HR officer's, not the administrator's.
  def endpoint_policy_key("PUT", "/number-sequences/:key/counter"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/employees"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/employees"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/employees/:id"), do: :HrAccess
  # T-4407 (HR B4): the change of a card and its change log are the HR officer's.
  def endpoint_policy_key("PATCH", "/modules/hr/employees/:id"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/employees/:id/history"), do: :HrAccess
  # T-4434 (HR H3 B5): the tax-deduction ticks of the card are the HR officer's, like the card
  # itself. The module manifest cannot carry this key: a `route_policies` entry may only name a
  # permission of the module's own (catalog rule: `{:undeclared_route_permission, permission}`),
  # and `:HrAccess` is a core permission.
  def endpoint_policy_key("PUT", "/modules/hr/employees/:id/deductions"), do: :HrAccess
  # T-4437 (HR H3 B6): the print of a card document (the hiring application and the tax-deduction
  # statement) and the empty form of a card print. The LITERAL path of the empty form stands
  # BEFORE the `:id` clause, so "print-empty" is not read as a card id.
  def endpoint_policy_key("GET", "/modules/hr/employees/print-empty"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/employees/:id/print"), do: :HrAccess
  # T-4425 (HR B2): the draft order routes of module hr are the HR officer's.
  def endpoint_policy_key("GET", "/modules/hr/orders"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/orders"), do: :HrAccess
  # T-4428 (HR B5): the print of an order, the empty form of a kind and the mark after the paper
  # signature are the HR officer's, like the order itself. The LITERAL path of the empty form
  # stands BEFORE the `:id` clause, so "print-empty" is not read as an order id.
  def endpoint_policy_key("GET", "/modules/hr/orders/print-empty"), do: :HrAccess
  # T-4592: the printed register of one series is the HR officer's, like the register itself.
  def endpoint_policy_key("GET", "/modules/hr/orders/print-register"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/orders/:id/print"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/orders/:id/close"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/orders/:id"), do: :HrAccess
  def endpoint_policy_key("PATCH", "/modules/hr/orders/:id"), do: :HrAccess
  def endpoint_policy_key("DELETE", "/modules/hr/orders/:id"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/employees/:id/documents"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/orders/:id/approve"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/orders/:id/cancel"), do: :HrAccess
  # T-4413 (HR H6-2): the month sheet routes are the HR officer's.
  def endpoint_policy_key("GET", "/modules/hr/timesheets/:year/:month"), do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/timesheets/:year/:month/corrections"),
    do: :HrAccess

  def endpoint_policy_key("DELETE", "/modules/hr/timesheets/:year/:month/corrections/:id"),
    do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/timesheets/:year/:month/close"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/timesheets/:year/:month/reopen"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/timesheets/:year/:month/history"), do: :HrAccess

  # T-4415 (HR H6-5): the print of the month sheet and its empty form are the HR officer's.
  def endpoint_policy_key("GET", "/modules/hr/timesheets/print-empty"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/timesheets/:year/:month/print"), do: :HrAccess

  # T-4436 (H3 B3): the hiring process and the "probation passed" mark.
  def endpoint_policy_key("GET", "/modules/hr/hirings"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/hirings"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/hirings/:id"), do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/hirings/:id/steps/:step/complete"),
    do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/hirings/:id/steps/:step/not-needed"),
    do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/hirings/:id/cancel"), do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/employees/:id/probation-passed"), do: :HrAccess

  # T-4451 (H4-1): the basis documents of a dismissal.
  def endpoint_policy_key("POST", "/modules/hr/dismissal-documents"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/dismissal-documents/:id"), do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/dismissal-documents/:id/approve"),
    do: :HrAccess

  def endpoint_policy_key("DELETE", "/modules/hr/dismissal-documents/:id"), do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/dismissal-documents/:id/cancel"),
    do: :HrAccess

  # T-4457 (HR H5-2): the leave application.
  def endpoint_policy_key("POST", "/modules/hr/leave-applications"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/leave-applications/:id"), do: :HrAccess
  def endpoint_policy_key("PATCH", "/modules/hr/leave-applications/:id"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/leave-applications/:id/approve"), do: :HrAccess
  def endpoint_policy_key("DELETE", "/modules/hr/leave-applications/:id"), do: :HrAccess

  # T-4441 (HR H3 B10): the two registers of the hiring are the HR officer's, like the card. The
  # module manifest cannot carry this key: a `route_policies` entry may only name a permission of
  # the module's own, and `:HrAccess` is a core permission.
  def endpoint_policy_key("GET", "/modules/hr/registers/contracts"), do: :HrAccess
  def endpoint_policy_key("GET", "/modules/hr/registers/assignments"), do: :HrAccess

  # T-4458 (HR H5-3): the leave balance register of a card and its correction are the HR
  # officer's, like the card.
  def endpoint_policy_key("GET", "/modules/hr/employees/:id/leave-balance"), do: :HrAccess

  def endpoint_policy_key("POST", "/modules/hr/employees/:id/leave-balance/corrections"),
    do: :HrAccess

  # T-4408 (HR H1 B5): the Company signer with a date range is the HR officer's, like the card.
  def endpoint_policy_key("GET", "/modules/hr/signers"), do: :HrAccess
  def endpoint_policy_key("POST", "/modules/hr/signers"), do: :HrAccess
  # REQ-561 (GH #3194): tenant scheduled jobs, one key for all six routes.
  def endpoint_policy_key("GET", "/scheduled-jobs"), do: :ScheduledJobsManage
  def endpoint_policy_key("GET", "/scheduled-jobs/:id"), do: :ScheduledJobsManage
  def endpoint_policy_key("POST", "/scheduled-jobs"), do: :ScheduledJobsManage
  def endpoint_policy_key("PATCH", "/scheduled-jobs/:id"), do: :ScheduledJobsManage
  def endpoint_policy_key("POST", "/scheduled-jobs/:id/enable"), do: :ScheduledJobsManage
  def endpoint_policy_key("POST", "/scheduled-jobs/:id/disable"), do: :ScheduledJobsManage

  # REQ-555 (decision 0066): saved list views. Reads reuse `:EntitiesQuery`; writes are their own key.
  def endpoint_policy_key("GET", "/entity-views"), do: :EntitiesQuery
  def endpoint_policy_key("GET", "/entity-views/:id"), do: :EntitiesQuery
  def endpoint_policy_key("POST", "/entity-views"), do: :EntitiesViewsManage
  def endpoint_policy_key("PUT", "/entity-views/:id"), do: :EntitiesViewsManage
  def endpoint_policy_key("DELETE", "/entity-views/:id"), do: :EntitiesViewsManage

  # REQ-414 — settings write for an installed module.
  # T-4249 (BP-ASSETS-19) — settings read for the settings screen.
  def endpoint_policy_key("GET", "/tenant/modules/:module_id/settings"), do: :ModulesManage
  def endpoint_policy_key("PUT", "/tenant/modules/:module_id/settings"), do: :ModulesManage

  # REQ-578 — soft uninstall and reactivate (behind :modules_uninstall_enabled).
  def endpoint_policy_key("POST", "/tenant/modules/:module_id/uninstall"), do: :ModulesManage
  def endpoint_policy_key("POST", "/tenant/modules/:module_id/reactivate"), do: :ModulesManage

  # REQ-768 — dry-run upgrade plan (read-only report, one planned journal row).
  def endpoint_policy_key("POST", "/tenant/modules/:module_id/upgrade/plan"), do: :ModulesManage
  def endpoint_policy_key("POST", "/tenant/modules/:module_id/upgrade"), do: :ModulesManage

  # Rollback slice (decision 0055 D9) — back to the previous applied version, per tenant, admin only.
  def endpoint_policy_key("POST", "/tenant/modules/:module_id/rollback"), do: :ModulesManage
  def endpoint_policy_key("POST", "/tenant/modules/:module_id/ensure-seeds"), do: :ModulesManage

  # REQ-415 — solution install: one atomic call installs a bundle of modules
  # in dependency order. Same :ModulesManage gate as the per-module install
  # route above (PLATFORM_ADMIN-only, per REQ-401/D5).
  def endpoint_policy_key("POST", "/tenant/solutions"), do: :ModulesManage

  # REQ-496 (decision 0050 D8, design D11) — Letflow.Routers.TenantScopeNodePaths'
  # read-only consistency check, mounted at /tenant/scope-node-paths.
  def endpoint_policy_key("GET", "/tenant/scope-node-paths/consistency"),
    do: :ScopeNodePathsConsistencyRead

  # REQ-497 PR 1b (decision 0051 D12, design req497-1b section 3.4) --
  # Letflow.Routers.TenantScopeEnforcement, mounted at /tenant/scope-enforcement.
  def endpoint_policy_key("GET", "/tenant/scope-enforcement"), do: :ScopeEnforcementRead
  def endpoint_policy_key("PUT", "/tenant/scope-enforcement"), do: :ScopeEnforcementManage

  def endpoint_policy_key("GET", "/tenant/scope-enforcement/integrity"),
    do: :ScopeGrantsIntegrityRead

  def endpoint_policy_key("GET", "/tenant/scope-enforcement/token-preconditions"),
    do: :ScopeEnforcementTokensRead

  # REQ-517 PR 2a (decision 0051 D1/D11; design req517-scoped-grants-admin-plane.md 3.14) --
  # Letflow.Routers.TenantRoleScopeGrants, mounted at /tenant/role-scope-grants, and the
  # service-principal flag route of Letflow.Routers.Identity. Policy keys over the EXISTING
  # :UsersGroupsRolesManage permission (no new permission atom).
  def endpoint_policy_key("GET", "/tenant/role-scope-grants"), do: :RoleScopeGrantsRead
  def endpoint_policy_key("POST", "/tenant/role-scope-grants"), do: :RoleScopeGrantsManage
  def endpoint_policy_key("DELETE", "/tenant/role-scope-grants/:id"), do: :RoleScopeGrantsManage

  def endpoint_policy_key("POST", "/tenant/role-scope-grants/make-tenant-wide"),
    do: :RoleScopeGrantsManage

  def endpoint_policy_key("PUT", "/users/:id/service-principal"), do: :ServicePrincipalManage

  # T-1570 (D-097) -- Letflow.Routers.TenantRoleGrants, mounted at /tenant/role-grants: the
  # per-tenant storekeeper grant overlay. Policy keys over the EXISTING :UsersGroupsRolesManage.
  def endpoint_policy_key("GET", "/tenant/role-grants"), do: :RoleGrantsRead
  def endpoint_policy_key("PUT", "/tenant/role-grants"), do: :RoleGrantsManage

  # REQ-403 — Letflow.Routers.Me's new route, mounted at /me (full path
  # /api/v1/me/modules). See this module's moduledoc "MyModulesRead" section
  # and lib/letflow/design/req403-module-install-route.md §5.3.
  def endpoint_policy_key("GET", "/me/modules"), do: :MyModulesRead

  # REQ-449 — Letflow.Routers.Me's GET /me/access (full path
  # /api/v1/me/access). See this module's moduledoc "MyAccessRead" section.
  def endpoint_policy_key("GET", "/me/access"), do: :MyAccessRead

  # T-4630: the caller's own side menu (the installed modules' menu records); same permission.
  def endpoint_policy_key("GET", "/me/menu"), do: :MyAccessRead

  # T-2195: the bare GET /me answers the same as /me/access (it was :Unknown, hence a 403 for every role).
  def endpoint_policy_key("GET", "/me"), do: :MyAccessRead

  # T-1389: per-user preferences store (Letflow.Routers.Me). The read reuses the role-agnostic
  # :MyAccessRead; the write is the role-agnostic :MyPreferencesSet (own rows only).
  def endpoint_policy_key("GET", "/me/preferences"), do: :MyAccessRead
  def endpoint_policy_key("PUT", "/me/preferences"), do: :MyPreferencesSet

  # T-1561: the in-app notification list (Letflow.Routers.Me); own rows only, same permissions.
  def endpoint_policy_key("GET", "/me/notifications"), do: :MyAccessRead
  def endpoint_policy_key("POST", "/me/notifications/read"), do: :MyPreferencesSet

  # T-1949: owner inbox; every route requires the platform-only atom.
  def endpoint_policy_key("GET", "/platform-problem-reports"), do: :ProblemReportsManage
  def endpoint_policy_key("GET", "/platform-problem-reports/:id"), do: :ProblemReportsManage

  def endpoint_policy_key("POST", "/platform-problem-reports/:id/decision"),
    do: :ProblemReportsManage

  # T-1963: owner list (class review): thread entry, state, screenshot.
  def endpoint_policy_key("POST", "/platform-problem-reports/:id/comments"),
    do: :ProblemReportsManage

  def endpoint_policy_key("POST", "/platform-problem-reports/:id/state"),
    do: :ProblemReportsManage

  def endpoint_policy_key("GET", "/platform-problem-reports/:id/images/:image_id"),
    do: :ProblemReportsManage

  # T-3028 (BP-PLATFORM-12 G3): the owner starts the tracking instance of a report.
  def endpoint_policy_key("POST", "/platform-problem-reports/:id/tracking"),
    do: :ProblemReportsManage

  # T-1948/T-1949: own reports; role-agnostic self-service atoms.
  def endpoint_policy_key("GET", "/me/problem-reports"), do: :MyAccessRead
  def endpoint_policy_key("POST", "/me/problem-reports"), do: :MyPreferencesSet

  # REQ-401 §4 — the Catalog-module route fallback. Every module route is
  # mounted at `/modules/<id>/<rest>` (relative to `/api/v1`, same convention
  # every clause above uses). Resolves to the permission atom the module's
  # own manifest `route_policies` declares for `(method, "/" <> rest)`, or
  # `:Unknown` if the module id is unregistered or no route_policies entry
  # matches — see `module_route_permission/3` below. Inserted immediately
  # before the final catch-all; every clause above keeps its exact position
  # and body, so no existing (method, path) pair's result changes.
  def endpoint_policy_key(method, "/modules/" <> rest) do
    case String.split(rest, "/", parts: 2) do
      [module_id, sub_path] -> module_route_permission(method, module_id, "/" <> sub_path)
      [_module_id] -> :Unknown
    end
  end

  def endpoint_policy_key(_method, _path), do: :Unknown

  @spec module_route_permission(String.t(), String.t(), String.t()) :: atom()
  defp module_route_permission(method, module_id, sub_path) do
    case Letflow.Modules.Catalog.fetch(module_id) do
      {:error, :not_found} ->
        :Unknown

      {:ok, entry_module} ->
        entry_module.manifest().route_policies
        |> Enum.find(fn {route_method, path_pattern, _permission} ->
          route_method == method and path_pattern == sub_path
        end)
        |> case do
          nil -> :Unknown
          {_method, _path_pattern, permission} -> permission
        end
    end
  end

  @doc """
  PROVENANCE (historical, not current decision authority):
  Ports `evaluateAccess/2` (authorization.zig L114-139) exactly, branch order
  included.
  """
  @spec evaluate_access(AccessContext.t(), endpoint_policy_key()) :: AccessDecision.t()
  def evaluate_access(%AccessContext{} = ctx, endpoint) do
    cond do
      # ISS-0993 rule 1 (design section 6, A2): `:Unknown` is denied for EVERY
      # role, PLATFORM_ADMIN included. Every route declares an explicit key;
      # router catch-alls carry the markers below instead.
      endpoint == :Unknown ->
        %AccessDecision{kind: :Deny403, task_scope: nil}

      # ISS-0993 rule 1a (design section 6/7.5): router catch-all markers (not
      # permissions, not routes). :UnmatchedPlatformPath (the five platform
      # prefixes) lets only a platform-tenant PLATFORM_ADMIN reach the router's
      # 404, so every other caller gets the same 403 as a matched platform
      # route (OQ-4). :UnmatchedRoute needs the platform flag too (REQ-447 LOW-3).
      endpoint == :UnmatchedPlatformPath ->
        if ctx.platform_tenant? == true and has_role?(ctx.roles, :PLATFORM_ADMIN),
          do: %AccessDecision{kind: :Allow, task_scope: nil},
          else: %AccessDecision{kind: :Deny403, task_scope: nil}

      endpoint == :UnmatchedRoute ->
        if ctx.platform_tenant? == true and has_role?(ctx.roles, :PLATFORM_ADMIN),
          do: %AccessDecision{kind: :Allow, task_scope: nil},
          else: %AccessDecision{kind: :Deny403, task_scope: nil}

      endpoint == :MetricsRead ->
        %AccessDecision{kind: :Allow, task_scope: :all}

      # REQ-449: GET /me/access answers every authenticated caller, one whose effective role
      # list is empty included (has_permission?/2 is false for no roles, so the role-agnostic
      # grant alone would 403 it): the body is the caller's own roles and permissions, which
      # for an empty list is the role-agnostic ones.
      endpoint == :MyAccessRead ->
        %AccessDecision{kind: :Allow, task_scope: :all}

      true ->
        # REQ-447 PR 2: the same non-platform PLATFORM_ADMIN drop as effective_roles/2,
        # applied to the atom roles before BOTH the grant and the task scope.
        roles =
          if ctx.platform_tenant? == true,
            do: ctx.roles,
            else: List.delete(ctx.roles, :PLATFORM_ADMIN)

        required = required_permission(endpoint)
        # ISS-0993 rule 3: a platform-scope permission is denied unless the
        # caller is a PLATFORM_ADMIN of the platform tenant; evaluated before
        # the role matrix so the PLATFORM_ADMIN catch-all cannot bypass it.
        if not has_permission_in_scope?(roles, required, ctx.platform_tenant?, ctx.role_overlay) do
          %AccessDecision{kind: :Deny403, task_scope: nil}
        else
          if endpoint == :TasksList and not reads_all_tasks?(roles, ctx.platform_tenant?) do
            %AccessDecision{
              kind: :AllowWithRowFilter,
              task_scope: {:own_user_and_groups, ctx.user_id}
            }
          else
            %AccessDecision{kind: :Allow, task_scope: :all}
          end
        end
    end
  end

  @doc """
  Roles stage 0 S0-5: true when the roles hold `:TasksReadAll`, i.e. may read every task of the
  tenant. Replaces `is_task_worker_only?/1` on the three task read routes (`GET /tasks`,
  `GET /tasks/inbox`, `GET /tasks/:id`). A non-platform PLATFORM_ADMIN is dropped by
  `has_permission_in_scope?/3`'s tenant branch. The overlay is left out on purpose: it keeps only
  `grantable/0` atoms and so can never carry `:TasksReadAll`.
  """
  @spec reads_all_tasks?([role()], boolean() | nil) :: boolean()
  def reads_all_tasks?(roles, platform_tenant?),
    do: has_permission_in_scope?(roles, :TasksReadAll, platform_tenant?)

  @doc """
  Ports `isTaskWorkerOnly/1` (L141-146), extended by REQ-447 (`TENANT_ADMIN`) and REQ-448 (`TENANT_AUDITOR`) exclusions.

  Since roles stage 0 S0-5 the task read routes use `reads_all_tasks?/2`; this predicate remains
  only for the instance participation check (`Routers.Instances`, GH #2932).
  """
  @spec is_task_worker_only?([role()]) :: boolean()
  def is_task_worker_only?(roles) do
    # REQ-448 (OQ-1): a read-only auditor who also holds TASK_WORKER sees all tasks.
    has_role?(roles, :TASK_WORKER) and
      not has_role?(roles, :PLATFORM_ADMIN) and
      not has_role?(roles, :PROCESS_DESIGNER) and
      not has_role?(roles, :PROCESS_OPERATOR) and
      not has_role?(roles, :TENANT_ADMIN) and
      not has_role?(roles, :TENANT_AUDITOR)
  end

  @doc """
  Ports `requiredPermission/1` (L148-169) exactly, including the SVC-04
  entries. REQ-404 broadened the domain/range beyond the closed
  `endpoint_policy_key()`/`permission()` sets: the final clause (see below)
  is an identity fallback for any Catalog-sourced permission atom (e.g.
  `:FixtureRead`) not already matched by a clause above it.
  """
  @spec required_permission(endpoint_policy_key() | atom()) :: permission() | atom()
  def required_permission(endpoint)

  def required_permission(key)
      when key in [
             :DefinitionsCreate,
             :DefinitionsUpdate,
             :DefinitionsPatch,
             :DefinitionsActivate,
             :DefinitionsDeprecate,
             :DefinitionsArchive,
             :DefinitionsDelete,
             :DefinitionsImport
           ],
      do: :DefinitionsWrite

  def required_permission(:DefinitionsRead), do: :DefinitionsRead
  def required_permission(:InstancesStart), do: :InstancesStart
  def required_permission(:InstancesCancel), do: :InstancesCancel
  def required_permission(:InstancesRead), do: :InstancesRead
  def required_permission(:InstancesAdvanceTimer), do: :InstancesAdvanceTimer
  def required_permission(key) when key in [:TasksList, :TasksGetById], do: :TasksRead
  def required_permission(:TasksComplete), do: :TasksComplete
  def required_permission(key) when key in [:TasksAssign, :TasksReassign], do: :TasksAssign

  def required_permission(key) when key in [:UsersManage, :GroupsManage],
    do: :UsersGroupsRolesManage

  def required_permission(:TokensManage), do: :TokensManage
  def required_permission(:AuditRead), do: :AuditRead
  def required_permission(:DlqReadRetryDiscard), do: :DlqOperate
  def required_permission(:MetricsRead), do: :MetricsRead
  def required_permission(:WebhookSubscriptionsManage), do: :WebhooksManage
  # any authenticated role — matches Zig's comment on this branch
  def required_permission(:ServicesRead), do: :DefinitionsRead
  # ISS-0993: the global service catalogue is PLATFORM scope. These keys used to
  # map to :UsersGroupsRolesManage (a tenant permission) by accident; no
  # non-PLATFORM_ADMIN role held it, so no grant changes.
  def required_permission(key) when key in [:AdminServicesManage, :AdminServicesRead],
    do: :PlatformServicesManage

  def required_permission(:TenantsManage), do: :TenantsManage
  def required_permission(:ModuleRolloutsManage), do: :ModuleRolloutsManage
  def required_permission(:ProblemReportsManage), do: :ProblemReportsManage
  # ISS-0993 identity clauses (policy-key name == permission name).
  def required_permission(:TenantSettingsManage), do: :TenantSettingsManage
  def required_permission(:PromotionsRead), do: :PromotionsRead
  def required_permission(:PromotionsManage), do: :PromotionsManage
  def required_permission(:DefinitionsRollback), do: :DefinitionsRollback
  def required_permission(:RolesManage), do: :RolesManage
  # GH 2524: REQUIRED clause. Without it the identity fallback below would return
  # :RolesRebind itself, which permission_scope/1 classifies as platform. Mapped to the
  # tenant admin permission (TENANT_ADMIN; PLATFORM_ADMIN inside the platform tenant).
  def required_permission(:RolesRebind), do: :UsersGroupsRolesManage
  def required_permission(:AttachmentsManage), do: :AttachmentsManage
  def required_permission(:AttachmentsRead), do: :AttachmentsRead
  def required_permission(:AttachmentLinksIssue), do: :AttachmentLinksIssue

  # REQ-309 — identity clauses (policy-key name == permission name), design §3.
  def required_permission(:EntitiesDefinitionsRead), do: :EntitiesDefinitionsRead
  def required_permission(:EntitiesDefinitionsWrite), do: :EntitiesDefinitionsWrite
  def required_permission(:EntitiesRecordsWrite), do: :EntitiesRecordsWrite
  def required_permission(:EntitiesQuery), do: :EntitiesQuery
  # REQ-315 — identity clause (policy-key name == permission name), design §3.
  def required_permission(:EntitiesAggregate), do: :EntitiesAggregate

  # REQ-318 — identity clauses (policy-key name == permission name), design §5.
  # :EntitiesRecordsExportUnredacted has no endpoint_policy_key/2 clause (see
  # that function above) but still needs this identity clause: REQ-319's
  # handler calls evaluate_access/2 against it directly, positionally.
  def required_permission(:EntitiesRecordsExport), do: :EntitiesRecordsExport

  def required_permission(:EntitiesRecordsExportUnredacted),
    do: :EntitiesRecordsExportUnredacted

  def required_permission(:EntitiesRecordsImport), do: :EntitiesRecordsImport

  # REQ-317 — identity clauses (policy-key name == permission name), design
  # §4, same shape as :AttachmentsManage/:AttachmentsRead above.
  def required_permission(:EntitiesAttachmentsManage), do: :EntitiesAttachmentsManage
  def required_permission(:EntitiesAttachmentsRead), do: :EntitiesAttachmentsRead
  def required_permission(:EntitiesRestrictionsManage), do: :EntitiesRestrictionsManage

  # REQ-352 — identity clause (policy-key name == permission name), same
  # shape as Entities*/ExamSession* above.
  def required_permission(:PublicReadHandlesIssue), do: :PublicReadHandlesIssue

  # REQ-366 — identity clause (policy-key name == permission name), same
  # shape as Entities*/ExamSession*/PublicReadHandlesIssue above.
  def required_permission(:HelpRead), do: :HelpRead
  def required_permission(:MembershipsRead), do: :MembershipsRead

  # REQ-403 — identity clauses (policy-key name == permission name), same
  # shape as HelpRead/MembershipsRead above.
  def required_permission(:ModulesManage), do: :ModulesManage
  # GH 2534 PR 7b-1: the two read policy keys need :ScriptsWrite (source is shown only to
  # :ScriptsWrite holders; the auditor read is the separate :ScriptRulesAuditRead, GH 2548).
  def required_permission(key) when key in [:ScriptRulesList, :ScriptRulesRead], do: :ScriptsWrite
  def required_permission(:ScriptRulesAuditRead), do: :AuditRead
  def required_permission(:ScriptsWrite), do: :ScriptsWrite
  def required_permission(:ScriptsPublish), do: :ScriptsPublish
  # REQ-536: identity clauses for the document routes.
  def required_permission(:DocumentHold), do: :DocumentHold
  def required_permission(:DocumentsRetentionManage), do: :DocumentsRetentionManage
  def required_permission(:IntegrationMappingsManage), do: :IntegrationMappingsManage
  def required_permission(:LabelsManage), do: :LabelsManage
  def required_permission(:DataExport), do: :DataExport
  def required_permission(:CurrenciesManage), do: :CurrenciesManage
  # T-2597 (pilot gap G14): the narrow atom of the outbound allow-list.
  def required_permission(:OutboundDestinationsManage), do: :OutboundDestinationsManage
  def required_permission(:ApprovalRulesManage), do: :ApprovalRulesManage
  def required_permission(:ApprovalRoutesManage), do: :ApprovalRoutesManage
  def required_permission(:HrAccess), do: :HrAccess
  def required_permission(:TimeCodesManage), do: :TimeCodesManage
  def required_permission(:LedgerSettingsManage), do: :LedgerSettingsManage
  def required_permission(:NotificationTemplatesManage), do: :NotificationTemplatesManage
  def required_permission(:NumberSequencesManage), do: :NumberSequencesManage
  def required_permission(:ScheduledJobsManage), do: :ScheduledJobsManage
  def required_permission(:DocumentPrintTemplatesManage), do: :DocumentPrintTemplatesManage
  def required_permission(:OfficialFormTemplatesManage), do: :OfficialFormTemplatesManage
  def required_permission(:SolutionOverridesManage), do: :SolutionOverridesManage
  def required_permission(:EntitiesExtensionsManage), do: :EntitiesExtensionsManage
  # REQ-555: identity clause for the saved-view write routes.
  def required_permission(:EntitiesViewsManage), do: :EntitiesViewsManage
  # GH 2534 PR 7b-2a (design P3): script policy route keys over the script permissions.
  def required_permission(:ScriptPolicyRead), do: :ScriptsWrite
  def required_permission(:ScriptPolicyManage), do: :ScriptsPublish
  # GH 2534 PR 7b-2b (decision 0053 D6): confirm a self-published version.
  def required_permission(:ScriptRulesConfirm), do: :ScriptsPublish
  # REQ-567 part 2: entity pre-write hook binding routes over the script permissions.
  def required_permission(:EntityTypeHooksList), do: :ScriptsWrite
  def required_permission(:EntityTypeHooksManage), do: :ScriptsPublish
  def required_permission(:EntityTypeHooksDryRun), do: :ScriptsWrite
  def required_permission(:RecordTriggerBindingsList), do: :ScriptsWrite
  def required_permission(:RecordTriggerBindingsManage), do: :ScriptsPublish
  def required_permission(:MyModulesRead), do: :MyModulesRead
  def required_permission(:MyAccessRead), do: :MyAccessRead
  def required_permission(:MyPreferencesSet), do: :MyPreferencesSet

  # REQ-496 (design D11): same holders as the tree-write permission (0050 D7);
  # tenant scope, so no new permission atom.
  def required_permission(:ScopeNodePathsConsistencyRead), do: :UsersGroupsRolesManage

  # REQ-497 PR 1b (design section 3.4): REQUIRED clauses (the identity fallback would
  # classify these keys as platform scope). Tenant scope: TENANT_ADMIN, and PLATFORM_ADMIN
  # inside the platform tenant only. The handlers then require a tenant-wide grant.
  def required_permission(key)
      when key in [
             :ScopeEnforcementRead,
             :ScopeEnforcementManage,
             :ScopeGrantsIntegrityRead,
             :ScopeEnforcementTokensRead
           ],
      do: :UsersGroupsRolesManage

  # REQ-517 PR 2a (design 3.14): REQUIRED clause, same trap as the keys above. Tenant scope,
  # exactly :UsersGroupsRolesManage; the handlers then require it tenant-wide.
  def required_permission(key)
      when key in [
             :RoleScopeGrantsRead,
             :RoleScopeGrantsManage,
             :RoleGrantsRead,
             :RoleGrantsManage,
             :ServicePrincipalManage
           ],
      do: :UsersGroupsRolesManage

  def required_permission(:Unknown), do: :MetricsRead

  # REQ-404 (design lib/letflow/design/req404-module-router-mount.md §0.2) --
  # identity fallback for a Catalog-sourced permission atom (e.g.
  # :FixtureRead), the first requirement to actually mount a module's own
  # router/0 behind Letflow.Plugs.Authorize. Placed last, after every
  # existing identity/core clause above (none of which change position or
  # body), so this only ever resolves an atom no clause above already
  # matched. Safe because Letflow.Modules.Catalog.validate/1's
  # {:core_permission_collision, _} rule (REQ-400/401) guarantees a module's
  # own declared permissions never intersect Authorization.core_permissions/0
  # -- so this fallback can never accidentally resolve a core permission
  # atom via the wrong path; it only ever resolves a genuinely
  # Catalog-sourced atom to itself, the same "policy-key name == permission
  # name" identity-clause pattern already used above for :EntitiesQuery,
  # :HelpRead, :ModulesManage, etc.
  def required_permission(endpoint), do: endpoint

  @doc "Ports `hasPermission/2` (L171-176) exactly."
  @spec has_permission?([role()], permission()) :: boolean()
  def has_permission?(roles, permission) do
    Enum.any?(roles, &role_allows?(&1, permission))
  end

  @doc """
  ISS-0993 rule 3 plus `has_permission?/2`: a `:platform`-scope permission is
  honoured only when `platform_tenant?` is `true` AND `:PLATFORM_ADMIN` is among
  `roles`. A tenant-scope permission follows the role matrix; REQ-447 PR 2
  deleted the C6 own-tenant switch, so `:PLATFORM_ADMIN` counts only when
  `platform_tenant?` is `true` (resolution through `effective_roles/2` already
  drops it elsewhere; the delete here keeps a hand-built context fail closed).
  `role_allows?/2` is unchanged. Fail closed on a non-`true` `platform_tenant?`.
  """
  @spec has_permission_in_scope?([role()], permission() | atom(), boolean()) :: boolean()
  def has_permission_in_scope?(roles, permission, platform_tenant?),
    do: has_permission_in_scope?(roles, permission, platform_tenant?, %{})

  @doc """
  `has_permission_in_scope?/3` with a per-tenant grant overlay (T-1570, D-097) as an explicit input
  value, like `platform_tenant?`. `%{}` is the baseline matrix. The overlay is sanitised against
  `grantable/0` and is only consulted for tenant-scope permissions.
  """
  @spec has_permission_in_scope?(
          [role()],
          permission() | atom(),
          boolean(),
          role_overlay_input()
        ) ::
          boolean()
  def has_permission_in_scope?(roles, permission, platform_tenant?, overlay) do
    case permission_scope(permission) do
      :platform ->
        platform_tenant? == true and has_role?(roles, :PLATFORM_ADMIN) and
          has_permission?(roles, permission)

      :tenant ->
        scoped_roles =
          if platform_tenant? == true,
            do: roles,
            else: List.delete(roles, :PLATFORM_ADMIN)

        Enum.any?(scoped_roles, &role_allows?(&1, permission, overlay))
    end
  end

  @doc "Ports `hasRole/2` (L178-183) exactly."
  @spec has_role?([role()], role()) :: boolean()
  def has_role?(roles, target) do
    target in roles
  end

  @doc """
  Ports `roleAllows/2` (L185-222) exactly, the full 6-role permission matrix,
  then (REQ-401, D4) falls back to `Letflow.Modules.Catalog.role_grants/1`
  for any permission the core matrix itself denies. `or` short-circuits on a
  truthy left side, so:

    * every pair `core_role_allows?/2` already answers `true` for (in
      particular every `PLATFORM_ADMIN` pair, via its unconditional `true`
      clause) is unaffected by the Catalog side — `PLATFORM_ADMIN`'s
      existing catch-all therefore also covers module permissions;
    * every pair `core_role_allows?/2` answers `false` for falls through to
      `permission in Letflow.Modules.Catalog.role_grants(role)` — this can
      only ever flip a pair from `false` to `true` for a permission atom a
      registered module actually grants that role, never for a core
      permission (`Letflow.Modules.Catalog.validate/1`'s
      `{:core_permission_collision, _}` rule keeps the two atom sets
      disjoint, checked against `core_permissions/0`).

  A Catalog-granted permission is typed `atom()` at the Catalog boundary
  (D4), not a member of the closed `permission()` union, hence the widened
  `@spec`.
  """
  @spec role_allows?(role(), permission() | atom()) :: boolean()
  # REQ-403 — :MyModulesRead is granted to every role, CANDIDATE included
  # (design §5.2, this module's moduledoc "MyModulesRead" section). Must
  # stay the FIRST def role_allows?/2 clause in this module (above the
  # generic clause below) so a call with :MyModulesRead as its second
  # argument matches here before core_role_allows?/2 or
  # Letflow.Modules.Catalog.role_grants/1 are ever consulted (AC6's grep
  # contract).
  def role_allows?(_role, :MyModulesRead), do: true

  # REQ-449 — same shape, second clause (the first one above must stay first).
  def role_allows?(_role, :MyAccessRead), do: true

  # T-1389 — third clause, same shape: the caller's own display preferences.
  def role_allows?(_role, :MyPreferencesSet), do: true

  def role_allows?(role, permission) do
    core_role_allows?(role, permission) or permission in Letflow.Modules.Catalog.role_grants(role)
  end

  @doc "role_allows?/2 minus the Catalog.role_grants/1 fallback: the :MyModulesRead clause, then core_role_allows?/2. For the permission matrix's `via` column only (GH #2586, `Letflow.Api.PermissionMatrix`); never an access decision (it can only under-grant)."
  @spec role_allows_without_module_grants?(role(), permission() | atom()) :: boolean()
  def role_allows_without_module_grants?(_role, :MyModulesRead), do: true
  def role_allows_without_module_grants?(_role, :MyAccessRead), do: true
  def role_allows_without_module_grants?(_role, :MyPreferencesSet), do: true

  def role_allows_without_module_grants?(role, permission),
    do: core_role_allows?(role, permission)

  @typedoc "Per-tenant add-only grants: role => granted permission atoms (closed by `grantable/0`)."
  @type role_overlay :: %{optional(role()) => [atom()]}

  @typedoc """
  What a decision takes as overlay: the map itself, or the request's lazy reader of it
  (`Letflow.Api.TenantGrants.lazy_for/3`), called with the permission asked about.
  """
  @type role_overlay_input :: role_overlay() | (atom() -> role_overlay())

  @doc """
  The closed set of grants a tenant may switch on (T-1570, D-097): STOREKEEPER may read and post
  assets. T-4555 (owner D-276 point 1, 14 Dec 2026): the HR permissions are grantable to EVERY
  tenant-assignable role, so the HR module follows the NORMAL model -- the tenant administrator
  gives a ROLE a permission and every user who holds that role gets the HR menu, the HR processes
  and the HR data. There is no parallel list of people (the Chief HR Officer list of T-4405 is
  gone, and so is the director's order-signers list of T-4443: the director's read of the orders
  waiting for signature, `:HrOrdersSignRead`, is granted to a role like every other permission).
  AssetsApprove, AssetsReverse, AssetsReconcile and AssetsCardWrite stay
  administrator-only. This constant, not stored data, decides what can ever be granted; a stored
  atom outside it is dropped (`sanitize_overlay/1`) and a PUT of one is refused.
  """
  @spec grantable() :: %{role() => [atom()]}
  def grantable do
    %{
      TENANT_ADMIN: [:HrAccess, :HrOrdersSignRead],
      TENANT_AUDITOR: [:HrAccess, :HrOrdersSignRead],
      STOREKEEPER: [:AssetsRead, :AssetsPost, :HrAccess, :HrOrdersSignRead],
      PROCESS_DESIGNER: [:HrAccess, :HrOrdersSignRead],
      PROCESS_OPERATOR: [:HrAccess, :HrOrdersSignRead],
      TASK_WORKER: [:HrAccess, :HrOrdersSignRead]
    }
  end

  @doc "Intersects any map with `grantable/0`; unknown roles, atoms and shapes are dropped (fail closed)."
  @spec sanitize_overlay(term()) :: role_overlay()
  def sanitize_overlay(overlay) when is_map(overlay) do
    Enum.reduce(grantable(), %{}, fn {role, allowed}, acc ->
      case Map.get(overlay, role) do
        list when is_list(list) ->
          kept = Enum.filter(allowed, &(&1 in list))
          if kept == [], do: acc, else: Map.put(acc, role, kept)

        _ ->
          acc
      end
    end)
  end

  def sanitize_overlay(_), do: %{}

  @doc "`role_allows?/2` plus the tenant's overlay (`%{}` equals `role_allows?/2`). A lazy overlay (T-4613) is called only when the baseline refuses and `grantable/0` could grant the pair."
  @spec role_allows?(role(), permission() | atom(), term()) :: boolean()
  def role_allows?(role, permission, overlay) do
    role_allows?(role, permission) or
      (permission in Map.get(grantable(), role, []) and
         permission in Map.get(sanitize_overlay(overlay_for(overlay, permission)), role, []))
  end

  defp overlay_for(fun, permission) when is_function(fun, 1), do: fun.(permission)
  defp overlay_for(overlay, _permission), do: overlay

  @spec core_role_allows?(role(), permission()) :: boolean()
  defp core_role_allows?(role, permission)

  # Roles stage 0 S0-2, ruling 1 (docs/design/roles-stage0-security-rulings.md): scoped task
  # work is TASK_WORKER's alone; the first exception to this catch-all.
  defp core_role_allows?(:PLATFORM_ADMIN, :TasksWorkInScope), do: false

  # T-4373 (P-1, D-276): HR data is not part of any administrator's catch-all; the tenant
  # administrator grants it explicitly (overlay, `grantable/0`).
  defp core_role_allows?(:PLATFORM_ADMIN, :HrAccess), do: false

  # H7-2 (D2): the director's read of HR orders is a module permission held through a per-user
  # list only; no administrator's catch-all carries it.
  defp core_role_allows?(:PLATFORM_ADMIN, :HrOrdersSignRead), do: false

  # Roles stage 0 S0-3, ruling 2 (docs/design/roles-stage0-security-rulings.md): the two admin-only
  # switches stay refused to a platform-tenant PLATFORM_ADMIN without TENANT_ADMIN.
  defp core_role_allows?(:PLATFORM_ADMIN, :TenantSecurityManage), do: false

  # T-1986, ruling 2: the four-eyes switch is a tenant administrator's control, not the platform's.
  defp core_role_allows?(:PLATFORM_ADMIN, :ApprovalRulesManage), do: false

  # T-4219: the approval route is a tenant administrator's control, not the platform's.
  defp core_role_allows?(:PLATFORM_ADMIN, :ApprovalRoutesManage), do: false

  # T-4401: the time-code table is a tenant administrator's control, not the platform's.
  defp core_role_allows?(:PLATFORM_ADMIN, :TimeCodesManage), do: false

  # REQ-835 (decision 0090 section 5.3): the negative balance switch is a tenant administrator's control.
  defp core_role_allows?(:PLATFORM_ADMIN, :LedgerSettingsManage), do: false

  # Roles stage 0 S0-4, ruling 2 (docs/design/roles-stage0-security-rulings.md): taking a routed task
  # away stays refused to a platform-tenant PLATFORM_ADMIN outside the routing role or group.
  defp core_role_allows?(:PLATFORM_ADMIN, :TasksReassignRouted), do: false
  defp core_role_allows?(:PLATFORM_ADMIN, _permission), do: true

  # Roles stage 0 S0-2, ruling 1: a scoped TENANT_ADMIN grant never counts for task work.
  defp core_role_allows?(:TENANT_ADMIN, :TasksWorkInScope), do: false

  # T-4373 (P-1, D-276): no HR access by default; only an explicit grant (overlay) adds it.
  defp core_role_allows?(:TENANT_ADMIN, :HrAccess), do: false
  defp core_role_allows?(:TENANT_ADMIN, :HrOrdersSignRead), do: false

  # REQ-447 (design req447-tenant-admin-role.md section 3.1): TENANT_ADMIN holds
  # exactly the tenant-scope permissions (except the explicit false clause above). permission_scope/1 classifies every
  # unclassified atom (including :Unknown and the Unmatched* markers) as
  # :platform, so this clause fails closed and never grants a platform-scope
  # permission. Catalog permissions are tenant scope and are covered here.
  defp core_role_allows?(:TENANT_ADMIN, permission),
    do: permission_scope(permission) == :tenant

  defp core_role_allows?(:PROCESS_DESIGNER, permission),
    do:
      permission in [
        :DefinitionsWrite,
        :DefinitionsRead,
        :InstancesStart,
        :InstancesRead,
        :TasksRead,
        :RolesManage,
        # GH 2534 PR 7b-1 (decision 0053 D6): a designer authors scripts; only a tenant
        # admin publishes (:ScriptsPublish is not here).
        :ScriptsWrite,
        :AttachmentsRead,
        # REQ-448 L1: the link-issue route was keyed :AttachmentsRead before.
        :AttachmentLinksIssue,
        # REQ-309 (design §3 role matrix): schema authoring tracks this role's
        # existing :DefinitionsWrite ("author a definition"); record authoring
        # (:EntitiesRecordsWrite) deliberately does NOT — that is
        # PROCESS_OPERATOR's "operate on live tenant data" class.
        :EntitiesDefinitionsRead,
        :EntitiesDefinitionsWrite,
        :EntitiesQuery,
        # REQ-315 (design §3 role matrix): every role holding :EntitiesQuery
        # also gets :EntitiesAggregate -- a role already trusted to read
        # individual rows for an entity type is, at minimum, equally trusted
        # to read an aggregate over the same rows.
        :EntitiesAggregate,
        # REQ-317 (design §7 OQ-2 role matrix): read only -- this role holds
        # :EntitiesQuery/:EntitiesDefinitionsRead/:EntitiesDefinitionsWrite
        # but not :EntitiesRecordsWrite (a schema-authoring role, not the
        # "operate on live tenant data" class Manage is reserved for).
        :EntitiesAttachmentsRead,
        # REQ-366 (design §1.3, this module's moduledoc "HelpRead" section):
        # help content is a read-only UI affordance meant to assist every
        # authenticated user regardless of role.
        :HelpRead,
        # REQ-384 (design §2.2, this module's moduledoc "MembershipsRead"
        # section): a user reading their own membership list is not a
        # privileged operation, same "assist every authenticated user"
        # class as :HelpRead above.
        :MembershipsRead,
        # Roles stage 0 S0-5: reads every task of the tenant.
        :TasksReadAll
      ]

  defp core_role_allows?(:PROCESS_OPERATOR, permission),
    do:
      permission in [
        :DefinitionsRead,
        :InstancesStart,
        :InstancesCancel,
        :InstancesRead,
        :TasksRead,
        :TasksComplete,
        :TasksAssign,
        :AuditRead,
        :DlqOperate,
        :MetricsRead,
        :WebhooksManage,
        :AttachmentsManage,
        :AttachmentsRead,
        # REQ-448 L1: the link-issue route was keyed :AttachmentsRead before.
        :AttachmentLinksIssue,
        :InstancesAdvanceTimer,
        # REQ-309 (design §3 role matrix): record authoring tracks this role's
        # existing InstancesStart/InstancesCancel/AttachmentsManage grants;
        # schema authoring (:EntitiesDefinitionsWrite) is deliberately withheld
        # — that is PROCESS_DESIGNER's class.
        :EntitiesDefinitionsRead,
        :EntitiesRecordsWrite,
        :EntitiesQuery,
        # REQ-315 (design §3 role matrix): mirrors :EntitiesQuery, see the
        # PROCESS_DESIGNER clause's comment above.
        :EntitiesAggregate,
        # REQ-317 (design §7 OQ-2 role matrix): both -- this role holds
        # :EntitiesRecordsWrite and both instance-scoped
        # :AttachmentsManage/:AttachmentsRead already, tracking the same
        # "operate on live tenant data" class :EntitiesRecordsWrite itself
        # was assigned to for this role.
        :EntitiesAttachmentsManage,
        :EntitiesAttachmentsRead,
        # REQ-366 (design §1.3): see PROCESS_DESIGNER clause's comment above.
        :HelpRead,
        # REQ-384: see PROCESS_DESIGNER clause's comment above.
        :MembershipsRead,
        # Roles stage 0 S0-5: reads every task of the tenant.
        :TasksReadAll
      ]

  defp core_role_allows?(:TASK_WORKER, permission),
    do:
      permission in [
        :DefinitionsRead,
        :InstancesRead,
        :TasksRead,
        :TasksComplete,
        :AttachmentsRead,
        # REQ-448 L1: the link-issue route was keyed :AttachmentsRead before.
        :AttachmentLinksIssue,
        # REQ-309 (design §3 role matrix): read-only in this subsystem — every
        # role that can read anything here also holds :EntitiesQuery, mirroring
        # how every role holding :InstancesRead also holds :AttachmentsRead.
        :EntitiesDefinitionsRead,
        :EntitiesQuery,
        # REQ-315 (design §3 role matrix): mirrors :EntitiesQuery, see the
        # PROCESS_DESIGNER clause's comment above.
        :EntitiesAggregate,
        # REQ-317 (design §7 OQ-2 role matrix): read only -- no write-class
        # entity permission at all is granted to this role, mirroring its
        # existing instance-scoped :AttachmentsRead-only grant.
        :EntitiesAttachmentsRead,
        # REQ-366 (design §1.3): see PROCESS_DESIGNER clause's comment above.
        :HelpRead,
        # REQ-384: see PROCESS_DESIGNER clause's comment above.
        :MembershipsRead,
        # Roles stage 0 S0-2: scoped task work (F1).
        :TasksWorkInScope
      ]

  # REQ-366 -- the one exception to this role's otherwise total, unconditional
  # `false` (see the clause below): help content is a read-only UI affordance
  # meant to assist every authenticated user regardless of role, and
  # AGENT_RUNNER has no ISS-0646-style closed-set invariant blocking it the
  # way CANDIDATE does (see this module's moduledoc "HelpRead" section for
  # why CANDIDATE is deliberately excluded instead).
  defp core_role_allows?(:AGENT_RUNNER, :HelpRead), do: true
  # REQ-384: see this module's moduledoc "MembershipsRead" section -- same
  # "assist every authenticated user regardless of role" exception as
  # :HelpRead above.
  defp core_role_allows?(:AGENT_RUNNER, :MembershipsRead), do: true
  defp core_role_allows?(:AGENT_RUNNER, _permission), do: false

  # REQ-413 — CANDIDATE's six exam-session grants (ExamSessionStart,
  # ExamSessionRead, ExamSessionSave, ExamSessionSubmit,
  # ExamSessionReportEvent, ExamCertificateIssue) moved out of core to
  # Letflow.Modules.Exam's manifest role_grants. The fallback in
  # role_allows?/2 (`permission in Letflow.Modules.Catalog.role_grants(role)`)
  # now supplies them, so core_role_allows?(:CANDIDATE, _) is uniformly
  # false — the Catalog side handles the grant.
  defp core_role_allows?(:CANDIDATE, _permission), do: false

  # REQ-448 (design req448-tenant-auditor-role.md section 2.2): TENANT_AUDITOR
  # is read-only. A CLOSED explicit list of 13 core atoms (deliberately NOT a
  # `permission_scope == :tenant` rule, unlike TENANT_ADMIN); :MyModulesRead is
  # granted to every role by the first role_allows?/2 clause. :PromotionsRead
  # is granted (ISS-1109 / GH #2489) now that the stored-tenant check of
  # Q-1011 / ISS-1029 gates the review-id read routes (GET /:id, /:id/context). Withheld on
  # purpose: :EntitiesRecordsExport and every write, manage, import, token,
  # user, role, module, settings, promotion-manage, rollback or link-issue
  # permission. Never a platform-scope permission.
  defp core_role_allows?(:TENANT_AUDITOR, permission),
    do:
      permission in [
        :DefinitionsRead,
        :InstancesRead,
        :TasksRead,
        :AuditRead,
        :MetricsRead,
        :AttachmentsRead,
        :EntitiesDefinitionsRead,
        :EntitiesQuery,
        :EntitiesAggregate,
        :EntitiesAttachmentsRead,
        :HelpRead,
        :MembershipsRead,
        :PromotionsRead,
        # Roles stage 0 S0-5: reads every task of the tenant.
        :TasksReadAll
      ]

  # D-093 / decision 0081: STOREKEEPER holds the stock permissions through the
  # stock manifest's role_grants (Catalog fallback in role_allows?/2). This is
  # the closed CORE list: own tasks (count and approval tasks), reference-data
  # reads for forms and pickers, and the xlsx import of opening lines (it does not hold
  # `:EntitiesRecordsImportAnyType`, so Routers.Entities.RecordImport limits it to `stock_opening_line`). No write,
  # manage, export, token, user, role, module, settings or audit permission,
  # never a platform-scope one.
  defp core_role_allows?(:STOREKEEPER, permission),
    do:
      permission in [
        :HelpRead,
        :MembershipsRead,
        :TasksRead,
        :TasksComplete,
        :EntitiesDefinitionsRead,
        :EntitiesQuery,
        :EntitiesRecordsImport
      ]
end
