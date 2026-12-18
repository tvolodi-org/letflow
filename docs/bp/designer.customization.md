# Designer area: customization audit (points a tenant has today, and the gaps)

Follow-up of `docs/bp/designer-practice.md` (T-3899) for task T-3990, 3 Dec 2026. Docs only: no product code, no run
on QA, no status change. Rule used: D-251/D-252 (the CORE is the functionality as in the books; tenant customization is
the PREFERRED way, not absolute; a deviation that cannot live in a tenant is stated with its reason and flagged for the
owner). Code is read at `origin/main` of 3 Dec 2026 (`git show origin/main:<path>`); every `file:line` below was re-opened
there in the rework round (router lines included). Routes and permission names come from `docs/bp/designer.md`.

Sources (the same list as `designer-practice.md`; clause, page and control numbers UNVERIFIED, none is claimed):
S1 OMG, *BPMN 2.0* (2011), ISO/IEC 19510:2013. S2 van der Aalst et al., "Workflow Patterns", *Distributed and Parallel
Databases* 14(1), 2003. S3 ISO 9001:2015, "Documented information". S4 ITIL 4, *Change Enablement* (AXELOS 2019).
S5 ISO/IEC 27001:2022 Annex A, segregation of duties. S6 OWASP ASVS 4.0. I could not open any of them in this step: every
statement "the books treat X as configurable" is a reading from memory of the source's subject, marked UNVERIFIED at
the level of the clause.

Who may change what (permission names are those of the routes; the role grants are in `docs/roles.md`, not re-derived
here): the tenant administrator and the process designer write definitions, record types and scripts; publishing a
script needs `ScriptsPublish`; retention needs `:DocumentsRetentionManage` (lib/letflow/routers/documents.ex, :68).

## 1. Customization points a tenant has TODAY, by process

