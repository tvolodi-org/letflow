# Customization audit of the area procurement (T-3993, 3 Dec 2026, docs only)

Follow-up of `docs/bp/procurement.md` (13 processes, BP-PROCUREMENT-01..13). Read against origin/main of 3 Dec 2026.
Nothing was run on QA and no product code was touched (D-194). Rule D-251/D-252: the CORE is the function as in the
books; tenant customization is the PREFERRED way, not absolute. Every claim read from code carries `file:line`.

## Sources (books and standards)

- S1 ISO 9001:2015, clause 8.4 "Control of externally provided processes, products and services": the organization
  decides the type and extent of control over suppliers and keeps the evidence (clause title confident; sub-clause
  numbers UNVERIFIED, not opened in this step).
- S2 ISO/IEC 27001:2022, Annex A control 5.3 "Segregation of duties" (control name confident; text UNVERIFIED here).
- S3 Monczka, Handfield, Giunipero, Patterson, *Purchasing and Supply Chain Management* (Cengage; edition and chapter
  numbers UNVERIFIED): requisition, approval by authority level, sourcing, order; approval limits are a policy of
  the buying organization, not a constant of the software.
- S4 ISO 20400:2017 "Sustainable procurement - Guidance" (title confident; clause numbers UNVERIFIED): criteria for
  the choice of supplier belong to the organization's own policy.
Two sources per gap are named below by number. No clause number is quoted: none was opened.

## What a tenant can change today (the whole inventory)

The module declares `settings_schema: nil`, `pack: nil`, `role_grants: %{}` (lib/letflow/modules/procurement/procurement.ex, :56, :63): there is NO
module setting, NO pack, NO shipped process definition, NO role grant. The only levers are those of the platform
and of the two modules procurement depends on (`depends_on: ["org", "catalog_items"]`, lib/letflow/modules/procurement/procurement.ex).

| # | Customization point | Where it lives | Who may change it | What it cannot change |
|---|---|---|---|---|
| C1 | Units of measure (a line must reference an ACTIVE `catalog_uom` record; a retired one is refused `retired`, an unknown one `unknown`) | `lookups/1`, lib/letflow/modules/procurement/purchase_requests.ex; rules in lib/letflow/modules/procurement/purchase_request.ex (one read per distinct unit) | the holder of the catalog_items write permission of the tenant (tenant administrator) | the field is required; the list cannot be restricted per request kind |
| C2 | Departments (a request references an ACTIVE `org_unit`) | same, lib/letflow/modules/procurement/purchase_requests.ex | the holder of the org write permission | the field's presence rule and the lookup type |
| C3 | Who holds the four permissions | `permissions:` and `route_policies:` lib/letflow/modules/procurement/procurement.ex, :66-84 | TENANT_ADMIN (and PLATFORM_ADMIN through the platform clause). Core grants nothing to any other role (`role_grants: %{}`, lib/letflow/modules/procurement/procurement.ex; moduledoc :27-31 says a widening needs "per-tenant grant snapshots") | the permission names, the split into Write / Read / Decide / LineRecord, the route-to-permission binding |
| C4 | Module installed or not (module guard of the tenant) | `on_install/3`, lib/letflow/modules/procurement/procurement.ex | tenant administrator, platform rollout | installing creates the document type with fixed attributes (G3) |
| C5 | The tenant's users: the requester, the decider, the officer of a line (the officer must be an existing tenant user, BP-PROCUREMENT-03) | identity of the tenant, `LineEvents.record_officer/3`, line_events.ex | tenant administrator | nothing about WHO may be officer: any existing user is accepted |
| C6 | Process definition around the decision: the moduledoc says "a process definition owns the approval route, threshold, assignee and delegation" (lib/letflow/modules/procurement/procurement.ex; lib/letflow/modules/procurement/decisions.ex) and gives the BPM entry `PurchaseRequests.submit_for_bpm/3` (lib/letflow/modules/procurement/purchase_requests.ex) | the tenant's definitions (platform designer) | the process designer of the tenant | UNVERIFIED in this step: whether a tenant definition can really call `submit_for_bpm`/`Decisions`; `procurement.md` BP-PROCUREMENT-13 records that no process starts from outside and the module ships no definition. Treat C6 as a stated intent, not a working point, until traced |
| C7 | NOT A POINT: no storage allowance applies. Procurement attachments are not counted in `get_storage_usage/1` and not refused by the storage allowance (open question of the requirement) | attachments.ex (moduledoc) | nobody | the 25 MiB per-file cap (G6) |

