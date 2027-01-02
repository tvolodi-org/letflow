defmodule Letflow.Modules.Catalog do
  @moduledoc """
  Reads the compiled list of platform modules and exposes lookup, the
  permission/role-grant unions, and manifest validation over it (REQ-400,
  `docs/migration/decisions/0039-platform-module-solution-layering.md` D4;
  design `lib/letflow/design/req400-module-behaviour-catalog.md` §2/§3).

  ## File placement (D3)

  `lib/letflow/modules/catalog.ex`, one level, no subdirectory — the **only**
  core file D3 permits to reference a file inside a `lib/letflow/modules/<id>/`
  directory. This module names a concrete module only via the compiled
  `config :letflow, :modules` list below — never by building a module name
  from a string (D3's xref limitation; `mix letflow.check_boundaries`,
  REQ-405, will encode this exception, not built here).

  ## Why this is a plain module, not a process (AC4)

  No long-running OTP server process, no started/registered process of any
  kind, no supervision-tree entry, no ETS table. `Letflow.Engine.create/2`
  already established this precedent for exactly this class of decision
  (REQ-045: "a plain transactional context module... with concurrency
  arbitrated by Postgres row locks, not a supervised process per instance";
  the per-instance supervision module for that subsystem "exists but is
  deliberately empty"). 0039's own REVIEWER sign-off restates it directly
  for this module: "A module is a code boundary, not a process; no module
  gets its own supervision entry unless its own design justifies one
  through the normal gates." `Catalog`'s data (the module list) is fixed at
  compile time via `Application.compile_env/3`; there is no runtime
  mutation and no concurrent-write hazard, so there is no reason for a
  process boundary.

  ## Source of the module list

  Read once at compile time via `Application.compile_env/3` (not
  `Application.get_env/3`) — the module list defines what code exists in the
  running build, not a runtime-togglable flag, so a compile-time read is the
  correct primitive. `config/config.exs` registers `[]` (no real module
  ships in P1); `config/test.exs` registers `[Letflow.Modules.Fixture]` for
  the test env only.

  ## Manifest validation is test-time, not a runtime guard

  None of the functions below perform manifest validation on every call —
  `validate/1`/`validate/2` are ordinary application functions a test calls
  once per manifest at `mix test` time (design §2.3, §3.1). Running the full
  six-rule check on every `fetch/1`/`permissions/0` call would be wasted
  work at request time; the validation test plus 0039's future boundary/CI
  checks (REQ-405) are the enforcement point.
  """

  require Logger

  alias Letflow.Api.Authorization
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.ScopeDeclaration
  alias Letflow.Modules.AccessFile
  alias Letflow.Modules.LedgerRegistration
  alias Letflow.Modules.ManifestHash
  alias Letflow.Modules.Module
  alias Letflow.Modules.Step
  alias Letflow.Modules.StepSpec
  alias Letflow.Modules.WriteHandlerSpec

  # T-1641: `:demo_modules` is non-empty only in a QA build (`LETFLOW_INCLUDE_RUNTIME_DEMO=true`, config/config.exs).
  @modules Application.compile_env(:letflow, :modules, []) ++
             Application.compile_env(:letflow, :demo_modules, [])
  # Compile-time only (config/test.exs): lets a test process name a resolver double. Never a runtime switch.
  @resolver_test_seam Application.compile_env(:letflow, :document_resolver_test_seam, false)

  @name_format ~r/\A[a-z][a-z0-9_]{0,63}\z/

  # T-4645 (D-286): the permissions a module declares in `priv/modules/<id>/access.json`, read
  # when this file is compiled. A file that does not parse stops the build.
  @access_glob Path.expand("../../../priv/modules/*/access.json", __DIR__)
  @access_paths @access_glob |> Path.wildcard() |> Enum.sort()
  for path <- @access_paths, do: @external_resource(path)

  @access_by_id Map.new(@access_paths, fn path ->
                  case AccessFile.parse(File.read!(path)) do
                    {:ok, access} ->
                      # The only place a declared name becomes an atom: compile time, over the
                      # checked-in files, after `AccessFile.parse/1` checked the name's format.
                      permissions =
                        for p <- access.permissions, do: %{p | name: String.to_atom(p.name)}

                      # A route that names a permission of the same file is a route policy. A
                      # resolver row that names a permission of the manifest is not (T-4680).
                      atoms = Map.new(permissions, &{Atom.to_string(&1.name), &1.name})

                      routes =
                        for r <- access.routes,
                            {:ok, atom} <- [Map.fetch(atoms, r.permission)],
                            do: {r.method, r.path, atom}

                      id = path |> Path.dirname() |> Path.basename()

                      resolver_lines =
                        for %{scope: :resolver} = r <- access.routes,
                            do: "#{r.method} /modules/#{id}#{r.path} #{r.permission}"

                      {id,
                       Map.put(
                         %{access | permissions: permissions, routes: routes},
                         :resolver_lines,
                         resolver_lines
                       )}

                    {:error, reason} ->
                      raise CompileError,
                        file: path,
                        description: "invalid access.json: #{inspect(reason)}"
                  end
                end)

  @declared_access for {_id, access} <- @access_by_id, p <- access.permissions, do: p
  @resolver_route_lines for {_id, access} <- @access_by_id,
                            line <- access.resolver_lines,
                            do: line
  @tenant_wide_module_ids for {id, %{tenant_wide: true}} <- @access_by_id, do: id
  @restricted_names for %{kind: :restricted, name: name} <- @declared_access, do: name
  @concealed_names for %{concealed: true, name: name} <- @declared_access, do: name

  @doc false
  def __mix_recompile__?, do: @access_glob |> Path.wildcard() |> Enum.sort() != @access_paths

  defmodule WriteHandler do
    @moduledoc """
    A write handler a module registered in its manifest (`:write_handlers`),
    as resolved by `Letflow.Modules.Catalog.write_handler/2` (GH #2590 /
    REQ-501 R1). Built only inside `catalog.ex`; every other file receives
    one from `Catalog` and never constructs one.

    The struct is an UNTRUSTED descriptor: it carries no function to call, and
    `Catalog.call_write_handler/4` re-resolves by `module_id` and `name`, so
    every other field (`entry_module`, `targets`, `args`) of a forged value is
    ignored there. Consumers that need the targets re-resolve through
    `Catalog.write_handler/2`. The manifest entry is a `Letflow.Modules.WriteHandlerSpec`
    struct.
    """

    @enforce_keys [:module_id, :name, :entry_module, :targets, :args]
    defstruct [
      :module_id,
      :name,
      :entry_module,
      :targets,
      :args,
      posts_ledger: nil,
      updates: %{},
      reads: [],
      reads_documents: false,
      issues_documents: [],
      outputs: []
    ]

    @type t :: %__MODULE__{
            module_id: String.t(),
            name: String.t(),
            entry_module: module(),
            targets: [String.t()],
            args: %{String.t() => %{required: boolean()}},
            posts_ledger: String.t() | nil,
            updates: %{optional(String.t()) => [String.t()]},
            reads: [String.t()],
            reads_documents: boolean(),
            issues_documents: [String.t()],
            outputs: [%{name: String.t(), type: atom()}]
          }
  end

  @doc "The list of registered entry modules, in config order."
  @spec entry_modules() :: [module()]
  def entry_modules, do: @modules

  @doc """
  Every entity-type name declared in some registered module's `manages_entity_types`
  (GH #2581), as `%{name => module_id}`. If two modules declare one name the lowest
  `module_id` wins, only to be deterministic. Pure: reads the compiled manifests.
  """
  @spec managed_name_declarations() :: %{String.t() => String.t()}
  def managed_name_declarations do
    entry_modules()
    |> Enum.map(& &1.manifest())
    |> Enum.sort_by(& &1.id, :desc)
    |> Enum.reduce(%{}, fn manifest, acc ->
      manifest
      |> Map.get(:manages_entity_types, [])
      |> Enum.reduce(acc, fn name, inner -> Map.put(inner, name, manifest.id) end)
    end)
  end

  @doc """
  One tenant's stock conclusion expiry warning pass (T-4606, BP-STOCK-58, slice S9 of
  `docs/bp/stock/conclusions.md` section 6); never raises.

  There is no flag (owner, D-277): the off state is the company that named no recipient, and the
  sweep stops inside the tenant's own schema before it reads the register.
  """
  @spec stock_conclusion_expiry_sweep(prefix :: String.t()) :: :ok
  def stock_conclusion_expiry_sweep(prefix),
    do: Letflow.Modules.Stock.ConclusionReminders.sweep(prefix)

  # REQ-859 (decision 0091 section 7): the three reads of the old Qoimeks address,
  # `Letflow.Routers.SharedStockAccess`. This file is the one core file the boundary check lets name a
  # module file; the answers are built by `Letflow.Modules.Stock.OldAppReads`.
  @doc false
  def old_app_catalog(prefix), do: Letflow.Modules.Stock.OldAppReads.catalog(prefix)
  @doc false
  def old_app_balances(authorized, params),
    do: Letflow.Modules.Stock.OldAppReads.balances(authorized, params)

  @doc false
  def old_app_movements(authorized, params),
    do: Letflow.Modules.Stock.OldAppReads.movements(authorized, params)

  # REQ-910: the scan lookup of the old Qoimeks address (read only), see `OldAppReads.code_lookup/2`.
  @doc false
  def old_app_code_lookup(prefix, params),
    do: Letflow.Modules.Stock.OldAppReads.code_lookup(prefix, params)

  # K10 / REQ-911: the voice draft of the old Qoimeks address, see `Letflow.Modules.Stock.OldAppVoice`.
  @doc false
  def old_app_voice(prefix, params),
    do: Letflow.Modules.Stock.OldAppVoice.answer(prefix, params)

  # REQ-860: the two writes of the old Qoimeks address (movement post and reverse), see `OldAppWrites`.
  @doc false
  def old_app_post(prefix, actor_id, authorized, params, header),
    do:
      Letflow.Modules.Stock.OldAppWrites.post_movement(
        prefix,
        actor_id,
        authorized,
        params,
        header
      )

  @doc false
  def old_app_reverse(prefix, actor_id, authorized, id, params, header),
    do:
      Letflow.Modules.Stock.OldAppWrites.reverse_movement(
        prefix,
        actor_id,
        authorized,
        id,
        params,
        header
      )

  @doc """
  Creates a record of an entity type that a module manages (GH #2680 slice 3) through that module's
  own authoring surface: a system path with no HTTP user, for the mix seed task. A type with no
  authoring surface returns `:not_managed`, and the caller writes it on the generic path.
  Request paths must not call this: they use the module's HTTP routes, which check the caller.
  """
  @spec create_via_module_surface(Letflow.Entities.Records.create_attrs(), prefix :: String.t()) ::
          :not_managed | {:ok, term()} | {:error, term()}
  def create_via_module_surface(%{entity_type: entity_type} = attrs, prefix) do
    cond do
      entity_type in Letflow.Modules.Exam.Authoring.authoring_types() ->
        Letflow.Modules.Exam.Authoring.create(attrs, prefix)

      entity_type == "exam_assignment" ->
        Letflow.Modules.Exam.Authoring.create_assignment(attrs, prefix)

      true ->
        :not_managed
    end
  end

  @doc "Looks up a registered entry module by its manifest's `:id` string."
  @spec fetch(id :: String.t()) :: {:ok, module()} | {:error, :not_found}
  def fetch(id) do
    case Enum.find(entry_modules(), fn entry_module -> entry_module.manifest().id == id end) do
      nil -> {:error, :not_found}
      entry_module -> {:ok, entry_module}
    end
  end

  @doc """
  Whether the module `module_id` lets a tenant extend `entity_type` with `x_` fields (REQ-550,
  decision 0067 OP-1, slice I6).

  The opt-OUT list of the module's manifest (`:non_extensible_entity_types`) holds the types the
  module keeps for itself: a type on the list is not extensible, every other managed type of the
  module is. A module that declares no list extends every type it manages.

  A module that is not registered (a module removed from the build, a type of a module the tenant
  never installed) answers `true`: the flag is opt-OUT, so only the module itself may close its
  own type. The caller (`Letflow.Entities.TypeExtensions`) refuses a closed type before it looks
  at the caller.
  """
  @spec extensible?(module_id :: term(), entity_type :: term()) :: boolean()
  def extensible?(module_id, entity_type) when is_binary(module_id) and is_binary(entity_type) do
    case fetch(module_id) do
      {:ok, entry_module} ->
        entity_type not in Map.get(entry_module.manifest(), :non_extensible_entity_types, [])

      {:error, _reason} ->
        true
    end
  end

  def extensible?(_module_id, _entity_type), do: true

  @doc """
  The `x_` keys of a module's entity definitions (REQ-550, decision 0067 R0, slice I6).

  The `x_` namespace belongs to the tenant extension layer, so a module may not name a field or a
  validation with that prefix. `entity_definitions` are the entries of a module's pack (the list
  under the pack's `"entity_definitions"` key); the answer is a list of `{entity_type, key}`
  pairs, empty when the module uses no `x_` key.

  The rule itself is `validate_extension_keys/1`, which `validate/2` runs over the pack of every
  module.
  """
  @spec extension_keys(entity_definitions :: [map()]) :: [{String.t(), String.t()}]
  def extension_keys(entity_definitions) when is_list(entity_definitions) do
    Enum.flat_map(entity_definitions, fn
      definition when is_map(definition) ->
        entity_type = Map.get(definition, "name")
        definition_json = Map.get(definition, "definition_json", %{})

        keys = list_of(definition_json, "fields") ++ list_of(definition_json, "constraints")

        for key <- keys,
            is_map(key),
            name = Map.get(key, "name"),
            is_binary(name),
            String.starts_with?(name, "x_"),
            do: {entity_type, name}

      _other ->
        []
    end)
  end

  def extension_keys(_entity_definitions), do: []

  # A pack is a checked-in file, but `validate/2` never raises on a malformed one (INV-8).
  defp list_of(map, key) when is_map(map) do
    case Map.get(map, key) do
      list when is_list(list) -> list
      _other -> []
    end
  end

  defp list_of(_map, _key), do: []

  @doc """
  Rule 23 of `validate/2` (REQ-550, decision 0067 R0, slice I6): a module may not use an `x_`
  field or validation key. Answers `:ok` or the first offending `{entity_type, key}`.
  """
  @spec validate_extension_keys(entity_definitions :: [map()]) ::
          :ok | {:error, {:module_uses_extension_key, String.t(), String.t()}}
  def validate_extension_keys(entity_definitions) do
    case extension_keys(entity_definitions) do
      [] -> :ok
      [{entity_type, key} | _rest] -> {:error, {:module_uses_extension_key, entity_type, key}}
    end
  end

  @doc """
  Like `fetch/1`, for the install: an entry module that exports `enabled?/0` (a release flag, REQ-893)
  and answers false is `{:error, :not_found}`, as an unknown id. Modules without it are always installable.
  """
  @spec fetch_installable(id :: String.t()) :: {:ok, module()} | {:error, :not_found}
  def fetch_installable(id) do
    with {:ok, entry_module} <- fetch(id) do
      if function_exported?(entry_module, :enabled?, 0) and not entry_module.enabled?(),
        do: {:error, :not_found},
        else: {:ok, entry_module}
    end
  end

  @doc """
  The set of `pack_id` values owned by registered modules (REQ-411).

  Used by `POST /api/v1/solution-packs/install` to refuse direct installation
  of a pack that is owned by a registered module (the caller must use the
  module-install route instead).  Returns a `MapSet.t(String.t())`.

  Reads each module's pack.json at call time; modules with `pack: nil` in
  their manifest contribute nothing.  One file-read per module that declares
  a pack — negligible on the admin-only install path.
  """
  @spec module_pack_ids() :: MapSet.t(String.t())
  def module_pack_ids do
    entry_modules()
    |> Enum.flat_map(fn entry_module ->
      case entry_module.manifest().pack do
        nil ->
          []

        pack_path ->
          full_path = Path.join(Application.app_dir(:letflow, "priv"), pack_path)

          with {:ok, contents} <- File.read(full_path),
               {:ok, %{"pack_id" => pack_id}} <- Jason.decode(contents) do
            [pack_id]
          else
            _ -> []
          end
      end
    end)
    |> MapSet.new()
  end

  @doc """
  Resolves a registered write handler by module id and handler name
  (GH #2590 / REQ-501 R1, design section 4.1, D-R.1/D-R.2).

  Resolution is binary comparison against the compiled manifest list only:
  a non-binary argument, an unknown module or an unknown handler answers
  `{:error, :not_found}`; no atom is ever created from the arguments
  (`String.to_atom`, `Module.concat`, `binary_to_term` are not used).

  `validate/2` runs only in tests and the mix task, so resolution RE-CHECKS
  the whole write-handler registration of the module on every call (shape,
  names, targets within that manifest's `manages_entity_types`, handler
  module within the entry module's namespace, `function_exported?/3`);
  any failure is `{:error, :not_found}` (fail closed, no distinct code).
  """
  @spec write_handler(module_id :: term(), name :: term()) ::
          {:ok, WriteHandler.t()} | {:error, :not_found}
  def write_handler(module_id, name), do: write_handler_in(entry_modules(), module_id, name)

  @doc false
  # Same as write_handler/2 over an explicit entry-module list: the seam the
  # F-6 tests use to resolve against a manifest that never went through
  # validate/2 (the compiled list is fixed at compile time).
  @spec write_handler_in([module()], term(), term()) ::
          {:ok, WriteHandler.t()} | {:error, :not_found}
  def write_handler_in(entries, module_id, name) do
    case resolve_write_handler(entries, module_id, name) do
      {:ok, handler, _function} -> {:ok, handler}
      :error -> {:error, :not_found}
    end
  end

  # Exactly one entry may carry the id (a duplicated id is ambiguous: fail
  # closed rather than pick the first); then the whole registration of that
  # module is re-validated; then the name is looked up. The function to call is
  # returned beside the descriptor and never stored in it.
  defp resolve_write_handler(entries, module_id, name)
       when is_list(entries) and is_binary(module_id) and is_binary(name) do
    with [entry] <-
           Enum.filter(entries, fn entry_module -> entry_module.manifest().id == module_id end),
         manifest = entry.manifest(),
         :ok <- validate_write_handlers(manifest, entry, :compiled),
         spec when not is_nil(spec) <-
           Enum.find(Map.get(manifest, :write_handlers, []), &(&1.name == name)) do
      {:ok,
       %WriteHandler{
         module_id: module_id,
         name: name,
         entry_module: entry,
         targets: Enum.sort(spec.targets),
         args: spec.args,
         posts_ledger: spec.posts_ledger,
         updates: spec.updates,
         reads: spec.reads,
         reads_documents: spec.reads_documents,
         issues_documents: spec.issues_documents,
         outputs: spec.outputs
       }, spec.function}
    else
      _ -> :error
    end
  end

  defp resolve_write_handler(_entries, _module_id, _name), do: :error

  @doc """
  Calls a registered write handler: `apply/3` of the handler function the
  Catalog itself resolved (the only `apply` of handler code). The struct's
  `module_id`/`name` are re-resolved here and every other field of it is
  ignored. Returns the handler's raw return (the caller validates the shape),
  or `{:error, :not_found}` when the registration no longer resolves. No
  caller exists in R1.
  """
  @spec call_write_handler(WriteHandler.t(), Ecto.Multi.t(), ctx :: struct(), args :: map()) ::
          term()
  def call_write_handler(%WriteHandler{module_id: module_id, name: name}, multi, ctx, args) do
    case resolve_write_handler(entry_modules(), module_id, name) do
      {:ok, _handler, {module, fun}} -> apply(module, fun, [multi, ctx, args])
      :error -> {:error, :not_found}
    end
  end

  @doc """
  The ledger registration `registration_name` of module `module_id` (REQ-684, decision 0073),
  in the plain-data shape `Letflow.Ledger.post/1` reads (`LedgerRegistration.to_plain/1`). Resolution
  is binary comparison against the compiled manifest list only (no atom is created): exactly one
  entry carries the id, rule 18 is re-validated for its manifest, and the name is a key of `:ledger`.
  Anything else, including a non-binary argument, is `{:error, :not_found}` (fail closed).
  """
  @spec fetch_ledger(module_id :: term(), registration_name :: term()) ::
          {:ok, map()} | {:error, :not_found}
  def fetch_ledger(module_id, registration_name)
      when is_binary(module_id) and is_binary(registration_name) do
    entries = entry_modules()

    with [entry] <- Enum.filter(entries, fn e -> e.manifest().id == module_id end),
         manifest = entry.manifest(),
         :ok <-
           LedgerRegistration.validate(
             with_declared_permissions(manifest),
             all_manifests(),
             entry
           ),
         %{^registration_name => registration} <- Map.get(manifest, :ledger) do
      {:ok, LedgerRegistration.to_plain(registration)}
    else
      _ -> {:error, :not_found}
    end
  end

  def fetch_ledger(_module_id, _registration_name), do: {:error, :not_found}

  @doc """
  REQ-687 (decision 0073): the registry `Letflow.Ledger.registration_for/1` reads, built from the
  compiled manifests: `%{ledger_id => %{name, registration, read_permission, reconcile_permission}}`.
  Each registration goes through `fetch_ledger/2`, so rule 18 is re-validated; an invalid one is
  skipped. Pure; `Letflow.Application.start/2` stores it in the app env when that is unset.
  """
  @spec ledger_registry() :: %{String.t() => map()}
  def ledger_registry do
    for entry <- entry_modules(),
        manifest = entry.manifest(),
        is_map(Map.get(manifest, :ledger)),
        {name, _raw} <- Map.get(manifest, :ledger),
        {:ok, plain} <- [fetch_ledger(manifest.id, name)],
        ledger_id <- plain.ledger_ids,
        into: %{} do
      {ledger_id,
       %{
         name: name,
         module_id: manifest.id,
         registration: plain,
         read_permission: plain.permissions[:read],
         reconcile_permission: plain.permissions[:reconcile]
       }}
    end
  end

  # REQ-685 (decision 0073 note 14.4): calls the registration's posting policy, `declare/2`, at build
  # time. The module comes from the compiled manifest (plain registration data), never from a
  # caller. A policy is pure by contract (`Letflow.Ledger.Policy`); a raise, exit or throw of
  # its code is `{:error, :declare_raised}` with NO text kept (INV-4), except a database or
  # connection error, which is re-raised. Anything but `{:ok, map}` / `{:error, {atom, map}}`
  # is `{:error, :declare_refused}`.
  @doc false
  @spec declare_posting(map(), map()) ::
          {:ok, map()} | {:error, {atom(), map()}} | {:error, :declare_raised | :declare_refused}
  def declare_posting(%{policy: %{module: module}} = registration, command)
      when is_atom(module) and not is_nil(module) do
    try do
      case module.declare(command, registration) do
        {:ok, posting} when is_map(posting) and not is_struct(posting) ->
          {:ok, posting}

        {:error, {code, details}} when is_atom(code) and is_map(details) ->
          {:error, {code, details}}

        _other ->
          {:error, :declare_refused}
      end
    rescue
      exception in [DBConnection.ConnectionError, Postgrex.Error] ->
        reraise exception, __STACKTRACE__

      _exception ->
        {:error, :declare_raised}
    catch
      :exit, _reason -> {:error, :declare_raised}
      :throw, _value -> {:error, :declare_raised}
    end
  end

  def declare_posting(_registration, _command), do: {:error, :declare_refused}

  @doc """
  The entry module of `module_id` when it opted `entity_type` in as a reference target (REQ-636,
  rule 19), else `:error`. Pure, no tenant. Resolution is binary comparison against the compiled
  manifest list (no atom is created); rule 19 is re-validated for the manifest, and the entry must
  export `lookup/2` and `active?/2`, so a module without them (Codes) can never be a target.
  """
  @spec reference_target(module_id :: term(), entity_type :: term()) ::
          {:ok, module()} | :error
  def reference_target(module_id, entity_type)
      when is_binary(module_id) and is_binary(entity_type) do
    with [entry] <-
           Enum.filter(entry_modules(), fn entry_module ->
             entry_module.manifest().id == module_id
           end),
         manifest = entry.manifest(),
         :ok <- validate_reference_targets(manifest),
         true <- entity_type in Map.get(manifest, :reference_targets, []),
         true <- Code.ensure_loaded?(entry),
         true <- function_exported?(entry, :lookup, 2),
         true <- function_exported?(entry, :active?, 2) do
      {:ok, entry}
    else
      _ -> :error
    end
  end

  def reference_target(_module_id, _entity_type), do: :error

  @doc """
  Whether module `module_id` registered an import function for `entity_type` (REQ-651). Resolution
  is binary comparison against the compiled manifest list only (no atom is created): exactly one
  entry carries the id, rule 14 is re-validated for it, and a spec with that name exists. Anything
  else, including a non-binary argument, is `{:error, :not_found}` (fail closed).
  """
  @spec import_function(module_id :: term(), entity_type :: term()) :: :ok | {:error, :not_found}
  def import_function(module_id, entity_type) do
    case resolve_import_function(entry_modules(), module_id, entity_type) do
      {:ok, _module, _fun} -> :ok
      :error -> {:error, :not_found}
    end
  end

  @doc """
  Calls the import function registered for `entity_type` by `module_id`: the only `apply/3` of
  import code. The registration is re-resolved here; unresolved is `{:error, :not_found}`. The
  function is `f(prefix, entry, ctx)` and returns `{:ok, %{record_id:, outcome:}}` or
  `{:error, reason}`; the core never builds an Owner for it.
  """
  @spec call_import_function(term(), term(), String.t(), map(), map()) :: term()
  def call_import_function(module_id, entity_type, prefix, entry, ctx) do
    case resolve_import_function(entry_modules(), module_id, entity_type) do
      {:ok, module, fun} -> apply(module, fun, [prefix, entry, ctx])
      :error -> {:error, :not_found}
    end
  end

  defp resolve_import_function(entries, module_id, entity_type)
       when is_list(entries) and is_binary(module_id) and is_binary(entity_type) do
    with [entry] <-
           Enum.filter(entries, fn entry_module -> entry_module.manifest().id == module_id end),
         manifest = entry.manifest(),
         :ok <- validate_import_functions(manifest, entry),
         spec when not is_nil(spec) <-
           Enum.find(Map.get(manifest, :import_functions, []), &(&1.entity_type == entity_type)) do
      {:ok, entry, spec.function}
    else
      _ -> :error
    end
  end

  defp resolve_import_function(_entries, _module_id, _entity_type), do: :error

  @doc """
  The reminder function module `module_id` declares for itself (REQ-754 criterion 2): the
  optional manifest key `:reminder_function`, a `{module, function}` pair of the declaring module
  or of a module under its namespace.

  The pair is resolved against the compiled manifest list only (no atom is created): exactly one
  entry carries the id, the named module must be the entry module itself or a module under its
  namespace, and the named function must be exported with arity 2 (`function(prefix, now)`).
  An entry that breaks one of those rules is SKIPPED and logged -- a misconfigured declaration
  never runs module code -- and the resolution answers `{:error, :not_found}` for it (fail
  closed). A module that declares no `:reminder_function` at all is not a misconfiguration: it
  answers `{:error, :not_found}` and logs nothing.
  """
  @spec reminder_function(module_id :: term()) :: {:ok, {module(), atom()}} | {:error, :not_found}
  def reminder_function(module_id), do: reminder_function_in(entry_modules(), module_id)

  @doc false
  # Same as reminder_function/1 over an explicit entry-module list: the seam the tests use to
  # resolve against a manifest that never went through validate/2 (the compiled list is fixed at
  # compile time).
  @spec reminder_function_in([module()], term()) ::
          {:ok, {module(), atom()}} | {:error, :not_found}
  def reminder_function_in(entries, module_id) do
    with [entry] <-
           Enum.filter(entries, fn entry_module -> entry_module.manifest().id == module_id end) do
      resolve_reminder_function(entry)
    else
      _ -> {:error, :not_found}
    end
  end

  defp resolve_reminder_function(entry) do
    manifest = entry.manifest()

    case Map.fetch(manifest, :reminder_function) do
      :error ->
        {:error, :not_found}

      {:ok, {module, function}}
      when is_atom(module) and is_atom(function) and not is_nil(module) and
             not is_nil(function) ->
        cond do
          not own_reminder_module?(entry, module) ->
            skip_reminder_function(
              manifest.id,
              module,
              function,
              "the module is neither the declaring module nor a module under its namespace"
            )

            {:error, :not_found}

          not Code.ensure_loaded?(module) or not function_exported?(module, function, 2) ->
            skip_reminder_function(
              manifest.id,
              module,
              function,
              "the function is not exported with arity 2"
            )

            {:error, :not_found}

          true ->
            {:ok, {module, function}}
        end

      other ->
        skip_reminder_function(
          manifest.id,
          other,
          nil,
          "the value is not a {module, function} pair"
        )

        {:error, :not_found}
    end
  end

  # The declaring module itself, or a module under its namespace (strictly nested, like a write
  # handler's module).
  defp own_reminder_module?(entry, module) do
    entry_name = Atom.to_string(entry)
    module_name = Atom.to_string(module)

    module_name == entry_name or String.starts_with?(module_name, entry_name <> ".")
  end

  defp skip_reminder_function(module_id, module, function, reason) do
    # The reason is part of the MESSAGE, not only of the metadata: the log line is read by a
    # human (and by a test) without the structured fields.
    Logger.warning("module reminder function skipped: #{reason}",
      module_id: module_id,
      module: inspect(module),
      function: function
    )
  end

  @doc """
  The SHA-256 manifest hash (`Letflow.Modules.ManifestHash`) of a registered
  entry module (by module atom) or of the module with the given manifest id.
  Computed per call from the compiled manifest; no state is kept.
  """
  @spec manifest_hash(entry_module :: module() | String.t()) ::
          {:ok, String.t()} | {:error, :not_found}
  def manifest_hash(id) when is_binary(id) do
    case fetch(id) do
      {:ok, entry_module} -> manifest_hash(entry_module)
      {:error, :not_found} -> {:error, :not_found}
    end
  end

  def manifest_hash(entry_module) when is_atom(entry_module) do
    if entry_module in entry_modules() do
      {:ok, ManifestHash.compute(entry_module.manifest())}
    else
      {:error, :not_found}
    end
  end

  def manifest_hash(_other), do: {:error, :not_found}

  @doc """
  The union of every registered module's own permissions: the manifest's `:permissions` and the
  permissions of the module's `access.json`.
  """
  @spec permissions() :: [atom()]
  def permissions do
    entry_modules()
    |> Enum.flat_map(fn entry_module -> permissions_of(entry_module.manifest()) end)
    |> Enum.uniq()
  end

  @doc """
  The permissions one manifest owns: its own `:permissions` list followed by the names in
  `priv/modules/<id>/access.json`, if the module has that file (T-4645, D-286).
  """
  @spec permissions_of(Module.manifest()) :: [atom()]
  def permissions_of(manifest) do
    case Map.fetch(@access_by_id, Map.get(manifest, :id)) do
      {:ok, access} -> manifest.permissions ++ Enum.map(access.permissions, & &1.name)
      :error -> manifest.permissions
    end
  end

  # The manifest as the ledger registration check reads it: its `permissions` list holds the
  # permissions of the module's `access.json` as well (T-4685).
  defp with_declared_permissions(manifest),
    do: Map.put(manifest, :permissions, permissions_of(manifest))

  @doc """
  The route policies of one manifest's module: the manifest's own `:route_policies` followed by
  the `routes` of `priv/modules/<id>/access.json`, if the module has that file (T-4646, D-286).
  Paths are relative to the module's mount, `/modules/<id>`.
  """
  @spec route_policies_of(Module.manifest()) :: [Module.route_policy()]
  def route_policies_of(manifest) do
    own = Map.get(manifest, :route_policies, [])

    case Map.fetch(@access_by_id, Map.get(manifest, :id)) do
      {:ok, access} -> own ++ access.routes
      :error -> own
    end
  end

  @doc """
  The routes the modules' `access.json` files mark `"scope": "resolver"` (T-4680), as
  `METHOD FULL_PATH KEY` lines: the module part of the expectation of
  `Letflow.Api.RouteScope.audit_routes/3`.
  """
  @spec resolver_route_lines() :: [String.t()]
  def resolver_route_lines, do: @resolver_route_lines

  @doc """
  The ids of the modules whose `access.json` says `"scope": "tenant_wide"` (T-4680): the route walk
  fails any route under `/modules/<id>` that has another scope class.
  """
  @spec tenant_wide_module_ids() :: [String.t()]
  def tenant_wide_module_ids, do: @tenant_wide_module_ids

  @doc """
  True for a permission an `access.json` declares with the kind `restricted`: held by no role at
  the start, the administrators included. A compile-time constant, safe on the request path.
  """
  @spec restricted_permission?(term()) :: boolean()
  def restricted_permission?(permission), do: permission in @restricted_names

  @doc "True for a permission an `access.json` marks `concealed`: a refused caller is told not found."
  @spec concealed_permission?(term()) :: boolean()
  def concealed_permission?(permission), do: permission in @concealed_names

  @doc "The restricted permissions of the registered modules, in config and file order."
  @spec restricted_permissions() :: [atom()]
  def restricted_permissions do
    Enum.flat_map(grant_stores(), fn {_id, _key, permissions} -> permissions end)
  end

  @doc """
  Where a company's grants of each registered module's restricted permissions are stored:
  `{module_id, settings key, permissions}`, one entry per module that declares any.
  """
  @spec grant_stores() :: [{String.t(), String.t(), [atom()]}]
  def grant_stores do
    for entry_module <- entry_modules(),
        id = entry_module.manifest().id,
        access = Map.get(@access_by_id, id),
        access != nil,
        restricted = for(%{kind: :restricted, name: name} <- access.permissions, do: name),
        restricted != [],
        do: {id, access.grants_key, restricted}
  end

  @doc """
  The kind of every permission of the registered modules as text, for the permission matrix:
  `ordinary` or `restricted`, followed by `,concealed` where the file says so. A permission
  declared in a manifest's own list is ordinary.
  """
  @spec permission_kinds() :: %{atom() => String.t()}
  def permission_kinds do
    for entry_module <- entry_modules(),
        manifest = entry_module.manifest(),
        {name, kind} <- kinds_of(manifest),
        into: %{},
        do: {name, kind}
  end

  defp kinds_of(manifest) do
    declared =
      case Map.fetch(@access_by_id, manifest.id) do
        {:ok, access} -> access.permissions
        :error -> []
      end

    Enum.map(manifest.permissions, &{&1, "ordinary"}) ++
      Enum.map(declared, fn p ->
        {p.name, Atom.to_string(p.kind) <> if(p.concealed, do: ",concealed", else: "")}
      end)
  end

  @doc """
  Validates the text of an `access.json` as the file of `manifest`'s module, against
  `known_manifests` (T-4645). Refused: whatever `AccessFile.parse/1` refuses (a kind outside the
  closed list, a key that names a role), a permission of the core, a permission another module
  owns, a permission the manifest itself already lists, and a route the manifest's own
  `route_policies` already declares (T-4646).
  """
  @spec validate_access(Module.manifest(), String.t(), [Module.manifest()]) ::
          :ok | {:error, tuple()}
  def validate_access(manifest, text, known_manifests) do
    with {:ok, access} <- AccessFile.parse(text) do
      names = Enum.map(access.permissions, & &1.name)
      # Compared as text: validating a file's text creates no atom.
      owned = Enum.map(manifest.permissions, &Atom.to_string/1) ++ names
      others = Enum.reject(known_manifests, &(&1.id == manifest.id))

      with :ok <- check_no_core_collision(owned),
           :ok <- check_not_listed_twice(owned),
           {rows, routes} =
             Enum.split_with(access.routes, fn route ->
               Map.has_key?(route, :scope) and
                 not Enum.any?(access.permissions, &(&1.name == route.permission))
             end),
           :ok <- check_resolver_rows(manifest, rows),
           :ok <- check_no_route_listed_twice(manifest, routes),
           do: check_not_owned_elsewhere(owned, others)
    end
  end

  # A resolver row that names no permission of its file is about a route of the manifest: the
  # same method, path and permission, or it is refused. Compared as text (no atom is created).
  defp check_resolver_rows(manifest, rows) do
    listed =
      for {method, path, permission} <- Map.get(manifest, :route_policies, []),
          do: {method, path, Atom.to_string(permission)}

    case Enum.find(rows, &({&1.method, &1.path, &1.permission} not in listed)) do
      nil -> :ok
      row -> {:error, {:access_resolver_route_not_declared, {row.method, row.path}}}
    end
  end

  defp check_no_route_listed_twice(manifest, routes) do
    listed =
      for {method, path, _permission} <- Map.get(manifest, :route_policies, []),
          do: {method, path}

    case Enum.find(routes, &({&1.method, &1.path} in listed)) do
      nil -> :ok
      route -> {:error, {:access_duplicate_route, {route.method, route.path}}}
    end
  end

  defp check_not_listed_twice(owned) do
    case owned -- Enum.uniq(owned) do
      [] -> :ok
      # A name twice inside the file is refused by the parser, so the manifest lists this one.
      [name | _] -> {:error, {:access_duplicate_permission, String.to_existing_atom(name)}}
    end
  end

  defp check_not_owned_elsewhere(owned, others) do
    declared =
      for other <- others, permission <- permissions_of(other), do: {permission, other.id}

    Enum.find_value(owned, :ok, fn name ->
      case Enum.find(declared, fn {permission, _id} -> Atom.to_string(permission) == name end) do
        nil -> nil
        {permission, id} -> {:error, {:permission_declared_by_other_module, permission, id}}
      end
    end)
  end

  defp permission_names(manifest), do: Enum.map(permissions_of(manifest), &Atom.to_string/1)

  defp check_no_core_collision(owned) do
    core_permissions = Authorization.core_permissions()

    core_names = Enum.map(core_permissions, &Atom.to_string/1)

    case Enum.find(owned, &(&1 in core_names)) do
      nil -> :ok
      name -> {:error, {:core_permission_collision, String.to_existing_atom(name)}}
    end
  end

  @doc """
  The union, over every registered module, of that module's own
  `role_grants[role]` — empty list if no module grants anything to `role`. A restricted
  permission is never in it.
  """
  @spec role_grants(role :: atom()) :: [atom()]
  def role_grants(role) do
    entry_modules()
    |> Enum.flat_map(fn entry_module ->
      Map.get(entry_module.manifest().role_grants, role, [])
    end)
    |> Enum.uniq()
    |> Enum.reject(&restricted_permission?/1)
  end

  @typedoc """
  A manifest validation failure: the reason atom and the terms it names.

  The inner tuple carries one term for most rules and two for the rules that name a pair
  (rule 18 names a ledger registration and its reason, rule 23 names an entity type and a key).
  """
  @type validation_error :: {atom(), term()} | {atom(), term(), term()}

  @doc """
  Validates `manifest` against the six invariants (design §3.2) using every
  currently-registered module's manifest as the "known set" for the
  set-relative rules (depends_on / uniqueness). Equivalent to
  `validate(manifest, all_manifests())`.
  """
  @spec validate(Module.manifest()) :: :ok | {:error, validation_error()}
  def validate(manifest), do: validate(manifest, all_manifests())

  @doc """
  Validates `manifest` against the six invariants (design §3.2), taking the
  "known set" of manifests explicitly — the set `depends_on`/uniqueness are
  checked against. `manifest` itself is folded into that set implicitly
  (a manifest counts as registered for its own dependents/uniqueness check),
  so callers may pass any set: the real registered set (`all_manifests/0`),
  a pair of deliberately-colliding inline manifests, or the real set with one
  bad inline manifest appended.

  Returns `:ok`, or `{:error, {rule_name, detail}}` naming which of the six
  rules failed:

    * `{:unknown_role, role}` — a `role_grants` key not in
      `Letflow.Api.Authorization.roles/0`.
    * `{:ungranted_permission_declared, permission}` — a `role_grants` value
      containing a permission atom absent from the manifest's own
      `:permissions`.
    * `{:core_permission_collision, permission}` — a `:permissions` atom that
      also appears in `Letflow.Api.Authorization.permissions/0`.
    * `{:unknown_dependency, module_id}` — a `depends_on` entry naming an id
      no manifest in the known set (plus `manifest` itself) carries.
    * `{:duplicate_module_id, module_id}` — more than one manifest in the
      known set (plus `manifest` itself) shares `manifest.id`.
    * `{:undeclared_route_permission, permission}` — a `route_policies` entry
      naming a permission absent from the manifest's own `:permissions`.

  Rules seven to nine run after those six, in this order:

    * `{:invalid_manages_entity_types, value}` — rule 7 (REQ-496, 0050 D7):
      the optional `:manages_entity_types` key is present but not a list of
      distinct binaries each matching `^[a-z][a-z0-9_]{0,63}$`. Absent is
      valid.
    * rule 8 (GH #2586 / REQ-498, decision 0055 D7): the optional
      `:widens_grants` key, a list of `{role, permission}` declarations of a
      NARROWING (a role losing a module atom) between two versions of this
      module. Absent is valid. Errors, first one returned:
      `{:invalid_widens_grants, value}` (not a list, or an element not a
      2-tuple; `value` is the whole key value),
      `{:unknown_widens_grants_role, role}` (first element not in
      `Letflow.Api.Authorization.roles/0`),
      `{:invalid_widens_grants_permission, permission}` (second element not an
      atom). Deliberately not checked: that the permission is in this
      manifest's own `:permissions` (a narrowing may remove the atom), and
      duplicates. The declaration is informational only: it can match a
      narrowing in `mix letflow.permission_matrix --check`, never authorise a
      widening (`Letflow.Api.PermissionMatrix`).
    * `{:invalid_grants_widening, value}` — rule 8b (T-2239 / D-161, decision 0055 D7 amendment): the
      optional `:grants_widening` key, a list of `{role, permission, version, decision}` signed exceptions
      to the refusal of a `role_grants` widening of a baseline role, is malformed: not a list of distinct
      4-tuples of a known role, a permission this manifest declares and grants that role, a version
      binary and a decision id `D-<n>`. Absent is valid. Honoured only by
      `mix letflow.permission_matrix --check` (`Letflow.Api.PermissionMatrix`), never at request time.
    * `{:permission_declared_by_other_module, permission, other_id}` — rule 9
      (GH #2586 F4): an atom in this manifest's `:permissions` that another
      manifest of the known set (a different `id`) also declares. Checked
      against the raw per-manifest lists, not `permissions/0` (which
      deduplicates); first offending atom in this manifest's order, first
      other manifest in known-set order.

  Rule 10 (GH #2590 / REQ-501 R1, design section 4.1) runs after rule 9: the optional
  `:write_handlers` key, a list of `Letflow.Modules.WriteHandlerSpec` structs
  (`name`, `function: {Mod, :fun}`, `targets`, `args`). Absent or `[]` is valid. Errors, first one returned:

    * `{:invalid_write_handlers, value}` - not a list of valid
      `WriteHandlerSpec` structs (a plain map is refused), a name outside `^[a-z][a-z0-9_]{0,63}$`, `targets` not a list
      of distinct binaries, `args` not `%{binary => %{required: boolean}}`, or
      `function` not a `{module, function}` atom pair.
    * `{:duplicate_write_handler, name}`.
    * `{:invalid_module_id_for_handlers, id}` - the manifest `id` outside the
      name format while handlers are declared.
    * `{:write_handler_without_managed_types, name}` - no (or empty)
      `:manages_entity_types`.
    * `{:write_handler_no_targets, name}`;
    * `{:write_handler_update_not_target, name, type}` (G2: an `updates` key that is not one of the handler's `targets`);
    * `{:write_handler_read_not_reachable, name, type}` (REQ-829: a `reads` type neither managed by the
      handler's own module nor by a module in its `depends_on`).
    * `{:write_handler_target_not_managed, name, target}` - target absent from
      this manifest's own `:manages_entity_types`.
    * `{:write_handler_outside_module, name}` - the handler module is not
      strictly nested under the namespace of the registered entry module
      carrying this manifest (the entry module itself is refused) (also when no registered module carries the manifest).
    * `{:write_handler_function_not_exported, name}` - not loadable, or no
      exported arity-3 function.

  Rule 11 (REQ-518) runs after rule 10: the optional `:scope_declarations` key. Errors:
  `{:invalid_scope_declarations, value}` (not a map of managed-format names to
  `{:column, field}` or `:tenant_wide`), `{:scope_declaration_unmanaged_type, name}` (a key not
  in the same manifest's `:manages_entity_types`, unless the module id is on the test-only
  `:scope_declaration_unmanaged_modules` allowlist), `{:duplicate_scope_declaration, name}`
  (another known manifest declares the same type). Absent is valid.

  Rule 12 (REQ-542, decision 0056 D1) runs after rule 11: the optional `:document_org_resolver`
  key, a module implementing `Letflow.Documents.OrgResolver`. Errors:
  `{:invalid_document_org_resolver, value}` (not a loaded module exporting `unit_exists?/2` and
  `legal_entity_of/2`), `{:duplicate_document_org_resolver, other_id}` (another known manifest
  declares one too). Absent is valid.

  Rule 13 (REQ-574, decision 0071 D9 slice X1) runs after rule 12: the optional
  `:extension_points` key, a list of extension point declarations (string-keyed maps with
  `name`, `kind`, `site`, `input`, `returns`). The check order is: shape, then kind, then
  duplicate names; the first problem found is returned. Errors:
  `{:invalid_extension_points, value}` (not a list, or an element that is not a map with
  exactly those keys, a name outside `^[a-z][a-z0-9_]{0,63}$`, a `site` that is not
  `definition`/`node_id` (non-empty strings) plus `position` `"after"`, an `input` that is not a
  list of strings, or a `returns` that is not a string-to-string map),
  `{:unknown_extension_point_kind, kind}` (a string kind other than `"script_step"`),
  `{:duplicate_extension_point, name}` (the first repeated name). Absent and `[]` are valid and
  equal. Shape only: that `site.definition` names a definition of the module and the `returns`
  subset are not checked here.

  Rule 14 (REQ-651, decision 0077 D5) runs after rule 13: the optional `:import_functions` key, a
  list of `%{entity_type: name, function: atom}` maps. The first problem found is returned:
  `{:invalid_import_functions, value}` (not a list of maps with exactly those two keys, a binary
  name and an atom function), `{:import_function_type_not_managed, name}` (name not in the same
  manifest's `:manages_entity_types`), `{:duplicate_import_function, name}`,
  `{:import_function_not_exported, name}` (the entry module does not export the function with
  arity 3). Absent and `[]` are valid.

  Rules 15 to 17 (REQ-640, decision 0055 D1) run in this order. Rule 15: `:version` is a
  strict semver 2.0.0 string (no leading zeros, no `v` prefix), else `{:invalid_version, value}`.
  Rule 16: the optional `:min_upgradable_from` is strict semver and not higher than `:version`, else
  `{:invalid_min_upgradable_from, value}`; absent means `:version`. Rule 17: the optional
  `:migrations` is a list of `Letflow.Modules.Step` structs with a `:declarative`/`:code` kind, a
  boolean `lossy`, non-nil `up` and `down`, strict semver `from` and `to` with `to` higher than `from`
  and unique ids, else `{:invalid_migrations, value}` (the whole `:migrations` value). Absent and
  `[]` are valid. Shape only; none of these is part of the manifest hash.

  Rule 18 (REQ-684, decision 0073; the words "rule 12" in that decision and in the design note mean
  this rule, written before rules 12 to 17 existed) runs after rule 17: the optional
  `:ledger` key, a map of registration name to ledger registration, validated by
  `Letflow.Modules.LedgerRegistration.validate/3`. Errors are
  `{:invalid_ledger_registration, name, reason}` with one closed reason per check (see that module).
  Absent is valid. The manifest hash covers `:ledger` only when present. Rule 10 also gains
  `{:write_handler_ledger_missing, handler_name}`: a handler whose `posts_ledger` names no
  registration of the same manifest.

  Rule 19 (REQ-636, decision 0070 slice C) runs after rule 18: the optional
  `:reference_targets` key, a list of managed-format entity type names, each a member of the
  manifest's own `:manages_entity_types`, without duplicates. Error
  `{:invalid_reference_targets, value}` (the whole offered value). Absent is valid. The manifest
  hash covers the key only when present. A tenant-owned type's field may refer to a record of
  such a type (`Letflow.Entities.ReferenceCheck`, resolved by `reference_target/2`).

  Rule 22 (REQ-550, decision 0067 OP-1, slice I6) runs right after rule 7, the managed-types
  rule: the optional `:non_extensible_entity_types` key, the names of the module's own managed
  types that a tenant may not extend with `x_` fields. It is the opt-OUT of decision 0067 OP-1
  (owner choice C2 of 2 January 2027): a type on the list is closed, every other managed type of
  the module is open. Every name must match `^[a-z][a-z0-9_]{0,63}$`, be distinct, and be one of
  the same manifest's `:manages_entity_types` — a type the module does not manage cannot be closed
  by it. Error, first one returned: `{:invalid_non_extensible_entity_types, value}` (the whole
  offered value: not a list, a name outside the managed-name format, a repeated name, or a name
  the module does not manage). Absent and `[]` are valid and equal; absent means every managed type
  of the module is extensible. The manifest hash does not cover the key: closing a type changes no
  installed definition and needs no module version. Read at run time by `extensible?/2`.

  Rule 21 (T-4788) runs after rule 19 and before rule 23: the optional `:dictionary_fields` key, a list of
  `%{entity_type: name, field: name, dictionary: code}` maps that say which managed type's field holds a
  value of a reference dictionary (`Letflow.Dictionaries`). Errors, first one returned:
  `{:invalid_dictionary_fields, value}` (not a list, an element that is not a map with exactly those three
  binary keys, or an `entity_type` not in the manifest's `:manages_entity_types`) and
  `{:unknown_dictionary, code}` (the code is none of `Letflow.Dictionaries.names/0`). Absent and `[]` are
  valid; the manifest hash does not cover the key. Read by `Letflow.Dictionaries.usage/1`.

  Rule 23 (REQ-550, decision 0067 R0, slice I6) runs after rule 21 and before rule 20: a module
  may not name an `x_` field or validation key, because the `x_` namespace belongs to the tenant
  extension layer. The module's own pack holds the definitions it installs, so the pack is the
  source of the keys; a pack that cannot be read (no pack, or a path the build does not carry) is
  skipped, as `module_pack_ids/0` skips it. Error, first one returned:
  `{:module_uses_extension_key, entity_type, key}` (the type and the key the module named). The
  rule itself is `validate_extension_keys/1`, the reader `extension_keys/1`.

  Rule 20 (T-4630, `docs/bp/platform-side-menu.md` slice 1) runs after rule 23 and is the last
  rule: the optional `:menu` key, a
  list of `t:Letflow.Modules.Module.menu_record/0`. Absent and `[]` are valid. Errors, first one
  returned: `{:invalid_menu, value}` (not a list, or an element that is not a map with exactly
  `key`, `order`, `label`, `route`, `permission`), `{:invalid_menu_key, key}` (not
  `<manifest id>.<name>`), `{:invalid_menu_order, key}` (not a positive integer),
  `{:invalid_menu_route, key}` (not a string starting with `/`), `{:invalid_menu_label, key}` (not
  exactly `en`, `ru` and `kk`, each a non-blank string), `{:undeclared_menu_permission, permission}`
  (not in `permissions_of/1` of the manifest, not a core permission and not a permission of a
  module tied to it by `depends_on` in either direction), `{:duplicate_menu_key, key}` and
  `{:duplicate_menu_route, route}`. Slice 2 (T-4631) adds groups: an element without `route` and
  `permission` is a group and has exactly `key`, `order`, `label`; an item and a group may add
  `parent`. After the checks above: `{:unknown_menu_parent, key}` (the record's `parent` is not
  the key of a group of this manifest), `{:menu_parent_loop, key}` (the parents of the record come
  back to a group already passed) and `{:menu_too_deep, key}` (more than 3 levels: group,
  sub-group, item). The manifest hash does not cover the key: a menu record grants nothing.
  """
  @spec validate(Module.manifest(), [Module.manifest()]) :: :ok | {:error, validation_error()}
  def validate(manifest, known_manifests) do
    # Rule 10 needs the entry module (handler namespace, function_exported?/3);
    # a manifest no registered module carries has none and fails closed there.
    entry_module =
      Enum.find(entry_modules(), fn entry -> entry.manifest().id == Map.get(manifest, :id) end)

    with :ok <- validate_role_grants_known(manifest),
         :ok <- validate_granted_permissions_declared(manifest),
         :ok <- validate_no_core_permission_collision(manifest),
         :ok <- validate_depends_on_registered(manifest, known_manifests),
         :ok <- validate_unique_id(manifest, known_manifests),
         :ok <- validate_route_policy_permissions_declared(manifest),
         :ok <- validate_manages_entity_types(manifest),
         :ok <- validate_non_extensible_entity_types(manifest),
         :ok <- validate_widens_grants(manifest),
         :ok <- validate_grants_widening(manifest),
         :ok <- validate_permissions_not_declared_elsewhere(manifest, known_manifests),
         :ok <- validate_write_handlers(manifest, entry_module, known_manifests),
         :ok <- validate_scope_declarations(manifest, known_manifests),
         :ok <- validate_document_org_resolver(manifest, known_manifests),
         :ok <- validate_extension_points(manifest),
         :ok <- validate_import_functions(manifest, entry_module),
         :ok <- validate_version(manifest),
         :ok <- validate_min_upgradable_from(manifest),
         :ok <- validate_migrations(manifest),
         :ok <- validate_min_data_version(manifest),
         :ok <-
           LedgerRegistration.validate(
             with_declared_permissions(manifest),
             known_manifests,
             entry_module
           ),
         :ok <- validate_reference_targets(manifest),
         :ok <- validate_dictionary_fields(manifest),
         :ok <- validate_no_extension_keys(manifest) do
      validate_menu(manifest, known_manifests)
    end
  end

  # Rule 21 (T-4788): the optional `:dictionary_fields` list. Never raises on a malformed value.
  defp validate_dictionary_fields(manifest) do
    case Map.fetch(manifest, :dictionary_fields) do
      :error ->
        :ok

      {:ok, records} when is_list(records) ->
        managed = List.wrap(Map.get(manifest, :manages_entity_types, []))

        case Enum.find_value(records, &dictionary_field_error(&1, managed)) do
          nil -> :ok
          error -> {:error, error}
        end

      {:ok, other} ->
        {:error, {:invalid_dictionary_fields, other}}
    end
  end

  defp dictionary_field_error(
         %{entity_type: type, field: field, dictionary: code} = record,
         managed
       )
       when map_size(record) == 3 and is_binary(type) and is_binary(field) and field != "" and
              is_binary(code) do
    cond do
      type not in managed -> {:invalid_dictionary_fields, record}
      code not in Letflow.Dictionaries.names() -> {:unknown_dictionary, code}
      true -> nil
    end
  end

  defp dictionary_field_error(record, _managed), do: {:invalid_dictionary_fields, record}

  defp validate_menu(manifest, known_manifests) do
    case Map.fetch(manifest, :menu) do
      :error ->
        :ok

      {:ok, records} when is_list(records) ->
        check_menu_records(manifest, known_manifests, records)

      {:ok, value} ->
        {:error, {:invalid_menu, value}}
    end
  end

  defp check_menu_records(manifest, known_manifests, records) do
    allowed = menu_permissions(manifest, known_manifests)

    with nil <- Enum.find_value(records, &menu_record_error(manifest, allowed, records, &1)),
         nil <- duplicate_menu_error(records, :key, :duplicate_menu_key),
         items = Enum.filter(records, &Map.has_key?(&1, :route)),
         nil <- duplicate_menu_error(items, :route, :duplicate_menu_route) do
      check_menu_tree(records)
    end
  end

  # The permissions a menu record of `manifest` may name: its own, a core one, and those of a
  # module it is tied to by `depends_on` in either direction (T-4634: the Items page of
  # catalog_items is read with stock's `StockRead`, and stock depends on catalog_items).
  defp menu_permissions(manifest, known_manifests) do
    tied =
      for other <- known_manifests,
          other.id in Map.get(manifest, :depends_on, []) or
            manifest.id in Map.get(other, :depends_on, []),
          permission <- permissions_of(other),
          do: permission

    permissions_of(Map.put_new(manifest, :permissions, [])) ++
      Authorization.core_permissions() ++ tied
  end

  @menu_max_levels 3

  defp check_menu_tree(records) do
    parents =
      for record <- records,
          not Map.has_key?(record, :route),
          into: %{},
          do: {record.key, Map.get(record, :parent)}

    Enum.find_value(records, :ok, fn record ->
      case menu_level(Map.get(record, :parent), parents, []) do
        {:ok, level} when level <= @menu_max_levels -> nil
        {:ok, _level} -> {:error, {:menu_too_deep, record.key}}
        {:error, error} -> {:error, {error, record.key}}
      end
    end)
  end

  # The level of a record whose parent is `key`: 1 without a parent, one more per group above it.
  defp menu_level(nil, _parents, seen), do: {:ok, length(seen) + 1}

  defp menu_level(key, parents, seen) do
    cond do
      key in seen -> {:error, :menu_parent_loop}
      not Map.has_key?(parents, key) -> {:error, :unknown_menu_parent}
      true -> menu_level(Map.fetch!(parents, key), parents, [key | seen])
    end
  end

  defp menu_record_error(
         manifest,
         allowed,
         _records,
         %{key: key, order: order, label: label, route: route, permission: permission} = record
       )
       when map_size(record) == 5 or (map_size(record) == 6 and is_map_key(record, :parent)) do
    cond do
      error = menu_common_error(manifest, key, order) ->
        error

      not (is_binary(route) and String.starts_with?(route, "/")) ->
        {:error, {:invalid_menu_route, key}}

      not menu_label?(label) ->
        {:error, {:invalid_menu_label, key}}

      permission not in allowed ->
        {:error, {:undeclared_menu_permission, permission}}

      true ->
        nil
    end
  end

  defp menu_record_error(
         manifest,
         _allowed,
         _records,
         %{key: key, order: order, label: label} = group
       )
       when map_size(group) == 3 or (map_size(group) == 4 and is_map_key(group, :parent)) do
    cond do
      error = menu_common_error(manifest, key, order) -> error
      not menu_label?(label) -> {:error, {:invalid_menu_label, key}}
      true -> nil
    end
  end

  defp menu_record_error(_manifest, _allowed, records, _other),
    do: {:error, {:invalid_menu, records}}

  defp menu_common_error(manifest, key, order) do
    cond do
      not menu_key?(manifest, key) -> {:error, {:invalid_menu_key, key}}
      not (is_integer(order) and order > 0) -> {:error, {:invalid_menu_order, key}}
      true -> nil
    end
  end

  defp menu_key?(manifest, key) when is_binary(key) do
    case String.split(key, ".", parts: 2) do
      [id, name] -> id == manifest.id and Regex.match?(~r/\A[a-z][a-z0-9_]{0,63}\z/, name)
      _ -> false
    end
  end

  defp menu_key?(_manifest, _key), do: false

  defp menu_label?(%{"en" => en, "ru" => ru, "kk" => kk} = label) when map_size(label) == 3,
    do: Enum.all?([en, ru, kk], &(is_binary(&1) and String.trim(&1) != ""))

  defp menu_label?(_label), do: false

  defp duplicate_menu_error(records, field, error) do
    case first_duplicate(Enum.map(records, &Map.fetch!(&1, field))) do
      nil -> nil
      value -> {:error, {error, value}}
    end
  end

  @doc "Every currently-registered module's own `manifest/0` return value."
  @spec all_manifests() :: [Module.manifest()]
  def all_manifests, do: Enum.map(entry_modules(), & &1.manifest())

  @doc """
  The template names the modules' print builders supply for `form` (T-5364), of every compiled
  module: tenant-free, like the form layouts themselves.
  """
  @spec print_names(form :: String.t()) :: Module.print_names()
  def print_names(form) do
    Enum.reduce(entry_modules(), %{employee: [], document: [], older: []}, fn entry, acc ->
      with true <- Code.ensure_loaded?(entry) and function_exported?(entry, :print_names, 1),
           %{} = names <- entry.print_names(form) do
        Map.merge(acc, names, fn _key, a, b -> a ++ b end)
      else
        _ -> acc
      end
    end)
  end

  @doc """
  The setting keys the module writes itself, through its own audited setter
  (`Letflow.Modules.Module`'s optional `owned_setting_keys/0`). The generic module-settings
  route (`PUT /api/v1/tenant/modules/:module_id/settings`) refuses a change of those keys (omitted
  or echoed unchanged they keep their stored value), so the module's own setter is their only writer (owner rule 15 Dec 2026: one
  way to do a thing).

  A module that does not implement `owned_setting_keys/0` owns no setting key: the list is
  empty. An id no registered module carries owns none either. Reads the compiled modules; no
  I/O.
  """
  @spec owned_setting_keys(id :: String.t()) :: [String.t()]
  def owned_setting_keys(id) when is_binary(id) do
    case fetch(id) do
      {:ok, entry_module} ->
        if function_exported?(entry_module, :owned_setting_keys, 0),
          do: entry_module.owned_setting_keys(),
          else: []

      {:error, :not_found} ->
        []
    end
  end

  @doc """
  The org resolver of the document service (REQ-542, decision 0056 D1): the module named by the
  one compiled manifest that declares `:document_org_resolver`, else the fail-closed
  `Letflow.Documents.OrgResolver.Default`. Two declarations give `{:error, :ambiguous_org_resolver}`.
  Reads compiled manifests only: no tenant setting, pack content, request or install argument
  can change it.
  """
  @spec document_org_resolver() :: {:ok, module()} | {:error, :ambiguous_org_resolver}
  if @resolver_test_seam do
    def document_org_resolver do
      case Process.get(:letflow_document_org_resolver) do
        resolver when is_atom(resolver) and not is_nil(resolver) -> {:ok, resolver}
        _none -> document_org_resolver_in(all_manifests())
      end
    end
  else
    def document_org_resolver, do: document_org_resolver_in(all_manifests())
  end

  @doc "Pure form of `document_org_resolver/0` over a manifest list."
  @spec document_org_resolver_in([Module.manifest()]) ::
          {:ok, module()} | {:error, :ambiguous_org_resolver}
  def document_org_resolver_in(manifests) do
    case Enum.flat_map(manifests, &List.wrap(Map.get(&1, :document_org_resolver))) do
      [] -> {:ok, Letflow.Documents.OrgResolver.Default}
      [resolver] -> {:ok, resolver}
      _several -> {:error, :ambiguous_org_resolver}
    end
  end

  defp validate_role_grants_known(manifest) do
    roles = Authorization.roles()

    manifest.role_grants
    |> Map.keys()
    |> Enum.find(fn role -> role not in roles end)
    |> case do
      nil -> :ok
      bad_role -> {:error, {:unknown_role, bad_role}}
    end
  end

  defp validate_granted_permissions_declared(manifest) do
    manifest.role_grants
    |> Map.values()
    |> List.flatten()
    |> Enum.uniq()
    |> Enum.find(fn permission -> permission not in permissions_of(manifest) end)
    |> case do
      nil -> :ok
      bad_permission -> {:error, {:ungranted_permission_declared, bad_permission}}
    end
  end

  # REQ-401: compared against core's permissions alone (Authorization.core_permissions/0), or
  # every module would trivially collide with itself. T-4645: the access.json names included.
  defp validate_no_core_permission_collision(manifest),
    do: check_no_core_collision(permission_names(manifest))

  defp validate_depends_on_registered(manifest, known_manifests) do
    known_ids =
      known_manifests
      |> Enum.map(& &1.id)
      |> MapSet.new()
      |> MapSet.put(manifest.id)

    manifest.depends_on
    |> Enum.find(fn dep_id -> dep_id not in known_ids end)
    |> case do
      nil -> :ok
      bad_id -> {:error, {:unknown_dependency, bad_id}}
    end
  end

  defp validate_unique_id(manifest, known_manifests) do
    effective_set =
      if Enum.any?(known_manifests, &(&1.id == manifest.id)) do
        known_manifests
      else
        [manifest | known_manifests]
      end

    if Enum.count(effective_set, &(&1.id == manifest.id)) > 1 do
      {:error, {:duplicate_module_id, manifest.id}}
    else
      :ok
    end
  end

  defp validate_route_policy_permissions_declared(manifest) do
    manifest.route_policies
    |> Enum.find(fn {_method, _path_pattern, permission} ->
      permission not in permissions_of(manifest)
    end)
    |> case do
      nil ->
        :ok

      {_method, _path_pattern, bad_permission} ->
        {:error, {:undeclared_route_permission, bad_permission}}
    end
  end

  # Rule 19 (REQ-636): the optional `:reference_targets` list. Never raises on a non-list.
  defp validate_reference_targets(manifest) do
    case Map.fetch(manifest, :reference_targets) do
      :error ->
        :ok

      {:ok, names} when is_list(names) ->
        managed = Map.get(manifest, :manages_entity_types, [])

        if Enum.all?(names, &ManagedTypes.managed_name?/1) and
             length(Enum.uniq(names)) == length(names) and
             Enum.all?(names, &(&1 in List.wrap(managed))) do
          :ok
        else
          {:error, {:invalid_reference_targets, names}}
        end

      {:ok, other} ->
        {:error, {:invalid_reference_targets, other}}
    end
  end

  defp validate_manages_entity_types(manifest) do
    case Map.fetch(manifest, :manages_entity_types) do
      :error ->
        :ok

      {:ok, names} when is_list(names) ->
        if Enum.all?(names, &ManagedTypes.managed_name?/1) and
             length(Enum.uniq(names)) == length(names) do
          :ok
        else
          {:error, {:invalid_manages_entity_types, names}}
        end

      {:ok, other} ->
        {:error, {:invalid_manages_entity_types, other}}
    end
  end

  # Rule 22 (REQ-550, decision 0067 OP-1, slice I6): the optional `:non_extensible_entity_types`
  # list, the opt-OUT of decision 0067 OP-1. Absent means every managed type of the module is
  # extensible. Every name must be a managed name, distinct, and one the module manages: a type
  # the module does not manage cannot be closed by it.
  defp validate_non_extensible_entity_types(manifest) do
    case Map.fetch(manifest, :non_extensible_entity_types) do
      :error ->
        :ok

      {:ok, names} when is_list(names) ->
        managed = List.wrap(Map.get(manifest, :manages_entity_types, []))

        if Enum.all?(names, &ManagedTypes.managed_name?/1) and
             length(Enum.uniq(names)) == length(names) and
             Enum.all?(names, &(&1 in managed)) do
          :ok
        else
          {:error, {:invalid_non_extensible_entity_types, names}}
        end

      {:ok, other} ->
        {:error, {:invalid_non_extensible_entity_types, other}}
    end
  end

  # Rule 23 (REQ-550, decision 0067 R0, slice I6): a module may not use an `x_` field or
  # validation key; the prefix belongs to the tenant extension layer. The module's own pack holds
  # the definitions it installs, so the pack is the source of the keys. A pack that cannot be read
  # (no pack, or a path the build does not carry) is skipped, as `module_pack_ids/0` skips it.
  defp validate_no_extension_keys(manifest) do
    manifest
    |> pack_entity_definitions()
    |> validate_extension_keys()
  end

  defp pack_entity_definitions(manifest) do
    case Map.get(manifest, :pack) do
      nil ->
        []

      pack_path when is_binary(pack_path) ->
        full_path = Path.join(Application.app_dir(:letflow, "priv"), pack_path)

        with {:ok, contents} <- File.read(full_path),
             {:ok, %{"entity_definitions" => definitions}} when is_list(definitions) <-
               Jason.decode(contents) do
          definitions
        else
          _unreadable_or_without_definitions -> []
        end

      _other ->
        []
    end
  end

  # Rule 8 (GH #2586 / REQ-498, design gh2586-permission-matrix-golden.md section 7).
  defp validate_widens_grants(manifest) do
    case Map.fetch(manifest, :widens_grants) do
      :error ->
        :ok

      {:ok, entries} ->
        if is_list(entries) and Enum.all?(entries, &match?({_, _}, &1)) do
          validate_widens_grants_entries(entries)
        else
          {:error, {:invalid_widens_grants, entries}}
        end
    end
  end

  defp validate_widens_grants_entries(entries) do
    roles = Authorization.roles()

    cond do
      bad = Enum.find(entries, fn {role, _} -> role not in roles end) ->
        {:error, {:unknown_widens_grants_role, elem(bad, 0)}}

      bad = Enum.find(entries, fn {_, permission} -> not is_atom(permission) end) ->
        {:error, {:invalid_widens_grants_permission, elem(bad, 1)}}

      true ->
        :ok
    end
  end

  # T-2239 / D-161: the optional `:grants_widening` key, a list of signed exceptions to the refusal of a
  # role_grants widening of a baseline role (decision 0055 D7 amendment). Each entry is
  # `{role, permission, version, decision}`: a known role, a permission this manifest declares AND grants
  # to that role in `role_grants`, a version string and a decision id `D-<n>`. Anything else (and a
  # duplicate) is `{:invalid_grants_widening, value}` (the whole key value). Absent is valid. The matrix
  # check honours an entry only while its version equals the module's version, so a stale entry is inert.
  defp validate_grants_widening(manifest) do
    case Map.fetch(manifest, :grants_widening) do
      :error ->
        :ok

      {:ok, entries} ->
        if is_list(entries) and Enum.all?(entries, &grants_widening_entry?(manifest, &1)) and
             length(Enum.uniq(entries)) == length(entries) do
          :ok
        else
          {:error, {:invalid_grants_widening, entries}}
        end
    end
  end

  defp grants_widening_entry?(manifest, {role, permission, version, decision})
       when is_atom(role) and is_atom(permission) and is_binary(version) and is_binary(decision) do
    role in Authorization.roles() and
      permission in permissions_of(manifest) and
      permission in Map.get(Map.get(manifest, :role_grants, %{}), role, []) and
      Regex.match?(~r/\AD-[0-9]{1,5}\z/, decision)
  end

  defp grants_widening_entry?(_manifest, _other), do: false

  # Rule 9 (GH #2586 F4): raw per-manifest lists, never permissions/0 (Enum.uniq/1).
  defp validate_permissions_not_declared_elsewhere(manifest, known_manifests) do
    others = Enum.reject(known_manifests, &(&1.id == manifest.id))
    check_not_owned_elsewhere(permission_names(manifest), others)
  end

  # Rule 11 (REQ-518 / GH #2535, design req518-compiler-scope-filter.md 3.2, SEC ruling R-3).
  # The optional `:scope_declarations` key: `%{type_name => {:column, field} | :tenant_wide}`.
  # Every key is a managed-name-format name that the SAME manifest lists in
  # `:manages_entity_types` -- except for a module id on the test-only allowlist
  # `:scope_declaration_unmanaged_modules` (set in config/test.exs only). A type declared by
  # two manifests is a duplicate.
  defp validate_scope_declarations(manifest, known_manifests) do
    case Map.fetch(manifest, :scope_declarations) do
      :error ->
        :ok

      {:ok, decls} when is_map(decls) and not is_struct(decls) ->
        with :ok <- check_scope_declaration_entries(manifest, decls) do
          check_scope_declaration_duplicates(manifest, decls, known_manifests)
        end

      {:ok, other} ->
        {:error, {:invalid_scope_declarations, other}}
    end
  end

  defp check_scope_declaration_entries(manifest, decls) do
    managed = Map.get(manifest, :manages_entity_types, [])

    allowlisted? =
      Map.get(manifest, :id) in Application.get_env(
        :letflow,
        :scope_declaration_unmanaged_modules,
        []
      )

    Enum.find_value(decls, :ok, fn {name, decl} ->
      cond do
        not (ManagedTypes.managed_name?(name) and ScopeDeclaration.valid_declaration?(decl)) ->
          {:error, {:invalid_scope_declarations, decls}}

        not allowlisted? and name not in managed ->
          {:error, {:scope_declaration_unmanaged_type, name}}

        true ->
          nil
      end
    end)
  end

  # Rule 12 (REQ-542). The optional `:document_org_resolver` key: one loaded module with the two
  # `Letflow.Documents.OrgResolver` callbacks, declared by one manifest of the known set only.
  defp validate_document_org_resolver(manifest, known_manifests) do
    case Map.fetch(manifest, :document_org_resolver) do
      :error ->
        :ok

      {:ok, resolver} ->
        others = Enum.reject(known_manifests, &(&1.id == manifest.id))

        cond do
          not resolver_module?(resolver) ->
            {:error, {:invalid_document_org_resolver, resolver}}

          other = Enum.find(others, &Map.get(&1, :document_org_resolver)) ->
            {:error, {:duplicate_document_org_resolver, other.id}}

          true ->
            :ok
        end
    end
  end

  # Rule 13 (REQ-574). The optional `:extension_points` key: shape, then kind, then duplicates.
  @extension_point_keys ~w(input kind name returns site)
  @extension_point_kinds ["script_step"]
  @extension_point_positions ["after"]
  @extension_point_name ~r/\A[a-z][a-z0-9_]{0,63}\z/

  defp validate_extension_points(manifest) do
    case Map.fetch(manifest, :extension_points) do
      :error -> :ok
      {:ok, points} when is_list(points) -> check_extension_points(points)
      {:ok, other} -> {:error, {:invalid_extension_points, other}}
    end
  end

  defp check_extension_points(points) do
    cond do
      not Enum.all?(points, &extension_point_shape?/1) ->
        {:error, {:invalid_extension_points, points}}

      bad = Enum.find(points, &(&1["kind"] not in @extension_point_kinds)) ->
        {:error, {:unknown_extension_point_kind, bad["kind"]}}

      dup = first_duplicate(Enum.map(points, & &1["name"])) ->
        {:error, {:duplicate_extension_point, dup}}

      true ->
        :ok
    end
  end

  defp first_duplicate(names) do
    names
    |> Enum.reduce_while(MapSet.new(), fn name, seen ->
      if MapSet.member?(seen, name),
        do: {:halt, {:dup, name}},
        else: {:cont, MapSet.put(seen, name)}
    end)
    |> case do
      {:dup, name} -> name
      _none -> nil
    end
  end

  defp extension_point_shape?(%{} = point) do
    point |> Map.keys() |> Enum.sort() == @extension_point_keys and
      is_binary(point["name"]) and Regex.match?(@extension_point_name, point["name"]) and
      is_binary(point["kind"]) and extension_site_shape?(point["site"]) and
      is_list(point["input"]) and Enum.all?(point["input"], &is_binary/1) and
      is_map(point["returns"]) and
      Enum.all?(point["returns"], fn {k, v} -> is_binary(k) and is_binary(v) end)
  end

  defp extension_point_shape?(_other), do: false

  defp extension_site_shape?(%{} = site) do
    site |> Map.keys() |> Enum.sort() == ~w(definition node_id position) and
      non_empty_binary?(site["definition"]) and non_empty_binary?(site["node_id"]) and
      site["position"] in @extension_point_positions
  end

  defp extension_site_shape?(_other), do: false

  defp non_empty_binary?(v), do: is_binary(v) and v != ""

  defp resolver_module?(resolver) do
    is_atom(resolver) and not is_nil(resolver) and Code.ensure_loaded?(resolver) and
      function_exported?(resolver, :unit_exists?, 2) and
      function_exported?(resolver, :legal_entity_of, 2)
  end

  defp declares_scope_type?(manifest, name) do
    case Map.get(manifest, :scope_declarations, %{}) do
      decls when is_map(decls) -> Map.has_key?(decls, name)
      _not_a_map -> false
    end
  end

  defp check_scope_declaration_duplicates(manifest, decls, known_manifests) do
    others = Enum.reject(known_manifests, &(&1.id == manifest.id))

    Enum.find_value(Map.keys(decls), :ok, fn name ->
      if Enum.any?(others, &declares_scope_type?(&1, name)),
        do: {:error, {:duplicate_scope_declaration, name}}
    end)
  end

  # Rule 10 (GH #2590 / REQ-501 R1). Shared by validate/2 and the per-call
  # re-check in write_handler_in/3 (F-6); `entry_module` may be nil.
  defp validate_write_handlers(manifest, entry_module, known_manifests) do
    case Map.get(manifest, :write_handlers, []) do
      [] ->
        :ok

      handlers ->
        with :ok <- check_handler_shapes(handlers),
             :ok <- check_handler_names_unique(handlers),
             :ok <- check_handler_module_id(manifest),
             :ok <- check_handler_managed_types(manifest, handlers),
             :ok <- check_handler_ledger(manifest, handlers) do
          check_handler_targets_and_code(manifest, handlers, entry_module, known_manifests)
        end
    end
  end

  defp check_handler_shapes(handlers) do
    if is_list(handlers) and Enum.all?(handlers, &well_formed_handler?/1) do
      :ok
    else
      {:error, {:invalid_write_handlers, handlers}}
    end
  end

  defp well_formed_handler?(handler), do: WriteHandlerSpec.valid?(handler)

  defp check_handler_names_unique(handlers) do
    names = Enum.map(handlers, & &1.name)

    case Enum.find(names, fn name -> Enum.count(names, &(&1 == name)) > 1 end) do
      nil -> :ok
      name -> {:error, {:duplicate_write_handler, name}}
    end
  end

  defp check_handler_module_id(manifest) do
    id = Map.get(manifest, :id)

    if is_binary(id) and Regex.match?(@name_format, id) do
      :ok
    else
      {:error, {:invalid_module_id_for_handlers, id}}
    end
  end

  defp check_handler_managed_types(manifest, [first | _]) do
    case Map.get(manifest, :manages_entity_types) do
      [_ | _] -> :ok
      _ -> {:error, {:write_handler_without_managed_types, first.name}}
    end
  end

  # REQ-684: a posting handler names a registration of the same manifest's `:ledger` map.
  defp check_handler_ledger(manifest, handlers) do
    ledger = Map.get(manifest, :ledger)

    Enum.find_value(handlers, :ok, fn handler ->
      case handler.posts_ledger do
        nil ->
          nil

        name ->
          if is_map(ledger) and not is_struct(ledger) and Map.has_key?(ledger, name),
            do: nil,
            else: {:error, {:write_handler_ledger_missing, handler.name}}
      end
    end)
  end

  defp check_handler_targets_and_code(manifest, handlers, entry_module, known_manifests) do
    managed = Map.fetch!(manifest, :manages_entity_types)

    Enum.find_value(handlers, :ok, fn handler ->
      {module, fun} = handler.function

      cond do
        handler.targets == [] ->
          {:error, {:write_handler_no_targets, handler.name}}

        bad = Enum.find(handler.targets, &(&1 not in managed)) ->
          {:error, {:write_handler_target_not_managed, handler.name, bad}}

        bad = Enum.find(Map.keys(handler.updates), &(&1 not in handler.targets)) ->
          {:error, {:write_handler_update_not_target, handler.name, bad}}

        bad = Enum.find(handler.reads, &(&1 not in readable_types(manifest, known_manifests))) ->
          {:error, {:write_handler_read_not_reachable, handler.name, bad}}

        not in_module_namespace?(module, entry_module) ->
          {:error, {:write_handler_outside_module, handler.name}}

        not (Code.ensure_loaded?(module) and function_exported?(module, fun, 3)) ->
          {:error, {:write_handler_function_not_exported, handler.name}}

        true ->
          nil
      end
    end)
  end

  # REQ-829: the types a handler may read: the module's own and those of every module it depends on.
  defp readable_types(manifest, known_manifests) do
    own = Map.get(manifest, :manages_entity_types, [])
    deps = List.wrap(Map.get(manifest, :depends_on))
    known_manifests = if known_manifests == :compiled, do: all_manifests(), else: known_manifests

    dep_types =
      known_manifests
      |> Enum.filter(&(Map.get(&1, :id) in deps))
      |> Enum.flat_map(&Map.get(&1, :manages_entity_types, []))

    own ++ dep_types
  end

  # Rule 14 (REQ-651). Shared by validate/2 and the per-call re-check in resolve_import_function/3.
  defp validate_import_functions(manifest, entry_module) do
    case Map.get(manifest, :import_functions, []) do
      [] ->
        :ok

      specs ->
        with :ok <- check_import_shapes(specs),
             :ok <- check_import_managed(manifest, specs),
             :ok <- check_import_unique(specs) do
          check_import_exported(specs, entry_module)
        end
    end
  end

  defp check_import_shapes(specs) do
    if is_list(specs) and Enum.all?(specs, &well_formed_import?/1),
      do: :ok,
      else: {:error, {:invalid_import_functions, specs}}
  end

  defp well_formed_import?(%{entity_type: name, function: fun} = spec),
    do: map_size(spec) == 2 and is_binary(name) and is_atom(fun) and not is_nil(fun)

  defp well_formed_import?(_other), do: false

  defp check_import_managed(manifest, specs) do
    managed = Map.get(manifest, :manages_entity_types, [])

    case Enum.find(specs, &(&1.entity_type not in managed)) do
      nil -> :ok
      spec -> {:error, {:import_function_type_not_managed, spec.entity_type}}
    end
  end

  defp check_import_unique(specs) do
    names = Enum.map(specs, & &1.entity_type)

    case Enum.find(names, fn name -> Enum.count(names, &(&1 == name)) > 1 end) do
      nil -> :ok
      name -> {:error, {:duplicate_import_function, name}}
    end
  end

  defp check_import_exported(specs, entry_module) do
    Enum.find_value(specs, :ok, fn spec ->
      unless is_atom(entry_module) and not is_nil(entry_module) and
               Code.ensure_loaded?(entry_module) and
               function_exported?(entry_module, spec.function, 3),
             do: {:error, {:import_function_not_exported, spec.entity_type}}
    end)
  end

  defp in_module_namespace?(_module, nil), do: false

  defp in_module_namespace?(module, entry_module) do
    # strictly nested: the entry module itself is refused (it exports
    # on_install/3, which would pass the arity-3 check)
    String.starts_with?(Atom.to_string(module), Atom.to_string(entry_module) <> ".")
  end

  # Official semver.org 2.0.0 grammar. `\z`, not `$`, so a trailing newline is refused.
  @semver_re ~r/\A(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-((?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*)(?:\.(?:0|[1-9]\d*|\d*[a-zA-Z-][0-9a-zA-Z-]*))*))?(?:\+([0-9a-zA-Z-]+(?:\.[0-9a-zA-Z-]+)*))?\z/

  defp semver_valid?(value), do: is_binary(value) and Regex.match?(@semver_re, value)

  # Only called on strings that passed `semver_valid?/1`; build metadata does not take part (semver
  # precedence), so "1.0.0+a" equals "1.0.0".
  defp semver_compare(a, b), do: Version.compare(Version.parse!(a), Version.parse!(b))

  # Rule 15 (REQ-640).
  defp validate_version(manifest) do
    value = Map.get(manifest, :version)
    if semver_valid?(value), do: :ok, else: {:error, {:invalid_version, value}}
  end

  # Rule 16 (REQ-640). Runs after rule 15, so `:version` is valid here.
  defp validate_min_upgradable_from(manifest) do
    case Map.fetch(manifest, :min_upgradable_from) do
      :error ->
        :ok

      {:ok, min} ->
        if semver_valid?(min) and semver_compare(min, manifest.version) != :gt,
          do: :ok,
          else: {:error, {:invalid_min_upgradable_from, min}}
    end
  end

  # Rule 20 (decision 0055 D5). Optional; strict semver, not above `:version`, not below
  # `:min_upgradable_from` when that is declared. Runs after rules 15-16, so both are valid here.
  defp validate_min_data_version(manifest) do
    case Map.fetch(manifest, :min_data_version) do
      :error ->
        :ok

      {:ok, min} ->
        if semver_valid?(min) and semver_compare(min, manifest.version) != :gt and
             not below_min_upgradable_from?(min, manifest),
           do: :ok,
           else: {:error, {:invalid_min_data_version, min}}
    end
  end

  defp below_min_upgradable_from?(min, manifest) do
    case Map.fetch(manifest, :min_upgradable_from) do
      {:ok, floor} -> semver_compare(min, floor) == :lt
      :error -> false
    end
  end

  # Rule 17 (REQ-640). Never raises on an arbitrary term (INV-8).
  defp validate_migrations(manifest) do
    case Map.fetch(manifest, :migrations) do
      :error ->
        :ok

      {:ok, steps} ->
        if is_list(steps) and Enum.all?(steps, &well_formed_step?(&1, manifest)) and
             unique_step_ids?(steps),
           do: :ok,
           else: {:error, {:invalid_migrations, steps}}
    end
  end

  defp well_formed_step?(%Step{} = step, manifest) do
    step.kind in [:declarative, :code] and is_boolean(step.lossy) and not is_nil(step.up) and
      not is_nil(step.down) and semver_valid?(step.from) and semver_valid?(step.to) and
      semver_compare(step.to, step.from) == :gt and valid_spec?(step, manifest)
  end

  defp well_formed_step?(_other, _manifest), do: false

  # REQ-773: a declarative `up` that carries an `:op` is governed by the closed vocabulary
  # (`Letflow.Modules.StepSpec`); any other `up` stays an opaque value the apply refuses.
  defp valid_spec?(%Step{kind: :declarative} = step, manifest) do
    not StepSpec.spec?(step) or StepSpec.validate(step, manifest) == :ok
  end

  defp valid_spec?(_step, _manifest), do: true

  defp unique_step_ids?(steps) do
    ids = Enum.map(steps, & &1.id)
    length(Enum.uniq(ids)) == length(ids)
  end

  @doc """
  The ordered, contiguous migration steps that lead from version `from` to version `to` of
  `manifest` (REQ-640, decision 0055 D1). Pure: it reads only the manifest it is given.

  Returns `{:ok, steps}` (each step's `from` equals the previous step's `to`; manifest order does
  not matter), `{:ok, []}` when `from` equals `to` and lies within `[min_upgradable_from, version]`,
  and `{:error, {:no_upgrade_path, from, to}}` when `from` or `to` is not strict semver, `from` is
  below `:min_upgradable_from` (absent means `:version`), `to` is above `:version`, `from` is above
  `to`, or no contiguous chain exists. Versions compare by semver precedence (build metadata
  ignored). Among steps with the same `from` the search tries the highest `to` not above the target
  first and backtracks, so a contiguous chain is found whenever one exists; the result is
  deterministic. The search terminates because every step taken strictly raises the version.
  """
  @spec upgrade_path(Module.manifest(), String.t(), String.t()) ::
          {:ok, [Step.t()]} | {:error, {:no_upgrade_path, term(), term()}}
  def upgrade_path(manifest, from, to) do
    no_path = {:error, {:no_upgrade_path, from, to}}
    version = Map.get(manifest, :version)

    if semver_valid?(from) and semver_valid?(to) and semver_valid?(version) do
      min = Map.get(manifest, :min_upgradable_from, version)

      cond do
        not semver_valid?(min) -> no_path
        semver_compare(from, min) == :lt -> no_path
        semver_compare(to, version) == :gt -> no_path
        semver_compare(from, to) == :gt -> no_path
        semver_compare(from, to) == :eq -> {:ok, []}
        true -> walk_or_stepless(usable_steps(manifest), from, to, no_path)
      end
    else
      no_path
    end
  end

  # REQ-770: a manifest with no usable migration steps that declares a window
  # (`min_upgradable_from`) states "every version in [min, version] upgrades without steps".
  # Without a declared window `min == version`, so this clause is never reached for from < to.
  defp walk_or_stepless([], _from, _to, _no_path), do: {:ok, []}
  defp walk_or_stepless(steps, from, to, no_path), do: walk_steps(steps, from, to) || no_path

  defp usable_steps(manifest) do
    case Map.get(manifest, :migrations, []) do
      steps when is_list(steps) ->
        Enum.filter(steps, fn
          %Step{from: f, to: t} ->
            semver_valid?(f) and semver_valid?(t) and semver_compare(t, f) == :gt

          _other ->
            false
        end)

      _other ->
        []
    end
  end

  # Depth-first, highest `to` first, backtracking. Returns {:ok, steps} or nil.
  defp walk_steps(steps, current, target) do
    candidates =
      steps
      |> Enum.filter(fn s ->
        semver_compare(s.from, current) == :eq and semver_compare(s.to, target) != :gt
      end)
      |> Enum.sort_by(&Version.parse!(&1.to), {:desc, Version})

    Enum.find_value(candidates, fn step ->
      if semver_compare(step.to, target) == :eq do
        {:ok, [step]}
      else
        case walk_steps(steps, step.to, target) do
          {:ok, rest} -> {:ok, [step | rest]}
          nil -> nil
        end
      end
    end)
  end
end
