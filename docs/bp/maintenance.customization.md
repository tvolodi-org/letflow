# Maintenance: customization audit (what a tenant can change today, and the gaps)

Follow-up of `docs/bp/maintenance-practice.md` (T-3896) and companion of `docs/bp/maintenance.md` (T-3987, BA,
3 Dec 2026, docs only, no code changed, nothing run on QA). Rule D-251/D-252: the CORE of a module follows the
books; tenant customization is the PREFERRED route, not an absolute one; a deviation that cannot live in a
tenant is stated with its reason and flagged OWNER.

Revision read: origin/main at 4c64b8da6 (read with `git show origin/main:<path>` / `git grep ... origin/main`).
Every `file:line` below was read at that revision; lines move, so grep the symbol next to the line.

## Sources (what "the books" say)

No source was opened in this session. All are named from knowledge and every clause-level claim is UNVERIFIED;
no clause number is relied on.

1. ISO 55000:2014 / ISO 55001:2014, asset management (overview, requirements): work on an asset is planned,
   recorded and traceable to the asset. UNVERIFIED (clauses).
2. EN 13306:2017, maintenance terminology: corrective maintenance, maintenance task, work order, failure/fault
   vocabulary. UNVERIFIED (clauses).
3. Palmer, *Maintenance Planning and Scheduling Handbook* (McGraw-Hill; edition UNVERIFIED): request,
   prioritisation, planned order, execution, completion report, approver separate from executor; priority is
   set by the business, not fixed by the tool. UNVERIFIED (page and chapter).
4. ISO 14224 (collection of reliability and maintenance data): failure data such as failure mode and cause.
   Named as a pointer only; its content was not checked. UNVERIFIED.

## What a tenant has today (the customization points that exist)

| # | point | where (file:line) | who may change it | what it cannot change |
|---|---|---|---|---|
| P1 | The module is installed or not for the tenant | install route; flag read in `lib/letflow/modules/maintenance/flag.ex`, delegate `lib/letflow/modules/maintenance/maintenance.ex::enabled?` | a tenant administrator installs; the flag itself is deployment configuration (`config/config.exs`, `config/test.exs`) | the flag is not a tenant setting; off means install answers unknown module (`maintenance.ex` moduledoc "Release flag") |
| P2 | Who does a work order (data, per order) | `assignee_user_id` in `@allowed`, `orders.ex`; `check_assignee` `orders.ex`; applied by `Letflow.Tasks.reassign_task/3` (`orders.ex` doc, `apply_assignee` `lib/letflow/modules/maintenance/orders.ex::apply_assignee`) | a holder of `MaintenanceOrderManage` (TENANT_ADMIN, PLATFORM_ADMIN only) | the assignee must be an active user of the tenant; a role cannot be chosen, only a person |
| P3 | The asset the work is on (data) | `asset_card_id` in `@allowed`, `lib/letflow/modules/maintenance/requests.ex` and `orders.ex` | the reporter / order creator | must be a card of the tenant (declarative reference, decision 0076) |
| P4 | The urgency of a request (data, from a FIXED list) | `@urgencies`, `lib/letflow/modules/maintenance/requests.ex`; `check_urgency` `lib/letflow/modules/maintenance/requests.ex` | the reporter chooses one of three | the list `low normal urgent` itself (see G1) |
| P5 | The process definition `maintenance_work_order` 2.0.0 | `priv/modules/maintenance/generate_pack.exs` (nodes `maintenance_work`, `maintenance_close`, edges e1..e5) | a tenant designer may create and activate a new version of a definition: `Definitions.create` `lib/letflow/definitions.ex`, `Definitions.activate` `definitions.ex` (permission DefinitionsActivate, seen in `lib/letflow/modules/maintenance/orders.ex::activator?`) | UNVERIFIED: whether a definition installed by a module may be versioned by the tenant, and whether the module still starts the tenant's version (the module reads `@definition "maintenance_work_order"`, `orders.ex`, and its two `module_call` handler names are fixed). Not traced in this task. |
| P6 | Who is addressed by the two human tasks | role label `TENANT_ADMIN` on `maintenance_work` and `maintenance_close`, `generate_pack.exs` | only through P5 (a new definition version) | no per-tenant setting for it |
| P7 | Permissions | atoms `MaintenanceRequestCreate`, `MaintenanceRead`, `MaintenanceOrderManage`, `lib/letflow/modules/maintenance/maintenance.ex::permissions`; `role_grants: %{}` `lib/letflow/modules/maintenance/maintenance.ex::role_grants` | nobody at tenant level today: only the two administrator catch-alls hold them (moduledoc, decision 0055 D7) | a tenant cannot grant a role to the atoms; the fall-back `Catalog.role_grants/1` is read at `lib/letflow/api/authorization.ex`, and for this module it returns nothing |
| P8 | Number series (document types) | `@document_types`, `lib/letflow/modules/maintenance/maintenance.ex::document_types`: `WR` and `WO`, scope year, pad 6 | not by a tenant: a grep of `lib/letflow/routers` and `lib/letflow/documents` for a document-type update route found none (command: `git grep -n -i -E 'document.?types?' origin/main -- lib/letflow/routers lib/letflow/documents/document_types.ex`; filtering on post/put/patch gave no hit). UNVERIFIED that no other route exists | prefix, year scope and pad are module code |
| P9 | Photo cap and purpose | `"maintenance_work_request" => %{purposes: %{"photo" => %{max: 5, main: false}}}`, `lib/letflow/attachments/owners.ex` | nobody at tenant level | 5 photos per request; the byte size, quota and rate limits belong to the attachment service (`Attachments.limits()`, `lib/letflow/modules/maintenance/photos.ex`) |
| P10 | Text limits | description 2000 (`@max_description`, `lib/letflow/modules/maintenance/requests.ex`), reason 500 (`@max_reason`, `lib/letflow/modules/maintenance/requests.ex`), work-done 2000 (`generate_pack.exs`, field `work_done` `maxLength`), page size 50 / max 200 (`lib/letflow/modules/maintenance/requests.ex`, `orders.ex`) | nobody | all fixed in code |
| P11 | Statuses | request `new ordered rejected` (`lib/letflow/modules/maintenance/requests.ex`); order `open in_work done closed cancelled` (`orders.ex`) | nobody | the order status is derived from the process tasks, there is no status field (`pack.json`, order entity description) |
| P12 | Screen texts | `web/src/modules/maintenance/maintenanceMessages.ts`, `MaintenanceIntlProvider.tsx` | not a tenant: product catalogue | a tenant cannot relabel (UNVERIFIED: no tenant label override was looked for beyond these files) |
| P13 | Notifications | `task_assigned` template reached by `reassign_task/3` (`orders.ex`) | the template catalogue is a platform matter; not traced for per-tenant override | no maintenance-specific template (no producer for one found in `lib/letflow/modules/maintenance/`) |