No other point exists. Not configurable today, by grep over `lib/letflow/modules/procurement/*.ex`: currency
(`grep -n currency purchase_request.ex` finds nothing, the request has no currency field), number series
(G3), statuses (G9), priorities, line kinds, approval levels, attachment types.

## Per process: which points apply, and what is closed

| Process | Points a tenant has today | Closed in core (cannot be changed by a tenant) |
|---|---|---|
| 01 Raise and submit | C1 units, C2 departments, C3 who may write, C5 the requester | priorities `low normal high urgent` (lib/letflow/modules/procurement/purchase_request.ex, :69); line kinds `material work service` (:25, :180); at most 200 lines (:31, :150); quantity < 1e6 (:36, :186), unit cost < 1e9 (:37, :190), 4 decimals (:32); text caps 4000/500/2000 (:33-35); the number PR-0001 per year (G3) |
| 02 Decide | C3 who holds Decide, C6 (unverified) | the three decisions `approve reject return` (lib/letflow/modules/procurement/decisions.ex); one decision on one exact version bound by a 64-hex content hash (lib/letflow/modules/procurement/decisions.ex); `:self_decision` refused (lib/letflow/modules/procurement/decisions.ex, :207); a single decider, no limit levels (G1) |
| 03 Record officer, supplier, order | C3 who holds LineRecord, C5 officer is any tenant user | reference kinds `purchase_order`, `contract` only (line_events.ex); field caps 64/128/200/500 (line_events.ex); supplier is free text (source system + identifier + display name), not a supplier register (G4) |
| 04 Cancel a line, close a request | C3 | reason required, at most 500 characters (line_events.ex); cancel is only for an approved request (state rule) |
| 05 Attachments | C3 (C7: no storage allowance, open question) | content-type allow-list of the whole platform (`@allowed_content_types`, lib/letflow/repository/attachments.ex, never text/html); 25 MiB (attachments.ex, pinned equal to the repository cap); name at most 255 characters (attachments.ex) (G6) |
| 06-13 SECURITY | C3 only | all of it: permission matrix, tenant isolation (uniform 404), separation of duties, idempotent retry, key format `A-Za-z0-9._:-` 1..128 (lib/letflow/modules/procurement/decisions.ex, line_events.ex). These are invariants (INV-1, INV-2, INV-5), not tenant matters |

## Gaps: hard-coded in core, but the books treat it as policy

For every gap: the two sources, the three options (A customization point of the tenant, B module setting, C core change),
a recommendation, and an owner flag where it cannot live in a tenant.

### G1 Approval levels and amount limits (single decider)
Code: the module has "no approval route, threshold, assignee or delegation" (lib/letflow/modules/procurement/procurement.ex); any holder of
Decide other than the requester may decide, and one decision ends the approval (lib/letflow/modules/procurement/decisions.ex).
Books: S3 (approval by authority level is a policy of the buyer), S1 8.4 (control proportionate to the risk, set by the
organization). Practice: a small request needs one approver, a large one two or three.
- A) tenant process definition with a condition on the total (the designer already has conditions): no core change,
  but depends on C6, which is UNVERIFIED.
- B) module setting `approval_limits` (list of limit and role): needs a `settings_schema` (today nil) and a core read.
- C) core multi-step approval: the heaviest; contradicts the moduledoc's "a process definition owns those".
Recommendation: A, after a task proves that a definition can run `submit_for_bpm` and the decisions (C6). Not a core
change. Owner flag: if C6 cannot be made to work, G1 cannot live in a tenant and the owner chooses between B and C.

