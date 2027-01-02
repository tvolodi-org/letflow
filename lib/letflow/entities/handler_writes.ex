defmodule Letflow.Entities.HandlerWrites do
  @moduledoc """
  GH #2590 / REQ-501 R4a + R4b (decision 0054 D6; design
  `lib/letflow/design/gh2590-req501-module-write-handlers.md` 4.6, 6.1, 7.2): the platform side
  of a module write handler's entity writes. R4a shipped the write path and its static scans;
  R4b wires it into a HUMAN_TASK completion (`Letflow.Engine` -> `EntityPort` -> `StepWrites`
  -> here): `authorize_module_writes/2` before the transaction, `prepare_targets/2` for the
  synthetic instances, `lock_types/3` and `build_call/4` inside it. R5 reaches the same functions
  from a SERVICE_TASK apply (origin `{:dispatch, id}`, platform sentinel as `actor_id` -- or the
  completing person on a `module_call` step that follows a human task, T-3457 -- and the
  activator as `subject_id`); `create/3` additionally byte-caps a service-origin write's values.
  REQ-688: a ledger posting (`post/3`) on that origin runs only after the apply's lock-only
  `:pre_ledger_lock` step, for a node whose signed `activated_by` lists it in
  `ledger_consent_nodes` and records an OIDC credential; the consent and the pre-step result reach
  `post/3` through the per-call token, never through the `HandlerContext`.

  ## Handler-facing API: `create/3`, `update/3`, `post/3` (and the read facade below)

  A module's handler writes with `create/3`, `update/3`, `create_and_issue_document/3` and, when its
  manifest entry names a `posts_ledger` registration, `post/3` (REQ-685), and nothing else (the contract is in
  `Letflow.Entities.HandlerContext`). `create/3` is the single place where every platform
  check lives (F-2), so "enforced twice" (the writer's target assertion plus the narrowed
  `Owner`) holds for the whole handler-visible API:

    1. the context and the command are well formed (`:invalid_write_command`);
    2. the type is one of the handler's REGISTERED targets (`:target_not_registered`), checked
       against the Catalog's registration, not only against the context;
    3. at most 49 `create` additions per handler call (`:too_many_writes`);
    4. the write-side field restrictions of `ctx.subject_id`;
    5. the `Owner` is derived on EVERY call by `ManagedTypes.owner_for_handler/2` from the
       Catalog registration (never taken from the context, F-4; which is also why this file is
       an `@authority_callers` file: the third argument of `Records.command_multi/3` is a
       non-literal here);
    6. `Records.command_multi/3` with that Owner, a server-built `StepSource` (`handler`
       with its ordinal) and a `{:line, key, :policy}` step that re-reads the type's
       definition row under its sequence lock and requires `managed_by == handler.module_id`
       (F-7: the registration only names the type in the MANIFEST) and an unscoped type
       (INV-6, until decision 0051).

  A build-time refusal of 4 or 6 (a restricted field, a managed-type refusal, an unknown
  type) is surfaced as a failing `{:line, key, :build}` step, exactly as `StepWrites` does, so
  the transaction rolls back and the engine's failure mapping applies; the three contract
  errors of 1-3 are returned to the handler.

  ## The tenant `x_` keys of a handler write (REQ-550 slice I3, owner choice C3)

  A `create` document or an update `set` that NAMES an `x_` key is outside input (a process
  definition or a step's input names it), so it is refused BY NAME:
  `{:error, {:extension_key_refused, key}}`. The stored keys a handler update merges in are
  never refused: they are the record's own, not the outside input's (design
  `docs/design/x-values-on-module-managed-types.md` section 5.3).

  ## Handler-facing read facade: `read/3` and `active?/3` (REQ-829, decision 0073 D6, OQ-R4)

  `read(ctx, entity_type, record_id)` answers `{:ok, map}` (the map of `Letflow.Modules.ReadApi.lookup/3`),
  `{:error, :not_found}` (non-uuid id, unknown id, record of another type, soft-deleted record),
  `{:error, :read_not_registered}` (a type outside the manifest entry's `reads`), or
  `{:error, :invalid_write_command}` (absent or forged context, the per-call token check of `create/3`).
  `active?/3` is true only when `read/3` answers `{:ok, map}` and the map's `active` field is `true`.
  Rules: the `reads` list is re-resolved from the Catalog on every call, never from the context;
  it runs only while the handler builds its Multi inside the completion transaction (already under the
  5 s statement timeout of `Letflow.Engine.maybe_entity_write_timeouts/2`; the facade sets none); in a
  dry build (the ledger pre-step, no database access) `read/3` answers `{:error, :dry_build}` without a
  query and `active?/3` is false; it reads only `entity_record_latest` in `ctx.prefix` by record id and
  type with bound parameters: no lock, no write, no ledger table, no other schema. A fact read is data,
  never authority, and may be stale at commit (ledger note 14.6). A ledger policy file cannot reach it
  (scan T-SC-4e): `declare/2` reads nothing.

  ## Document read: `read_document_version/3` (REQ-902, decision 0073 D6, L7 part 2b)

  `read_document_version(ctx, document_id, version_no)` reads one version of one document of the handler's
  own module (`documents`, `document_versions`, `document_types` of `ctx.prefix` only). It needs the
  manifest entry's `reads_documents: true` (re-resolved from the Catalog on every call), answers
  `{:error, :not_found}` uniformly for a malformed id, a bad version number, an unknown document or
  version, another tenant's document and a document whose type is owned by another module, and
  `{:error, :dry_build}` in a dry build without a query. No lock, no write, no ledger table; the answer
  may be stale at commit (note 14.6). The query is `Letflow.Documents.read_version_for_module/4`, which
  has no other caller.

  ## Document write: `create_and_issue_document/3` (T-3095)

  The one document write of a handler: a NEW document of a type the manifest entry lists under
  `issues_documents`, created and issued by one step, with platform-derived ids; no process is
  started. See its doc.

  ## Platform-facing functions (not for handler code; scan H4 forbids them in handler files)

    * `build_call/4`: ONE handler call of a `module_writes` line, as the steps
      `{:line, k0, :owner_recheck}` and a lazily built handler Multi (`k0 =
      StepSource.call_key(line_index)`). The recheck re-reads the install row's manifest hash
      with NO lock (TOCTOU) and requires installed == compiled == the stamp's hash, so a change
      of the install row or the build between the pre-transaction authorization and the write is
      caught at execution time. The handler is resolved by the Catalog from the PINNED line's module
      and handler strings (string comparison, no atom creation); the arguments are resolved
      from the line (`var` from the merged variables, `const` as is, never `_sys`) and
      re-checked against the CURRENT registration; the handler is invoked through
      `Catalog.call_write_handler/4`; its return is shape-checked and every step name it
      added must lie in the call's own `{:line, k0 + 1 .. k0 + 49, _}` range, AND the returned
      Multi must hold ALL the entries `create/3` produced for every key it keeps, in order (a
      dropped `:policy` step is a contract violation). A handler that raises, throws or exits
      while building is reduced to the closed reason `:handler_raised`. Build time READS (the
      completer's field restrictions, the type definition) but writes nothing, so a failed build
      has no write state to corrupt; a database or connection error is re-raised to the engine's
      contention mapping, and a database error inside a step is never rescued here.
    * `lock_types/3`: the type locks (`EventStore.lock_instance_sequence/3`), one step per
      type in ASCENDING byte order, to be placed before any write step (0054 D3 rule 4), so a
      handler can neither reorder nor skip them.

  Neither function authorizes the stamp or the body hash (`authorize_module_writes/2`, run by
  the engine's plan BEFORE the transaction, does, INV-3); `build_call/4` re-verifies only the
  install row and hash.

    * `authorize_module_writes/2`, `prepare_targets/2` and `registered_targets/1`: the
      pre-transaction authorization (it reuses `Letflow.Definitions.ModuleWrites`, the activation
      validator, so the two cannot drift), the targets `prepare/2` creates instances for (only
      those whose CURRENT row is managed by the registering module, F-7), and the targets the
      ascending type locks cover.

  Replay never reaches this module: it has no caller outside a completion's Multi build (D-R.19).
  """

  alias Ecto.Multi
  alias Letflow.Definitions.ModuleWrites
  alias Letflow.Documents
  alias Letflow.Engine.CompletedTaskOutput
  alias Letflow.Engine.VariableMerge
  alias Letflow.Entities.EntityDefinition
  alias Letflow.Entities.EntityTypeInstance
  alias Letflow.Entities.HandlerContext
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Query.FieldGrants
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.RecordAccess
  alias Letflow.Entities.ReferenceCheck
  alias Letflow.Entities.Records
  alias Letflow.Entities.StepSource
  alias Letflow.Entities.StepWrites
  alias Letflow.Entities.TypeExtensions
  alias Letflow.EventStore
  alias Letflow.Ledger.HandlerPost
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Installs
  alias Letflow.NumberSequences

  require Logger

  @max_writes_per_call 49

  # Per-call token (SECURITY review of R4a, S1/S2): `invoke/4` stores the exact context it built,
  # and the entries `create/3` produced, in the calling process for the duration of the handler
  # call. `create/3` refuses any context that is not that exact struct, so a handler cannot forge
  # `prefix` / `handler` / actor fields by updating the context it was given; `check_built/3`
  # accepts only entries `create/3` produced, so a handler cannot smuggle in a `Multi.run` with a
  # live repo. The process dictionary is reachable from handler code; scan H4 flags `Process`,
  # `:erlang` and context-key updates as a tripwire (modules are compiled-in code: the residual is
  # stated in decision 0054's R4a amendment).
  @token_key {__MODULE__, :call}

  @type write_command :: %{required(:entity_type) => String.t(), required(:field_values) => map()}
  @type handler_error :: :invalid_arguments | :not_permitted | {:refused, atom()}

  @typedoc """
  What the platform supplies for one handler call (an atom-keyed map): the `HandlerContext`
  fields except `handler`, plus the stamp's `manifest_hash` for the run-time recheck.
  `subject_id` defaults to `actor_id`.
  """
  @type call_attrs :: %{
          required(:prefix) => String.t(),
          required(:instance_id) => Ecto.UUID.t(),
          required(:origin) => HandlerContext.origin(),
          required(:node_id) => String.t(),
          required(:definition_id) => Ecto.UUID.t(),
          required(:definition_version) => String.t(),
          required(:line_index) => non_neg_integer(),
          required(:actor_id) => Ecto.UUID.t(),
          required(:activator_id) => Ecto.UUID.t(),
          required(:manifest_hash) => String.t() | nil,
          optional(:owner_module_id) => String.t() | nil,
          optional(:subject_id) => Ecto.UUID.t(),
          optional(:credential) => atom() | nil,
          optional(:variable_labels) => %{optional(String.t()) => [String.t()]}
        }

  # ---------------------------------------------------------------------
  # create/3 (the handler-facing writer)
  # ---------------------------------------------------------------------

  @doc """
  Appends one create to `multi` for `command` (`%{entity_type, field_values}`; nothing else is
  accepted). See the moduledoc for the checks. Returns `{:ok, multi}` or one of the three
  closed contract errors.
  """
  @spec create(Multi.t(), HandlerContext.t(), write_command()) ::
          {:ok, Multi.t()}
          | {:error, :target_not_registered | :too_many_writes | :invalid_write_command}
          | {:error, {:extension_key_refused, String.t()}}
  def create(%Multi{} = multi, %HandlerContext{} = ctx, command) do
    with {:ok, token} <- fetch_token(ctx),
         :not_dry <- dry_mode(token),
         {:ok, entity_type, field_values} <- check_command(ctx, command),
         {:ok, owner} <- check_target(ctx, entity_type),
         {:ok, ordinal} <- next_ordinal(token) do
      written = build_write(multi, ctx, owner, ordinal, entity_type, field_values)
      record_produced(token, Multi.to_list(written) -- Multi.to_list(multi))
      {:ok, written}
    else
      # REQ-688: a dry build (the ledger pre-step) never builds an entity write.
      :dry -> {:ok, multi}
      {:error, _reason} = error -> error
    end
  end

  def create(_multi, _ctx, _command), do: {:error, :invalid_write_command}

  @doc """
  G2 (decision 0054 R-update): appends one allow-listed UPDATE of an existing record of a registered
  target. `command` is `%{entity_type, record_id, expect, set}` and nothing else:

    * `set` (`%{field => value}`) and `expect` (`%{field => value | [values]}`) may name only fields
      the handler's manifest entry lists under `updates` for that type (`:update_field_not_allowed`);
    * the record is READ at build time (no write); every `expect` pair must match the stored value
      (a list means any of; `nil` may be a member), else the build step fails with
      `:expectation_failed` and the whole completion rolls back;
    * `set` is merged into the stored document and written through `Records.command_multi/3`
      (`kind: :update`) pinned to the read row's `last_event_global_seq`: a concurrent change is
      `:record_version_conflict` under the type's sequence lock, and rolls the completion back.

  Same gate as `create/3` (context, registered target, the 49 shared write slots, type access,
  restrictions, the `{:line, key, :policy}` step); a dry build writes nothing. There is no delete.
  """
  @spec update(Multi.t(), HandlerContext.t(), map()) ::
          {:ok, Multi.t()}
          | {:error,
             :target_not_registered
             | :too_many_writes
             | :invalid_write_command
             | :update_field_not_allowed}
          | {:error, {:extension_key_refused, String.t()}}
  def update(%Multi{} = multi, %HandlerContext{} = ctx, command) do
    with {:ok, token} <- fetch_token(ctx),
         :not_dry <- dry_mode(token),
         {:ok, type, record_id, expect, set} <- check_update_command(ctx, command),
         {:ok, owner} <- check_target(ctx, type),
         :ok <- check_update_fields(ctx, type, expect, set),
         {:ok, ordinal} <- next_ordinal(token) do
      written = build_update(multi, ctx, owner, ordinal, {type, record_id, expect, set})
      record_produced(token, Multi.to_list(written) -- Multi.to_list(multi))
      {:ok, written}
    else
      :dry -> {:ok, multi}
      {:error, _reason} = error -> error
    end
  end

  def update(_multi, _ctx, _command), do: {:error, :invalid_write_command}

  @doc """
  REQ-760: the record id the NEXT `create/3` of this call will give its record (the ordinal
  `create/3` would take, not consumed). Derived by the platform from the step source
  (`StepSource.record_id/1`), never chosen by the caller. A handler that must name the record it
  creates (a posting leg at a new card) calls this immediately before the `create/3`; `post/3`
  shares the ordinal counter. Refused like `create/3` for an absent or forged context, and in a
  dry build (the ledger pre-step).
  """
  @spec next_record_id(HandlerContext.t()) ::
          {:ok, Ecto.UUID.t()} | {:error, :invalid_write_command | :too_many_writes}
  def next_record_id(%HandlerContext{} = ctx) do
    with {:ok, token} <- fetch_token(ctx),
         :not_dry <- dry_mode(token),
         true <- valid_context?(ctx),
         {:ok, ordinal} <- next_ordinal(token),
         {:ok, source} <- source_for(ctx, ordinal) do
      {:ok, StepSource.record_id(source)}
    else
      {:error, :too_many_writes} = error -> error
      _refused -> {:error, :invalid_write_command}
    end
  end

  def next_record_id(_ctx), do: {:error, :invalid_write_command}

  @doc """
  T-3095 (owner D-205 / D-228): appends ONE step that creates a NEW document of the handler's own
  module and issues it, in the transaction of the call. `command` is `%{type_key,
  issuing_org_unit_id, content}` and nothing else. Answers `{:ok, multi, ids}` where `ids` is
  `%{document_id, version_id, version_no}`: the PLATFORM derives both ids from the step source (the
  own instance, node and write ordinal), like a record id, and the version number of a new document
  is 1. So the handler can neither name nor touch an existing document: the only target is the
  document this call of this instance creates. The number is allocated when the step runs.

  It starts NO process: nothing posts the document; the caller of the instance decides what happens
  next (the composite's own child posts it).

  Refusals, before any step is added: `{:error, :invalid_write_command}` (absent or forged context,
  the per-call token check of `create/3`, or a malformed command), `{:error,
  :document_type_not_registered}` (a type outside the manifest entry's `issues_documents`,
  re-resolved from the Catalog), `{:error, :too_many_writes}` (it takes one of the 49 write slots)
  and `{:error, :dry_build}`. The step itself refuses a type that is unknown or owned by another
  module in the tenant, an unusable org unit and a busy number sequence; the whole command then
  rolls back.
  """
  @spec create_and_issue_document(Multi.t(), HandlerContext.t(), map()) ::
          {:ok, Multi.t(),
           %{document_id: Ecto.UUID.t(), version_id: Ecto.UUID.t(), version_no: 1}}
          | {:error,
             :invalid_write_command
             | :document_type_not_registered
             | :too_many_writes
             | :dry_build}
  def create_and_issue_document(%Multi{} = multi, %HandlerContext{} = ctx, command) do
    with {:ok, token} <- fetch_token(ctx),
         true <- valid_context?(ctx),
         :not_dry <- dry_mode(token),
         {:ok, type_key, unit, content} <- check_document_command(command),
         :ok <- check_document_issuable(ctx, type_key),
         {:ok, ordinal} <- next_ordinal(token),
         {:ok, source} <- source_for(ctx, ordinal) do
      step_key = StepSource.idempotency_key(source)

      ids = %{
        document_id: StepSource.record_id_for_key(step_key <> ":document"),
        version_id: StepSource.record_id_for_key(step_key <> ":document_version"),
        version_no: 1
      }

      attrs =
        ids
        |> Map.take([:document_id, :version_id])
        |> Map.merge(%{type_key: type_key, issuing_org_unit_id: unit, content: content})

      %{prefix: prefix, actor_id: actor_id, handler: %{module_id: module_id}} = ctx
      key = StepSource.call_key(ctx.line_index) + ordinal

      written =
        Multi.run(multi, {:line, key, :issue_document}, fn _repo, _changes ->
          StepWrites.keeping_timeouts(fn ->
            Documents.create_issued_for_module(prefix, module_id, attrs, actor_id)
          end)
        end)

      record_produced(token, Multi.to_list(written) -- Multi.to_list(multi))
      {:ok, written, ids}
    else
      :dry -> {:error, :dry_build}
      false -> {:error, :invalid_write_command}
      {:error, _reason} = error -> error
    end
  end

  def create_and_issue_document(_multi, _ctx, _command), do: {:error, :invalid_write_command}

  defp check_document_command(
         %{type_key: type_key, issuing_org_unit_id: unit, content: content} = command
       )
       when map_size(command) == 3 and is_binary(type_key) and is_binary(unit) and
              is_map(content) and not is_struct(content),
       do: {:ok, type_key, unit, content}

  defp check_document_command(_command), do: {:error, :invalid_write_command}

  # Re-resolved from the Catalog on every call, never from the context.
  defp check_document_issuable(
         %HandlerContext{handler: %{module_id: module_id, name: name}},
         type_key
       ) do
    with {:ok, %{issues_documents: types}} <- Catalog.write_handler(module_id, name),
         true <- type_key in types do
      :ok
    else
      _not_registered -> {:error, :document_type_not_registered}
    end
  end

  @doc """
  REQ-829 (decision 0073 D6, OQ-R4): reads ONE live record of a type the handler's manifest entry lists
  under `reads`, by id. Answers `{:ok, map}` (the map of `Letflow.Modules.ReadApi.lookup/3`: string keys
  `record_id`, `entity_type` and every stored field value), `{:error, :not_found}` (a non-uuid id, an
  unknown id, a record of another type, a soft-deleted record), `{:error, :read_not_registered}` (a type
  outside `reads`), `{:error, :invalid_write_command}` (an absent or forged context, the same per-call
  token check as `create/3`) or `{:error, :dry_build}` (the ledger pre-step has no database access).

  The `reads` list is re-resolved from the Catalog on every call, never from the context. It reads only
  the tenant's latest-record table (`entity_record_latest`) in `ctx.prefix`, by record id and type with
  bound parameters: no lock, no write, no ledger table, no other schema. A fact read is data, never
  authority, and may be stale at commit (ledger note 14.6).
  """
  @spec read(HandlerContext.t(), String.t(), String.t()) ::
          {:ok, map()}
          | {:error, :not_found | :read_not_registered | :invalid_write_command | :dry_build}
  def read(%HandlerContext{} = ctx, entity_type, record_id) when is_binary(entity_type) do
    with {:ok, token} <- fetch_token(ctx),
         true <- valid_context?(ctx),
         :not_dry <- dry_mode(token),
         :ok <- check_readable(ctx, entity_type) do
      with {:ok, uuid} <- Ecto.UUID.cast(record_id),
           {:ok, %Latest{} = row} <- Latest.get_live(uuid, entity_type, ctx.prefix) do
        {:ok,
         Map.merge(row.field_values, %{
           "record_id" => row.record_id,
           "entity_type" => row.entity_type
         })}
      else
        _absent -> {:error, :not_found}
      end
    else
      :dry -> {:error, :dry_build}
      false -> {:error, :invalid_write_command}
      {:error, _reason} = error -> error
    end
  end

  def read(_ctx, _entity_type, _record_id), do: {:error, :invalid_write_command}

  @doc """
  REQ-902 (decision 0073 D6, L7 part 2b): reads ONE version of ONE document of the handler's OWN module, by
  document id and version number. Answers `{:ok, map}` with the string keys `document_id`, `version_id`,
  `version_no`, `type_key`, `status` (the stored status as a string), `current` (true only when the
  document's `current_version` is this version), `issuing_org_unit_id`, `content` and `content_hash`;
  `{:error, :not_found}` (a non-uuid id, a `version_no` that is not a positive integer, an unknown document
  or version, a document of another tenant, a document whose type's `owner_module` is not the handler's own
  module: all the same answer, INV-1/INV-5); `{:error, :read_not_registered}` (the registration has
  `reads_documents` false); `{:error, :invalid_write_command}` (an absent or forged context, the per-call
  token check of `create/3`) or `{:error, :dry_build}` (the ledger pre-step: no database call).

  The registration is re-resolved from the Catalog on every call, never from the context. The query is the
  internal `Letflow.Documents.read_version_for_module/4` (its only caller): it reads only `documents`,
  `document_versions` and `document_types` in `ctx.prefix` with bound parameters: no lock, no write, no
  ledger table, no other schema. A fact read is data, never authority, and may be stale at commit (ledger
  note 14.6). A ledger policy file cannot reach it (scan T-SC-4e).
  """
  @spec read_document_version(HandlerContext.t(), term(), term()) ::
          {:ok, map()}
          | {:error, :not_found | :read_not_registered | :invalid_write_command | :dry_build}
  def read_document_version(%HandlerContext{} = ctx, document_id, version_no) do
    with {:ok, token} <- fetch_token(ctx),
         true <- valid_context?(ctx),
         :not_dry <- dry_mode(token),
         :ok <- check_documents_readable(ctx) do
      Documents.read_version_for_module(
        ctx.prefix,
        ctx.handler.module_id,
        document_id,
        version_no
      )
    else
      :dry -> {:error, :dry_build}
      false -> {:error, :invalid_write_command}
      {:error, _reason} = error -> error
    end
  end

  def read_document_version(_ctx, _document_id, _version_no), do: {:error, :invalid_write_command}

  defp check_documents_readable(%HandlerContext{handler: %{module_id: module_id, name: name}}) do
    case Catalog.write_handler(module_id, name) do
      {:ok, %{reads_documents: true}} -> :ok
      _not_registered -> {:error, :read_not_registered}
    end
  end

  @doc "REQ-829: true only when `read/3` answers `{:ok, map}` and the map's `active` field is `true`."
  @spec active?(HandlerContext.t(), String.t(), String.t()) :: boolean()
  def active?(ctx, entity_type, record_id) do
    match?({:ok, %{"active" => true}}, read(ctx, entity_type, record_id))
  end

  # The read list is re-resolved from the Catalog (never from the context), like the update allow-list.
  defp check_readable(%HandlerContext{handler: %{module_id: module_id, name: name}}, type) do
    with {:ok, %{reads: reads}} <- Catalog.write_handler(module_id, name),
         true <- type in reads do
      :ok
    else
      _not_registered -> {:error, :read_not_registered}
    end
  end

  defp dry_mode(token), do: if(Map.has_key?(token, :dry), do: :dry, else: :not_dry)

  @doc """
  REQ-685 (decision 0073 A2/A3): appends the ONE ledger posting step of this handler call. A
  one-line delegate to `Letflow.Ledger.HandlerPost`, which verifies the per-call token and the
  context exactly as `create/3` does (`{:error, :invalid_context}` for an absent or forged one),
  checks the command at build time, mints the server-side capability and appends a single
  `{:line, key, :ledger_post}` step. It shares the 49 write slots of the call with `create/3`
  (`{:error, :too_many_writes}` is the existing budget refusal). Every other problem of the
  posting is stored in the capability and released at run time, after the authority check.
  """
  @spec post(Multi.t(), HandlerContext.t(), map()) ::
          {:ok, Multi.t()} | {:error, :invalid_context | :too_many_writes}
  def post(multi, ctx, command), do: HandlerPost.build(multi, ctx, command)

  # The seam `HandlerPost` (the only caller; scan H4 and the boundary rule keep everyone else out)
  # uses so that `create/3` and `post/3` share ONE `produced` list and ONE write budget.
  @doc false
  @spec __token__(term()) :: {:ok, map()} | :error
  def __token__(ctx) do
    case fetch_token(ctx) do
      {:ok, token} -> if valid_context?(ctx), do: {:ok, token}, else: :error
      _forged_or_absent -> :error
    end
  end

  @doc false
  def __next_ordinal__(token), do: next_ordinal(token)

  # The ledger rules of module code live behind `Letflow.Modules` and the ledger scan (rule 7b)
  # keeps `Letflow.Ledger` from naming it, so the registration lookup and the policy call pass here.
  @doc false
  def __registration__(module_id, name), do: Catalog.fetch_ledger(module_id, name)

  @doc false
  def __declare__(registration, command), do: Catalog.declare_posting(registration, command)

  # The `posts_ledger` registration name of a handler (nil when it posts to none); the resolver
  # stays in this file (scan H3).
  @doc false
  @spec __posts_ledger__(term(), term()) :: {:ok, String.t()} | :error
  def __posts_ledger__(module_id, name) do
    case Catalog.write_handler(module_id, name) do
      {:ok, %{posts_ledger: ledger}} when is_binary(ledger) -> {:ok, ledger}
      _none -> :error
    end
  end

  @doc false
  def __record__(token, entries), do: record_produced(token, entries)

  # REQ-688: the per-call facts only the platform sets, read by `HandlerPost` (never a field of the
  # `HandlerContext`, which a handler can copy): the consent of the node, the `:pre_ledger_lock`
  # result of the enclosing transaction (nil when the node has none) and the dry-build collector.
  @doc false
  @spec __facts__(map()) :: %{consent: boolean(), prelocked: map() | nil, dry?: boolean()}
  def __facts__(token) do
    %{
      consent: Map.get(token, :consent) == true,
      prelocked: Map.get(token, :prelock),
      dry?: Map.has_key?(token, :dry)
    }
  end

  @doc false
  def __dry_collect__(token, cap), do: Process.put(@token_key, %{token | dry: [cap | token.dry]})

  # The context must be EXACTLY the one the platform built for the handler call now running in
  # this process; anything else (a forged copy, a call outside a handler call) is refused.
  defp fetch_token(ctx) do
    case Process.get(@token_key) do
      %{ctx: ^ctx} = token -> {:ok, token}
      _forged_or_absent -> {:error, :invalid_write_command}
    end
  end

  defp record_produced(token, entries) do
    Process.put(@token_key, %{token | produced: token.produced ++ entries})
  end

  defp check_command(
         %HandlerContext{} = ctx,
         %{entity_type: type, field_values: values} = command
       )
       when map_size(command) == 2 and is_binary(type) and is_map(values) and
              not is_struct(values) do
    with true <- valid_context?(ctx),
         :ok <- refuse_extension_key(values) do
      {:ok, type, values}
    else
      {:error, {:extension_key_refused, _key}} = error -> error
      _invalid -> {:error, :invalid_write_command}
    end
  end

  defp check_command(_ctx, _command), do: {:error, :invalid_write_command}

  defp check_update_command(
         %HandlerContext{} = ctx,
         %{entity_type: type, record_id: record_id, expect: expect, set: set} = command
       )
       when map_size(command) == 4 and is_binary(type) and is_binary(record_id) and
              is_map(expect) and not is_struct(expect) and is_map(set) and not is_struct(set) and
              map_size(set) > 0 do
    with true <- valid_context?(ctx),
         true <- Enum.all?(Map.keys(expect) ++ Map.keys(set), &is_binary/1),
         :ok <- refuse_extension_key(set),
         {:ok, record_id} <- Ecto.UUID.cast(record_id) do
      {:ok, type, record_id, expect, set}
    else
      {:error, {:extension_key_refused, _key}} = error -> error
      _invalid -> {:error, :invalid_write_command}
    end
  end

  defp check_update_command(_ctx, _command), do: {:error, :invalid_write_command}

  # The allow-list is re-resolved from the Catalog (never from the context), like the Owner.
  defp check_update_fields(
         %HandlerContext{handler: %{module_id: module_id, name: name}},
         type,
         expect,
         set
       ) do
    with {:ok, %{updates: updates}} <- Catalog.write_handler(module_id, name),
         allowed when is_list(allowed) <- Map.get(updates, type),
         true <- Enum.all?(Map.keys(expect) ++ Map.keys(set), &(&1 in allowed)) do
      :ok
    else
      _not_allowed -> {:error, :update_field_not_allowed}
    end
  end

  # REQ-550 slice I3 (owner choice C3, design section 5.3): a `set` or a create document that
  # NAMES an `x_` key is outside input (a process definition or a step's input), so it is refused
  # by name. The stored keys a handler update merges in are never refused: they are not named by
  # the outside input, they are the record's own (design section 5.3).
  defp refuse_extension_key(map) when is_map(map) do
    case TypeExtensions.extension_keys(map) do
      [] -> :ok
      [key | _rest] -> {:error, {:extension_key_refused, key}}
    end
  end

  defp valid_context?(%HandlerContext{
         prefix: prefix,
         origin: {tag, origin_id},
         line_index: line_index,
         handler: %{module_id: module_id, name: name, targets: targets}
       }) do
    is_binary(prefix) and tag in [:task, :dispatch] and is_binary(origin_id) and
      is_integer(line_index) and line_index >= 0 and is_binary(module_id) and
      is_binary(name) and is_list(targets)
  end

  defp valid_context?(_ctx), do: false

  # Registered target, checked twice: the context's list AND the Owner re-derived from the
  # Catalog (F-4). An unresolvable handler fails closed as an unregistered target.
  defp check_target(
         %HandlerContext{handler: %{module_id: module_id, name: name, targets: targets}},
         type
       ) do
    with true <- type in targets,
         {:ok, %{manages: manages} = owner} <- ManagedTypes.owner_for_handler(module_id, name),
         true <- MapSet.member?(manages, type) do
      {:ok, owner}
    else
      _not_registered -> {:error, :target_not_registered}
    end
  end

  # The ordinal is the number of distinct keys `create/3` already produced in this call, plus
  # one. It is taken from the per-call token, not from the Multi the handler passes in, so a
  # handler cannot reset the count by passing a fresh Multi.
  defp next_ordinal(%{produced: produced}) do
    used =
      produced
      |> Enum.flat_map(fn
        {{:line, key, _step}, _op} -> [key]
        _other -> []
      end)
      |> Enum.uniq()
      |> length()

    if used >= @max_writes_per_call, do: {:error, :too_many_writes}, else: {:ok, used + 1}
  end

  # The StepSource of the write with `ordinal` in this handler call: ONE builder for `build_write/6`
  # and `next_record_id/1`, so the id a handler is told is the id the create gets.
  defp source_for(ctx, ordinal) do
    {origin_tag, origin_id} = ctx.origin

    origin_attrs =
      if origin_tag == :task, do: %{task_id: origin_id}, else: %{dispatch_id: origin_id}

    StepSource.new(
      Map.merge(origin_attrs, %{
        instance_id: ctx.instance_id,
        node_id: ctx.node_id,
        definition_id: ctx.definition_id,
        definition_version: ctx.definition_version,
        line_index: ctx.line_index,
        activator_id: ctx.activator_id,
        handler: %{
          module_id: ctx.handler.module_id,
          name: ctx.handler.name,
          ordinal: ordinal
        }
      })
    )
  end

  defp build_write(multi, ctx, owner, ordinal, entity_type, field_values) do
    key = StepSource.call_key(ctx.line_index) + ordinal

    with :ok <- check_type_access(ctx, entity_type),
         :ok <- check_restrictions(ctx, entity_type, field_values),
         # REQ-636: a guard; check_target/2 admits only the handler module's managed types, which
         # the check skips (the owner validates its own references).
         :ok <- ReferenceCheck.check(entity_type, field_values, ctx.prefix),
         {:ok, source} <- source_for(ctx, ordinal),
         {:ok, line_multi} <-
           Records.command_multi(
             %{
               kind: :create,
               entity_type: entity_type,
               field_values: field_values,
               actor_id: ctx.actor_id,
               source: source
             },
             ctx.prefix,
             owner
           ) do
      module_id = ctx.handler.module_id

      multi
      |> Multi.append(line_multi)
      |> Multi.run({:line, key, :policy}, fn _repo, changes ->
        policy(Map.fetch!(changes, {:line, key, :recheck_definition}), module_id)
      end)
    else
      {:error, reason} -> Multi.error(multi, {:line, key, :build}, reason)
    end
  end

  defp build_update(multi, ctx, owner, ordinal, {entity_type, record_id, expect, set}) do
    key = StepSource.call_key(ctx.line_index) + ordinal

    with :ok <- check_type_access(ctx, entity_type),
         :ok <- check_restrictions(ctx, entity_type, set),
         :ok <- ReferenceCheck.check(entity_type, set, ctx.prefix),
         {:ok, %Latest{} = row} <- read_for_update(record_id, entity_type, ctx.prefix),
         :ok <- check_expectations(row, expect),
         {:ok, source} <- source_for(ctx, ordinal),
         {:ok, line_multi} <-
           Records.command_multi(
             %{
               kind: :update,
               entity_type: entity_type,
               record_id: record_id,
               expected_last_event_global_seq: row.last_event_global_seq,
               field_values: Map.merge(row.field_values, set),
               actor_id: ctx.actor_id,
               source: source
             },
             ctx.prefix,
             owner
           ) do
      module_id = ctx.handler.module_id

      multi
      |> Multi.append(line_multi)
      |> Multi.run({:line, key, :policy}, fn _repo, changes ->
        policy(Map.fetch!(changes, {:line, key, :recheck_definition}), module_id)
      end)
    else
      {:error, reason} -> Multi.error(multi, {:line, key, :build}, reason)
    end
  end

  # A missing, deleted or unreadable row all answer `{:record_not_found, id}` (INV-5).
  defp read_for_update(record_id, entity_type, prefix) do
    case Latest.get(record_id, entity_type, prefix) do
      {:ok, %Latest{deleted: false} = row} -> {:ok, row}
      _absent_or_deleted -> {:error, {:record_not_found, record_id}}
    end
  end

  defp check_expectations(%Latest{field_values: stored}, expect) do
    if Enum.all?(expect, fn {field, wanted} -> expected?(Map.get(stored, field), wanted) end),
      do: :ok,
      else: {:error, :expectation_failed}
  end

  defp expected?(stored, wanted) when is_list(wanted), do: stored in wanted
  defp expected?(stored, wanted), do: stored == wanted

  # GH #2808: the same TypeAccess check, subject and refusal as a declarative line.
  defp check_type_access(ctx, entity_type) do
    StepWrites.check_type_access(entity_type, %{
      subject_id: Map.get(ctx, :subject_id) || ctx.actor_id,
      actor_id: ctx.actor_id,
      prefix: ctx.prefix
    })
  end

  defp check_restrictions(ctx, entity_type, field_values) do
    subject = Map.get(ctx, :subject_id) || ctx.actor_id

    case FieldGrants.load_restrictions(subject, entity_type, ctx.prefix) do
      {:ok, restricted} ->
        if RecordAccess.names_restricted?(field_values, restricted),
          do: {:error, :field_restricted},
          else: :ok

      {:error, _reason} ->
        {:error, :field_restricted}
    end
  end

  # Reads the row `:recheck_definition` returned under the type's sequence lock (F-7, INV-6).
  defp policy(%EntityDefinition{managed_by: managed_by} = row, module_id) do
    cond do
      managed_by != module_id -> {:error, :target_not_managed_by_module}
      StepWrites.scoped_type?(row) -> {:error, :scoped_type}
      true -> {:ok, :allowed}
    end
  end

  defp policy(_other, _module_id), do: {:error, :target_not_managed_by_module}

  # ---------------------------------------------------------------------
  # Platform-facing: run-time authorization, targets, type locks, one handler call
  # ---------------------------------------------------------------------

  @typedoc "The ownership stamp of the definition row the engine plan read (opaque strings)."
  @type owner_stamp :: %{
          required(:module_id) => String.t(),
          required(:module_version) => String.t(),
          required(:manifest_hash) => String.t(),
          required(:body_hash) => String.t()
        }

  # `ModuleWrites` activation codes -> the closed detail atoms of the tenant audit entry
  # (design 8). Anything not listed is a malformed line.
  @authorize_details %{
    module_write_stamp_missing: :stamp_missing,
    module_write_stamp_mismatch: :stamp_mismatch,
    module_write_module_not_installed: :module_not_installed,
    module_write_handler_unknown: :handler_unknown,
    module_write_hash_mismatch: :hash_mismatch,
    module_write_upgrade_required: :hash_mismatch,
    module_write_body_changed: :body_changed,
    module_write_arg_unknown: :arg_unknown,
    module_write_arg_missing: :arg_missing,
    module_write_arg_source_invalid: :arg_source_invalid,
    module_write_arg_sys_reference: :arg_source_invalid
  }

  @doc """
  The run-time authorization of a node's `module_writes` lines (design 4.5, 6.1 P0b, INV-3):
  BEFORE `prepare/2`, any entity lock or the handler build, against the tenant's CURRENT state
  and the PINNED snapshot. Reuses the activation validator (`Letflow.Definitions.ModuleWrites`)
  so the two cannot drift: the stamp is present and names the line's module, the module is
  installed, the installed manifest hash equals the stamp AND the compiled manifest hash
  (strict, OQ-R3), the handler is registered NOW, the arguments match the CURRENT registration
  (`:arg_unknown` / `:arg_missing`), and `graph_hash(snapshot_graph)` equals the stamped body
  hash. Reads only, no lock.

  `ctx`: `:prefix`, `:owner` (the stamp read from the definition row, or `nil`),
  `:snapshot_graph` (the pinned snapshot's raw graph map) and `:entity_write_count` (the node's
  declarative line count, so a reported index is the declared one). Returns the first refusal
  as `{:error, {declared_index, detail}}`; the detail is for the tenant audit only, except
  `:hash_mismatch_upgrade` (REQ-771): the ONLY refusal is that the tenant's installed module is
  behind the compiled build, which the engine answers as 409 `upgrade_required`.
  """
  @spec authorize_module_writes([map()], %{
          required(:prefix) => String.t(),
          required(:snapshot_graph) => map(),
          optional(:owner) => owner_stamp() | nil,
          optional(:entity_write_count) => non_neg_integer()
        }) :: :ok | {:error, {non_neg_integer(), atom()}}
  def authorize_module_writes(lines, %{prefix: prefix, snapshot_graph: graph} = ctx)
      when is_list(lines) and is_binary(prefix) and is_map(graph) do
    definition =
      case Map.get(ctx, :owner) do
        %{module_id: id, module_version: version, manifest_hash: m_hash, body_hash: b_hash} ->
          %{
            owner_module: id,
            owner_module_version: version,
            owner_manifest_hash: m_hash,
            owner_body_hash: b_hash,
            graph: graph
          }

        _no_stamp ->
          %{graph: graph}
      end

    case ModuleWrites.runtime_line_violations(
           lines,
           definition,
           Map.get(ctx, :entity_write_count, 0),
           prefix
         ) do
      [] ->
        :ok

      [%{index: index, code: code} | _rest] = violations ->
        # REQ-771: the clear "upgrade required" answer only when it is the ONLY reason.
        if Enum.all?(violations, &(&1.code == :module_write_upgrade_required)),
          do: {:error, {index, :hash_mismatch_upgrade}},
          else: {:error, {index, Map.get(@authorize_details, code, :line_malformed)}}
    end
  end

  @doc """
  The handlers' registered target types of `lines`, sorted, de-duplicated, resolved through the
  Catalog by string comparison. Pure of the database; an unresolvable line contributes nothing
  (authorization refused it already).
  """
  @spec registered_targets([map()]) :: [String.t()]
  def registered_targets(lines) when is_list(lines),
    do: targets_of(lines, fn handler -> handler.targets end)

  @doc """
  The target types `prepare/2` creates a synthetic instance for (design 4.5, F-7): the registered
  targets of the verified lines whose CURRENT active definition in `prefix` is managed by the
  registering module. A target whose row is unmanaged, managed by another module or inactive gets
  no instance (the write then refuses). The process-writable flag does not apply (a managed type
  can never carry it, F-R7). Sorted ascending.
  """
  @spec prepare_targets([map()], prefix :: String.t()) :: [String.t()]
  def prepare_targets(lines, prefix) when is_list(lines) and is_binary(prefix) do
    targets_of(lines, fn handler ->
      Enum.filter(handler.targets, &managed_by?(&1, handler.module_id, prefix))
    end)
  end

  # The Catalog-resolved handlers of `lines` (string comparison; an unresolvable or malformed line
  # contributes nothing), mapped by `select`, sorted and de-duplicated.
  defp targets_of(lines, select) do
    lines
    |> Enum.flat_map(fn
      %{"module" => module_id, "handler" => name} ->
        case Catalog.write_handler(module_id, name) do
          {:ok, handler} -> select.(handler)
          {:error, :not_found} -> []
        end

      _other ->
        []
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp managed_by?(type, module_id, prefix) do
    match?(
      {:ok, %EntityDefinition{managed_by: ^module_id}},
      Letflow.Entities.Definitions.get_active_definition_by_name(type, prefix)
    )
  end

  @doc """
  Appends one `{:type_lock, type}` step per distinct type, in ascending byte order, each taking
  the type's `instance_sequences` row lock (`EventStore.lock_instance_sequence/3`). The caller
  passes the union of the declarative and handler-target types and places the result before any
  write step. A type without a synthetic instance fails the step with
  `{:entity_type_instance_missing, type}`.
  """
  @spec lock_types(Multi.t(), [String.t()], prefix :: String.t()) :: Multi.t()
  def lock_types(%Multi{} = multi, types, prefix),
    do: lock_types(multi, types, prefix, :type_lock)

  @doc """
  `lock_types/3` with the step-key tag chosen by the caller: `:type_lock` for the locks inside the
  write Multi, `:pre_type_lock` for the service apply's pre-lock (GH #2704), which must not reuse
  the key because both exist in one Multi.
  """
  @spec lock_types(Multi.t(), [String.t()], prefix :: String.t(), :type_lock | :pre_type_lock) ::
          Multi.t()
  def lock_types(%Multi{} = multi, types, prefix, tag)
      when is_list(types) and is_binary(prefix) and tag in [:type_lock, :pre_type_lock] do
    types
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.reduce(multi, fn type, acc ->
      Multi.run(acc, {tag, type}, fn repo, _changes ->
        case EntityTypeInstance.fetch_instance_id(type, prefix) do
          {:ok, instance_id} ->
            with {:ok, locked} <- EventStore.lock_instance_sequence(repo, instance_id, prefix) do
              lock_bound_counter(repo, type, prefix, locked)
            end

          {:error, :not_found} ->
            {:error, {:entity_type_instance_missing, type}}
        end
      end)
    end)
  end

  # REQ-541 / GH #3160 (decision 0061 item 5a): right after the type's sequence row, the counter
  # row of a bound type's current period is locked (empty row inserted if absent, no increment). An
  # unbound type keeps the step value of `lock_instance_sequence/3`.
  defp lock_bound_counter(repo, type, prefix, locked) do
    case NumberSequences.lock_counter(repo, type, prefix) do
      {:ok, :unbound} -> {:ok, locked}
      {:ok, {:locked, _period} = bound} -> {:ok, bound}
    end
  end

  @doc """
  Appends the steps of ONE `module_writes` line to `multi` (see the moduledoc). `line` is the
  PINNED string-keyed line (`module`, `handler`, `args`); `variables` the merged instance
  variables (a closure over the transaction's changes is the caller's business: pass the map
  as read inside the transaction, or use `build_call/4` from within a `Multi.merge`).

  Build failures are failing `{:line, k0, :build}` steps with a closed reason:
  `:handler_unknown`, `:handler_invalid_arguments`, `:handler_not_permitted`,
  `:handler_shape`, `:handler_raised`. The recheck step fails with `:hash_mismatch`.
  """
  @spec build_call(Multi.t(), call_attrs(), map(), %{optional(String.t()) => term()}) :: Multi.t()
  def build_call(
        %Multi{} = multi,
        %{line_index: line_index, prefix: prefix} = attrs,
        line,
        variables
      )
      when is_integer(line_index) and line_index >= 0 and is_binary(prefix) and is_map(line) and
             is_map(variables) do
    k0 = StepSource.call_key(line_index)
    module_id = Map.get(line, "module")
    stamp_hash = Map.get(attrs, :manifest_hash)
    owner_module_id = Map.get(attrs, :owner_module_id)

    multi
    |> Multi.run({:line, k0, :owner_recheck}, fn _repo, _changes ->
      # T-3192: a `module_call` has no owner stamp (its authority is the catalogue entry and the
      # signed activator, checked by the engine); only the engine sets `:entry_authority`.
      if Map.get(attrs, :entry_authority) == true,
        do: installed_recheck(module_id, prefix),
        else: owner_recheck(module_id, prefix, stamp_hash, owner_module_id)
    end)
    |> Multi.merge(fn changes ->
      # T-3451: a call `prepare_call/3` already built is appended as built: the handler runs
      # once, so the records it writes are the ones its outputs name.
      case Map.get(attrs, :prebuilt) do
        %Multi{} = built -> built
        _not_built -> invoke(attrs, line, variables, k0, changes)
      end
    end)
  end

  @doc """
  T-3451 (decision 0094, amendment of 2026-11-30 on module outputs): builds the handler call of a
  `module_call` step BEFORE its apply, because its outputs decide where the instance goes next.
  The same recheck, resolution, arguments, context and shape checks as `build_call/4`; nothing
  is written. `{:ok, built, outputs}` (the Multi to pass back as `attrs.prebuilt`, and the
  handler's raw output map, `%{}` for a `{:ok, multi}` answer) or `{:error, failed_step, reason}`
  with the step name `build_call/4` would have failed with.

  The caller must be inside the step's transaction. It builds without a ledger pre-lock, so a
  posting handler's posting would be refused at run: the engine builds no posting call this way.
  """
  @spec prepare_call(call_attrs(), map(), %{optional(String.t()) => term()}) ::
          {:ok, Multi.t(), map()} | {:error, term(), term()}
  def prepare_call(%{line_index: line_index, prefix: prefix} = attrs, line, variables)
      when is_integer(line_index) and line_index >= 0 and is_binary(prefix) and is_map(line) and
             is_map(variables) do
    k0 = StepSource.call_key(line_index)

    case installed_recheck(Map.get(line, "module"), prefix) do
      {:ok, :verified} ->
        case build_checked(attrs, line, variables, k0, %{}) do
          {:ok, built, outputs} -> {:ok, built, outputs}
          {:error, reason} -> {:error, {:line, k0, :build}, reason}
        end

      {:error, reason} ->
        {:error, {:line, k0, :owner_recheck}, reason}
    end
  end

  # The install row and both hashes, re-read with NO lock at execution time (TOCTOU defence).
  # Row existence is not the whole check (REQ-578): `Installs.installed_manifest_hash/2` returns
  # `{:error, :not_installed}` for a row with status `uninstalled`, so an uninstalled module falls
  # through to `:hash_mismatch` here.
  # REQ-758 (decision 0082): the stamp hash is the STAMP module's. A line of another module N (a
  # cross-module posting line accepted at activation) is judged on N's own hashes only: installed
  # equals compiled. A call without `owner_module_id` keeps the strict stamp comparison for every
  # line, so a caller that does not set it can never weaken the check.
  defp owner_recheck(module_id, prefix, stamp_hash, owner_module_id)
       when is_binary(module_id) and is_binary(stamp_hash) and is_binary(owner_module_id) and
              module_id != owner_module_id,
       do: installed_recheck(module_id, prefix)

  defp owner_recheck(module_id, prefix, stamp_hash, _owner_module_id)
       when is_binary(module_id) and is_binary(stamp_hash) do
    # REQ-769: the stamp is the installed hash or an accepted earlier one; installed == compiled stays.
    with {:ok, %{installed: installed, accepted: accepted}} <-
           Installs.install_hashes(module_id, prefix: prefix),
         {:ok, compiled} <- Catalog.manifest_hash(module_id),
         true <- installed == compiled and (stamp_hash == installed or stamp_hash in accepted) do
      {:ok, :verified}
    else
      _mismatch -> {:error, :hash_mismatch}
    end
  end

  defp owner_recheck(_module_id, _prefix, _stamp_hash, _owner_module_id),
    do: {:error, :hash_mismatch}

  # The installed manifest of `module_id` must be the compiled one (no stamp is compared).
  defp installed_recheck(module_id, prefix) when is_binary(module_id) do
    with {:ok, %{installed: installed}} <- Installs.install_hashes(module_id, prefix: prefix),
         {:ok, compiled} <- Catalog.manifest_hash(module_id),
         true <- installed == compiled do
      {:ok, :verified}
    else
      _mismatch -> {:error, :hash_mismatch}
    end
  end

  defp installed_recheck(_module_id, _prefix), do: {:error, :hash_mismatch}

  @doc """
  REQ-688 (decision 0073 D-L12): the WRITE-FREE dry build of one posting line, for the service
  apply's ledger pre-step. Runs the handler's `build` with the same resolution, arguments and
  context as `invoke/5` but with a dry token: `post/3` only mints and collects the capability and
  `create/3` is a no-op. NO database access: variables are the in-memory ones, the registration's
  `declare/2` goes through the compiled manifest. Returns `{:ok, [capability]}` or `:skip` (any
  failure: the real build fails the same way later and containment fails closed).
  """
  @spec dry_postings(map(), map(), map(), [map()]) :: {:ok, [struct()]} | :skip
  def dry_postings(attrs, line, variables, plan) do
    with {:ok, handler} <- resolve(line),
         {:ok, args} <-
           resolve_args(
             Map.get(line, "args", %{}),
             handler.args,
             variables,
             Map.get(attrs, :variable_labels, %{})
           ),
         ctx = build_context(attrs, handler),
         {answer, token} <-
           run_handler(handler, ctx, args, plan, %{
             dry: [],
             consent: Map.get(attrs, :ledger_consent) == true,
             prelock: nil
           }),
         true <- built_answer?(answer) do
      {:ok, Enum.reverse(token.dry)}
    else
      _other -> :skip
    end
  end

  defp built_answer?({:ok, %Multi{}}), do: true
  defp built_answer?({:ok, %Multi{}, _outputs}), do: true
  defp built_answer?(_other), do: false

  defp invoke(attrs, line, variables, k0, changes) do
    case build_checked(attrs, line, variables, k0, changes) do
      {:ok, built, _outputs} -> built
      {:error, reason} -> Multi.error(Multi.new(), {:line, k0, :build}, reason)
    end
  end

  defp build_checked(attrs, line, variables, k0, changes) do
    with {:ok, handler} <- resolve(line),
         {:ok, args} <-
           resolve_args(
             Map.get(line, "args", %{}),
             handler.args,
             variables,
             Map.get(attrs, :variable_labels, %{})
           ),
         ctx = build_context(attrs, handler),
         {:ok, built, produced, outputs} <-
           call_handler(handler, ctx, args, plan_of(changes), %{
             consent: Map.get(attrs, :ledger_consent) == true,
             prelock: Map.get(attrs, :ledger_prelock)
           }),
         :ok <- check_built(built, produced, k0) do
      {:ok, built, outputs}
    end
  end

  # REQ-685 (0073 A2): the postings planned by the calls built BEFORE this one, read from the
  # enclosing merge's changes. A step that failed never reaches a later build (the transaction has
  # stopped), and a duplicate retry skips the node's steps, so the plan only holds steps that ran.
  defp plan_of(changes) do
    for {{:line, _key, :ledger_post}, {:planned, cap}} <- changes do
      %{
        ledger_id: Map.get(cap.posting || %{}, :ledger_id),
        document_type: Map.get(cap.posting || %{}, :document_type),
        document_id: Map.get(cap.posting || %{}, :document_id)
      }
    end
    |> Enum.sort_by(&{&1.ledger_id, &1.document_id})
  end

  defp resolve(%{"module" => module_id, "handler" => name}) do
    case Catalog.write_handler(module_id, name) do
      {:ok, handler} -> {:ok, handler}
      {:error, :not_found} -> {:error, :handler_unknown}
    end
  end

  defp resolve(_line), do: {:error, :handler_unknown}

  defp build_context(attrs, handler) do
    %HandlerContext{
      prefix: attrs.prefix,
      instance_id: attrs.instance_id,
      origin: attrs.origin,
      node_id: attrs.node_id,
      definition_id: attrs.definition_id,
      definition_version: attrs.definition_version,
      line_index: attrs.line_index,
      actor_id: attrs.actor_id,
      subject_id: Map.get(attrs, :subject_id, attrs.actor_id),
      credential: Map.get(attrs, :credential),
      activator_id: attrs.activator_id,
      handler: %{module_id: handler.module_id, name: handler.name, targets: handler.targets}
    }
  end

  # Arguments: names must be declared, every `required` one present after resolution (a `var`
  # absent from the variables, or a reserved `_sys` key, resolves to nothing).
  defp resolve_args(args, declared, variables, labels)
       when is_map(args) and not is_struct(args) do
    resolved =
      Enum.reduce_while(args, {:ok, %{}}, fn
        {name, source}, {:ok, acc} when is_binary(name) ->
          cond do
            not Map.has_key?(declared, name) ->
              {:halt, {:error, :handler_invalid_arguments}}

            true ->
              case put_arg(acc, name, source, variables, labels) do
                {:ok, next} -> {:cont, {:ok, next}}
                {:error, _reason} = error -> {:halt, error}
              end
          end

        _bad, _acc ->
          {:halt, {:error, :handler_invalid_arguments}}
      end)

    with {:ok, values} <- resolved do
      missing? =
        Enum.any?(declared, fn {name, spec} ->
          spec.required and not Map.has_key?(values, name)
        end)

      if missing?, do: {:error, :handler_invalid_arguments}, else: {:ok, values}
    end
  end

  defp resolve_args(_args, _declared, _variables, _labels),
    do: {:error, :handler_invalid_arguments}

  # A `var` argument on a SERVICE_TASK node is EXTERNAL data (an HTTP response or a script output):
  # the handler must validate its type, shape and size. The platform only byte-caps the written
  # values (the entity-side cap in `Records.command_multi/3`, GH #2689).
  #
  # Decision 0062 R5: a handler decides its own target fields, so the platform cannot know their
  # restriction set; a variable that carries any label is therefore never passed to a handler.
  defp put_arg(acc, name, %{"const" => value}, _variables, _labels),
    do: {:ok, Map.put(acc, name, value)}

  defp put_arg(acc, name, %{"var" => var}, variables, labels) when is_binary(var) do
    cond do
      VariableMerge.reserved_key?(var) ->
        {:ok, acc}

      Map.get(labels, var, []) != [] ->
        {:error, :entity_write_restriction_widened}

      true ->
        case Map.fetch(variables, var) do
          {:ok, value} -> {:ok, Map.put(acc, name, value)}
          :error -> {:ok, acc}
        end
    end
  end

  defp put_arg(acc, _name, _source, _variables, _labels), do: {:ok, acc}

  # Reduces a build-time raise, throw or exit of handler code to a closed reason; ids and names
  # are logged, never the exception text (INV-4). Build time is not database-free: `create/3`
  # READS (the completer's field restrictions, `FieldGrants`) and `Records.command_multi/3`
  # reads the type definition, but nothing is written until the Multi runs, so a failed build
  # has no write state to corrupt. A database or connection error from such a read is NOT
  # reduced here: it is re-raised so the engine's contention mapping around
  # `Repo.transaction` sees it (the transaction rolls back either way).
  @handler_refusal_codes [:record_version_conflict, :master_inactive]

  defp call_handler(handler, ctx, args, plan, extra) do
    case safe_call(handler, ctx, args, plan, extra) do
      {{:ok, %Multi{} = built}, produced} ->
        {:ok, built, produced, %{}}

      # T-3451: only a registration that declares outputs may return them.
      {{:ok, %Multi{} = built, outputs}, produced}
      when is_map(outputs) and not is_struct(outputs) and handler.outputs != [] ->
        {:ok, built, produced, outputs}

      {{:error, :invalid_arguments}, _produced} ->
        {:error, :handler_invalid_arguments}

      {{:error, :not_permitted}, _produced} ->
        {:error, :handler_not_permitted}

      {{:error, {:refused, code}}, _produced}
      when code in @handler_refusal_codes and is_binary(handler.posts_ledger) ->
        release_handler_refusal(ctx, handler.posts_ledger, code)

      {{:raised, exception_module}, _produced} ->
        Logger.error(
          "module write handler raised at build: module=#{handler.module_id} " <>
            "handler=#{handler.name} exception=#{inspect(exception_module)}"
        )

        {:error, :handler_raised}

      _other ->
        {:error, :handler_shape}
    end
  end

  # REQ-901: a dispatch has the existing invalid-arguments classification. On the human
  # path, use the SAME live credential, role and scope decision as a posting, before
  # releasing any code. A handler may refuse before building a posting: without leg data
  # the authority check fails closed for a scoped principal (no scope may be inferred).
  defp release_handler_refusal(%{origin: {:dispatch, _}}, _registration, _code),
    do: {:error, :handler_invalid_arguments}

  defp release_handler_refusal(ctx, registration, code) do
    with {:ok, cap} <-
           Letflow.Ledger.Capability.mint(ctx, registration, %{command: %{}}, "handler_refusal"),
         :ok <- Letflow.Ledger.Authority.check(cap) do
      {:error, {:handler_refused, code}}
    else
      _denied -> {:error, :handler_not_permitted}
    end
  end

  # Runs the handler with the per-call token set (and always cleared). Returns the handler's raw
  # return paired with the entries `create/3` produced during the call.
  defp safe_call(handler, ctx, args, plan, extra) do
    {raw, token} = run_handler(handler, ctx, args, plan, extra)
    {raw, token.produced}
  end

  # `{raw return, final token}`; a raise, throw or exit leaves a token with nothing produced.
  defp run_handler(handler, ctx, args, plan, extra) do
    Process.put(@token_key, Map.merge(%{ctx: ctx, produced: [], plan: plan}, extra))

    try do
      raw = Catalog.call_write_handler(handler, Multi.new(), ctx, args)
      {raw, Process.get(@token_key)}
    rescue
      exception in [DBConnection.ConnectionError, Postgrex.Error] ->
        reraise exception, __STACKTRACE__

      exception ->
        {{:raised, exception.__struct__}, %{produced: [], dry: []}}
    catch
      # An exit that comes from the DB layer (pool checkout timeout, connection process gone) is
      # not a handler fault: propagate it so the transaction fails as a database error would.
      :exit, reason ->
        if db_exit?(reason), do: exit(reason), else: {{:raised, :exit}, %{produced: [], dry: []}}

      :throw, _value ->
        {{:raised, :throw}, %{produced: [], dry: []}}
    after
      Process.delete(@token_key)
    end
  end

  defp db_exit?(reason), do: inspect(reason, limit: 30) =~ ~r/DBConnection|Postgrex/

  # Two checks (SECURITY re-review of R4a):
  #
  #   * every entry the handler returned must be one `create/3` produced during this call (same
  #     step name AND same operation, so a handler's own `Multi.run`/`insert` with a live repo is
  #     refused), and its step name must lie in the call's own `{:line, key, _}` range;
  #   * COMPLETENESS: for every `{:line, key, _}` key that appears, the returned Multi must hold
  #     ALL the entries `create/3` produced for that key, in the same relative order. A handler
  #     cannot keep a write's record steps and drop its `:policy` step (the managed-by / scope
  #     re-read), nor reorder a write's steps.
  defp check_built(%Multi{} = built, produced, k0) do
    entries = Multi.to_list(built)

    in_range_and_produced? =
      Enum.all?(entries, fn
        {{:line, key, step}, _op} = entry when is_integer(key) and is_atom(step) ->
          key > k0 and key <= k0 + @max_writes_per_call and entry in produced

        _other ->
          false
      end)

    if in_range_and_produced? and complete?(entries, produced),
      do: :ok,
      else: {:error, :handler_shape}
  end

  defp complete?(entries, produced) do
    entries
    |> Enum.flat_map(fn {{:line, key, _step}, _op} -> [key] end)
    |> Enum.uniq()
    |> Enum.all?(fn key ->
      for_key = fn list -> Enum.filter(list, &match?({{:line, ^key, _}, _}, &1)) end
      for_key.(entries) == for_key.(produced)
    end)
  end

  @doc """
  T-2431 (audit T-2429): reads the variables the handler's OWN instance was STARTED with, from its
  `INSTANCE_STARTED` event (sequence 1; an oversized payload is resolved by `EventStore.read/2`).
  Answers `{:ok, map}` (string keys, the `initial_variables` of the start request),
  `{:error, :not_found}` (no such event: the handler treats it as a refusal),
  `{:error, :invalid_write_command}` (an absent or forged context, the per-call token check of
  `create/3`) or `{:error, :dry_build}` (the ledger pre-step).

  Why this source: the instance's `variables` merge the completer's output and are not a trusted
  record of what the instance is for; the start event is append-only and is written by
  `Letflow.Engine.create/2` from module code, so a handler that compares its resolved arguments
  with it knows they are the instance's own document and posting. The instance is always the
  context's own (`ctx.instance_id`, never an argument) in `ctx.prefix`: no other instance or
  tenant can be named. Reads only the event tables, no lock, no write; a fact read is data, never
  authority.
  """
  @spec read_instance_start(HandlerContext.t()) ::
          {:ok, map()} | {:error, :not_found | :invalid_write_command | :dry_build}
  def read_instance_start(%HandlerContext{instance_id: instance_id, prefix: prefix} = ctx) do
    with {:ok, token} <- fetch_token(ctx),
         true <- valid_context?(ctx),
         :not_dry <- dry_mode(token) do
      with {:ok, events} <- EventStore.read(instance_id, prefix: prefix, up_to_sequence: 1),
           %{payload: %{"initial_variables" => vars}} when is_map(vars) <-
             Enum.find(events, &(&1.event_type == "INSTANCE_STARTED")) do
        {:ok, vars}
      else
        _absent -> {:error, :not_found}
      end
    else
      :dry -> {:error, :dry_build}
      false -> {:error, :invalid_write_command}
      {:error, _reason} = error -> error
    end
  end

  def read_instance_start(_ctx), do: {:error, :invalid_write_command}

  @doc """
  T-3455 (decision 0094, amendment of 2026-11-30 on the module family, part A): the SAVED
  completion values of a named earlier HUMAN_TASK of THIS instance, cut to that task's declared
  form keys. Answers `{:ok, map}` (the values the task's completion saved, under the form keys the
  task declares), `{:error, :not_found}` (no task of this instance answers to that node id: another
  instance's task and another tenant's task are out of reach, the instance and the tenant are the
  context's own), `{:error, :not_completed}` (the task is not completed yet), `{:error,
  :invalid_write_command}` (an absent or forged context, the per-call token check of `create/3`) or
  `{:error, :dry_build}` (the ledger pre-step has no database access).

  Why this source (the amendment of 2026-11-30, GAP 1 of the pilot's conversion): a `module_call`
  step may not take a value a person typed (decision 0094 (b)), so the person's value reaches the
  write only through SAVED data: the handler reads the completed task's own record instead of the
  definition's args carrying the value. The read is engine-owned data of the instance, it takes no
  lock and writes nothing, and the value it returns is a fact, never authority.
  """
  @spec completed_task_output(HandlerContext.t(), String.t()) ::
          {:ok, map()}
          | {:error, :not_found | :not_completed | :invalid_write_command | :dry_build}
  def completed_task_output(%HandlerContext{} = ctx, node_id) when is_binary(node_id) do
    with {:ok, token} <- fetch_token(ctx),
         true <- valid_context?(ctx),
         :not_dry <- dry_mode(token) do
      CompletedTaskOutput.read(ctx.instance_id, node_id, ctx.prefix)
    else
      :dry -> {:error, :dry_build}
      false -> {:error, :invalid_write_command}
      {:error, _reason} = error -> error
    end
  end

  def completed_task_output(_ctx, _node_id), do: {:error, :invalid_write_command}
end