Summary: the tenant's real freedom today is DATA (which asset, which text, which of three urgencies, which person)
and, possibly, a new version of the process definition (P5, UNVERIFIED). There is no setting, template, number
series, unit list, status list or permission grant a tenant can change for this module.

## Customization points per process

| process | tenant may change today | cannot |
|---|---|---|
| BP-MAINTENANCE-01 report a fault | asset, text, one of 3 urgencies (P3, P4) | the urgency list, the number series WR (P8), the length limits (P10) |
| BP-MAINTENANCE-02 photos | which photos, captions (data) | the cap of 5 (P9) |
| BP-MAINTENANCE-03 review, reject | the reject reason text (data, 500) | the statuses (P11), the length (P10) |
| BP-MAINTENANCE-04 create an order | asset, text, urgency, optional assignee (P2, P3) | number series WO (P8); the process it starts (P5 only, UNVERIFIED) |
| BP-MAINTENANCE-05 assign | the person (P2) | the default role of the pending task (P6) |
| BP-MAINTENANCE-06 report work done | the text typed (data) | the form: one text field, no parts, hours or failure data (P5/P10; `generate_pack.exs`) |
| BP-MAINTENANCE-07 close | nothing | closer role and approval steps without a new definition version (P5, P6); four-eyes is deliberately not in slice 1 (`generate_pack.exs`, comment "No distinct_from") |
| BP-MAINTENANCE-08 read and list | filters the route accepts | page size (P10) |
| BP-MAINTENANCE-09/10/11 screens | nothing | labels (P12) |
| BP-MAINTENANCE-12/13 export and import | credentials are deployment configuration | platform functions, not tenant customization |
| BP-MAINTENANCE-14..23 security | nothing, by design | product invariants INV-1, INV-2, INV-5, not customization points |

## Gaps: hard-coded in core, but the books treat as configurable

Each gap names the two sources, the three options and a recommendation. A source claim is UNVERIFIED as stated
above; none is relied on as a clause.

### G1. Urgency / priority list (P4)
- Code: fixed `low normal urgent`, `lib/letflow/modules/maintenance/requests.ex`, refused otherwise `:invalid_urgency` (`lib/letflow/modules/maintenance/requests.ex`).
  The entity description marks the list "UAT assumptions, to be confirmed by the process owner" (`pack.json`).
- Books: Palmer (priority systems are set by the business and differ by site); EN 13306 does not fix a priority
  scale (UNVERIFIED). A criticality or priority scheme tied to the asset is common practice; ISO 55001 asks for
  risk-based decisions (UNVERIFIED).
- Options: (A) customization point: a per-tenant list of priorities with a default of the three today; (B) module
  setting: the same list as a module setting of the tenant install; (C) core change: widen the fixed list to a
  four-level scheme for everybody.
- Recommendation: (B), default = today's three, so nothing changes for a tenant that does nothing. Not OWNER-blocking;
  OWNER decides the default scheme.

### G2. Who works and who closes (P6)
- Code: both tasks are routed to the role label TENANT_ADMIN, `generate_pack.exs`.
- Books: Palmer (planner/supervisor and executor are different people; who approves close-out depends on the
  organisation); ISO 55001 (roles and responsibilities are defined by the organisation, UNVERIFIED).