### G2 Who may request, approve and handle (roles are empty)
Code: `role_grants: %{}` (lib/letflow/modules/procurement/procurement.ex): only TENANT_ADMIN holds any permission, so an ordinary employee cannot
raise a request and "the procurement officer" is a tenant administrator (`procurement.md`, BP-01/03 actors).
Books: S2 (segregation of duties: requester, approver, buyer are different people; the roles are defined by the
organization), S3 (a requisition is raised by the user of the need, not by the administrator).
- A) tenant role mapping: the tenant gives the permissions to its own roles. Cannot be done today: moduledoc
  lib/letflow/modules/procurement/procurement.ex says a widening needs per-tenant grant snapshots, which are not an existing tenant function
  (UNVERIFIED: not searched beyond the moduledoc).
- B) not applicable (a setting cannot grant a permission; INV-2 is checked server side).
- C) core default grants: for example Write and Read to an employee role, LineRecord to a buyer role, Decide stays
  with the administrator. The three role names would have to exist in `docs/roles.md` first.
Recommendation: C for the defaults (a real warehouse buyer needs them) plus A for tenant variations. Owner flag: this
touches access and is a decision of the owner (it decides who may spend money); not taken here.

### G3 Number series, prefix and year reset
Code: `@type_attrs` fixed: prefix `PR`, pad 4, scope `:year`, set once at install (lib/letflow/modules/procurement/procurement.ex); the only
function that writes the type is `Documents.register_type/3` (documents.ex; `grep -n "def .*type" documents.ex`
shows `register_type` and `number_label`, no update).
Books: S1 (documented information is identified and controlled; the identification scheme is the organization's).
Practice (S3): requisition numbers follow the buyer's own scheme (per plant, per year).
- A) tenant edit of the type attributes: needs an update function and a screen; none exists.
- B) module settings `number_prefix`, `number_pad`, `numbering_scope` read in `on_install/3` (lib/letflow/modules/procurement/procurement.ex).
- C) leave as is.
Recommendation: B, read only at install and changed only before the first number is issued (a changed series after
numbers exist breaks the audit trail). Core change small (a `settings_schema` with three keys).

### G4 Supplier is free text, not a supplier register
Code: supplier is `source_system`, `identifier`, `display_name` strings (line_events.ex, caps :66); no check
that the supplier exists or is approved.
Books: S1 8.4 (suppliers are evaluated, selected and re-evaluated; records are kept), S4 (selection criteria are the
organization's policy). The books treat an approved supplier list as a configured master.
- A) a tenant supplier master in `catalog_items` or `org` (a new entity type) and a lookup like `lookups/1`
  (lib/letflow/modules/procurement/purchase_requests.ex). The module depends on both already (lib/letflow/modules/procurement/procurement.ex).
- B) a setting `require_registered_supplier` (on/off).
- C) core supplier register: out of scope of this module.
Recommendation: A plus B: the tenant owns the list, a switch decides whether free text is still accepted. Core change:
one more lookup in line_events. Do not build until the owner confirms procurement has a supplier master need.

### G5 Required fields and per-tenant validation
Code: required fields and caps are constants (lib/letflow/modules/procurement/purchase_request.ex; justification 4000, line 200). The comment at
lib/letflow/modules/procurement/purchase_request.ex says the lists and caps are "assumed ... open questions for the process owner".
Books: S3 (the content of a requisition: item, quantity, need date, cost estimate, budget code, delivery place); which
are mandatory varies by organization; S1 (needs are defined before ordering).
- A) tenant validation rules (a form or script): none runs on this document type today.
- B) settings: `priorities`, `line_kinds`, `max_lines`, `require_budget_code`.
- C) keep as is and add fields in a later version.
Recommendation: B for the two closed lists (priorities, kinds) and the caps, which are explicitly assumptions; keep
the numeric sanity bounds (1e6, 1e9) in core, they protect the decimal context (lib/letflow/modules/procurement/purchase_request.ex comment).
No budget code or need-by-line or delivery place exists today (grep `required_date` finds only the header date, :68):
to be given to the owner as a feature gap, not a setting.

