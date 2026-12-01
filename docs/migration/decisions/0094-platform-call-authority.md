# 0094: the authority rule for platform steps (T-2588, pilot gap G2)

Status: accepted. Implements the G2 gap of the "Register a tenant" pilot (the spike of 2026-11-21, decision record
`docs/decision-record-g2-authority-rule.md` of the team repository, PM ruling D-179 of 2026-11-21: option A of all five
decisions). The step library that RUNS a platform call (gap G1) landed later (T-2703, see the amendment of 2026-11-24 at the end of the residual risks); this record settles who may switch one on,
where it may run, what it may read and who may start the definition that carries it.

## Problem

Today the only path from a step of a definition to Letflow's own code is a `module_writes` line, and it needs the OWNER STAMP: the
definition must be an unedited copy of a version an installed module shipped, with a matching manifest hash and an unchanged body.
Any tenant-created, edited, imported, promoted or rolled-back copy has no stamp, so its handler lines are refused with
`:module_write_stamp_missing` (`lib/letflow/definitions/module_writes.ex:33-35`).

The pilot needs the opposite: a definition the platform tenant draws and edits must be able to call a platform function ("create a
tenant"), switched on by the person who holds the platform authority, not by code review of a shipped module.

## Options

**(a) Which functions a definition may call.**

*Option A (chosen).* A COMPILED catalogue of platform functions, next to `Letflow.Modules.Catalog` and in the same form: an entry is
declared in code (by the core, for the platform family) and exists only if it is in the build. An entry holds its name, family and
version, its typed inputs with a SOURCE CLASS (`:start`, `:step`, `:person`), its typed outputs, the permission the activator and the
starter must hold, its side effects in plain words plus a class, its idempotency key, and whether it may run only in the platform
tenant. There is NO write route and no run-time registration: who may add an entry is whoever may merge code.

*Option B (rejected).* A catalogue the platform administrator registers at run time (rows in a table: name, endpoint or script,
argument schema). More flexible, but a row is then code-by-configuration: a person, not a review, decides what a name does, and a
stolen admin session can add a function.

**(b) Who may add a step of which kind, and what replaces the owner stamp.**

*Option A (chosen).* The step kind carries its own atom, checked at activation against the SIGNED ACTIVATOR: a `platform_call` step
needs the catalogue entry's permission (`:TenantsManage` for the tenant family), the definition must live in the platform tenant, and
the activator's tenant must be the platform tenant (INV-10). Activation, version rollback and promotion all run the same check, because
all three sign the `activated_by` document. The signed activator REPLACES the owner stamp for catalogue calls: the rule is "switched on
by someone who holds the entry's permission, in the right tenant, with a signature checked at every call", not "unchanged since the
module shipped it". The T-2430 rule carries over by input source class: a write-like input of a catalogue call reads only start
variables or earlier platform-step outputs, never a human task's completer. A designer-fixed `%{"const" => json}` argument is a THIRD,
signed source beside those two variable sources: it is accepted for any declared input, is not person-writable, and sits inside the
signed graph hash, so the activator fixes its value at activation time rather than reading it at start time. A variable name is ONE
flat top-level key: a nested or dotted name such as `a.b` is malformed and is refused with `:platform_call_arg_source_invalid` at
activation; the G1 dispatcher must resolve names only as flat keys and must never add dotted-path resolution, which would bypass the
exact-match person-writable source comparison. No write-like input may
come from a FOREIGN SOURCE either: a graph that carries a write-like catalogue call carries no inline HTTP service task, no
script-bound one and no sub-process, because such a node merges its own output into the same instance variables and could overwrite
the value the call reads. The refusal is
`:platform_call_foreign_source_refused`, at activation AND at dispatch (the dispatch guard re-checks the graph it is about to run).
The step kinds are EXCLUSIVE: a node that declares `platform_call` may not also carry `endpoint`, `service_id` or `script_key`. Such a
node would otherwise be parsed by the runtime as the other route while the source rule exempted it as a closed catalogue call. Graph
validation, activation and dispatch all refuse it with `:conflicting_platform_call_routes`; a dual-route node also remains a foreign
source beside a write-like catalogue call.

*Option B (rejected).* A new atom per definition class (`PlatformDefinitionsWrite`) needed to EDIT any definition in the platform
tenant that contains a platform step. It blocks drawing and testing a draft and still needs the activation check.

**(c) The per-tenant channel and address allow-list.** Settled in a later change (the pilot's guardrail gap G14, with the new
`OutboundDestinationsManage` atom). Nothing of it is in this record, and nothing of it is in this change.

**(d) The audit actor.** The lifecycle audit row carries the caller: the HTTP paths pass the caller's user id into the lifecycle
functions, and a caller that is not a person (module code, a seed task) writes no actor. The reason REQ-195 gave for the `actor_id:
nil` disposition (its AC11 forbade touching the definitions router) has lapsed; the router now supplies the actor. The row ALSO carries
the KIND of the actor in the new tenant-scoped column `audit_entries.actor_kind` -- `user` or `system` -- so that "nobody" and "the
system" are told apart BY THE ROW and not only by a `nil` actor id (the column is not part of REQ-195's canonical hashed form: the
chain keeps its eleven fields, and the table's own immutability trigger keeps the kind from being edited afterwards).
`Audit.insert_entry/3` applies that default to EVERY audit row, not only to definition lifecycle rows: a valid user UUID means `user`;
a missing or non-person actor means `system`.

Every HTTP lifecycle path THAT WRITES a definition audit row carries the caller -- create, IMPORT, activate, reactivate, deactivate,
archive, and the DELETE route (which writes the deactivate and archive rows). The two activation rows carry the ACTIVATOR's user id --
the person who switched the version on -- and the other rows the caller's user id; both are the caller, and the row must say so. The
import path is the one that was easy to forget: it passes the caller as the separate `imported_by` argument (which reaches the
definition's `created_by` column) and had handed the context the prefix-only opts, so its `definition.create` row named nobody and
claimed the system did it. The opts and the `imported_by` argument are BOTH the caller, and the row must say so.

Two pre-existing exclusions are explicit: PUT/PATCH draft update and hard-delete write NO definition audit row, and version rollback
writes the `DEFINITION_VERSION_ROLLED_BACK` EVENT (with its actor) rather than a definition audit row. This change does not invent rows on those paths;
the actor invariant governs every lifecycle audit row that is written. Adding audit rows to draft update or hard-delete is a later slice,
not part of G2.

A SCAN TEST (`test/letflow/definitions/definition_audit_actor_paths_scan_test.exs`) keeps it that way. It derives, from the AST of the
definition context modules, every public function that writes a definition AUDIT row, reads where that function's audit actor comes
from (the `opts[:actor_id]` a caller passes, or the activator a caller passes), and requires every router path that calls such a
function to carry that actor. Nothing in it is a hand-written list of paths, so a new definition-writing route that forgets the actor
fails the scan.

**(e) How a definition that calls a platform function is started.** The START PERMISSION of a definition is the catalogue permission of
the entries its steps call, and the ONE start function (`Letflow.Engine.create/2`) checks it: the start variables of such a definition
are trusted inputs, so the start needs the same authority the activation does. A caller without it, and every caller outside the
platform tenant, gets the answer for an UNKNOWN definition (INV-5) and starts nothing. The SUB_PROCESS children a definition starts
count with it: a child inherits the parent's start variables, so a child that calls a platform function needs the same authority as a
direct start. Until the server-side caller is propagated to a child's own activation (gap G3/G17), a child that carries a platform call
is REFUSED at its activation -- fail closed, with the answer for an unknown definition.

## Choice and reasons

Option A everywhere. The compiled catalogue keeps the "who may add a function" question inside code review; the signed activator
replaces the owner stamp without opening a hole, because the signature is verified at every call and a permission lost since the
activation flags the row `needs_reactivation` (REQ-515's existing path).

## D-180 boundary: standard definitions and later forks

The pilot definition is a STANDARD definition in the platform tenant. Under owner decision D-180 a standard definition is LOCKED for
everyone inside a tenant, including `TENANT_ADMIN`; a tenant may later FORK a `custom` copy recording `based_on: <standard
key>@<version>`, with a per-tenant binding choosing which copy runs. That fork/binding mechanism is NOT built in this change.

G2 adds no definition field, column or table, so there is no schema migration to reserve for `based_on` or `custom`. The extension
point is the definition's existing versioned row and graph: the start permission is derived independently from EACH definition's own
graph, and nothing here assumes that a definition is editable by whoever can see it, or that a tenant has exactly one definition per
key. The later D-180 slice may add nullable lineage/binding data without changing the authority checks in this record.

## What the code does

| Where | What |
|---|---|
| `lib/letflow/platform_functions/catalog.ex` | the compiled catalogue: `list/1` (only the entries the caller's tenant may use), `fetch/1`, `permission_atoms/0`, `entry_map/1`. A duplicate or malformed entry is a COMPILE error |
| `lib/letflow/platform_functions/entry.ex` | the entry shape: typed inputs with a source class, typed outputs, the permission, the side effects, the idempotency key, the platform-tenant flag |
| `lib/letflow/platform_functions/tenant_family.ex` | the platform family's declarations: `tenant.validate`, `tenant.create`, `tenant.provision`, `tenant.bind_realm`, `tenant.grant_first_admins`, `tenant.install_default_modules`, `tenant.notify_admin` (T-2727 V8) |
| `lib/letflow/platform_functions/guard.ex` | the RUN-TIME fence: the tenant (INV-10), the catalogue entry, exclusive step routes, foreign sources, the signature, and the activator's CURRENT permission (a loss flags the row `needs_reactivation`) |
| `lib/letflow/definitions/graph.ex` | graph validation refuses a `platform_call` node that also carries `endpoint`, `service_id` or `script_key` with `:conflicting_platform_call_routes` |
| `lib/letflow/definitions/platform_calls.ex` | the ACTIVATION fence: the platform tenant, exclusive step routes, the entry, the activator's permission, the argument shape, the input source classes (the human-task inputs AND the foreign sources) |
| `lib/letflow/definitions/start_permission.ex` | the START permission of a definition, derived from its entries and from the entries of the SUB_PROCESS children it starts |
| `lib/letflow/audit.ex`, `lib/letflow/audit/entry.ex` | the `actor_kind` of an audit row: `user` against `system` |
| `lib/letflow/routers/platform_functions.ex` | the read route `GET /api/v1/platform-functions` (`:TenantsManage`); the only route the catalogue has; the catch-all `authz_unmatched(:platform_prefix)` answers an unmatched sub-path (the uniform 403 for a non-operator, the zero-detail 404 for the platform tenant's operator) instead of raising |
| `lib/letflow/engine/write_targets.ex` | the read keys of a catalogue call join the write-target keys: a completion body may not carry them (the T-2430 rule, extended) |

The `platform_call` step is a SERVICE_TASK attribute, the fourth route of that node kind next to the HTTP endpoint, the catalogue
service and the Lua script: `attributes["platform_call"] :: %{"function" => name, "args" => %{arg => %{"var" => v} | %{"const" => j}}}`.
A `const` is the third, designer-fixed source described in (b): it is accepted for any declared input and is signed inside the graph,
fixing the value at activation time rather than start time. The routes are mutually exclusive on one node: a platform-call node carrying
any of `endpoint`, `service_id` or `script_key` is invalid.

The read route's body publishes an entry's key composition under `idempotency_inputs` -- the input names that make a repeat the same
call -- and never under the name of the CALLER's idempotency key: that key belongs to `Letflow.Idempotency` alone, and the AC5 guard of
`test/letflow/idempotency_test.exs` scans every source file for it.

## The one code a company tenant ever sees

A company tenant may not carry a `platform_call` step at all. Every path that touches such a definition -- the write path of a draft
(and therefore the import), the UPDATE path (PUT and PATCH), the designer's validate route, the activation, the promotion -- answers
`:platform_call_not_allowed`, the same answer whether the function exists or not, and the same 422 at the HTTP surface. A stranger may
not learn which platform functions exist (INV-5).

The rule is checked where the graph is written, and a SCAN TEST (`test/letflow/definitions/platform_call_write_paths_scan_test.exs`)
lists every entry point that writes a definition row and fails when a new one appears without the check -- so "one path forgotten" cannot
come back.

## Tests

| # | Abuse case | Test |
|---|---|---|
| S1 | a `PROCESS_DESIGNER` of the platform tenant activates a version with a platform call | `test/letflow/definitions/platform_call_activation_authority_test.exs`: refused; `PLATFORM_ADMIN` activates; the rollback path runs the same check |
| S2 | a human task writes the key the platform call reads | `test/letflow/engine/platform_call_completer_refused_test.exs` (the completion is refused with the 422 `output_refused`) and `test/letflow/modules/write_target_sources_scan_test.exs` (the scan covers `platform_call`) |
| S3 | a company tenant carries a platform call | `test/letflow/definitions/platform_call_company_tenant_refused_test.exs` (validate, import, activation, promotion) and `test/letflow/engine/platform_dispatch_tenant_guard_test.exs` (a forged dispatch row in a company schema) |
| S4/S5 | a company user, or a platform user without the permission, starts the definition | `test/letflow/engine/platform_call_start_permission_test.exs`: the answer for an unknown definition |
| S9 | the `activated_by` document is edited, or the activator lost the permission | `test/letflow/definitions/platform_call_activator_signature_test.exs`: the tampered MAC is refused; a revoked role refuses the call and flags the row `needs_reactivation` |
| S13 | run-time catalogue tampering | `test/letflow/api/platform_catalogue_has_no_write_route_test.exs`: the route inventory holds one GET under the catalogue's mount and no write method |
| S13 (read route) | a company tenant learns which platform functions exist | `test/letflow/routers/platform_functions_test.exs`: the platform admin of the platform tenant reads the catalogue; a company administrator and a company tenant whose stored token still carries `PLATFORM_ADMIN` are refused the uniform 403, and the refusal names no function |
| catalogue shape | an entry drifts from the contract the designer reads | `test/letflow/platform_functions/catalog_test.exs`: the compiled chain, the platform atom, the platform-tenant flag and the EXACT key set of the entry map; compile-time validation refuses a write-like entry with a `:person` input while allowing one on a read-only entry |
| S3 (the write paths) | a company tenant PUTs or PATCHes a platform call into a draft | `test/letflow/definitions/platform_call_write_path_refused_test.exs`: create, PUT and PATCH answer the one fixed code (422) and store nothing |
| S2 (the foreign sources and dual-route exploit) | an inline HTTP, script or sub-process node overwrites the value the catalogue call reads; one node declares both `platform_call` and another route | `test/letflow/definitions/platform_call_foreign_source_refused_test.exs`: graph validation, activation and dispatch refuse mixed routes with `:conflicting_platform_call_routes`; a dual-route node still triggers `:platform_call_foreign_source_refused` beside a write-like call |
| the start of a parent | a platform PROCESS_OPERATOR starts a parent whose sub-process child calls `tenant.create` | `test/letflow/engine/platform_call_subprocess_start_refused_test.exs`: the answer for an unknown definition, nothing written; the child's own activation fails closed |
| S11 (the audit actor) | a lifecycle row says nothing about who did it | `test/letflow/definitions/definition_audit_actor_test.exs`: a person's row says `user`, a non-HTTP caller's row says `system`; EVERY HTTP lifecycle route is driven through the real router and writes the caller's row -- create, IMPORT, activate, reactivate, deactivate, archive and DELETE (T-2598, the pilot's guardrail gap G15, completed the proof of the routes T-2588 had wired); a system caller (the reactivation marker) and a module install write `system`, and the module install's row names the module that shipped it |
| "one path forgotten" | a new definition write path skips the platform-call check | `test/letflow/definitions/platform_call_write_paths_scan_test.exs`: every entry point is classified and reaches the check its class demands; insert, changeset update (`update`/`update!`), update-all and delete writes are all derived |
| "one path forgotten" (the actor) | a new definition write path writes its audit row without the caller | `test/letflow/definitions/definition_audit_actor_paths_scan_test.exs`: the audit-writing context functions and the router paths that call them are derived from the AST, and every router path carries the actor its context function demands; a router path that reaches a writer which writes NO actor (the system class -- module code, a seed task, the reactivation marker) fails the scan, because a person made that request; the scanned ROOT may not shrink either -- every module of the definitions tree that writes a definition audit row is in it, or the scan says so |
| the start over the route | the caller's authority never reaches the start gate, and the pilot's process can never be started | `test/letflow/routers/platform_call_start_route_test.exs`: over the real `POST /api/v1/instances`, the platform tenant's PLATFORM_ADMIN starts the definition (201); a platform user without the entry's permission and a company tenant's administrator get the answer for an unknown definition, and nothing is written |

## Amendment 2026-11-24: the system-authority start (design T-2734, build T-2727)

Decision (e) refuses every start that has no person behind it (`StartPermission.check/3`: a nil `auth_context` gets the
answer for an unknown definition). Two of the four tenant-creating paths of gap G17 have no person behind them: the
provisioner mount `POST /admin/v1/tenants` (decision 0072, QA only) and the self-service signup. The PM ruled on
2026-11-24 that they start `platform.register_tenant` through a NARROW system authority, under five conditions:

1. it is bound to this ONE definition name (`platform.register_tenant`), in the platform tenant, and only to a version
   whose catalogue calls need exactly `:TenantsManage`, which starts no SUB_PROCESS child, and which carries the v2
   start contract. Any other definition, version or tenant gets the answer for an unknown definition, and nothing is
   written;
2. its `instance.create` audit row says `actor_kind: system`, with no actor id, and names the calling route
   (`started_via`);
3. no value from a request is trusted as identity or permission: the server builds the authority value after its own
   authentication (the provisioner credential class, or the signup's verified row), from a closed route list, and no
   request field can make one;
4. today's rate and abuse limits stay in front of it: the credential limiter, the body cap, the request validation,
   and the demo cap with the two daily budgets. The cap and the budgets answer 409 before any instance starts. They are
   kept race-safe by a reservation row (`tenant_admissions`) that is written under the existing cap lock;
5. the change runs the security and security_deep gates. Every file it touches is already under a sensitive path.

Decision (e) is otherwise unchanged: a PERSON still needs the entry's permission in the platform tenant. The system
authority is not a role, holds no permission atom, and cannot be reached from a route that has a user. A source-scan
pin keeps its constructor and its start function inside `Letflow.TenantProvisioner`. The design, with the step table
(failure and repeat per step), the start key and the 202 + poll consumer, is `docs/platform-register-tenant-v2.md`.

## Update 2026-11-25: the system-authority start is built (T-2727, gap G17c)

The five conditions of the amendment above are code now. This is an Update of the amendment, not a new decision.

* **C1 -- one definition.** `Letflow.PlatformProcesses.SystemStart` is a struct with ONE constructor, `for_route/1`, over the
  closed list `[:admin_v1_tenants_create, :signup_provisioning]`. `Letflow.Definitions.StartPermission.check/4` admits it only
  when ALL hold: the definition's name is `platform.register_tenant`; the start prefix is the platform prefix; the derived
  permission atoms are exactly `[:TenantsManage]` and so is the declared one; the definition starts no SUB_PROCESS child; the
  definition declares the v2 variables `requested_tenant_id`, `tenant_type` and `notify_admin`. Anything else, and any value
  that is not a `%SystemStart{}`, answers as an unknown definition and writes nothing.
* **C2 -- audit.** The `instance.create` audit row of a system start carries `actor_id: nil`, `actor_kind: "system"` and
  `started_via` (the route) in `after_state`. The engine start opt is `system_start:`; only the start gate and the audit row read it.
* **C3 -- no trusted value.** The start variables are chosen by `PlatformProcesses.register_tenant_system_variables/1`; no request key
  names an actor, a role or a route. `admin_email` is data (the grant stays pending until the first sign-in).
* **C4 -- limits in front.** The front gate (demo cap, both budgets, the `tenant_admissions` reservation) and the route rewire are the
  consumer half (T-2728, G17d); this change adds the table and the step that reads it, and rewires NO route.
* **C5 -- gates.** Every touched file is under a `[sensitive]` prefix.

This keeps today's behaviour behind the definition: **no new way to create a tenant.** The one-definition restriction applies to the
NEW system-start authority only (`system_check` in `start_permission.ex`: one definition name, the platform prefix, an exact
permission set, no child). The retained creation paths are unchanged: `TenantProvisioner` still calls
`Identity.create_provisioned_tenant` directly, and the dispatcher and `Guard.authorize_dispatch` check tenant, signature and
permissions without restricting the definition name. This change adds no restriction to those paths and no new one beside them;
`tenant.create` is a further caller of the same primitive, reachable only from an active, signed definition in the platform tenant. A source-scan pin (`system_start_callers_test.exs`) keeps `SystemStart` and `start_register_tenant_system/3`
inside the allowed files.

## Amendment 2026-11-29: the start form is a start source (T-3301, PM ruling D-220, part 1a)

Owner requirement D-219: the "Register tenant" menu entry STARTS an instance, and the tenant's data is typed in the first task
of it. Decision (b) refused exactly that (`:platform_call_input_source_refused`). It is amended NARROWLY; PM ruling D-220 chose
this over keeping (b) unchanged.

**What changes.**

1. Only the one start_form HUMAN_TASK counts as a start-class source. It is the node `Graph.start_form_node_id/1` answers: the
   only node marked `start_form: true`, a HUMAN_TASK, the step START leads to -- directly or through ONE exclusive gateway -- and
   entered once: nothing but START enters it or that gateway, so the process can never come back to it. The variables it
   declares (`completer_inputs`, `form_schema` properties) may feed a write-like call, and a step may declare it writes one of
   them (as it may overwrite a start variable). EVERY OTHER HUMAN TASK STAYS REFUSED, also for a key the start form declares
   too. Any doubt about the shape means no node is trusted.
2. Completing that task needs the completer to hold, AT THAT MOMENT, every platform permission the definition's calls need
   (`:TenantsManage`, platform tenant), whatever made them the assignee. It is checked twice
   (`Letflow.Engine.StartFormAuthority`): the person's database roles inside the completion transaction (every caller of
   `Engine.complete_task/3`), and the roles of the request's credential at the route. It applies to every node marked
   `start_form` in a graph with a platform call. It fails closed (no actor, unknown function, unreadable snapshot), and the
   answer is the missing task's (INV-5): nothing is written.
3. CHK-31 accepts ONE exclusive gateway between START and the start-form task.

**What does not change.** The foreign-source rule, the exclusive step routes, the start permission, the signed activator, the
dispatch guard, the completion refusal of every other read key (422 `output_refused`), and the `module_call` fence (a start
form is no source there).

**Residual risk.** The values are now typed after the start by a holder of the permission who need not be the starter, so the
audit trail of "who chose these values" is the task completion, not the start event.

## Amendment 2026-11-29: the taint through a read-only step (T-3353)

Decision (b) carries the T-2430 rule by input source class: "a write-like input of a catalogue call reads only start variables or
earlier platform-step outputs, never a human task's completer". The rule compared the NAMES of the variables, so it did not ask
where a value CAME from. A read-only step may read a person's value -- that is intended, the read step is where the value is
checked -- but the value it computes may not reach a write-like call one step further:

    start -> human task (writes "slug")
          -> platform.validate_registration (reads "slug", writes "normalized_slug")
          -> tenant.create (reads "normalized_slug")

The chain meets "earlier platform-step outputs" and defeats "never a human task's completer": the completer of the human task
decides what the platform writes.

**What changes.**

1. The taint flows through the graph: a human task writes `k`; a read-only catalogue step reads `k`; that step writes `o`; a
   write-like call reads `o` -- refused with the SAME code as the direct case (`:platform_call_input_source_refused`), because the
   source of the value IS a person either way. The set is closed over the graph, so a chain of read-only steps is closed too. A
   graph with no read-only step, or a read-only step that reads no person's value, taints nothing.
2. The rule runs at every switch-on door -- activation, reactivate, version rollback and promotion apply, the same four paths the
   other fences of this record run -- and at dispatch (the dispatch guard re-checks the graph it is about to run, so a version
   switched on before the rule existed is refused too).
3. The `module_call` fence asks the same rule of the same graph: the taint is a property of the GRAPH, so a read-only step of
   either kind may carry the value into a later step of either kind. The module fence keeps its own list of human tasks (a start
   form is no source there), so it asks for the taint without the exemption.
4. The ONE start form (the amendment above) is not a taint: its values are typed by a person who holds the calls' permissions, so
   they stay a start source.

**What does not change.** The foreign-source rule, the exclusive step routes, the start permission, the signed activator, the
dispatch guard, the completion refusal of every other read key (422 `output_refused`), and the direct source rule (a write-like
call still reads no variable a human task may write directly).

**The class, not the example.** The carriers are the READ-ONLY entries of the compiled catalogue that have outputs: today
`platform.validate_registration` and `definition.promote_check` (`tenant.validate` is read-only but produces no output, so it
carries nothing). The test reads the catalogue instead of naming the entries, so a new read-only entry with outputs joins the
class automatically. The class and its tests are in row A17 of `docs/g2-source-class-table.md`.

## Amendment 2026-11-29: module families -- the authority of a `module_call` (T-3046, D-204 task P3)

Decisions (b) and (e) were written for the PLATFORM family. A MODULE family step, `attributes["module_call"]`
(`docs/design/module-process-conversion.md` section 1.4; built by tasks P1, P2a and P2b), follows the same idea with one
difference in the tenant rule and one in who may start. This amendment is the authority model as built. It changes nothing
for `platform_call` steps and nothing for `module_writes` lines, which keep the owner stamp.

**Who may switch a version on.** The activator must hold the permission of EVERY module entry the graph calls, in the
definition's own tenant (`Letflow.Definitions.ModuleCalls.violations/4`, on activate, reactivate, version rollback and
promotion apply). The module must be installed in that tenant with the compiled manifest hash
(`Letflow.PlatformFunctions.ModuleTenantRule`). The rule is "the module is installed here", not "platform tenant only".

**How the activator is signed.** The same `activated_by` document and per-tenant HMAC as for a platform call
(`Letflow.Definitions.ActivatedBy`), bound to the row's id, version and graph. For a `module_call` it records the user id,
the entry permissions the activator held, `module_functions`, and for a posting entry `ledger_consent_nodes` and the
credential kind.

**What replaces the owner stamp and the body hash.** At every run, inside the entering transaction
(`Letflow.Engine.ModuleStep.authorize/4`): the compiled entry exists; the pinned graph still obeys the source rules; the
definition is not flagged and the document's signature verifies; the document records this function and its permission;
the activator is an active user who holds the permission NOW; the module is installed with the compiled manifest. The
columns `owner_module`, `owner_module_version`, `owner_manifest_hash` and `owner_body_hash` are not read for this
decision, so a tenant may draw or edit the graph. What a call writes is still bound by the function body to engine-owned
data of the instance; the definition decides the order of steps, never the document.

A permission found missing at a run marks a TENANT-OWNED definition `needs_reactivation`
(`activator_lost_catalogue_permission`, after the refused command rolled back), as for a platform call: new starts are
refused, and a person who holds the permission reactivates it, which also heals the waiting instances. A module-owned row
is not marked (see the residual risks of this amendment).

**Who may start.** Only the module's start code (`Letflow.Engine.create/2` with `module_start: true`, set by no route).
A definition is MODULE-ONLY when its own graph, or that of any SUB_PROCESS child it starts (transitively, the active
version of each child), has `module_writes` or a `module_call` (`Letflow.Engine.WriteTargets.module_only?/2`). The public
route, the startable list, a scheduled job and every other caller get the answer for an UNKNOWN definition (INV-5), and
nothing is written. For a module start the caller is not asked for the entry permissions of the definition's OWN steps:
the activator's signed authority covers them. A child's requirements are still asked of the starter.

**The `:420` fence and what stays refused for a tenant parent.** Neither fence of
`lib/letflow/engine/sub_process.ex` is weakened:

| Case | Answer | Where |
|---|---|---|
| a child with `module_writes` under a parent that lacks the same module's stamp | refused as an unknown definition (unchanged) | `refuse_module_only_child/4` |
| a child with a `module_call` (or `platform_call`) under ANY parent, tenant-made or module-stamped | refused (unchanged); no child is written: a start that reaches it fails, a waiting parent lands in ERROR | `refuse_platform_call_child/1` |
| a public start of a parent that reaches such a child | unknown definition, nothing written (extended here to `module_call`) | `module_only?/2` |
| a task completion that sets a variable a child's call reads | 422 `output_refused` | `WriteTargets.refused_keys/4` |
| a tenant-made or edited definition with a `module_writes` line | refused at activation, `module_write_stamp_missing` (unchanged) | `Letflow.Definitions.ModuleWrites` |
| a write-like `module_call` beside a sub-process, an inline HTTP or a script step | refused at activation and at run | `ModuleCalls`, foreign-source rule |

For a `module_call` child the replacement of the same-module rule ("the parent's activator holds every entry permission of
the child") is NOT built: it belongs to task P7, behind owner question Q13. Until then the child stays refused outright.
P7 may not lift `refuse_platform_call_child/1` without it.

**Residual risks of this amendment.**

* `module_start: true` does not name the starting module. A module's start code starts the active definition of a name,
  and the signed activator of that version decides which functions run. The person who starts needs the route's
  permission, not the entry's: this is the intended delegation.
* The issue routes of stock and assets still start only their own STAMPED definitions (`ensure_active`). No shipped
  definition carries a `module_call` yet; each conversion task changes its module's start check.
* The module's system activator (`Letflow.Modules.ProcessActivator`) holds no entry permission, so it cannot switch on
  a definition with a `module_call`, and a module-owned definition activated by a person who later loses the permission
  stays refused until the permission is restored. The first conversion that ships a `module_call` in a pack must settle
  this activator path. (Settled narrowly by amendment C, 2026-12-01.)
* A lost permission is found at the next run, not when the role changes (the role writers reconcile
  `EntitiesRecordsWrite` only).

**The core calls and the approval before a posting (T-3048, D-204 task P4).** Two `module_call` entries belong to no
module (`approval.four_eyes_required`, `approval.record_self_approval`). They carry no permission: the version is still
signed by an activator who must be active at each run, and what the CALLER of a command must hold is the
`required_permission` of the approval task the call names. A version in which a ledger-posting `module_call` can be
reached without that task or the four-eyes gateway is refused at activation, and the posting checks the instance's own
approval again when it runs (`docs/design/module-process-conversion.md` section 2.4). Tests:
`test/letflow/engine/module_call_approval_test.exs`.

Tests: `test/letflow/engine/module_call_authority_test.exs` (AUTH-1..AUTH-4),
`test/letflow/engine/module_call_runtime_test.exs`, `test/letflow/definitions/module_calls_test.exs`.

## Amendment 2026-11-30: a `module_call` beside a SUB_PROCESS that merges nothing (T-3449, gap G2-A)

Dated 30 Nov 2026, PM decision D-228 (the PM decides on its recommendation while the owner's veto stays open, as D-220).

**Old text, kept.** Decision (b): "No write-like input may come from a FOREIGN SOURCE either: a graph that carries a
write-like catalogue call carries no inline HTTP service task, no script-bound one and no sub-process, because such a node
merges its own output into the same instance variables and could overwrite the value the call reads." The module-family
amendment of 2026-11-29 applies the same rule to a `module_call` (`:module_call_foreign_source_refused`). Both texts above
are unchanged; this amendment narrows the second one only.

**Reason.** The rule is about a node that merges its output into the instance variables. A SUB_PROCESS node whose
`interface` declares no outputs merges nothing back (`Letflow.Engine.SubProcess.build_parent_merge_variables/2`), so it
cannot overwrite anything: the argument the notification step's exemption already makes. Without the narrowing a composite
process (a write-like step beside its child processes) cannot be switched on.

**What changes.** In the `module_call` fence only, a SUB_PROCESS node is not a foreign source when ALL of these hold:

1. the node has an `interface` attribute that is a JSON object;
2. that object declares `"outputs": []` explicitly;
3. the interface parses with no violation (`Letflow.Definitions.SubProcessInterface.parse_interface/2`).

Anything else FAILS SAFE and stays refused: no interface (the child then merges EVERYTHING), an omitted, malformed or
non-empty `outputs`, a malformed `inputs`. The rule is one function (`Letflow.Definitions.ModuleCalls`), asked at the four
switch-on doors and again by the run-time guard on the pinned graph (`Letflow.Engine.ModuleStep.authorize/4`). The
interface is an attribute of the PARENT's node, inside the signed graph, and the same attribute the completion merge
reads, so the child's own definition (and a later version of it) does not enter the decision.

**What does not change.** The platform-call rule of decision (b): a write-like `platform_call` still sits beside no
SUB_PROCESS at all. Inline HTTP and script service tasks stay foreign sources for both families. The input source rule,
the taint rule, the entry-path rule (a `module_call` entered from a sub-process is still refused), the signed activator and
the fence of a module child are unchanged.

## Amendment 2026-11-30: the outputs of a `module_call` (T-3451, gap G1-A)

Dated 30 Nov 2026, PM decision D-228 (the PM decides on its recommendation while the owner's veto stays open, as D-220).

**Old text, kept** (as built, P2b: `docs/design/module-process-conversion.md` section 3.2 and
`Letflow.Definitions.ModuleCalls`): "A write handler returns only a `Multi`, so a step produces no output value: a declared
`writes` is refused (`module_call_writes_unsupported`). The `outputs` of section 1.3 (`postable`, `entry_id`) need an
output channel in the handler contract first." This amendment narrows that refusal.

**Reason.** A composite process needs the identity of what a module step created (the variables of its next child's
start). The manifest already declares the handler's `outputs` and the manifest hash already covers them.

**What changes.**

1. A handler whose registration declares `outputs` may answer `{:ok, multi, outputs}`. The three-element answer of a
   handler that declares none stays a contract violation. On the `module_writes` route the values are discarded.
2. A `module_call` step may declare `"writes": {name: type}`, ONLY for names the entry declares as outputs, each with the
   type the typed step mapping calls it (`uuid` is `string`). Refused with `:module_call_writes_unsupported` at the
   switch-on doors and again at run on the pinned graph: any other shape or name, a reserved `_sys` name, a name in the
   `completer_inputs` or `form_schema` of ANY human task of the graph, and any `writes` on a posting entry
   (`:ledger_post`).
   A CORE step (`approval.four_eyes_required`) keeps its older shape: it declares exactly the entry's outputs, each
   with the entry's own type name (the typed step mapping's spelling of rule 2 applies to module entries only; the one
   core output is a `boolean`, the same in both). The rule on the names a human task may write applies to it too, with
   the same refusal at the same two places.
3. The values merged are the handler's answer cut to the declared names (`Letflow.Engine.ModuleOutputs`): each of the
   declared type, JSON-native, all together within 65 536 bytes. A reserved key anywhere in the answer, a wrong type or an
   oversize value refuses the whole command (422 `validation_failed`, audit detail `output_rejected`); nothing is
   written. A declared name the handler does not return is not written.
4. They travel the existing path: merged by `VariableMerge.merge/5` before the token leaves the node, and stored as
   `decoded_body` of `SERVICE_TASK_COMPLETED`, which replay folds verbatim. NO new event type.
5. Because a gateway and a child's start variables read the values, the call of a step with `writes` is built BEFORE the
   token moves on, in the same transaction, from the variables as they were when the step was entered, and the apply
   appends that same build: the handler runs once. A posting entry is excluded because a posting is built after the
   apply's ledger pre-lock. A step without `writes` runs as before.
6. An output is engine-owned. A task completion that sets a key any `module_call` step of the pinned graph writes is
   refused (422 `output_refused`), with no `completer_inputs` exception.

**What does not change.** The input source rule, the taint rule of T-3353 (the output of a read-only step that read a
person's value stays tainted), the refused read keys, the foreign-source rule, the exclusive step routes, the entry-path
and approval-path fences, the signed activator, the module-only start, the refusal of a module child, and the whole
platform-call side. No shipped definition declares a `module_call` with `writes` and no shipped handler returns outputs.

**Residual risk.** An output is whatever the compiled handler answers; it carries no restriction label (decision 0062),
so a handler that returned a value it read from a restricted field would show it to whoever may read the instance's
variables. Each handler that starts returning outputs is reviewed for that. Tests:
`test/letflow/engine/module_call_outputs_test.exs`, `test/letflow/engine/module_outputs_test.exs`.

## Amendment 2026-11-30: a `module_call` handler reads the COMPLETED TASK's output (T-3455, gap G1-A part 2)

Dated 30 Nov 2026, PM decision D-228 (the PM decides on its recommendation while the owner's veto stays open, as D-220).

**Old text, kept.** Decision (b), carried over to the module family: "a write-like input of a catalogue call reads only start
variables or earlier platform-step outputs, never a human task's completer" (the T-2430 rule by input source class). Every
module entry's input is source class `:start` (`Letflow.PlatformFunctions.ModuleFamily`), so the activation refuses a
`module_call` step whose argument names a variable a human task of the graph may write (`:module_call_input_source_refused`,
`Letflow.Definitions.ModuleCalls`; probe A of T-3023). Both texts are unchanged: this amendment adds a READ, not an input.

**Reason.** The maintenance step "record done" takes the text "work done" that a person types in the completer's form. Under
the rule above the step cannot take that text as an argument, so the module function had no way to reach it: the value of a
person was unreachable from a `module_call` step (GAP 1 of the pilot's conversion). Option (a) -- the PM's recommendation, now
decided -- is that the HANDLER reads the value from the SAVED record of the completed task (engine-owned data), so a person's
value reaches a write only through saved data (D-222). Option (b), one declared `:person` input that never chooses the target,
was not taken; the rule stays.

**What changes.**

1. A new platform read: `Letflow.Entities.HandlerWrites.completed_task_output/2`, the handler-facing facade of
   `Letflow.Engine.CompletedTaskOutput.read/3`. It answers the SAVED completion values of a named HUMAN_TASK of the
   CONTEXT'S OWN instance, cut to that task's DECLARED FORM KEYS (the `properties` of the form schema the task was activated
   with): `{:ok, map}`, `{:error, :not_found}` (no task of this instance answers to that node id), `{:error, :not_completed}`
   (the task is not completed), `{:error, :invalid_write_command}` (a context the platform did not build) and `{:error,
   :dry_build}` (the ledger pre-step).
2. The bound: the instance is the context's own (never an argument of the handler's call) and the tenant is the context's
   schema, so another instance's and another tenant's task are out of reach (INV-1, INV-5). The task must be COMPLETED, and a
   value whose variable name carries a restriction label (decision 0062) is not returned: the platform cannot know the
   restriction set of the handler's own target, so it hands over no labelled value (the rule the arguments of a call follow).
3. The step names the task it reads: the node id is an ARGUMENT of the call, so the DEFINITION names it (a `const` in the signed
   graph). The definition's args still carry NO person value: a `var` that names a value a human task may write is still
   refused (`:module_call_input_source_refused`), and the taint rule of 2026-11-29 (T-3353) is unchanged.
4. The read is a read: no lock, no write, no ledger table, the value is a fact and never authority. The handler bounds the
   value itself (length, type), as the decision says.

**What does not change.** The input source rule of decision (b) and of the module-family amendment, the taint rule (T-3353),
the foreign-source rule, the exclusive step routes, the entry-path and approval-path fences, the signed activator, the
module-only start, the refusal of a module child, the `module_writes` route (a handler on the human task itself keeps taking
the completer's own output variables as its arguments), and the whole platform-call side.

**Residual risk.** The read may name ANY completed human task of the instance, not only the one the step follows: the
platform does not check the position of the node in the graph. What it returns is the instance's own tenant data, so the
reach stays inside the tenant; a module that must read one particular task checks the answer itself. A value a handler READS
is DATA, never authority: the target of a write stays bound to the engine-owned data of the instance, so the conversion slice
that uses this read (the maintenance pack) states the rule for its own handlers -- a value read from a completed task may be
written into a field, never used as the identifier of a record to write. The read runs synchronously, in the process that
runs the handler, so its queries use that process's open transaction connection: the read is part of the enclosing
transaction and sees the writes that transaction made before it (the completion of the task the step follows among them). It
takes no row lock, so a fact it returns may be stale by the time the transaction commits. The label cut fails OPEN when the
instance has no projection row (no labels, so nothing is filtered): the schema forbids that state -- a `tasks` row carries an
`instance_id` that references `instance_projections` (`on_delete: :restrict`), so a completed task always has its projection
row -- and a value a human typed carries no labels (decision 0062 R9), so no restricted value reaches a handler that way.

**Tests.** `test/letflow/engine/module_call_completed_task_output_test.exs` (A1 a handler reads the saved output of an earlier
task of its own instance; A2 the read reaches the own instance and the own tenant only; A3 a task that is not completed answers
nothing; A4 the rules of 0094 (b) are unchanged), and the handler-purity scan of the new call in
`test/letflow/entities/handler_writes_callers_test.exs`.

## Amendment B, 2026-11-30: the actor of the module-call handler context (T-3457, D-228)

Dated, narrow amendment on the PM's decision of 30 November 2026 (D-228); the owner's veto stays open, as in D-220. It changes
attribution only.

**Old behaviour, kept here as history.** The context of a service-origin handler call carried the platform sentinel
(`EventStore.platform_actor_id()`) as `actor_id`, and a `module_call` step is applied as a service step. So a person's task
completion that entered the step ran the handler with `ctx.actor_id` = the sentinel, while the step's audit rows and its
`SERVICE_TASK_COMPLETED` event already named that person.

**Reason.** A handler stores "done by" and "closed by" from `ctx.actor_id` (the maintenance handlers). On the `module_call`
route those fields held `00000000-0000-0000-0000-000000000002` instead of the person who did the work (inbox #691 of T-3023,
gap 2; probe B).

**Decision.** For a `module_call` step that FOLLOWS A HUMAN TASK of the same instance, `actor_id` of the handler context is the
person who completed the task whose completion led to the step. The engine reads that person from `completed_by` of the task
row it saved in the same transaction: never from a request body, a variable or an argument, and never from another instance.
Every `module_call` step of the chain that one completion enters carries the same person, a step built before the apply (one
with `writes`) and the ledger dry build included. A step with NO human task before it -- one the START entered -- keeps the
platform sentinel, although its audit rows go on naming the caller of the start.

**What follows from the same field.** The writes the handler makes name the same person: the entity events of its records, the
actor of a ledger entry it posts, and the actor stored with a record-trigger outbox row those writes enqueue.

**Authority stays with the activator.** The actor is a fact, never a grant. `subject_id` and `activator_id` stay the signed
activator; the signature, the activator's current permission, the tenant rule, the type access and field restrictions (asked of
`subject_id`), the ledger authority (asked of `subject_id`), the input-source rules and the approval fences are unchanged. A
completer without the entry permission is not given it by being the actor, and a completer who holds it lends nothing to an
activator who lost it.

**What does not change.** The HTTP and script service-task routes keep the sentinel; `module_writes` on a human task keeps its
completer context; the step's instance events and audit rows are as before; `approval.record_self_approval` already named the
completing person. No stored row is rewritten.

**Tests.** `test/letflow/engine/module_call_runtime_test.exs`: B1 the completer (not the activator) in the handler context,
ordinary, prebuilt and consecutive calls, and on the record events; B2 the sentinel for a step the start entered; B3 two
instances each name their own completer, forged output variables ignored; B4 a completer without the permission is the actor
and gains nothing; B5 a completer with the permission does not replace an activator who lost it.
`test/letflow/engine/module_call_approval_test.exs`: the self-approval audit row and the ledger entry name the person who
submitted, the ledger subject stays the activator.

## Amendment C, 2026-12-01: the system activator signs a module's own unmodified shipped definition (T-3555, D-228)

Dated, narrow amendment on the PM's decision of 1 December 2026 (option (a) of inbox #721); the owner's veto stays open, as
in D-220. **Old text:** the residual risk of the module-family amendment above (the system activator "cannot switch on a
definition with a `module_call`"). **Reason:** nobody could switch such a shipped definition on automatically.

**What changes** (`Letflow.PlatformFunctions.ShippedModuleAuthority`, asked at activation and at every run):

1. The system activator's signature may cover a `module_call` only when the definition ROW carries the whole owner stamp and
   the stamp's body hash EQUALS `graph_hash` of the row's graph: the module's own, unmodified shipped definition.
2. Only for entry permissions of THAT module, declared by it; never a core (platform) permission or another module's. One
   entry the row does not cover means no permission at all; a claim of the authority map is replaced.
3. `Letflow.Engine.ModuleStep` accepts the signature only for such a row, with the system user still as created and without a
   role; it never judges that user by roles. A core call under this signature needs the shipped row too.

A tenant or promoted copy, a graph changed under its old stamp, a stamp copied onto another graph or naming another module,
and a re-versioned or rolled-back row that does not match its stamp are refused. The module must still be installed.

**Unchanged:** the activator holds NO role; the signature and what it covers; the source, output, taint, entry-path and
approval-path rules; the module-only start; a person's activation; the platform-call family.

**Residual risks.** A LEDGER POSTING stays refused (`Letflow.Ledger.Authority` asks the subject's own roles and credential).
A `module_call` CHILD of a parent signed this way stays refused (the SUB_PROCESS fence asks by role). The call's writes are
judged by the type and field restrictions of a user with no role. The stamp columns are outside the signature's MAC; the row
condition trusts them as the `module_writes` route does (written by a module install only, then guarded by a trigger).
Tests: `test/letflow/engine/module_call_system_activator_test.exs`.

## Residual risks, stated plainly

* A stolen `PLATFORM_ADMIN` session can do everything the platform admin can, now also through a definition. The audit actor and the
  signed activator make it VISIBLE; they do not prevent it.
* A SUB_PROCESS child that calls a platform function is refused outright until the server-side caller is propagated to the child's own
  activation (gap G3/G17). The parent's start already refuses a caller without the entry's permission, so the child is unreachable for
  the wrong caller; what the refusal costs today is that a platform admin cannot use such a child either.
* A `platform_call` step ran nowhere when this record was written. Amendment 2026-11-24 (T-2703, gap G1): the engine now runs it. On
  entering the node the engine arms the `platform_step_dispatches` row inside its own transaction and parks the instance; a worker
  (default off, env `LETFLOW_START_PLATFORM_STEP_RUNNER`) runs the due rows of the platform schema OUTSIDE every transaction under the
  fence of this record, re-checked at every attempt; the outputs are cut to the node's declared writes; a failure after the retries
  puts the instance in ERROR with an EXECUTION_ERROR event and a DLQ entry of type `platform_step`, whose retry resumes it once.
  A result the engine refuses to apply is landed the same way, and the runner recovers outstanding rows of any age; every state and
  event of the dispatch is in the state table of `docs/platform-steps.md`. The decision above is unchanged. The residual risk that
  remains: the tenant-creating routes still call the code directly until gap G17 (T-2704) makes them start the definition.
* The start permission is DERIVED from the definition's catalogue calls. An explicit per-definition `start_permission` (a column) comes
  with the screen that starts the pilot's process (gap G3); until then the derived rule is the floor.