| process | customization point (name) | where it lives | who may change | what it cannot change |
|---|---|---|---|---|
| 01 draft and check a definition | the definition itself: nodes, edges, variables, attributes per node | `lib/letflow/routers/definitions.ex::POST /api/v1/definitions` (create), `:257` (import) | process designer, administrator | graph rules are core: at most 500 nodes (`lib/letflow/definitions/graph.ex`), 2000 edges (`:353`), variable key at most 255 bytes (`lib/letflow/definitions.ex`); node kinds are a closed list |
| 01 | extension points: NOT a tenant point. A definition may be checked against named extension points (`site` = definition name and `node_id`), but they come from the module manifest `:extension_points` (`lib/letflow/definitions.ex`, `lib/letflow/modules/catalog.ex`), checked by `check_extension_sites` in `lib/letflow/definitions/graph.ex` (`extension_site_unknown_node`) | module author | not a tenant | a tenant cannot declare one |
| 01 | timers on a human task: reminder and escalation (a co-required duration and role pair) | checks `lib/letflow/definitions/graph.ex` (`check_human_task_escalation`), `:1461` (`check_timer_duration`), reminder pair `:1624` (`check_human_task_reminder`), `:1640` (`reminder_pair_violations`); attributes `reminder_timer_duration`, `reminder_role`, `reminder_repeat_interval`, `reminder_repeat_count` (`:511-513`) | designer, in the definition | there is no tenant-wide default: each node carries its own pair |
| 02 activate, retire | the choice of the active version, with a rationale | `definitions.ex` (router) | designer, administrator | one active version per process; activation rules core |
| 03 export, import, roll back | export file, import as a new draft | `definitions.ex`, `:327` | administrator | file format core |
| 04 promotion with review | which definitions go from which tenant | `lib/letflow/routers/promotions.ex::POST /api/v1/promotions/:id/approve` (approve), `:247` (reject), `:251` (apply) | administrator submits, a second person approves | self-approval is always refused: `requested_by == actor_id` gives `:self_approval_forbidden` (`lib/letflow/definitions/promotion_review_store.ex`, rendered at `lib/letflow/routers/promotions.ex::GET /api/v1/promotions`); no setting turns the second look off or adds a second approver |
| 05 solution pack | tenant overrides of a pack (create, new version, retire, activate) and export or install of a pack | `lib/letflow/routers/solution_packs.ex::POST /api/v1/solution-packs/:pack_id/overrides`, `:232`, `:236`, `:241` (permission `SolutionOverridesManage`); export `:196`, install `:200` | holder of `SolutionOverridesManage` (overrides); `DefinitionsRead` (export), `DefinitionsCreate` (install) | the pack's own content is not edited in place: a tenant changes behaviour only through an override object, not the pack module's code |
| 06-09 record types, records, import, saved views | the tenant's own record types, fields, active definition; saved views; field restrictions on import | `lib/letflow/routers/entities.ex::POST /api/v1/entities/definitions`, `:360`, `:387`; `lib/letflow/routers/entity_views.ex::GET /api/v1/entity-views` | designer, administrator | module-managed types are refused `entity_type_managed` (`lib/letflow/routers/entities.ex::POST /api/v1/entities/records/:entity_type/export`, `:813-814`); field type list is core |
| 10-12 hooks, triggers, rule scripts | published scripts bound to a record type (derive values) or to a record event (run after) | `lib/letflow/routers/entity_type_hooks.ex::GET /api/v1/entity-type-hooks`; `lib/letflow/routers/record_trigger_bindings.ex::GET /api/v1/record-trigger-bindings`; `lib/letflow/routers/script_rules.ex::GET /api/v1/script-rules`, `:90` | designer writes, administrator publishes | the sandbox and its limits are core (INV-3, `lib/letflow/scripts/runtime.ex::Letflow.Scripts.Runtime`) |
| 13 script policy | kill switch; separation of duties `strict` or `solo_audited`; the list of record types scripts may read (at most 200) | `lib/letflow/routers/script_policy.ex::PUT /api/v1/script-policy/kill-switch` (kill switch), `:63` (SoD), `:90` (readable masters); type and flag in `lib/letflow/scripts/policy.ex::Letflow.Scripts.Policy`, `:119` | administrator | `solo_audited` needs a platform flag as well (`lib/letflow/scripts/policy.ex::Letflow.Scripts.Policy`, error `:solo_audited_forbidden`): a tenant cannot grant itself the weaker mode |
| 14-16 start, attachments, task inbox | the process addressed to whom (role, group, person) is set in the definition | `lib/letflow/routers/instances.ex::POST /api/v1/instances` (start), `tasks.ex`, `:168` | designer (in the definition) | claim and completion rules are core |
| 15 attachments | none | `lib/letflow/repository/attachments.ex` (`@max_upload_bytes` 26 214 400 = 25 MiB), `:142` (`@allowed_content_types`) | nobody (code) | size and type list |
| 17-18 failed jobs, webhooks | the subscription: URL, events | `lib/letflow/routers/webhooks.ex::POST /api/v1/webhooks/subscriptions`; failed jobs: list, show, retry, discard at `lib/letflow/routers/dlq.ex::GET /api/v1/dlq`, `:109`, `:113`, `:117` (`DlqReadRetryDiscard`) | operator | 4 attempts, wait 1 s, 2 s, 4 s: `lib/letflow/webhooks.ex` (`@max_attempts 4`), `:580` (`backoff_delay_ms`); private addresses refused (`lib/letflow/webhooks/url_validator.ex`, INV-9) |
| 19 integration mapping | field-name map per integration | `lib/letflow/routers/integration_mappings.ex::POST /api/v1/integration-mappings` | administrator | none found |
| 20 scheduled job | interval in minutes, a UTC anchor, variables, scope node, on/off | `lib/letflow/scheduled_jobs.ex`, `:108`; router `scheduled_jobs.ex` (create), `:75` (edit), `:89`, `:100` (enable, disable) | administrator | only a fixed interval from an anchor (`Schedule.first_slot_not_before`, `scheduled_jobs.ex`); no calendar rule |
| 21 documents | retention period in days, "from" event, retention action per document type (default `keep`); legal hold; own print layout and form template | `lib/letflow/routers/documents.ex` (retention), `:72`, `:77`; schema default `lib/letflow/documents/document_type.ex`; templates `lib/letflow/documents/form_template.ex`, `print_layout.ex` | administrator | hold semantics core; a number series exists as a module (`lib/letflow/documents/document_sequence.ex`) but I found no tenant route that sets its format: not opened further, UNVERIFIED |
| 22 public read | issue and revoke a handle per record | `lib/letflow/routers/public_read_handles.ex::POST /api/v1/public-read-handles`; `lib/letflow/routers/public_read.ex::GET /api/public/:kind/:handle` | administrator | the visible field list |
| 23 service catalog | none | `lib/letflow/service_catalog.ex` | nobody | the list |
| 24-33 security | none, by design | S6, S5 | nobody | all |
| 34 sub-process | compose parent and child definitions | engine `lib/letflow/engine/sub_process.ex` (not re-read) | designer | child call semantics |

Statuses, units and numbers: the designer area has no tenant-defined status list or unit table of its own (instance
and task states are engine states; documents and units belong to the stock and master areas). I searched only the
files named in the table; a setting in `config/` or in a module pack was not searched.

## 2. Gaps: hard-coded in core, but the books treat the matter as configurable

For each gap: the three options (a) a tenant customization point, (b) a module setting, (c) a core change, and a
recommendation.

**G1. Webhook retry policy (attempts and backoff are constants).** `webhooks.ex`, `:580`. Practice: delivery
retry count and back-off are normally a subscriber setting (OWASP/ITIL treat resilience as an operational parameter;
UNVERIFIED, no clause). (a) per-subscription `max_attempts` and base delay, bounded by a core ceiling; (b) a
platform setting; (c) leave. Recommendation: (a) with a ceiling in core, because the cost of a retry falls on the
tenant's own URL. Can live in a tenant: yes.

