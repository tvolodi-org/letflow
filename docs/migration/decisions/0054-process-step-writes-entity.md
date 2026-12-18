# 0054 -- A process step writes entity records in the same transaction as the task completion

Status: Accepted: ruled by the advisor session (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15; BA-delegated defaults marked as such may be vetoed by the advisor.

Date: 2026-10-14, reworked 2026-10-15 (rework 2 and rework 3). Drafted by `CODE-DESIGNER`. Owner: `ORCH`. Roadmap: wave 2, item "Process step writes entity in the same transaction" (`docs/migration/core-roadmap-20261014.md`); WMS slice 5 (stock ledger) starts after it.

Depends on / related: 0039 D3 (core must not depend on modules), 0050 (D3 reference contract, D7 `managed_by`, D8 `scope_node_paths`), 0051 (D1 script/instance principal, T12, T13, T14), 0053 (D2 hook 1 runtime shape, F10 behaviour rule; hook 2 "Record E" depends on THIS record), GH #2528 (merged), #2529 (merged), #2543 (merged, f7ce96f0), #2550 (open; HARD prerequisite, see D9), #2534 7c (open).

## Scope: what is decided and what is direction

BINDING when ratified: how a process step declares entity writes, the single transaction they share with the task completion, the lock-order rule, the idempotency key, version expectations, the managed-by / append-only / field / scope rules, the privilege model, failure codes, audit. NOT decided: script outputs as commands (D2 only fixes how they map onto this record), hook 2 (Record E), after-commit triggers (Record T), org-relative assignment. DIRECTION only: option C (script outputs) and the `Letflow.Engine.EntityPort` merge with 0053's read port (open point 8).

## Decision as given / Deviations from the relayed wording

1. "Idempotency key = task id + line index": done, with a reserved `sys:step:` prefix enforced INSIDE `Records.*` (D9), because the key space is a single unique index per tenant (`lib/letflow/event_store.ex`).
2. "Retryable vs not": only `entity_write_contention` is retryable; a version conflict is not retried blindly even though HTTP 409.
3. Rework 2 removes from the first draft: the `last_writer_wins` / `"any"` expectation, the `org_structure: true` node flag with a per-tenant cap, and the `read_in_step` free-form expected (kept in a narrowed form, D5). They were scope creep (REVIEWER R9); org-type writes are decided by D6 ownership alone.
4. Rework 3 closes the `_sys.` namespace centrally in `VariableMerge` (D1a), states how entity writes run on the service-task path (D3), scopes the contention rescue to the `Repo.transaction()` call (D3), re-checks `writable_by_process` at run time (D4a), and makes the scope-ceiling read lock explicit (D4b). Rework 2 adds: a Consequences section, a privilege-delegation model (D4a), a server-side input source (D1a), an ownership stamp specification (D6).

## Context

Current state, verified on `main` (42c33024) by file:line:

- Today the write is a separate follow-up call. `Letflow.Modules.Exam.Certificate` calls `Records.create_record/2` (call at `lib/letflow/modules/exam/certificate.ex`; the deterministic-key explanation is in the moduledoc) with key `"certificate:issue:" <> session_id` and `idempotency_match: :target`. Nothing ties it to a task completion; a crash between the two leaves a completed task with no record, or the reverse.
- `Engine.complete_task/3` (`lib/letflow/engine.ex`) builds one `Multi` in `run_complete_task/6` (`lib/letflow/engine.ex`): `:task` (lock tasks row), `:instance_projection` (lock projection row), `:snapshot_and_state`, `:completion_guards` (`check_completion_guards/6`, `lib/letflow/engine.ex`), `:form_expression_reevaluation`, `:merge` (output variables), `:transition`, then the tail `Multi.merge`, all in one `Repo.transaction()` (`lib/letflow/engine.ex`). The transaction is wrapped in a blanket `rescue exception -> {:error, {:transaction_failed, exception}}` (`lib/letflow/engine.ex`). The public error union is `complete_error` (`lib/letflow/engine.ex`); a refusal inside the Multi becomes `{:completion_refused, ...}` mapped to `{:output_refused, ...}` or `:separation_of_duties`. `:merge` can return `{:ok, {:execution_error, args}}` (a "successful" step that records an instance error; the return is at `lib/letflow/engine.ex`, VERIFIED on main in rework 3; the `:merge` step spans `lib/letflow/engine.ex`).
- Lock inventory (`engine.ex` moduledoc "EE-12"): the section's opening claim (: every lock "is scoped to a single `instance_id`, never wider"); `complete_task/3` locks `tasks` then `instance_projections`; `EventStore.append` takes the `instance_sequences` row of the stream (; code `lib/letflow/event_store.ex`); the sentence "**No global or table-level lock is held anywhere in these write paths.**" (); the clause that none of the three modules holds "a `LOCK TABLE`" (); the "Lock ordering" paragraph (: "same-instance deadlock-avoidance discipline, not a cross-instance one"); and the isolation statement () that cites `test/letflow/engine_concurrency_test.exs` (REQ-055). The test asserts overlap depth > 1 across DIFFERENT instances (`test/letflow/engine_concurrency_test.exs`, failure text "accidentally-reintroduced global lock/serializer"); it does not quote the moduledoc sentences, so the amendment does not break it, but it MUST keep passing (D3 amendment list).
- `Records.create_record/update_record/delete_record` each run ONE `Multi` and `Repo.transaction/1` via the private `run_command/2` (`lib/letflow/entities/records.ex`): `EventStore.append_multi/3` adds FIXED step names (`:active_instance_guard`, `:assign_sequence`, `:idempotency`, `:insert_event`, `:update_projection`, optional `:store_oversized_payload`; `lib/letflow/event_store.ex`) and `Records` adds fixed `:check_record_version`, `:upsert_record_latest`, `:dual_write_promoted_columns` (`lib/letflow/entities/records.ex`). `interpret_result/3` (`lib/letflow/entities/records.ex`) pattern-matches on those fixed names. `Ecto.Multi` raises on a duplicate step name. `EntityTypeInstance.get_or_create/2` runs EAGERLY before the Multi (`lib/letflow/entities/entity_type_instance.ex`, `lib/letflow/entities/records.ex`), and `update_record` does eager reads (`fetch_active_definition`, `fetch_existing_record`, `validate_field_values`, `lib/letflow/entities/records.ex`) and builds event attrs before the transaction (`build_event_attrs`, `lib/letflow/entities/records.ex`). Entity events live on a per-entity-type synthetic instance stream, so the lock is the per-TYPE `instance_sequences` row (`lib/letflow/entities/records.ex`).
- No public function returns the Multi. A nested `Repo.transaction` would work physically but Postgres cannot roll back an inner transaction independently, and `interpret_result` would conflict with the engine's steps.
- Concurrency (#2528): `expected_last_event_global_seq` adds `:check_record_version`, a `FOR UPDATE` re-read of the record row after the sequence lock and idempotency claim; mismatch returns `{:error, :record_version_conflict}` (`lib/letflow/entities/records.ex`), mapped to HTTP 409 in `render_record_command` (`lib/letflow/routers/entities.ex::POST /api/v1/entities/records/:entity_type/export`). `expected_seq/1` raises `ArgumentError` on a bad value (`lib/letflow/entities/records.ex`).
- Append-only (#2529): `update_record`/`delete_record` return `{:error, {:entity_append_only, type}}` when the CURRENT active definition has `"append_only" => true`; create is unaffected (`lib/letflow/entities/records.ex`).
- Idempotency (#2543): the key is bound to command, actor, entity type, target record id and field values; reuse with a different request is `{:error, :idempotency_key_reuse}` (`lib/letflow/entities/records.ex`). The key space is ONE unique index per tenant (`lib/letflow/event_store.ex`, `conflict_target: :idempotency_key` at ). The HTTP router takes the key from the client body or mints a UUID (`lib/letflow/routers/entities.ex::POST /api/v1/entities/records/:entity_type/export`), so a client can choose any string, including one a server later derives: that is #2550 (text NOT FOUND, only its title "Idempotency key squatting", roadmap line 44).
- Payload size: the inline limit is `@payload_inline_max_bytes 4096` (`lib/letflow/event_store.ex`); larger payloads go to the stored-payload `$ref` mechanism (`lib/letflow/entities/records.ex` is `resolve_original_payload`, a read-back helper, NOT a size rule; the first draft cited it wrongly).
- Event types: `Registry.validate_payload/3` returns `{:error, :unknown_event_type}` for an unregistered type (`lib/letflow/event_store/registry.ex` via `get_type`), called at `lib/letflow/event_store.ex`. So `TASK_ENTITY_WRITES_APPLIED` MUST be registered (migration/seed) or every completion with lines fails. VERIFIED.
- Permission atoms (`lib/letflow/api/authorization.ex`): `:DefinitionsWrite` (), `:DefinitionsActivate` (), `:EntitiesRecordsWrite` (), `:EntitiesDefinitionsWrite` (), `:EntitiesRestrictionsManage` (). `ProcessDefinitionsWrite` (first draft) does NOT exist.
- Layering: `lib/letflow/engine.ex` and `lib/letflow/engine/*.ex` contain no `Letflow.Entities` / `Records.` reference. 0039 D3 forbids files outside `lib/letflow/modules/<id>/` referencing a module and checks it with `mix letflow.check_boundaries`.
- `managed_by`: NOT FOUND in `lib` code (only a comment `definition.ex` and `lib/letflow/api/error.ex`). `owner_module`: NOT FOUND in `lib`/`priv`. Instance `scope_node`: NOT FOUND in code. `scope_node_paths` / `ScopeNodePaths.lock!`: NOT FOUND. REQ-496 (GH #2530) and its design rev 3 are NOT on main (`lib/letflow/design/req496*` absent); D3 rule 3a is taken from the relayed, validated design and must be re-verified after merge.
- Field restrictions: `FieldGrants` is read-side redaction only (`lib/letflow/entities/query/field_grants.ex`); `Records` references no restriction. A restricted field is write-open today; `:EntitiesRestrictionsManage` is a restriction-ADMIN permission, not a data-access grant.
- Service tasks use `EventStore.platform_actor_id()` (`lib/letflow/engine/service_task_dispatcher.ex`; sentinel `lib/letflow/event_store.ex`). The service-task result is applied in a second transaction via `advance_after_service_task_outcome/4` (`lib/letflow/engine.ex`), which is an imperative `repo.transaction(fn -> ... repo.rollback(reason) ... end)` (); it locks the dispatch row then the projection (`advance_service_task_dispatch/4`), merges the HTTP response body with `VariableMerge.merge(seed_state.variables, decoded_body, nil)` (, no key filter), and `do_persist_service_task_advance/10` () builds a real `Multi` and runs it with a NESTED `repo.transaction(multi)` (; the nesting is documented in the comment at ) inside a function-level `rescue` (). Whether the sentinel is accepted as `actor_id` on entity-type streams: NOT VERIFIED.

## Options

### Who declares the write

A. **Declared on the node as `entity_writes`** (a list of commands, interpreted by the engine, validated at definition activation). Pros: reviewable and auditable without running code; works for HUMAN_TASK and SERVICE_TASK identically; the activation check can enforce `managed_by`, append-only, scope columns and field lists before anything runs; no module dependency. Cons: limited expressiveness (values come from variables / constants, no logic).
B. **Module callback**. Pros: arbitrary logic. Cons: core would call into a module (0039 D3 allows only the Catalog edge), a code deploy per process change, and the callback runs inside the locked transaction (unbounded time under row locks).
C. **Script outputs as commands** (0053 hook 1). Pros: tenant logic. Cons: not built (#2534 7c open); the script principal is tenant-wide-only (0051 D1); scripts must stay pure (0053 D4).

**Recommendation: A, with C and B mapped onto the same command list.** The write itself is one engine-owned data structure, the `entity_write command` (D1). A script (C) later PRODUCES the same list as validated output through the identical path with the identical checks. A module (B) needs no callback: a module that must write a managed type ships the process definition that declares the write and is recognised as the owner by D6.

## Decisions

### D1. The command shape and where it is declared

An `entity_writes` attribute on a HUMAN_TASK node (applied on completion) and on a SERVICE_TASK node (applied with the result, in the existing second transaction, `lib/letflow/engine.ex`). Each line: `op` (`create | update | delete`), `entity_type`, `record` (update/delete: a server-side variable reference, D1a), `fields` (map field name -> server-side variable reference or constant; whole-document replacement as in `update_record`, `lib/letflow/entities/records.ex`), `expected` (D5), optional `output_record_id_var` (create: the engine stores the minted record id in an instance variable; the name MUST be `_sys.`-prefixed (D1a) and is written ONLY by the engine-internal writer after the create line, in the same transaction; it MUST NOT be pre-seeded, and a create line never accepts a client-chosen record id, `lib/letflow/entities/records.ex` mints it). The engine also writes `<output_record_id_var>.seq` (the `event_global_seq` of that create) so a LATER line of the same instance can use it as `expected` (D5). Values come ONLY from the allowed sources of D1a and constants; no expressions beyond what `Letflow.Engine.Expr` offers for gateways.

Activation REFUSES a definition whose lines reference an unknown / non-active entity type, an unknown field, a type for which the designer is not authorised (D4a), any declarative line on a `managed_by` type (D4 open-point-2 correction; managed types are written only through a module-registered handler, D6), an update/delete on an append-only type (D7), a line that maps any value onto a scope column (D4b), more than 20 lines on a node, or an input that violates D1a. The 20-line cap is ALSO enforced at runtime on the pinned snapshot (a hand-edited snapshot must not bypass it).

### D1a. Where `record`, `fields` and `expected` may come from (closes the completer-controls-input hole)

`:merge` writes the COMPLETER's submitted output variables. A variable that feeds `record` or `expected`, or a `fields` entry, from a form output lets the completer pick the target record, defeat the version check (submit the current seq) or choose values. Rules:

1. `record` and `expected` may reference ONLY variables in the **engine-owned namespace** `_sys.`. Definition of the namespace (flat, once): instance variables are a flat string-keyed map (`lib/letflow/engine/variable_merge.ex`, `merge/3` iterates `Map.keys(incoming_variables)`); the reserved keys are exactly the key `_sys` (even when its value is a map) and every key beginning `_sys.`; a reference names the flat key `_sys.<name>`, never a nested path, so no map under another key can reach it.
2. **Central closure (N1).** `VariableMerge.merge/3` is the one choke point and REFUSES any reserved key in `incoming_variables` before it validates or applies anything, returning the same `{:rejected, current_variables, [execution_error event]}` shape as a schema rejection, with a new reason `:reserved_variable_key`. It is applied from EVERY external source that already goes through `merge/3`: form outputs (`:merge`, `lib/letflow/engine.ex`), the service-task result body (`lib/letflow/engine.ex`; the response is attacker-influenceable data, so a body carrying a reserved key is rejected like a schema-rejected body is today; the handling of the `{:rejected, ...}` branch after  is NOT re-read here, the requirement must confirm it fails the advance), sub-process output mapping (`lib/letflow/engine/sub_process.ex`; a child's `_sys.` values never propagate to the parent), and replay (`lib/letflow/engine/reconstruction.ex`, see item 3). Advisor answers to the former NOT VERIFIED list (advisor session, against origin/main 1465df2a1; Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15.) replace it. `VariableMerge.merge/3` is called by: task completion (`lib/letflow/engine.ex`, with validations), sub-process (`lib/letflow/engine/sub_process.ex`, with validations), the service-task result (`lib/letflow/engine.ex`, validations `nil`), replay (`lib/letflow/engine/reconstruction.ex`, `nil`) and a no-op (`lib/letflow/engine/transition.ex`). Process START variables do NOT go through `merge/3`: `PinResolver.validate_initial_variables` validates them against the pinned JSON schema, so the `_sys` / `_sys.` refusal MUST be added there too (same reason code, same rejection shape as a schema rejection). No message node type exists (`correlation_key` only dedups starts), so there is no message-variable source; timers carry no variable payload; scripts are not built yet (0053 D2 requires a merge with real validations, which then inherits the refusal; hook 1 outputs map to variables and cannot write `_sys.`; option C may only influence `_sys.` by producing `entity_writes` lines through D2). Still NOT VERIFIED: any admin variable-patch endpoint (the requirement routes it through `merge/3` or gives it the same check). Activation checks of the node's own form schema are insufficient alone (variables written by EARLIER tasks' forms are not covered); the central runtime refusal is what protects.
3. **Engine-internal writer.** Reserved keys are written only by a SEPARATE function (e.g. `VariableMerge.put_sys/3`) that takes engine-computed values, is not reachable from any path carrying an external map, and is the only way to bypass the refusal; a test asserts no call site of it receives data derived from a request, form, HTTP response, start input, message or script. Because replay and projection rebuild merge recorded events through `merge/3` (`lib/letflow/engine/reconstruction.ex`), engine-written `_sys.` values are recorded as their own event kind (registered like `TASK_ENTITY_WRITES_APPLIED`, D10) which reconstruction applies through the same internal writer; the event name and payload are the requirement's design. Replay never re-executes `entity_writes` (D11).
4. **`bind_at_activation` is DROPPED.** It had no defined source and would add an engine -> entities read edge at activation (the TOCTOU of open point 3). The only legitimate `_sys.` sources in this record are (a) `output_record_id_var` and its `.seq`, written after a `create` line of the same instance (D1, D5), and (b) engine-held state copied by the engine itself (instance scope node, once 0051 exists). `update`/`delete` lines on records the same instance did not create therefore have no legitimate `record`/`expected` source and are out of scope of this record until a read edge exists (open point 3, resolved below; open point 8, resolved in D2).

   **Ruling. Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15.** (open point 3, option (b), MVP.) Steps may only CREATE records on append-only types; an update or delete of a record the instance did not create is refused (at activation and at run time). The re-activation scheme (a) of the former open point 3 is not built; a conflicting `expected` on the same-instance path (D5) returns `record_version_conflict` as specified in D8 and is not an MVP surface. WMS slice 5 needs only create lines.
5. `fields` entries MAY reference form outputs (that is the point of a worker entering a quantity) but the VALUE then passes the type's own field validation (`validate_field_values`) AND the write-side field check of D4c; a `fields` entry never names a scope column (D4b).
6. A line whose `record` or `expected` input would be a form output is REFUSED at activation. (A completer can therefore never choose which record is written and never skip the version check. This closes the S9 bypass.)

### D2. Layering: a behaviour defined in the engine, implemented in Entities

The engine names no `Letflow.Entities` module. It defines a behaviour `Letflow.Engine.EntityWrites` with callbacks `multi(multi, lines, ctx)` (appends the steps for the lines to the caller's `Multi` and returns it) and `validate_lines(lines, definition_ctx)` for activation. `Letflow.Entities.StepWrites` implements it, injected by configuration (same mechanism and same REVIEWER sign-off as 0053 F10: one new engine -> entities dependency edge, via behaviour). Whether `mix letflow.check_boundaries` allows a core->core behaviour impl injected via `Application.get_env`: NOT VERIFIED (not run in rework 2); the implementing requirement MUST run it.

`Records` gains a public `command_multi/3` returning `{:ok, Multi.t()} | {:error, term()}` (building can fail: definition missing, validation). It is NOT a thin export of today's private Multi; it MUST satisfy:

1. **Namespaced step names (composability).** `command_multi/3` takes a `line_key` (the declared line index) and prefixes every step it adds, including those added by `EventStore.append_multi/3`: `{:line, index, :assign_sequence}`, `{:line, index, :idempotency}`, `{:line, index, :insert_event}`, `{:line, index, :check_record_version}`, `{:line, index, :upsert_record_latest}`, etc. `EventStore.append_multi/3` therefore gains a step-name prefix option (it hard-codes the names at `lib/letflow/event_store.ex` today). The existing single-command path passes no prefix and keeps the current names and `interpret_result/3` unchanged (D12).
2. **Error decoding.** A new `interpret_in_multi/1` decodes `{:error, {:line, index, step}, reason, _changes}` into `{:entity_write_refused, index, code}`. It has NO duplicate-as-success clause: the single-command `interpret_result` treats `{:duplicate_idempotency_key, event}` as success (`lib/letflow/entities/records.ex`); inside a completion a duplicate is an integrity error (D9) and MUST NOT be mapped that way.
3. **No eager work inside the transaction.** `EntityTypeInstance.get_or_create/2` for EVERY line's type runs BEFORE the transaction opens (types are known from the node, so the engine calls a `StepWrites.prepare/2` before `Repo.transaction`); it is an insert that would otherwise add an unlisted lock edge (unique-index wait) under the instance locks. Everything that depends on the existing record (existing row, carry-over of unseen fields, old scope value, the version value) is computed lazily in a `Multi.run` AFTER the type sequence lock and the record row `FOR UPDATE`, never from a pre-lock read. Pure validation that needs no row (definition lookup, field-name check) may run before.

Script outputs (option C) call the same behaviour; modules (B) never call it.

**Ruling. Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15.** (open point 8, resolved.) There is ONE engine -> entities port, `Letflow.Engine.EntityPort`, a single behaviour carrying both the read callbacks (0053's read port) and the write callbacks (`multi/3`, `validate_lines/2`, `prepare/2` of this record). The name `Letflow.Engine.EntityWrites` used above is the write half of that behaviour, not a second behaviour; there is one injected implementation, one config key and one `check_boundaries` allowance, and one REVIEWER sign-off for the edge (F10).

### D3. One Multi, one execution order, lock order

Amended by 0061 (engine lock order is a platform invariant: for a sub-process child the ancestor group is taken after step 2 and before steps 3a/4, and the service path takes the entity-type rows before its first audit write).

All lines of one node run as additional `Multi` steps of the SAME `Repo.transaction()` as the completion (new step `:entity_writes` placed after `:merge` and before `:transition`). A refusal of any line aborts the whole Multi: the task stays `pending`, no event, no record, no idempotency claim commits.

**Execution order (normative, numbered; identical to the declared steps):**

0. BEFORE the transaction: `get_or_create` for every line's type (D2.3), in its OWN short transaction with `SET LOCAL lock_timeout` / `statement_timeout` (open point 4, a smaller value) so a concurrent create of the same type's row cannot hold the completion unbounded; a timeout there maps to `entity_write_contention` before the main transaction opens. It is safe to commit independently: `get_or_create` is idempotent and leaves only an empty per-type synthetic instance, never a record or event (N6).
1. `tasks` row `FOR UPDATE`.
2. `instance_projections` row `FOR UPDATE` (1-2 are the existing instance mutex, `lib/letflow/engine.ex`).
3. The instance's own `instance_sequences` row (any instance-stream append, e.g. in `:merge`).
3a. ONLY when a line's type feeds `scope_node_paths` (org-tree types, owned by the org module per D6) OR is a scoped type whose ceiling check (D4b) reads `scope_node_paths` (N5): the `scope_node_paths` SHARE ROW EXCLUSIVE table lock via `Letflow.ScopeNodePaths.lock!(prefix)`, taken by the engine immediately AFTER step 3 and BEFORE step 4. (Rule order is therefore 1, 2, 3, 3a, 4, 5; the first draft's text put 3a before 3 in prose; this is corrected: 3a follows 3 and precedes every entity-type lock.) The `lock!` implementation MUST NOT interpolate the tenant schema name into SQL; it uses a validated/quoted identifier (INV-7).
4. Lines are EXECUTED sorted by `(entity_type, declared index)`. For each line in that order the sequence is: (4a) the type's `instance_sequences` row `FOR UPDATE` (taken by the first command of that type via `lock_and_increment_sequence`, held to commit); (4b) idempotency claim; (4c) for update/delete, the record row `FOR UPDATE` (`:check_record_version`); (4d) read-dependent computations (D2.3); (4e) event insert and `entity_record_latest` upsert.
5. `:transition` and the tail.

Lock order is therefore lexicographic over `(type, sequence-row < record-row)`: for each type, sequence row first, then that type's record rows, types in ascending `entity_type` byte order. Idempotency keys and error indexes keep the DECLARED index.

**Record-row order, resolved.** Two lines on the SAME type touching records (r1, r2) and (r2, r1) in two completions: both completions take the type's sequence row first (4a), and it is held to commit, so the second completion waits there and never reaches the record rows while the first holds them. Record-row order is therefore moot for every writer that goes through the event-store sequence protocol (all `Records` and engine writers take sequence-then-record). The first draft's "ascending record_id" sentence is DELETED because the execution order sorts by `(entity_type, declared index)` and the sentence was not implemented. Whether any other path locks `entity_record_latest` rows `FOR UPDATE` outside `lib/letflow/entities/records.ex`: NOT VERIFIED exhaustively (a grep of `lib` outside `engine.ex` showed no other locker on that table among the first 20 hits; not complete). The implementing requirement re-greps; if another locker exists, lines are sorted by `(entity_type, record_id, index)` for update/delete.

**Deadlock check, three scenarios.**
- Completion with lines vs concurrent `Records.update` of the same type: both take the type sequence row first (`lib/letflow/event_store.ex`, then `lib/letflow/entities/records.ex`); the completion also holds 1-3, which `Records.update` never requests. No cycle.
- Completion vs an org move (REQ-496 rev 3: table lock, then per-type sequence, then record): a completion with org types takes 3a before 4, same order; a completion without org or scoped types never takes 3a and holds nothing the org move needs before 4 except the org types' sequence rows, which it takes only if it writes org types (then it took 3a first). SAFE under rev 3; NOT VERIFIED against merged code.
- Two completions of different instances with line sets (A,B) and (B,A): both execute (A then B). The instance's own `instance_sequences` row (step 3) may in fact first be taken only in `:transition` (after step 4) if `:merge` appends no instance event; that is harmless because every writer of that instance stream holds the projection mutex (steps 1-2, or the dispatch-then-projection locks of the service path), so that row is never contended in the opposite order. SAFE, provided no step before 4 (`:merge`, any hop chain in `:transition`, which runs AFTER 4 in this order) touches an entity-type sequence row; that is true for `:merge` (instance stream only) by construction; NOT VERIFIED for the `:transition` hop chain emitting entity events (none known).

**SERVICE_TASK path (N2).** `advance_after_service_task_outcome/4` is an imperative `repo.transaction(fn -> ... repo.rollback(reason) ... end)` (`lib/letflow/engine.ex`), but it is NOT Multi-free: `do_persist_service_task_advance/10` (`lib/letflow/engine.ex`) builds the real `Multi` (hop chain, timer arms, dispatches, `:service_task_completed_event`, `:projection`) and runs it with a nested `repo.transaction(multi)` (). `StepWrites.multi(multi, lines, ctx)` therefore appends `:entity_writes` to THAT Multi, after the hop-chain / timer / dispatch steps and before `:service_task_completed_event` and `:projection`; no imperative twin of the steps is needed, and the same composed steps and checks run on both paths. Lock order there: dispatch row (), projection row (), then the Multi steps, so rules 3-5 hold unchanged after those two locks; entity-type locks are requested only inside `:entity_writes`. Semantics: the nested `repo.transaction(multi)` is the same connection and the same Postgres transaction as the outer, so a failing entity step returns `{:error, step, reason, _}` from the inner call, which `do_persist_service_task_advance` already returns as `{:error, reason}` (), and the outer then calls `repo.rollback(reason)`, rolling back the dispatch re-lock, the advance and every entity write together. `reason` is decoded by `interpret_in_multi/1` into `{:entity_write_refused, index, code}` before it propagates. A refusal audit is NOT written in the inner call (it would roll back with the outer, ISS-0784 comment ); it is written by `ServiceTaskDispatcher` after the outer returns, as for existing rejections. The `execution_error` branch of that function (`{:error, {:execution_error_not_supported_for_service_task_advance, _}}`) needs no skip rule. The `SET LOCAL` timeouts are issued as the first statement of `:entity_writes` here (the dispatch and projection waits at  are not governed by them); the interaction of `SET LOCAL` with the nested call is NOT VERIFIED by a test (AC 19). Lock-order inversion against `complete_task` (tasks then projection): none found (the service path takes dispatch then projection and does not take `tasks`; no path was found that takes the dispatch row after the projection or `tasks`); the requirement re-proves it by reading both and adds a test.

**Ruling. Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15.** (open point 6, resolved.) Atomicity with the RESULT apply is ENOUGH for stock posting, on these conditions: (1) stock posting happens ONLY inside the result-apply transaction (the `:entity_writes` step above) or in a HUMAN_TASK step; (2) it is keyed by `(instance, node, attempt)` and never depends on a side effect of the HTTP call; a lost response is an incident to be resolved, never a second posting; (3) external systems (1C, SAP) are told AFTER the posting, through the outbound mirror (an after-commit mechanism), never before and never as part of the posting. Tension to be closed by the WMS slice 5 requirement: D9 keys the entity-write line on the dispatch row id and states it is not keyed on attempt; the `(instance, node, attempt)` key of this ruling is the stock-posting business key and must be defined so that a lost response or a retry of the same dispatch maps to the same posting.

**Timeouts and contention (INV-8, N3).** The transaction runs `SET LOCAL lock_timeout` and `SET LOCAL statement_timeout` (values: open point 4) as its first statement (HUMAN_TASK; for the service path see above), plus an overall wall-clock guard checked between lines. These are applied ONLY when the node has `entity_writes`, so completions without lines behave exactly as today; for such completions the waits on `tasks` and the projection also fall under `lock_timeout` (a plain instance-mutex wait becomes `entity_write_contention`; accepted). A Postgres `40P01` (deadlock), `55P03` (lock not available) or `57014` (statement timeout) is RAISED as `Postgrex.Error` out of `Repo.transaction` (Ecto rolls back, then re-raises), not returned as a Multi error. Rescue placement: the existing blanket `rescue exception -> {:error, {:transaction_failed, exception}}` (`lib/letflow/engine.ex`) is function-level and also covers the post-commit stages `maybe_snapshot_after_complete_task`, `emit_task_completed_telemetry` and `interpret_complete_result` (`lib/letflow/engine.ex`); a contention code raised THERE would be reported as "nothing committed" for a task that DID complete. Therefore: (1) wrap EXACTLY the `Repo.transaction()` call (`lib/letflow/engine.ex`) in its own `try ... rescue` that matches `%Postgrex.Error{postgres: %{code: code}}` for the three codes (and `DBConnection.ConnectionError`, pool/checkout timeout) and returns a tagged `{:error, {:entity_write_refused, :contention, :entity_write_contention}}`; because Postgres errors re-raise only after rollback, a rescue at that exact point means nothing committed; (2) the tagged result skips the post-commit stages and goes straight to the error union; (3) the post-commit stages, and any exception from them, stay under the existing blanket clause and are never mapped to contention; (4) the blanket rescue at `lib/letflow/engine.ex` is kept, and the new clause sits ahead of it by clause order, active only when the node has lines; (5) on the service path the same wrap goes around the nested `repo.transaction(multi)` (); because it is nested, "nothing committed" is true only once the OUTER transaction has returned, so the tag is mapped to the public error after `advance_after_service_task_outcome/4` returns; (6) a step inside `StepWrites` MUST NOT rescue a database error and continue (the transaction would be aborted, `25P02`). A bad `expected` value (which makes `expected_seq/1` raise, `lib/letflow/entities/records.ex`) is validated first by `StepWrites` and mapped to `validation_failed`, never allowed to crash the completion.

**Amendment of EE-12 (this record changes exactly these sentences; they are rewritten in the implementing PR):**
1. The section's opening scope claim, `lib/letflow/engine.ex` ("scoped to a single `instance_id`, never wider"): rewritten to say the claim holds for the engine's own locks, and that `entity_writes` additionally takes entity-type sequence rows (PER TYPE, therefore cross-instance within a tenant), record rows, and, for org types only, the `scope_node_paths` table lock.
2. The sentence at `lib/letflow/engine.ex` ("No global or table-level lock is held anywhere in these write paths."): replaced by: no global/table-level lock is held EXCEPT the `scope_node_paths` table lock of rule 3a, taken only by completions whose lines write org-tree types or scoped types (N5).
3. The clause at `lib/letflow/engine.ex` listing "a `LOCK TABLE`" among things the modules do not hold: amended to except `ScopeNodePaths.lock!` reached through `entity_writes`.
4. The "Lock ordering" paragraph, `lib/letflow/engine.ex` ("same-instance ... not a cross-instance one"): extended with rules 3, 3a, 4, 5 and the statement that entity-type locks are cross-instance and ordered by this record.
5. The closing statement at `lib/letflow/engine.ex` about isolation resting on the row-locking discipline "verified ... by `test/letflow/engine_concurrency_test.exs` (REQ-055)": extended to say that test covers instance isolation only and that cross-instance entity-type contention is covered by AC 6. The REQ-055 test itself asserts overlap depth > 1 across different instances (`test/letflow/engine_concurrency_test.exs`) for completions WITHOUT entity_writes; it does not assert any of the five sentences, so it needs no edit and MUST pass unchanged. A completion WITH org-type lines serialises other org writers by design.

**Bounds:** at most 20 lines per node (activation and runtime). Per-line field-value size follows the existing entity payload limit (`@payload_inline_max_bytes`, `lib/letflow/event_store.ex`; larger payloads use the stored-payload `$ref`).

### D4. Principal, privilege and field rules

**D4a. Privilege delegation (stated, not implied).** A task completer needs `:TasksComplete` plus assignment; `:EntitiesRecordsWrite` is held only by admin-class roles. A completion with `entity_writes` therefore writes records the worker's own role could not write: the write is a DELEGATED privilege of the **activator**. Rules:
1. At definition activation the engine records, on the definition version, `activated_by` (principal id), the permissions evaluated (`:DefinitionsActivate` and `:EntitiesRecordsWrite`) and the set of `(entity_type, op)` pairs authorised. The authority is evaluated and RECORDED at activation and is not re-evaluated per run.
2. **Per-type designer authorisation (N4)**: coarse `:EntitiesRecordsWrite` is NOT enough. Declaring `entity_writes` on a type requires an explicit per-type allow: a `writable_by_process` flag on the entity type definition. (a) **Who may set it**: only a principal holding `:EntitiesDefinitionsWrite` (`lib/letflow/api/authorization.ex`), through the existing type-definition write path; an `:EntitiesRecordsWrite`-only or `:DefinitionsWrite`-only principal cannot. (b) **Where it is refused**: setting `writable_by_process` is refused outright on `managed_by` types, org types (the `org_*` family and any type feeding `scope_node_paths`), user/role-adjacent types and attachment-metadata types; the refusal lives in the type-definition write path, not in the UI. (c) **Re-checked at RUN time**: the flag is read from the CURRENT active type definition, which D2.3 already reads under lock, on every execution of a line; if it is absent the line is refused (`write_not_permitted`), so removing the allow stops a running definition. Activation checks it too (fail early). (Closes first-draft open point 1: per-type, not coarse.)
3. At run time the write never exceeds BOTH the activator's grants as recorded at activation AND the completer's scope: a line is refused if the completer's role scope (existing completion authorization) does not cover the instance, and the field/scope ceilings of D4b/D4c use the recorded activator grants for the field check and the INSTANCE scope for the scope check.
4. If the activator is later deactivated (#2557) the definition keeps running with the recorded authority; this is flagged as a known weakness: deactivating a principal MUST mark its definitions `needs_reactivation` (open point 9) rather than silently continuing; until built, the weakness is accepted and documented. Built by GH #2692 (REQ-515): a flag on the active row (`activation_state`, `status` unchanged), set in the writer's transaction, with `POST /definitions/:id/reactivate` as the in-place fix; the task keeps its pending status.

5. **Amendment (2026-10-15, supervisor ruling under delegation, advisor FYI; from letflow-4's B1 review of GH #2587): the activator is a principal of the TARGET tenant.** D4a was silent on whose schema the activator lives in. The activator recorded in `activated_by` is always a principal of the tenant the definition is activated in. **Cross-tenant promotion of a graph that carries entity-write lines is REFUSED at promotion** with the distinct code `entity_write_activator_not_in_target_tenant`; this is documented as a PILOT LIMIT. Promotion has NO draft mode (the target row is inserted as `:draft` and activated inside the same swap, `lib/letflow/definitions/promotion.ex`), so such a graph cannot be promoted at all; both promotion routes answer 422. Recovery: the graph is created as a DRAFT directly in the target tenant and ACTIVATED there by a target-tenant user, who then becomes the recorded activator. (Corrected 2026-10-15 from letflow-4's B1 implementation: the first wording of this note said "promoted as a draft".) The activator of a promotion's apply step is the APPLYING principal (`apply_review/4`'s `actor_id`), never `review.requested_by`. The platform operator never activates a definition in another tenant.

**D4b. Scope ceiling (0051 T12/T13/T14).** The write is authorized against the INSTANCE `scope_node`, never re-derived from the caller. (1) Activation REFUSES any line that maps a variable or constant onto a scope column (scope is never taken from a mutable field). (2) On create, the scope column is set by the engine to the instance `scope_node`. (3) On update/delete, the OLD scope value is read from the row UNDER the row lock (D2.3), and both OLD and NEW values must lie inside the instance subtree. (4) An instance with no node or `:unresolvable` is denied for scoped types; `tenant_wide` types need no node. (5) **Until `scope_node` exists in code (0051 landed), ALL lines on scoped types are refused (fail closed)**; this is an explicit `depends_on` of the implementing requirement. (5a) **Once it exists (N5)**, the ceiling check for ANY scoped type, org or not, reads `scope_node_paths` only AFTER the rule-3a lock of D3 is held (a mode that conflicts with a concurrent org move; SHARE for a read-only ceiling check vs SHARE ROW EXCLUSIVE for org writers is decided against 0050 D8 when #2530 merges, NOT VERIFIED), so an org move cannot commit between the check and the write; the contention cost (3a now covers all scoped types) is listed in Consequences. Reading the scope paths without that lock is not allowed. (6) The ceiling check runs regardless of actor, including the platform actor of SERVICE_TASKs (INV-6); the platform actor is tenant-wide by nature, so the node ceiling is the only bound.

**D4c. Write-side field restrictions are NEW work.** `FieldGrants` is read-only today and `Records` never consults restrictions, so "a field the completer may edit" does not exist yet. The requirement MUST add a write check: the engine calls `load_restrictions` for `(type, subject)` and refuses a line naming a restricted field the subject lacks a grant for, where subject = the completer (HUMAN_TASK) or the activator recorded in D4a (SERVICE_TASK). `:EntitiesRestrictionsManage` is a restriction-administration permission, not a data grant, and is NOT used as one (the first draft's wording was a category error; 0053 D5 is re-read by the implementing requirement). Hidden fields: on `update`, a restricted field the subject cannot see is carried over from the row READ UNDER LOCK (D2.3), never nulled and never taken from a pre-lock read; the same carry-over applies to the defaults of a `create`. The `Records` result returns the full record (`command_result`); the engine MUST NOT return it to the completer or copy values into the instance event.

- **Event actor**: HUMAN_TASK: the completer's user id (`actor_id` attr, required by `complete_task`, `:missing_actor_id`, `lib/letflow/engine.ex`). SERVICE_TASK: `EventStore.platform_actor_id()` (`lib/letflow/engine/service_task_dispatcher.ex`), with the activator id carried in `source` (D10). Acceptance of the sentinel as actor on entity-type streams: NOT VERIFIED.

**Ruling. Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15.** (open point 2, resolved; CORRECTED by the advisor 2026-10-15, option A, see below.) A `managed_by` type is never the target of a declarative `entity_write`. A process step may cause a write to a type managed by module M only by invoking a write handler that M registers through `Letflow.Modules.Catalog`. The handler runs inside the step's transaction through `EntityPort`. Only a definition version that carries the `owner_module` stamp of M may invoke M's handlers; the stamp decides which module's handlers a definition may call. Declarative `entity_writes` target only non-managed types that declare `writable_by_process`. The completer remains the step actor and the subject of the scope and role check (D4). The event records the completer (as `actor_id`) and the definition version (`source.definition_version`, D10).

**Correction (advisor, option A, recorded by the supervisor, 2026-10-15).** The first wording of this ruling ("a write to a module-owned type is allowed by the `owner_module` stamp PLUS `writable_by_process`") contradicted D4a.2(b), which refuses `writable_by_process` on `managed_by` types, and 0050 OP9. D4a.2(b) stands unchanged. Reason: ledger invariants (balanced two-leg transfers, no negative stock under lock) belong in reviewed module code, not in declarative step data. The module write-handler registration mechanism is its own requirement, REQ-501 (GH #2590) (a prerequisite of the stock ledger, not of this record's first implementing PR).

### D5. Version expectations on updates and deletes

`expected` is REQUIRED on `update`/`delete` lines (fail closed), and per D1a it comes from the engine-owned `_sys.` namespace (D1a): the `<output_record_id_var>.seq` the engine wrote after a `create` line of the same instance, never from a completer-writable variable, a service-task response or any other external source (`bind_at_activation` is dropped, D1a.4). The value is validated as a non-negative integer BEFORE `expected_seq/1` is reached; invalid -> `validation_failed`. A mismatch returns `record_version_conflict` (`lib/letflow/entities/records.ex`) and rejects the completion (D8). The version is never read from client request fields of the completion call. There is no literal `"any"` and no `last_writer_wins` (removed as scope creep); a type's guarantee is never relaxable by the process designer.

### D6. managed_by types and the ownership stamp (AMENDS 0050 D7)

0050 D7 says a process step that writes an entity and hook 2 "must also refuse managed types, with the owning module path identified by caller, not by request data". 0050 D7 (`0050` lines ~150-195) says `managed_by` is declared by module code/manifest, immutable, and that the owning module's own path writes it. It does NOT say a PROCESS DEFINITION can be an owner. This record introduces that concept and is therefore an **amendment to 0050 D7**. ACKNOWLEDGED by the advisor (open point 1 resolved; see the ruling after the list; the amendment is recorded here and in 0050's consistency list by the implementing requirement).

The mechanism is an `owner_module` stamp on a process-definition VERSION, with these properties:
1. **Set only by the module install step**, in code unreachable from `POST/PUT/PATCH /definitions`, import, rollback and `DefinitionsActivate`. The definitions API refuses the field outright.
2. **Per version, never inherited**: a tenant-created, edited, imported or rolled-back version of a module-owned definition (same key) NEVER carries the stamp; a module-owned version is immutable to tenant edits.
3. **Hash-pinned**: the stamp stores the hash of the module manifest/definition body; verified at activation AND at run from the pinned snapshot. A hash mismatch refuses the write.
4. **PinRebind**: an instance pinned to a module-owned version MUST NOT be rebindable to a tenant version that keeps its managed writes; `pin_rebind.ex` () refuses a rebind whose target lacks the same stamp when the source has lines on managed types.
5. **Runtime recheck reads BOTH**: the `managed_by` of the CURRENT type definition (so a type that became managed after activation is refused) AND the stamp of the instance's PINNED definition snapshot.
6. Same-name supersession (0050 D7 tamper rule) cannot transfer the stamp (follows from 2).

**Ruling. Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15.** (open point 1, resolved.) The 0050 D7 amendment is ACKNOWLEDGED. The module manifest hash lives on the process-definition VERSION row, beside `owner_module` and `owner_module_version`. It is written only by `Installs` and by the module-upgrade path (0055), never by the definitions API (which refuses the field, property 1). At activation the stamp MUST equal the hash of the module version recorded in `tenant_modules`; otherwise activation is refused. Property 3 (verification at run time from the pinned snapshot) is unchanged.

**Since the open-point-2 correction (D4, option A), the stamp never authorises a declarative `entity_write` on a managed type; it only decides which module's registered write handlers a definition version may invoke.** **Until the stamp exists (it does not; `owner_module` NOT FOUND), managed_by types cannot be written by a step: REFUSE.** Because `managed_by` is today just a JSON key a tenant could set or omit, a flag-presence stub protects nothing and is documented as non-protection: the WMS ledger MUST NOT rely on it. The only protection before 0050 D7 is the per-type authorisation of D4a.2. The test with a fake flag covers the refusal path only.

### D7. Append-only types

`create` lines are allowed; `update` and `delete` lines on a type whose CURRENT active definition has `"append_only" => true` are refused at activation and again at runtime with `entity_append_only` (`lib/letflow/entities/records.ex`), ordered before the claim as today (`lib/letflow/entities/records.ex`). Stock ledger corrections are new compensating `create` lines. A create line can never target an existing record id (D1: ids are minted). MVP scope per the ruling in D1a.4: steps create records on append-only types only; update and delete lines are not an MVP surface.

### D8. Failure semantics (stable codes; nothing commits)

Any line failure rejects the completion; the task stays `pending`, no instance event, no record, no idempotency claim. New public members of `complete_error`: `{:error, {:entity_write_refused, index, code}}` with `code` one of:

- `record_version_conflict` (409, not retryable with the same input)
- `entity_append_only` (422, no)
- `write_not_permitted` (403, no): one code for managed type, unauthorised type, field restriction, and scope denial (see INV-5 below)
- `validation_failed` (422, no field names for restricted fields)
- `idempotency_conflict` (422, no; D9)
- `entity_write_contention` (503/409, retryable after backoff; D3)
- `entity_type_inactive` (422, no)

**INV-5 (no existence leak).** `record_not_found`, out-of-scope record and `field_restricted`-on-an-unseen-record all return the SAME `write_not_permitted`/uniform not-found-shaped response to the completer; `record_version_conflict` is evaluated only AFTER the scope and permission checks so it never reveals a record in another scope; `field_restricted` carries no field names. The detailed reason (managed, scope, restriction, missing) is written to the tenant audit log and the log, not the response. `managed_entity_type` can fire at runtime only from a tampered definition: logged, generic response.

`index` is the declared line index (never the sorted execution index). `{:output_refused,...}` and `:separation_of_duties` are unchanged and checked BEFORE the entity lines.

**`:merge` execution error.** `:merge` may return `{:ok, {:execution_error, _}}` (a successful Multi step recording an instance error; `lib/letflow/engine.ex`). The `:entity_writes` step MUST pattern-match on the `:merge` result and SKIP (write nothing) when it is an execution error; otherwise records would be written for a failed completion.

### D9. Idempotency key (hard prerequisite: #2550)

Each line's key is SERVER-DERIVED and never supplied by a client: `"sys:step:" <> dispatch_or_task_id <> ":" <> index`. HUMAN_TASK: the locked task row id. SERVICE_TASK: the DISPATCH row id (one per `(instance, node)` dispatch; a retried attempt reuses the same dispatch id and MUST NOT re-apply; the key is not keyed on attempt). Bound by #2543 to command, actor, entity type, target and field values.

**Squatting.** The key is derivable by any assignee (task ids are visible); a client can pre-claim it through `POST /entities/records` and wedge the task. Required, as a hard `depends_on` that lands BEFORE or in the same PR as `entity_writes`:
1. The `sys:` refusal lives INSIDE `Records.*` (every caller: HTTP create/update/delete, bulk import in `routers/entities.ex`, module code, scripts), NOT only in the router. An internal-only bypass is reachable only from `StepWrites`.
2. The check is on exact bytes after no normalisation. The closed charset (ASCII letters, digits and `:_-.` only) applies ONLY to the `sys:`-namespaced SERVER keys that `StepWrites` builds (the ids it appends are validated against it, so a lookalike cannot be minted). It is NOT a new global validator on client keys (N7): client keys are namespaced per #2550 (assumed form `client:<route>:<actor>:<K>`; text NOT FOUND, final scheme is open point 7), so they cannot collide with `sys:` by construction and existing clients are not broken (D12). The `Records.*` boundary refuses an INCOMING client key that, as exact bytes before #2550 namespacing, begins `sys:`; case or Unicode-lookalike variants are harmless only because of the namespacing, not because of a charset rule.
3. The #2550 final scheme must not re-allow `sys:`.

**Amendment (2026-10-15, #2550 REVIEWER finding 3; supersedes the "refuses an INCOMING client key" sentence of item 2 and Test 7's "is refused").** #2550 does not refuse a client key that begins `sys:`. It NAMESPACES it at the entry points: the entity body (POST, PUT and import), the instances idempotency-key header, and Lua `platform.emit_event`. Such a key is stored as `client:rec:<actor>:sys:step:...`, and the call succeeds with 201 (`client_key_namespace_test.exs`). So a client can never claim a server `sys:step:` key. `sys:` is held in `Letflow.Idempotency.reserved_prefixes/0`, not `server_prefixes/0`, because no server writer produces it yet. In-process `Records.*` callers still pass raw keys unchanged, because server writers such as `Certificate` rely on that. The item-1 boundary is therefore narrowed: an in-process caller other than `StepWrites` cannot store a raw `sys:step:` key. That is new enforcement in REQ-499 (GH #2587) PR A.

A duplicate key found inside a completion is NOT success: the task was pending, so a prior claim is an integrity error -> `idempotency_conflict`, rolling back (D2.2). The completion's own client `idempotency_key` is unrelated.

### D10. Audit and event shape

Each line appends the existing entity events on the entity-type stream (`ENTITY_RECORD_CREATED/UPDATED/DELETED`) with metadata `source: {kind: "process_step", instance_id, task_id, node_id, definition_id, definition_version, line_index, activator_id}`. **`source` is set by the engine only**: `Records.*` public entry points REFUSE any client-supplied `source` (reserved key) so a direct write cannot impersonate a process write; the reserved-key check lives inside `Records.*` like the `sys:` check. The reserved-key refusal and `validate_metadata` (`lib/letflow/event_store.ex`) behaviour for client metadata: NOT VERIFIED in rework 2.

The instance stream gets ONE `TASK_ENTITY_WRITES_APPLIED` event in the completion tail carrying `(entity_type, record_id, event_global_seq)` per line and a hash of the declared lines. **The event type MUST be registered** (`Registry.validate_payload` returns `:unknown_event_type` otherwise; VERIFIED above); registration is part of the implementing requirement's migration. Tenant `Audit.append_multi/4` (`audit.ex`) is called UNCONDITIONALLY for every line (hash-chain trail), not only for managed or ledger types. No field values are copied into the instance event (INV-2).

### D11. Replay and reconstruction

The instance event records ids and global sequences, not a command to re-run. Rebuilding instance state from events never re-executes `entity_writes`; rebuilding `entity_record_latest` replays the entity-type stream as today. New record ids are minted ONCE inside the transaction and recorded in the event (`lib/letflow/entities/records.ex`). A test proves no replay path calls `StepWrites`. Timer, escalation and cancellation paths never call it (D12). A service-task retry cannot double-apply because the whole apply is one transaction keyed by the dispatch row (0053 D2 compare-and-set).

### D12. What does NOT change

`Records.create/update/delete` semantics and HTTP routes (the refactor to `command_multi/3` is behaviour-preserving for the single-command path, which passes no prefix and keeps `interpret_result/3`, proven by the existing suite); the exam `Certificate` path; the REQ-045 decision (no process per instance); variable merge and form validation (except the `_sys.` refusal of D1a, which also covers start variables via `PinResolver.validate_initial_variables`); gateways stay `Expr`; scripts stay pure (0053 D4); the instance lock mutex; `managed_by` / `scope` declarations by modules (0050/0051). No entity write from timers, escalations or cancellation.

## Acceptance-criteria candidates

1. A completion with two lines commits both records and the task completion atomically; forcing the second line to fail leaves task `pending`, no record from line 1, no event, no idempotency row.
2. Three lines on the same node (including two lines on one type) compose in one Multi without a duplicate-step-name error.
3. `entity_writes` on an update without `expected` is refused at activation; an `expected` or `record` that references a form output is refused at activation; a completion submitting an output key starting `_sys.` is refused.
4. Stale `expected` -> completion rejected `record_version_conflict`; fresh -> success; a non-integer `expected` -> `validation_failed`, not `{:transaction_failed, _}`.
5. Update/delete line on an append-only type refused at activation and at runtime; create allowed.
6. Two completions with lines on types (A,B) and (B,A) never deadlock (N parallel); a forced `40P01` and a `55P03` map to `entity_write_contention`, not `{:transaction_failed, _}`; the REQ-055 concurrency test passes unchanged.
7. A client sending `idempotency_key: "sys:step:..."` (and case/Unicode variants) through any entry point (create, update, delete, import) has it stored NAMESPACED (`client:rec:<actor>:...`, 201) and can never claim the server key (#2550; D9 amendment). An in-process `Records.*` caller other than `StepWrites` passing a raw `sys:step:` key is refused. A client-supplied `source` metadata key is refused.
8. Managed type: a declarative `entity_write` line on a `managed_by` type is refused at activation and runtime for every definition, stamped or not (D4 correction); a tenant-created version of a module-owned definition does not carry `owner_module`; PinRebind to it is refused; before the stamp exists every managed write is refused.
9. A type without the per-type allow (D4a.2) is refused at activation; the write does not exceed the activator's recorded grants.
10. A line mapping a variable onto a scope column is refused; old and new scope value checked inside the subtree with the OLD value read under lock; scoped types refused entirely until `scope_node` exists; ceiling applies to a SERVICE_TASK.
11. Restricted field, subject without grant: refused; restricted hidden field carried over from the locked row on update; the result is not returned to the completer.
12. Out-of-scope and nonexistent record ids return the same code.
13. `:merge` returning `{:execution_error, _}`: no record is written.
14. `TASK_ENTITY_WRITES_APPLIED` is registered; one tenant audit entry per line.
15. Replay of the instance stream calls no entity write.
16. Existing `Records` and `complete_task` tests pass unchanged.
17. (N1) A key `_sys` (map value) and a key `_sys.x` are refused by `VariableMerge.merge/3` from each source: form output, service-task response body, sub-process output, process start variables (refused in `PinResolver.validate_initial_variables`, which does not use `merge/3`), and, once scripts are built, a script output (no message node type exists and timers carry no variable payload, so those two are not sources); the internal writer is the only way to set a `_sys.` key; reconstruction rebuilds `_sys.` values without calling `entity_writes`.
18. (N2) A service-task result apply with an `entity_writes` line whose second line fails rolls back the dispatch advance, the first record and the instance event together; the refusal audit is written after the outer transaction returns.
19. (N3) A forced `40P01` / `55P03` / `57014` / pool timeout raised inside `Repo.transaction()` maps to `entity_write_contention` (also on the nested service path, including `SET LOCAL` behaviour); the same code raised in `maybe_snapshot_after_complete_task` / telemetry AFTER a commit is NOT reported as contention and the task is shown completed; a completion without `entity_writes` is unchanged.
20. (N4) Removing `writable_by_process` from a type after activation makes a running definition's line refuse; setting it on a managed, org, user/role-adjacent or attachment type is refused; a principal without `:EntitiesDefinitionsWrite` cannot set it.
21. (N5) With an org move racing a completion that writes a scoped non-org type, the record never lands outside the moved subtree; before `scope_node` exists scoped types are refused.
22. (N8) The platform actor sentinel is accepted (or refused with a stable code) as `actor_id` on an entity-type stream, proven by a test BEFORE any SERVICE_TASK line is allowed; SERVICE_TASK lines are blocked until it passes.
23. (open point 6) Stock posting is keyed by `(instance, node, attempt)`: a lost HTTP response followed by a retry of the same dispatch never produces a second posting; posting runs only in the result-apply transaction or a HUMAN_TASK step; the outbound mirror notification is sent only after the posting commits.
24. (open point 1) Activation of a module-owned definition version is refused when its stamped manifest hash differs from the hash of the module version in `tenant_modules`; the definitions API refuses the hash field.
25. (open point 3) A step update or delete of a record the instance did not create is refused at activation and at run time; create lines on append-only types commit.

## Consequences

- One new engine -> entities edge (behaviour), used twice: at run time (`multi/3`) and at definition activation (`validate_lines/2`); one new public Records function with prefixed step names and a changed `EventStore.append_multi/3` signature (additive option).
- EE-12 becomes a cross-instance lock inventory for completions with `entity_writes`: entity-type sequence rows are PER TYPE, so a long completion blocks every other writer of those types in the tenant (DoS hazard, mitigated by the 20-line cap, `lock_timeout`, `statement_timeout` and a wall-clock guard) and the `scope_node_paths` table lock (rule 3a, now also taken by completions that write scoped non-org types, N5) blocks org-tree writes, and concurrent completions of scoped types, while held.
- Process designers gain delegated write power: the per-type allow-list (D4a.2) is the new administrative surface; deactivated-activator definitions keep running until open point 9 is built (built by GH #2692, REQ-515).
- Service-task writes are atomic with the RESULT apply, not with the external call. Ruled (open point 6): that is enough for stock posting provided posting happens only in the result-apply transaction (or a HUMAN_TASK step), is keyed by `(instance, node, attempt)`, never depends on a side effect of the HTTP call (a lost response is an incident, never a second posting), and external systems (1C/SAP) are told AFTER posting through the outbound mirror (D3).
- New prerequisites that must land first: #2550 `sys:` and `source` refusal inside `Records.*`; the `owner_module` stamp plus the module write-handler registration mechanism (REQ-501, GH #2590) before any managed or ledger type is written by a step; 0051 `scope_node` before any scoped type; write-side field restrictions.
- Existing tenants: opt-in per node; a definition without `entity_writes` behaves exactly as today.

## Blast radius

Core engine (`engine.ex` Multi, EE-12 moduledoc: the five sentences listed in D3), `Letflow.Entities.Records` (new public `command_multi/3`, `interpret_in_multi/1`, central `sys:`/`source` refusal), `Letflow.EventStore.append_multi/3` (step-name prefix), definition validator (new node attribute, `_sys.` namespace refusal in `:merge` and in `PinResolver.validate_initial_variables` for start variables), definitions activation and the definitions API (`owner_module`, `activated_by`), `PinRebind`, `FieldGrants` (write check), the completion HTTP response union, event-type registration migration, `docs/` lock inventory, anti-patterns.

## Consistency with existing decision records

- 0039 D3: the engine defines the behaviour, Entities implements it, injected by config; no engine file names a module. `mix letflow.check_boundaries`: NOT VERIFIED.
- 0050 D3/D8: scope_node_paths table lock before per-type sequence locks (D3 rule 3a). 0050 D7: AMENDED by D6 (process-definition ownership), not merely consistent.
- 0051 T12/T13/T14: D4b. 0051 `scope_node` is a `depends_on` (D4b.5).
- 0053: D2 hook 1 shape reused for the service-task second transaction; F10 behaviour rule reused; Record E (hook 2) is the same path and depends on this record; the two engine -> entities edges (0053 reads port, this writes port) are ONE `Letflow.Engine.EntityPort` behaviour (ruled, D2).
- GH #2528, #2529, #2543: reused as-is; #2550: D9 makes its `sys:` refusal a hard prerequisite and constrains, but does not decide, its final scheme.

## Open points for the advisor

1. D6 amends 0050 D7 (process-definition `owner_module`): acknowledge, and decide where the module manifest hash lives.
   **RESOLVED.** Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15. Acknowledged; the hash lives on the process-definition version row beside `owner_module` and `owner_module_version`. Moved into D6 (ruling after the property list).
2. Step actor on HUMAN_TASK: record the completer (this draft) or a process principal? The completer is the scope-role subject; changing it removes that check.
   **RESOLVED.** Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15. The completer is the step actor. Moved into D4 (event actor). Corrected the same day (option A): managed types are never declarative targets; see the D4 correction.
3. **Stale-forever `expected`.** A `_sys.` `expected` bound at activation never refreshes, so a conflict wedges the task and the completer cannot refresh it. Recommendation: (a) a conflicting `expected` returns `record_version_conflict` and the task is offered a re-activation (engine re-reads and re-binds `_sys.` values, a new attempt of the same task) rather than staying wedged; (b) for the MVP restrict to ledger-style append-only types where the line is a `create` and no `expected` is needed (WMS slice 5 needs only that), deferring update/delete lines until (a) exists. With `bind_at_activation` dropped (D1a.4), update/delete on records the same instance did not create already fall under (b); the advisor confirms, or reinstates a defined activation read edge. Pick one.
   **RESOLVED.** Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15. Option (b) for the MVP. Moved into D1a.4 and D7.
4. Numbers: `lock_timeout`, `statement_timeout`, overall wall-clock guard, line cap (20, proposed).
   **Decided by the BA under delegation (2026-10-15); the advisor may veto.** Conservative default: `lock_timeout` 2 s, `statement_timeout` 5 s, overall wall-clock guard 10 s, line cap 20. The pre-transaction `get_or_create` (D2.3) uses the same `lock_timeout` and a `statement_timeout` of 2 s.
5. Re-verify D3 rule 3a and the org-type definition against REQ-496 rev 3 on main after #2530 merges (design validated, not merged).
   **Decided by the BA under delegation (2026-10-15); the advisor may veto.** Conservative default: re-verify D3 rule 3a and the org-type definition against REQ-496 rev 3 on main once #2530 has merged; implementation of those rules does not start before that check is recorded here.
6. Service-task result application is a second transaction (`lib/letflow/engine.ex`); confirm that atomicity with the RESULT apply is enough for stock posting.
   **RESOLVED.** Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15. Enough, with conditions. Moved into D3 (stock posting rule) and Consequences.
7. #2550's final scheme (prefix on client keys vs a separate column).
   **Decided by the BA under delegation (2026-10-15); the advisor may veto.** Conservative default: follow #2550's final scheme; until it lands the key is `client:<route>:<actor_id>:<K>`, and this record adopts whatever #2550 merges as the scheme.
8. One `Letflow.Engine.EntityPort` behaviour with a read and a write callback vs two ports.
   **RESOLVED.** Ruled by the advisor (letflow-ec) under the user's delegation, recorded by the supervisor, 2026-10-15. One `EntityPort` behaviour with read and write callbacks. Moved into D2.
9. Deactivated-activator handling (`needs_reactivation`) and the exact shape of `activated_by`.
   **Decided by the BA under delegation (2026-10-15); the advisor may veto.** Conservative default: a deactivated activator moves the task to a `needs_reactivation` status (the write is not applied, nothing is committed); `activated_by` = `{user_id, role_ids at activation}`.

## Threat list for SECURITY-REVIEWER

- T-1 Managed-type bypass via a tenant definition, via a type that BECOMES managed after activation, via same-name supersession, via new/edited/imported versions inheriting the stamp, via PinRebind (D6).
- T-2 Privilege escalation: a worker causes writes their role could not do (D4a delegation, per-type allow, D4c field restrictions).
- T-3 Scope escape: scope column from a variable (refused D4b.1), out-of-subtree update, NULL node, `tenant_wide` misuse.
- T-4 Idempotency squatting from the client (D9, #2550) and `is_duplicate` returned as success (D2.2).
- T-5 Version-check bypass: completer-chosen `expected` or `record` (closed by D1a).
- T-6 Lock hazards: inversion deadlock, long transactions holding record / sequence / table locks, unbounded lines.
- T-7 Information leak via error codes or timing (D8 INV-5), instance event leaking values.
- T-8 Append-only circumvention by delete+create or definition downgrade.
- T-9 Replay re-applying writes; script output forging `source` or lines (D10).
- T-10 Service-task path: platform actor writes without a user; activator authority.

## NOT VERIFIED (carried forward)

`mix letflow.check_boundaries` result; any non-`records.ex` lock on `entity_record_latest`; sentinel actor on entity streams (blocking, AC 22); any admin variable-patch endpoint through `VariableMerge.merge/3` (D1a.2; the call sites of `merge/3` and the start-variable path are now verified there); the `{:rejected, ...}` branch after `lib/letflow/engine.ex`; `SET LOCAL` behaviour in the nested service-path transaction; lock mode for the scoped-type ceiling read against 0050 D8; client `source`/metadata refusal in `validate_metadata`; service-task lock order vs `complete_task`; `:transition` hop chain emitting entity events; merged form of REQ-496 rev 3 and `ScopeNodePaths.lock!`; existence/shape of an activator record on definitions; `PinRebind` exact refusal point; 0053 D5 wording on the SERVICE_TASK restriction rule; 0050 D7 line numbers.

## Amendment (GH #2590 / REQ-501 PR R2): D6 stamp STORAGE

The module ownership stamp of a process definition version is four nullable columns on
`process_definitions` (`owner_module`, `owner_module_version`, `owner_manifest_hash`,
`owner_body_hash`; all-or-none CHECK) written ONLY by the INSERT of
`Letflow.Definitions.create_owned/3` from a module install, never by a cast list and never by
an UPDATE; a database trigger refuses any later change of an `owner_*` column and, on a stamped
row, of `graph`. `tenant_modules.manifest_hash` records the install-time manifest hash (NULL for
modules installed before R2; no backfill). The hashes are never serialised; `owner_module` and
`owner_module_version` are read-only on the definitions API. The manifest hash covers the
declared surface only (not handler code, permissions or settings) and is not proof of behaviour.
Nothing consumes the stamp until R3 (activation) and R4 (run time).

## Amendment (GH #2590 / REQ-501 PR R3): D6 ACTIVATION checks

A HUMAN_TASK node may declare `module_writes` (a node attribute of its own, separate from
`entity_writes`). On all three activation paths (`activate/2`, version rollback, promotion apply),
through the one function they share (`Definitions.check_entity_writes/3`), a definition that
declares `module_writes` is refused with `entity_writes_invalid` unless: the row carries the
install stamp and the line names the stamp's module; the module is installed in the tenant and
the installed manifest hash equals the stamp AND the hash of the manifest compiled into the
running build (strict equality, OQ-R3; an install with no recorded hash cannot activate a
handler caller, OQ-R7); the handler is registered now; the graph still hashes to the stamped
body; the arguments match the registration; and the activator holds `:EntitiesRecordsWrite` and
is an active user (OQ-R6). Violations carry codes only, never a hash. A plan-independent
completion guard refuses every task completion whose pinned node declares `module_writes` until
the execution PR (R4b) removes it; `PinRebind` refuses a `:module` entry only for an instance
whose pinned definition is stamped AND whose pinned snapshot declares `module_writes`
(OQ-R1). The validation lives in `Letflow.Definitions.ModuleWrites` (design rev 3), not behind an EntityPort callback. Pilot limit of the strict hash and its operator symptoms:
`docs/runbooks/module-write-handlers-manifest-hash.md`.

## Amendment (GH #2590 / REQ-501 PR R4a): D6 handler WRITE path (below the engine)

The platform side of a module write handler's entity writes ships without engine integration:
`Letflow.Entities.HandlerWrites.create/3` is the only writer a handler sees; it derives the
`Owner` on every call from the Catalog registration (`ManagedTypes.owner_for_handler/2`, narrowed to
the handler's registered targets), refuses a type outside those targets, caps a call at 49 creates,
applies the completer's field restrictions and, in a `:policy` step, requires the type's row to be
managed by the registering module and unscoped. `StepSource` gains one optional `handler` map
(`%{module_id, name, ordinal}`; GH #2671 folded the separate `write_ordinal` into it) (key `20 + line_index * 50 + ordinal`, idempotency key with the ordinal, three more
metadata keys); declarative lines are byte-identical. `EventStore.lock_instance_sequence/3` is the
lock-only primitive for the engine's ascending type locks. `TASK_ENTITY_WRITES_APPLIED` is bumped
IN PLACE to schema_version 2 (three optional line-item keys); GH #2671 renamed the payload key `handler` to `handler_name`, made the three keys all-or-none and bumped it to schema_version 3 (a stored R4a v2 row is never updated in place, so a rename needs a new version). The R4b executor re-verifies the
install row and both hashes at execution time (`HandlerWrites.build_call/4`, step
`owner_recheck`). Nothing in the engine calls it yet: R3's interim guard stays until R4b.

Security review follow-up (R4a, same PR): `HandlerWrites.build_call/4` sets a per-call token (the
exact `HandlerContext` it built, plus the entries `create/3` produced) in the calling process
while the handler runs. `create/3` refuses any context that is not that exact struct (a handler
cannot forge `prefix`, `handler` or actor fields), and the executor accepts a returned Multi only
if every entry is one `create/3` produced (same step name and operation), so a handler cannot add
a `Multi.run`/`insert` with a live repo. Residual, stated plainly: a handler is compiled-in
module code, and the process dictionary is reachable from it; scan H4 (`Process`, `:erlang`,
context-key updates, `alias ..., as:`, `import Ecto.Multi`, every `.ex` file under the module's
directory) is a tripwire for that, not a boundary. The `owner_recheck` step checks row existence
only: `tenant_modules` has no status column in this build, so uninstall (decision 0055) must
delete the row or add a status that step then checks. Step-name note for R4b: the overflow failure
`{:line, 20, :build}` of `StepWrites` (a 21st declarative line) and `call_key(0)` are both key 20;
they never coexist because the combined declarative + handler line count is capped at 20 before
any Multi is built.

Outcomes of the items the design left open: (a) boot-time replay reach: there is NO automatic
boot-time replay. `TenantProvisioning.replay_all_pending/0` is the only sweep and nothing in
`lib/` calls it at start; a tenant gains the v2 event schema only when replayed (provisioning,
onboarding, or an operator running that function). R4b must not emit handler lines before the
rollout has run `replay_all_pending/0`, and its plan phase also refuses a node whose tenant lacks
v2 (design 4.11). (b) `graph_hash` input form: equality of the pre-insert graph, the persisted row
and the snapshot copy is proven by R2's test (design 4.2). (c) history allowlist: `Response`
projects each applied line to `line_index` and `entity_type` only, so the handler keys are not
exposed to API consumers.

Sign-off for this amendment: pending (SECURITY-REVIEWER re-review after the follow-up above;
REVIEWER findings 1-3 accepted, no code).

## Amendment (GH #2590 / REQ-501 PR R4b): D6 engine integration on a HUMAN_TASK completion

The engine runs a module write handler inside a HUMAN_TASK completion (SERVICE_TASK is R5).
R3's interim guard (`check_module_writes_unsupported/2`) is deleted in the same change that adds
execution; the existing "node declares writes but the completion has no plan" guard now covers
`module_writes` as well, so a node whose definition row is unreadable (a deleted stamped
definition) still fails closed with nothing committed.

Order of a completion with `module_writes` (design 6.1): (P0) the plan reads the task, the
pinned snapshot (the raw graph included), the definition row and the activator; the 20-line cap
is on the COMBINED declarative + handler count; (P0b, INV-3) `EntityPort.authorize_module_writes/2`
re-runs the activation validator against the tenant's CURRENT state and the PINNED snapshot:
stamp present and naming the line's module, module installed, installed manifest hash equal to
the stamp AND to the compiled manifest (strict, OQ-R3), handler registered now, arguments match
the current registration, `graph_hash(snapshot)` equal to the stamped body hash; then the
tenant must hold `TASK_ENTITY_WRITES_APPLIED` schema v2 (otherwise `event_schema_outdated`);
(P1) `prepare/2` creates the synthetic instances of the handlers' registered targets whose
CURRENT row is managed by the registering module (no process-writable filter); (transaction)
after `:entity_writes_started`, one ascending `{:type_lock, type}` step per type of the
declarative-plus-handler union, the declarative lines unchanged, then each handler call behind
its own deadline guard and a no-lock `owner_recheck` of the install row and both hashes.

Failure mapping (one public body per cause, INV-5): every authorization refusal, the in-transaction
hash drift, a handler answering "not permitted", a write outside the registered targets and a
managed-by or scope refusal answer 403 `write_not_permitted` with the DECLARED `line_index` of
the handler call (declarative lines come first); the task stays `pending` and nothing is
committed. The closed detail atom (`stamp_missing`, `stamp_mismatch`, `module_not_installed`,
`handler_unknown`, `hash_mismatch`, `body_changed`, `arg_unknown`, `arg_missing`,
`arg_source_invalid`, `line_malformed`, `event_schema_outdated`, `handler_not_permitted`,
`target_not_managed_by_module`, ...) goes to the tenant audit entry `entity_write.refused` only;
no hash or module name is in a response. Handler "invalid arguments" is 422 `validation_failed`.
A handler that raises, throws or exits, returns a non-Multi, smuggles a step or drops a write's
`:policy` step is an internal failure (500, no body detail; ids and names only in the log).
`TASK_ENTITY_WRITES_APPLIED` v3 lines carry `handler_module`, `handler_name` and `write_ordinal` (all three or none; GH #2671) for
handler writes; the audit entry per write carries the same three keys; the history response still
projects each line to `line_index` and `entity_type` only.

Carried security findings of the R4a re-review: scan H4 now also flags a remote call with an
atom-literal receiver outside a short allowlist (`:ets`, `:persistent_term`, `:code`, a quoted
`:"Elixir.Process"`, ...), a variable-receiver remote call, a `%Multi{}` literal, a field access
on the Multi parameter and `Map.*`/`Keyword.*` on the Multi or context variable (source
pipe-normalised); `check_built/3` requires ALL the entries `create/3` produced for every key it
keeps, in order (a handler cannot drop a `:policy` step); a throw or exit in a handler is reduced
to the same closed reason as a raise (a database or connection error from a build-time read is
re-raised to the contention mapping). Residual risk, unchanged in kind: a handler is compiled-in
module code reviewed with the module; H4 is a tripwire for computed receivers and function names,
macros and anything the AST scan cannot see, and the process dictionary (the per-call token) is
reachable from handler code. The boundary is that the API hands a handler no repo, no Owner and
no raw step; a handler that defeats the tripwires is a module the platform operator chose to
compile in.

Pilot limit (OQ-R3, unchanged): after any module deploy that changes a module's manifest surface,
every in-flight task of a stamped, handler-calling definition answers 403 `write_not_permitted`
(audit detail `hash_mismatch`) and stays `pending` until the upgrade path (decision 0055)
re-stamps; recovery today is reverting the deploy. See
`docs/runbooks/module-write-handlers-manifest-hash.md`.

Write ceiling (SECURITY S2): a node is capped at 20 lines combined, and one handler call at 49
`create/3` additions, so one completion may write up to 20 x 49 = 980 records, all inside the
2 s lock / 5 s statement / 10 s wall-clock bounds of the completion. No separate per-completion
total-writes cap is added (it would be a new knob with no consumer yet); the three time bounds
are what limits a completion in practice. Revisit if a real handler needs more than a few writes.

Rollout: the v2 event schema reaches a tenant only through `TenantProvisioning.replay_all_pending/0`
(or provisioning / onboarding). `replay_all_pending/0` MUST have run for every existing tenant
BEFORE a build that emits handler lines is deployed; the `event_schema_outdated` refusal (403,
nothing committed) is the fail-closed backstop, not the plan.

Sign-off for this amendment: pending (SECURITY-REVIEWER and REVIEWER on the R4b PR).

## Amendment (GH #2587 PR C1): the SERVICE_TASK path is switched on

PR C0 (`%StepSource{}`, #2649) and PR C2 (dispatch-time composition for the HTTP and the script
route, #2674) landed the SERVICE_TASK composition behind a closed activation fence. PR C1 opens the
fence: `Definitions.check_entity_writes/3` accepts `entity_writes` on a `SERVICE_TASK` node (both
routes) on the three activation paths, with the unchanged violation codes and the unchanged
activator authority (`activated_by`, never settable through a request). Every other node type still
gets `entity_writes_node_type_not_supported`; `module_writes` on a SERVICE_TASK node is still
refused (`module_writes_node_type_not_supported`; lifted by the R5 amendment below). New product behaviour, recorded in
`docs/runbooks/service-task-entity-write-refusal.md`: a refusal or internal failure of a service
task's entity step lands the instance in ERROR + DLQ (it cannot stay pending). Design:
`lib/letflow/design/gh2587-req499-pr-c-service-task-writes.md`.

## Amendment (GH #2590 / REQ-501 PR R5): module write handlers on a SERVICE_TASK node

R5 lifts the last fence of D6: a stamped definition may declare `module_writes` on a SERVICE_TASK
node, HTTP route and script-bound route alike (`Definitions.ModuleWrites` accepts the node type;
the activation codes, the activator authority and the stamp rules are unchanged). D-R.18 ("a script
output is never a command") holds: the module, handler and arguments are fixed by the stamped
definition and the install-time stamp; a script output or an HTTP body can only feed a declared
`var` argument, exactly as it can feed a declarative line, and the handler validates it.

Composition (design 4.6, 6.1, PR C D-C.4/D-C.7/D-C.9): the service plan carries `module_writes`,
`owner` (the stamp read from the definition row) and uses the raw snapshot; the plan phase runs, in
order, the combined 20-line cap, the activator checks, `EntityPort.authorize_module_writes/2`
(stamp, install, both hashes, handler, arguments, body hash against the PINNED snapshot), the
`TASK_ENTITY_WRITES_APPLIED` v2 backstop and `prepare/2`, all before any lock. The S4 fail-closed
guard requires the plan to carry the node's `module_writes` as well as its lines. The Multi is the
existing service Multi (`:lock_ancestors` first, #2695; dispatch and projection locks; then the
ascending type locks of the declarative-plus-handler union; audit chain row last); each handler call
sits behind the call-level deadline guard whose budget is the C2 `min(10 s, remaining - 8 s)`
(handler lines count toward the 20-line cap). The handler context carries the dispatch origin, the
platform sentinel as actor and the ACTIVATOR as the field-restriction subject; idempotency keys are
`sys:step:<dispatch_id>:<line_index>:<ordinal>`. Handler values get the service byte caps of D-C.7
(`validation_failed`, detail `value_too_large`).

Failure mapping is the C2 one (D-C.8): a refusal rolls the apply back and lands the instance in
ERROR + one value-free DLQ entry in a second transaction, with the public codes of design section 8
and the closed detail atom in the `entity_write.refused` audit entry only; `hash_mismatch` inside
the transaction (the no-lock `owner_recheck`) is `write_not_permitted`; the deadline guard and
the contention classes are re-applied (3 attempts) and then land as `entity_write_contention`.

Rollout: `TenantProvisioning.replay_all_pending/0` must have run for every tenant BEFORE the first
handler-calling service definition is activated (the `event_schema_outdated` landing is the
backstop). Because a service completion cannot stay pending, the strict manifest-hash pilot limit
(OQ-R3) means ERROR + DLQ instead of a pending task for a SERVICE node; see
`docs/runbooks/module-write-handlers-manifest-hash.md` and
`docs/runbooks/service-task-entity-write-refusal.md`.

The fence is the stamped snapshot, not the node type. A script-bound node can now write module data, so
the separation-of-duties and publish rules of decision 0053 D6 apply to such a script: a script
computing stock quantities needs the same publish-time review (`ScriptsWrite` / `ScriptsPublish`,
`scripts.sod` strict or solo_audited, the stored test cases that must pass before publish) as any
other script; nothing in this PR relaxes or waives them.

Script-bound conditions (advisor ruling; each is visible in code and covered by a test):

1. A script cannot affect handler selection. Module, handler and line come from the stamped, hash-
   verified snapshot (`Engine.resolve_service_entity_plan/5` -> `HandlerWrites.authorize_module_writes/2`
   and `StepWrites.append_handler_calls/6`, `HandlerWrites.build_call/4`/`invoke/4`: `resolve/1` reads
   the PINNED line); the ordinal is minted in `HandlerWrites.create/3` (`next_ordinal/1`) and the key in
   `StepSource.idempotency_key/1`. Test: `module_write_service_task_test.exs` "COND 1: script output
   keys named module/handler/ordinal/... are ignored".
2. A script output only fills declared `var` arguments (`HandlerWrites.resolve_args/3`, `put_arg/4`:
   argument names the handler did not declare are refused; a `var` naming a reserved `_sys` key resolves to nothing) and the handler validates them
   (`test/support/modules/fixture_ledger/handlers.ex`: string item, non-negative integer quantity).
   Undeclared and `_sys` output keys never get that far: the closed output schema rejects the run
   (`ScriptTaskDispatcher`, outcome `output_invalid`). Tests: "COND 2: a script output violating the
   handler's validation (negative quantity)", "... (string quantity)", "... undeclared output keys and
   `_sys` keys".
3. The write goes through the same path as every other caller, outside the Lua process, after the
   script returned: `Engine.apply_script_task_result/3` -> `maybe_service_entity_writes/5` ->
   `EntityPort.multi/3` -> `StepWrites.multi/3` -> `HandlerWrites.build_call/4`, actor
   `EventStore.platform_actor_id()`, key `sys:step:<dispatch_id>:<line>:<ordinal>`. Tests:
   `lua_host_no_handler_access_test.exs` (inverted scan over ALL of `lib/**/*.ex`: only an explicit
   allowlist of ten files may name `HandlerWrites`, `HandlerContext`, `write_handler`,
   `write_handler_in` or `call_write_handler`, so every Lua, script, wasm, exam-scoring and admission
   file is covered; a named assertion keeps the Lua/script/wasm surface out of the allowlist;
   non-vacuity cases) and the script-route success test
   "activation accepts the stamped script-bound node; the run commits the handler writes" (sentinel
   actor, dispatch key, activator).

If a reviewer finds any of the three not holding, the fallback is HTTP-only: drop the script clause
from `Definitions.ModuleWrites` (one line) and refuse a script-bound node's `module_writes` in
`resolve_service_entity_plan/5`.

Review outcome (recorded, not a sign-off): SECURITY-REVIEWER returned PASS_WITH_FINDINGS and RULED that
script-bound SERVICE_TASK nodes are allowed (consistent with 0053/0054 D2: the module, handler, arguments
and ordinal come from the stamped snapshot, a script output only feeds a declared `var` argument). REVIEWER
returned PASS_WITH_FINDINGS and TEST-DESIGN-VALIDATOR FAIL on missing test rows, which this PR addresses.

Authorization parity with HUMAN: a handler line is authorized by the definition stamp, the manifest hash
triple and the `managed_by` assertion of its registered target, NOT by the activator's recorded
(entity type, `create`) pairs (those authorize declarative lines only); the activator contributes the
field-restriction subject and `source.activator_id`. A `var` argument on a SERVICE_TASK node is EXTERNAL
data (an HTTP response or a script output): the handler must validate its type, shape and size.

Sign-off for this amendment: pending (SECURITY-REVIEWER and REVIEWER on the R5 PR).

## Sign-off

Recorded by letflow-2 (DOC-UPDATER) 2026-10-16 as pointers, taken from the merged PR bodies
(read, not re-run). This record has no separate sign-off session; each implementing PR ran its own
gates, and those results are the sign-off. Each PR body is the evidence.

| Part | PR | SECURITY-REVIEWER | REVIEWER |
|---|---|---|---|
| A1 reserved namespace | #2620 | PASS_WITH_FINDINGS, then PASS (design); PASS_WITH_FINDINGS (code), fixed in fc732b4c | PASS_WITH_FINDINGS, findings fixed |
| B2 HUMAN_TASK completion | #2645 | gate rework applied (findings 1-2) | F1-F3 applied |
| C0 StepSource | #2649 | PASS (first commit; delta re-check for the key derivation) | PASS_WITH_FINDINGS, applied |
| C2 SERVICE_TASK composition | #2674 | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS |
| C1 activation fence lift | #2684 | requested in the PR body; verdict not stated there | requested; verdict not stated |
| R1 handler registration | #2650 | PASS_WITH_FINDINGS, findings applied | PASS_WITH_FINDINGS |
| R4a handler write API | #2670 | first pass FAIL, re-review PASS_WITH_FINDINGS | findings applied |
| R4b engine integration | #2672 | PASS_WITH_FINDINGS on 677dc998, findings in fac69466 | PASS_WITH_FINDINGS |

Not found in the PR bodies: R2 (#2652), R3 (#2665) and B1/B3/A2-A4 verdicts, and the C1 verdicts.
The two amendment lines above that say "pending" refer to the R4a and R4b PRs: their outcomes are
in this table. The decision text itself was not re-reviewed by a separate session.

## Correction (2026-10-17, letflow-2, from the REQ-501 RELEASE-VALIDATOR re-verification)
The statement in the R4b outcomes ("there is NO automatic boot-time replay ... nothing in `lib/` calls it at start") is wrong on main: `Letflow.TenantProvisioning.MigrationReplayBoot` (`lib/letflow/tenant_provisioning/migration_replay_boot.ex`, ISS-0771) is a child of `Supervisor.Infrastructure` and runs `replay_all_pending/0` on every boot, but swallows failures. The rollout rule stands: replay must have succeeded for every tenant before the first handler-calling definition is activated; a tenant whose boot replay failed is caught only by the fail-closed `event_schema_outdated` refusal.

**Follow-up (2026-10-21, GH #2727).** A failed boot replay is no longer visible only through the refusal: `replay_all_pending/0` now records each tenant's outcome in `tenant_schemas.migration_replay_failure_code` / `migration_replay_failed_at` (set on failure, cleared by a later success), readable with `Letflow.TenantProvisioning.list_replay_failures/0`, and the boot log line for a failed tenant is at error level. Boot still always completes. The `event_schema_outdated` refusal remains the fail-closed backstop.

## Amendment (GH #2618): D4a.2 refusal by type classification (replaces the interim name list)

The refusal in D4a.2(b) reads a **write class** of the entity type, not its name.

1. **Classes.** `managed`, `org_tree`, `identity_adjacent`, `attachment_metadata`, `ordinary`.
   `writable_by_process` is refused for every class except `ordinary`, and also for any row whose
   `managed_by` is set, whatever its class (D4a.2(b) unchanged). The create path refuses the flag
   when the new version carries a module stamp (`managed_by` set) OR its class is not `ordinary`.
   Both checks are needed: see item 8.
2. **Where it lives.** A column `write_class` of `entity_definitions` (tenant schema), `NOT NULL`,
   with a CHECK over the five values. It is a COLUMN, never a key of `definition_json` (same reasoning
   as `managed_by`, REQ-496 D1). `EntityDefinition.changeset/2` never casts it.
3. **Who assigns it.** Only core code, inside `Letflow.Entities.Definitions.create_definition/3`,
   under the name's advisory lock (`ManagedTypes.lock_names/2`):
   (a) a new version of an existing type name inherits the class of the existing rows of that
   `(tenant, name)`; if any existing row of that name has `managed_by` set, the inherited class is
   `managed`. So a version bump cannot change a type's class;
   (b) a type with no existing rows gets `managed` when it is module-stamped and `ordinary` otherwise.
   The classes `org_tree`, `identity_adjacent` and `attachment_metadata` are assigned to existing rows
   only, by the migration backfill (item 4). No tenant input path (HTTP body, solution pack,
   `definition_json`) reads or writes the column.
4. **Existing rows.** The migration backfills `write_class` from the interim list, so every type it
   refused stays refused. Rules, in order, on `lower(name)`:
   `managed_by IS NOT NULL` -> `managed`;
   `org` or `orgs`, or prefix `org_` -> `org_tree`;
   `user`, `users`, `role`, `roles`, `permission`, `permissions`, `principal`, `principals`, `group`,
   `groups`, `membership`, `memberships`, or prefix `user_`, `users_`, `role_`, `roles_`, `permission_`,
   `permissions_`, `principal_`, `principals_`, `group_`, `groups_`, `membership_` -> `identity_adjacent`;
   `attachment` or `attachments`, or prefix `attachment_`, `attachments_` -> `attachment_metadata`;
   all other rows -> `ordinary`.
   After the backfill a guard trigger refuses any UPDATE that changes `write_class`.
5. **Refusal.** `check_settable/3` refuses with the unchanged rule `:writable_by_process_not_permitted`,
   path `[:writable_by_process]`, HTTP 422. The managed message is unchanged; the other classes use
   `writable_by_process cannot be set: the entity type is classified "<class>"`. Free text, documented
   for API clients.
6. **Run time.** `ProcessWritable.writable?/1` reads the row's `write_class`, its `managed_by` and the
   flag; it does not read the name.
7. **Not decided here.** A module declaring a non-`ordinary`, non-`managed` class for its own types
   (no shipped module needs it today; the class vocabulary is reserved for it).
8. **Module stamp is the authority for stamped rows.** `ManagedTypes.Stamp` (release task, GH #2596)
   sets `managed_by` on existing exam rows inside its own exception window. It does NOT change
   `write_class`: the guard trigger refuses that, and the class is immutable. So a row stamped after the
   backfill keeps its backfilled class (possibly `ordinary`). Its refusal rests on `managed_by`:
   `writable?/1` refuses when `managed_by` is set, and `check_settable/3` refuses when the stamp argument
   is set (from `create_definition/3`) or when the inherited class is not `ordinary` (item 3a turns any
   stamped row into `managed`). `write_class = managed` is therefore not required for a stamped row; it is
   required only for the backfill and for fresh module-stamped types.

## Amendment (GH #2619): D4a.2(a) for solution packs

A pack install runs under `:DefinitionsCreate`, so the interim rule (PR A4) refused `writable_by_process`
in any pack: a pack needing a process-writable unmanaged type had no path, and an exported pack carrying the
flag could not be re-imported. Decision: **option (b), the installer must hold `:EntitiesDefinitionsWrite`
(EDW) when the pack declares the flag.**

1. `SolutionPack.install/3,4` takes the option `:process_writable_authorized`. Only the literal `true`
   admits the flag; absent, `false`, `nil` or any other value keeps the refusal (fail closed).
2. Only `Routers.SolutionPacks.install_document/2` sets it, from the DB-resolved auth context
   (`Authorization.has_permission_in_scope?` on `:EntitiesDefinitionsWrite`, the recipe of
   `Routers.ScriptRules.holds?/2`). A body key, query parameter or header is never read. Module installs
   (`Modules.Installs`) never pass it.
3. An admitted flag still goes through `create_definition/3`, so the managed-type and write-class refusals
   (D4a.2(b), GH #2618) apply unchanged. The version is stored `:inactive`; it goes live only through
   `POST /entities/definitions/:name/activate`, which is itself keyed EDW.
4. Role vs scope: the router check is role-only, while the EDW routes are `scope: :tenant_wide`. Today both
   answer the same: every role holding `:DefinitionsWrite` (the install key's permission) holds EDW
   (PLATFORM_ADMIN, TENANT_ADMIN, PROCESS_DESIGNER). A test pins that for every core role; a change to roles
   or scopes must re-check it.
5. Audit: the rows carry `created_by` (the installer) and activation is audited by its own route. No new
   audit event.

Rejected: (a) a pending request confirmed by an EDW holder needs a new table, route and audit trail, and the
inactive-until-activated step already gives a second EDW-keyed decision point. (c) module code only leaves
tenant-authored packs with no path, and module-managed types are refused the flag by D4a.2(b) anyway.

## Amendment (T-2253): stock-owned drafts may use a module-local system activator

The owner-authorized T-2253 task permits a system activator for untouched stock definitions.
`Stock.Documents.Posting.ensure_active/3` keeps lazy activation, including on existing installations;
0052 D4's pack-install behavior is unchanged. This is a narrow exception to the interactive
activator provenance of D4a and D6: the stock process activator is a tenant-local internal user with
no password, role, membership or login-directory entry. The reviewed stock path constructs its
activation authority only for the closed stock process-name list, after verifying the stock owner
stamp and unchanged graph of every candidate version. It never supplies this authority to a
request, tenant-authored process, declarative entity write, imported graph or script.

Normal `Definitions.activate/2` semantic/module validation, HMAC signing and transactional
`definition.activate` audit remain mandatory. The existing engine verifies the signature and active
user on completion; ledger posting still checks the completer's own credential and stock permission.
A deactivated internal user is never reactivated automatically. Tenant-created versions and changed,
deprecated or archived candidates fail closed. A fixed internal user id prevents a pre-existing
same-name tenant user from being adopted as the activator. No authorization role or policy changes.

Independent security review is required before integration; this amendment records the implementation
choice, not a reviewer sign-off.

## Amendment (T-1489 / assets G2): D6 handler UPDATE (`HandlerWrites.update/3`)

A write handler could only create records (`create/3`) and post to the ledger (`post/3`). The assets card must follow a
posted hand over in the same transaction (owner decision D-111: one card, one org unit), so D6 gains ONE more handler-facing
call, with these rules:

1. **Allow-list in the signed manifest.** The handler registration gets an optional `updates: %{entity_type => [field]}`
   (default `%{}`; every type must also be in `targets`, `Catalog` rule 10 `{:write_handler_update_not_target, ..}`). It is
   part of the manifest hash only when non-empty, so no existing hash changes. `set` and `expect` may name only those fields
   (`:update_field_not_allowed`); the allow-list is re-resolved from the Catalog on every call, never from the context.
2. **Expectation and version pin.** The call reads the record at build time (no write), checks every `expect` pair against
   the stored value (a list means any of, `nil` allowed) and merges `set` into the stored document. The write is
   `Records.command_multi/3` with `kind: :update`, `record_id` and `expected_last_event_global_seq` = the seq it read:
   `{:line, i, :check_record_version}` re-reads the row `FOR UPDATE` under the type's sequence lock, so a concurrent change
   is `:record_version_conflict` and the whole completion rolls back. A deleted or missing record is `{:record_not_found, id}`
   (`write_not_permitted`, INV-5).
3. **Same gate as create.** Context token, registered target, the 49 shared write slots (`:too_many_writes`), TypeAccess,
   field restrictions on `set`, `ReferenceCheck` on `set`, and the `{:line, key, :policy}` step. The `:update` kind of
   `command_multi/3` is reached only from `HandlerWrites` (`command_multi_callers_test.exs`). No delete, no create-or-update.
4. **Residual trust gap (decision 0078 D5).** The handler reads nothing, so a `card_moves` entry in the `posting` argument is
   cross-checked only against the arguments the handler can see (the posting's own lines and destination unit; for a reversal
   the document's header unit). A forged posting that forges its own lines is the gap the posting argument always had; the
   `expect` pin limits it to a card that sits at the stated source unit.