- Options: (A) the tenant designer versions the definition (P5), if the platform allows it; (B) a module setting
  naming the role label of each task; (C) core change to a different default role.
- Recommendation: (A) if P5 is confirmed possible (it keeps the core as is); otherwise (B). OWNER: confirm P5, and
  confirm that TENANT_ADMIN as the only holder is acceptable for a tenant with a maintenance team. See G3.

### G3. Permissions have no tenant grant (P7)
- Code: `role_grants: %{}`, `lib/letflow/modules/maintenance/maintenance.ex::role_grants`; only the administrator catch-alls hold the three atoms. A real
  technician is therefore not able to read a request or an order, only to complete the work task assigned to them.
- Books: Palmer and ISO 55001 assume a technician sees their own jobs and a supervisor sees all; separation of
  duties between the reporter, the planner and the closer (UNVERIFIED as clauses).
- Options: (A) a tenant-level grant of the atoms to a role; (B) a module setting that grants a built-in role
  (for example TASK_WORKER for read of own orders); (C) core change: ship `role_grants` for built-in roles.
- Recommendation: (C) for a read-own-orders grant and (A) for the rest. This touches access, so it is OWNER only
  (decision 0055 D7 is the settled rule today); this note does not decide it.

### G4. Number series (P8)
- Code: prefix `WR`/`WO`, year scope, pad 6, `lib/letflow/modules/maintenance/maintenance.ex::document_types`.
- Books: ISO 9001:2015 7.5 (documented information is identified; clause UNVERIFIED) asks for identification, not for
  a given format; sites choose their own scheme.
- Options: (A) a tenant document-type edit (prefix, scope, pad) if the document-type table is editable by a tenant
  (route not found, UNVERIFIED); (B) a module setting; (C) leave as core.
- Recommendation: (C) leave. Low value, and a changed prefix breaks the number already printed on a closed order
  (records are never changed). Not flagged.

### G5. Photo cap (P9)
- Code: 5 per request, `lib/letflow/attachments/owners.ex`. Books: no source states a number; a cap is a storage-safety rule.
- Options: (A) none; (B) module setting for the cap, bounded by the attachment service maximum; (C) leave.
- Recommendation: (C). Not flagged.

### G6. Failure and cause data, parts, labour time (what the work-done report cannot hold)
- Code: one text field, 1 to 2000 characters (`generate_pack.exs`, `work_done`); no failure code, cause, downtime,
  hours or spare parts anywhere in `entity_definitions/maintenance_work_order.json` (read the field list in the
  file before relying on this: not re-grepped field by field here).
- Books: EN 13306 (failure and fault vocabulary, UNVERIFIED), ISO 14224 (failure mode and cause, UNVERIFIED),
  Palmer (completion report with time and parts, UNVERIFIED). These are the usual content of a close-out.
- Options: (A) tenant-defined fields on the order or on the work task form; (B) module setting for a code list;
  (C) core change in the CMMS design slice (D-224/D-225: norms and readings are designed at the CMMS design moment,
  and the register shape is a core decision: a document with its own table, posting to a set of registers at
  approve; the equipment maintenance register is not a ledger).
- Recommendation: (C) at the CMMS design moment; the lists of codes inside it are then (A) tenant data. OWNER,
  because it changes the record and the registers, and cannot live in a tenant: a register is core.

### G7. Preventive maintenance, schedules, spare parts
- Code: absent (`docs/bp/maintenance-practice.md`, "Where it does not"). Books: ISO 55001, EN 13306 (preventive
  maintenance), Palmer (planning and scheduling), all UNVERIFIED as clauses.
- Options: (A) not applicable (a new process, not a point); (B) not applicable; (C) a new core slice.
- Recommendation: (C), design first; no build queued from this note. OWNER.

### G8. Release flag is deployment-wide (P1)
- Code: `:maintenance_enabled`, false by default (`lib/letflow/modules/maintenance/flag.ex`); one value for every tenant.
- Books: not a books matter; platform rule (new features default off).
- Options: (A) per-tenant enablement exists already through install (P1); (B) not needed; (C) leave.
- Recommendation: (C). Not flagged.

## What cannot live in a tenant (flag for the owner)

1. G6 and G7: the record shape and the registers of a CMMS are core (D-225); only the code lists on top can be
   tenant data.
2. G3: permission grants touch access; decided by the owner (decision 0055 D7 is the rule in force).
3. The tenant-isolation, separation-of-duties and uniform-404 rules (BP-MAINTENANCE-14..23) are invariants,
   not points to relax.

## Not verified here (honest list)

- Whether a tenant designer may version a module-owned definition and the module then runs that version (P5).
- Whether any route edits a document type (P8); only the grep named in the row was run.
- The field-by-field list of `maintenance_work_order.json` (G6).
- Every clause of every source: none was opened.

## Assumptions

- UAT assumption, to be confirmed by the process owner: a tenant-defined priority list (G1) and a tenant-chosen
  closer role (G2) are wanted. No source in the repository says so; they are the BA's reading of the books.