**G2. Attachment size and type allowlist are constants.** `attachments.ex`, `:142`. ISO 9001 "documented
information" (S3, UNVERIFIED clause) asks for the organisation to decide what records it keeps; the type list is also a
security control (S6). (a) tenant list that may only NARROW the core list; (b) a size limit setting below the core cap;
(c) leave. Recommendation: (a) narrowing only. FLAG FOR THE OWNER: widening must not live in a tenant (INV-9 style
risk); the reason is that a tenant could then store executable content for other users.

**G3. Promotion approval rule is fixed to one second person.** `lib/letflow/definitions/promotion_review_store.ex` refuses self-approval,
and no setting adds approvers. Change enablement (S4) distinguishes change types and approval authorities
(UNVERIFIED section). (a) a per-tenant "approvers required" count of 1 or more; (b) none; (c) leave. Recommendation: (a),
minimum fixed at 1 in core. Making it weaker than 1 stays impossible (S5). FLAG FOR THE OWNER: yes, it touches
separation of duties.

**G4. Task reminder and escalation have no tenant default.** Each human task node must carry its own pair
(`lib/letflow/definitions/graph.ex` escalation, `:1624` reminder). Workflow practice (S2 patterns on deadlines and escalation, pattern numbers UNVERIFIED;
S1 timer events, clause UNVERIFIED) treats a service-level default as configuration. (a) a tenant default pair applied
when the node has none; (b) a module setting; (c) leave. Recommendation: (a). Lives in a tenant: yes.

**G5. Scheduled job has only "every N minutes from an anchor".** `scheduled_jobs.ex`, `:230`. Business calendars
(working days, month end) are normal in BPM scheduling (S1 timer start events allow a date, a duration and a cycle;
UNVERIFIED clause). (a) a calendar field on the job; (b) a tenant calendar table; (c) a core change in
`Schedule.first_slot_not_before` (called at `scheduled_jobs.ex`). Recommendation: (c), then (a): the slot computation is core code. Cannot live in a tenant
alone. FLAG FOR THE OWNER.

**G6. Graph limits are constants.** 500 nodes, 2000 edges (`lib/letflow/definitions/graph.ex`). These are protective, not a book
rule: keep in core. No option asked; listed so that nobody searches for a setting that is not there.

**G7. Script sandbox limits and the `solo_audited` flag.** Limits are core (`lib/letflow/scripts/runtime.ex::Letflow.Scripts.Runtime`); `solo_audited` is a
platform flag (`lib/letflow/scripts/policy.ex::Letflow.Scripts.Policy`). By D-251 these stay out of the tenant: they protect other tenants (INV-3, S6). FLAG
FOR THE OWNER only if a pilot tenant asks for a higher limit: that would be a platform-level exception, not a
tenant setting.

**G8. Document number series format.** A sequence module exists (`lib/letflow/documents/document_sequence.ex`); I did not find a tenant
route that sets prefix or width (searched `lib/letflow/routers/documents.ex` headings only). Documented-information
control (S3, UNVERIFIED) expects identifiable documents, and the format is normally the organisation's. (a) a
tenant series definition (prefix, width, reset period); (b) a setting per document type; (c) leave. Recommendation:
(a) after confirming the code: UNVERIFIED claim, the task that follows must read the module first.

**G9. Service catalog.** The list a process may call is core code (`lib/letflow/service_catalog.ex`). (a) tenant-registered
services (calls to the tenant's own HTTP endpoints, under INV-9 checks); (b) none; (c) leave. Recommendation: (a),
since a tenant integration is the preferred way. FLAG FOR THE OWNER: it opens outbound calls (money and data risk).

## 3. What cannot live in a tenant (stated with reasons, for the owner)

1. Sandbox and outbound-address rules (G7, INV-3, INV-9): a tenant relaxing them harms other tenants.
2. Self-approval refusal and the weaker SoD mode (G3, `lib/letflow/scripts/policy.ex::Letflow.Scripts.Policy`): the control exists to stop one person
   acting alone (S5).
3. Widening of the attachment types (G2): same reason as 1.
4. A business calendar engine (G5): needs core code.

## 4. Checks and limits of this note

- All `file:line` were re-opened on `origin/main` on 3 Dec 2026 through `git show` / `git grep`, router lines
  included; the sub-process engine file and the sequence module were not read in depth (marked above).
- "None found" means no setting in the file named; `config/` and module packs were not searched.
- No standard clause number is claimed; sources are named by title and year only and UNVERIFIED at clause level.
- Assumption (UAT assumption, to be confirmed by the process owner): the recommendations above are the BA's reading
  of D-251/D-252; none is a decision.
