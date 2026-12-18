# Designer area: common practice, sources, and CORE / TENANT CUSTOMIZATION

Hand-written companion of `docs/bp/designer.md` (D-251/D-252, task T-3899, 3 Dec 2026). It is a separate file
because `designer.md` is generated from `designer.json` by `scripts/bp/bp_doc.py` and the gate
`bp_doc.py --check` fails a hand edit; the map has no field for this text. Docs only: no status is changed.
Code lines are read at the trunk of 3 Dec 2026 (the line numbers are those of `designer.json` code_refs).

## Common practice and sources

The designer area is a business-process-management (BPM) design studio: process definitions, record types,
rules (scripts), task inbox, integrations. The practice it follows:

- **Process modelling as a graph of start, task and end nodes with sub-processes** (BPMN-style). Sources:
  1. OMG, *Business Process Model and Notation (BPMN) 2.0* (2011), also ISO/IEC 19510:2013. Clause numbers: UNVERIFIED (not opened).
  2. van der Aalst, ter Hofstede, Kiepuszewski, Barros, "Workflow Patterns", *Distributed and Parallel Databases* 14(1), 2003. Pattern numbers: UNVERIFIED.
- **Lifecycle of a definition: draft, activate, retire, archive, with a recorded rationale and a second look** (change control, controlled documented information). Sources:
  3. ISO 9001:2015, "Documented information" (control of creation, update and retention). Clause number: UNVERIFIED.
  4. ITIL 4, *Change Enablement* practice (AXELOS, 2019). Page and section: UNVERIFIED.
- **Separation of duties** for publishing scripts and activating definitions (BP-DESIGNER-31). Source:
  5. ISO/IEC 27001:2022 Annex A, "Segregation of duties" control. Control number: UNVERIFIED.
- **Tenant-controlled outbound calls and sandboxed scripts** (BP-DESIGNER-30, -32). Source:
  6. OWASP, *Application Security Verification Standard* 4.0 (SSRF and sandboxing requirements). Requirement numbers: UNVERIFIED.

No standard clause number is claimed anywhere in this file; each source is named by title and year only.

## CORE and TENANT CUSTOMIZATION by process

CORE = what the platform does the same for every tenant (the books' behaviour). TENANT CUSTOMIZATION = what a
tenant changes today, with the place in code. The three options for a deviation that cannot live in a tenant are:
(a) a customization point, (b) a module setting, (c) a core change.

| process | CORE (as in the books) | TENANT CUSTOMIZATION today (file:line) | cannot be changed by a tenant |
|---|---|---|---|
| 01-03 definitions: draft, activate, export/import | node graph, check before activation, one active version, export as file (routes in `lib/letflow/routers/definitions.ex`: import , create , activate , export ) | the tenant owns its definitions: writes its own drafts, activates, imports (definitions.ex, :261, :271) | graph rules (`lib/letflow/definitions/graph.ex` checks) are core; a new node type needs option (c) |
| 04 promotion with review | plan, second look, assertions, apply (`lib/letflow/routers/promotions.ex::POST /api/v1/promotions`) | the administrator chooses the source tenant and the definitions | the review-required rule: not read as a setting; if a tenant needs it off, option (b), flag for the owner |
| 05 solution packs | install, update review, tenant override (`lib/letflow/routers/solution_packs.ex::POST /api/v1/solution-packs/export`) | tenant override of a pack item is the customization point | the pack content itself is owned by its module |
| 06-09 entity types, records, import/export, saved views | typed fields, active definition, query (routes in `lib/letflow/routers/entities.ex`: definitions , records , import ; saved views `lib/letflow/routers/entity_views.ex::GET /api/v1/entity-views`) | the tenant defines its own record types and saved views (lib/letflow/routers/entities.ex::POST /api/v1/entities/definitions, :360; lib/letflow/routers/entity_views.ex::POST /api/v1/entity-views) | module-managed types are refused with `entity_type_managed` (refusal rendered at lib/letflow/routers/entities.ex::POST /api/v1/entities/records/:entity_type/export and :567-568; BP-DESIGNER-33): option (a) a module extension field, or (c) |
| 10-12 hooks, triggers, rule scripts | script versions, tests, publish, withdraw (`lib/letflow/routers/script_rules.ex::GET /api/v1/script-rules`; `entity_type_hooks.ex`; `lib/letflow/routers/record_trigger_bindings.ex::GET /api/v1/record-trigger-bindings`) | the tenant writes and binds its own scripts: this IS the customization point for business rules | the sandbox and its limits (`lib/letflow/scripts/runtime.ex::Letflow.Scripts.Runtime`) are core (INV-3) |
| 13 script policy | kill switch, separation of duties (`lib/letflow/routers/script_policy.ex`: read , kill switch , separation of duties ) | settings per tenant: kill switch, separation of duties, readable record types (script_policy.ex PUT /kill-switch, :63 PUT /sod, :90 PUT /readable-masters/:entity_type) | none beyond the permission ScriptsPublish |
| 14-16 start, attachments, task inbox | start an instance, claim and complete tasks (`instances.ex` start, `tasks.ex` complete claim) | which process, who is addressed: set in the definition | claim and completion rules are core; no setting found for them |
| 17-18 failed jobs, webhooks | retry or discard; subscriptions with signed delivery (`dlq.ex`; `webhooks.ex` list create deliveries) | the tenant subscribes its own URLs (webhooks.ex) | the refusal of private or internal addresses (`Letflow.Webhooks.UrlValidator.validate`, called at lib/letflow/webhooks.ex; lib/letflow/webhooks/url_validator.ex, INV-9) is core and stays |
| 19-20 integration mapping, scheduled jobs | field mapping, schedule (`integration_mappings.ex`; `scheduled_jobs.ex`) | the tenant defines mappings and jobs | none found |
| 21 document governance | retention, hold, print forms (`lib/letflow/routers/documents.ex`) | the tenant keeps its own retention per kind and its own print layout | legal-hold semantics are core |
| 22 public read | handle for one record, fixed fields (`lib/letflow/routers/public_read_handles.ex::POST /api/v1/public-read-handles`; `lib/letflow/routers/public_read.ex::GET /api/public/:kind/:handle`) | the administrator issues and revokes handles | partial in the map (status unchanged); field list is core |
| 23 service catalog | list of callable services (`lib/letflow/routers/services.ex::GET /api/v1/services`; `lib/letflow/service_catalog.ex`) | none read: the catalog is core code | a tenant-specific service: option (a) a customization point, flagged for the owner |
| 24-33 SECURITY | permission matrix, uniform 404, token, upload limits | none and by design: security rules are not tenant-configurable | all of them |
| 34 sub-process proof | child definition as a node, input filtered, output merged (`lib/letflow/engine/sub_process.ex`, `prepare_child_activation`; the route fence is `lib/letflow/definitions.ex`; not re-read beyond those pointers) | the tenant composes its own parent and child definitions | engine behaviour of the child call |

Assumptions (UAT assumption, to be confirmed by the process owner): rows marked "none found" mean no setting was
found in the router files named; a setting elsewhere (config, a module) was not searched. The CORE column
describes what the router offers, not that it equals every clause of the sources above.