### G6 Attachment types and size
Code: allow-list and 25 MiB belong to the platform repository (lib/letflow/repository/attachments.ex; attachments.ex
pins them equal); a procurement tenant cannot allow, for example, a CAD drawing type or a larger tender document.
Books: S1 (documented information is kept in the form the organization defines), S2 (a limit is a security control
that the organization sets by risk).
- A) none: the list is platform wide on purpose (INV-3, INV-8: untrusted content).
- B) per-tenant narrowing (a tenant may only REMOVE types or lower the size), never widen.
- C) leave.
Recommendation: C now; B (narrowing only) if a pilot asks. Flag for the owner: widening cannot live in a tenant, it is
a security decision of the platform.

### G7 Reference kinds of the order
Code: only `purchase_order` and `contract` (line_events.ex).
Books: S3 (call-off, blanket order, framework agreement, purchase card are normal alternatives).
- A) tenant list of kinds: not available.  B) module setting `reference_kinds`.  C) add kinds in core.
Recommendation: B, small; the identifier stays a free string (cap 128).

### G8 Decision vocabulary and reasons
Code: `approve reject return` only (lib/letflow/modules/procurement/decisions.ex). A rejection or return carries no mandatory reason list.
Books: S2 and S3 (a rejection states a reason; the reasons are the organization's list).
- A) tenant list of reason codes in `catalog_items`; B) setting `reason_required`; C) core: reason mandatory.
Recommendation: C for "a reason is required on reject and return" only if the owner confirms (it changes behaviour
of BP-PROCUREMENT-02); the code list itself, A. Read the current rule again before the task: this audit did not check
whether the reason is already required (UNVERIFIED).

### G9 Statuses and their names
Code: the status of a request is derived from versions and decisions in core; no tenant status list exists.
Books: the status words are a vocabulary, not a policy; a tenant may want its own labels.
Recommendation: C (leave): labels belong to the screen catalogue (there is no procurement screen in `web/src`,
`docs/bp/orphans-procurement.md`), so the point is a UI translation task, not a data one.

### G10 Notifications, delegation and escalation
Code: the module has no notification, delegation or time-out (lib/letflow/modules/procurement/procurement.ex; lib/letflow/modules/procurement/decisions.ex).
Books: S3 (an approval that waits too long is escalated; delegation during absence is normal).
Recommendation: A, through the tenant's process definition (timers and notifications are platform functions), after
the C6 trace. Not a module setting, not core.

## Cannot live in a tenant (for the owner)

1. G2: grants of the permissions (access and money). A tenant may only choose among roles that core has defined.
2. G6: widening of upload types or size (security of the platform).
3. The invariants of BP-06..13: tenant isolation, uniform 404, no self-decision, the version-hash binding of a
   decision, the idempotency key format. A tenant may not switch them off, even where a book would allow a deviation.
4. G1 if C6 fails: multi-level approval needs either a core change or a proven definition path.

## Summary of recommendations

| Gap | Recommendation | Size | Needs owner |
|---|---|---|---|
| G1 | A (process definition), after proving C6 | task: trace and a scenario | only if C6 fails |
| G2 | C defaults plus A | role design and golden matrix | YES |
| G3 | B (three settings, install time) | small core change | no |
| G4 | A plus B | new lookup, tenant master | confirm the need |
| G5 | B (lists and caps) | settings schema | no |
| G6 | C (leave); B narrowing later | none | YES for widening |
| G7 | B | settings key | no |
| G8 | C (reason) / A (list) | behaviour change | YES |
| G9 | C | UI catalogue only | no |
| G10 | A | process definition | no |

## What this audit did not check (UNVERIFIED, listed so nobody trusts it)

- Whether a tenant process definition can invoke `submit_for_bpm` and `Decisions` (C6): moduledoc says so,
  `procurement.md` BP-PROCUREMENT-13 and the absence of a shipped definition say it is not demonstrated.
- Whether a per-tenant role grant snapshot facility exists (G2, option A).
- Whether `reject` and `return` already require a reason (G8).
- All clause numbers of S1..S4: only titles are cited.
