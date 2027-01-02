defmodule Letflow.Modules.Installs do
  @moduledoc """
  Per-tenant module install/list context (REQ-402, design
  `lib/letflow/design/req402-tenant-modules-install-context.md` §3;
  `docs/migration/decisions/0039-platform-module-solution-layering.md` D5).

  ## File placement (D3)

  `lib/letflow/modules/installs.ex`, one level, no subdirectory — core
  mechanism file, named explicitly in decision 0039 D3.

  ## Tenant scoping (INV-1)

  The tenant is identified ONLY by `opts[:prefix]` — no function here
  accepts a tenant id or schema name as a separate argument
  (`docs/agents/instructions/security-invariants.md` INV-1; AC7's literal
  grep contract: `git grep -nE "def (install|list_installed)\\(" lib/letflow/modules/installs.ex`
  must show no parameter named `tenant_id` or `schema`).

  ## Scope

  `install/3` rejects an unknown module id, a module already installed, and
  a module whose `depends_on` is not fully satisfied; if the manifest names
  a `pack`, installs it through the EXISTING
  `Letflow.Definitions.SolutionPack.install/3` (no second pack installer);
  inserts the `tenant_modules` row; then calls the module's `on_install/3`
  if exported, else its `on_install/2` if exported (never both; decision 0052 D3).

  ## Rationale (decision 0052 D3, GH 2531)

  `opts[:rationale]` is REQUIRED for every install: a non-blank string, the
  installer's own justification, passed VERBATIM to `on_install/3` as
  `ctx.rationale` and from there to `activate_definition/4`'s append-only
  activation trail. Missing, non-string or blank returns
  `{:error, :rationale_required}` before anything is written. The HTTP layer
  never synthesises one; internal non-HTTP callers pass a fixed, reviewed
  constant naming the cause. All of this happens in ONE `Repo.transaction/1` — any step
  failing rolls back every write, including the pack install (design §3.4).

  ## Managed entity types (REQ-496, decision 0050 D7)

  The pack is installed with the module's `Letflow.Entities.ManagedTypes.Owner`,
  built from its compiled manifest by `ManagedTypes.module_owner/1` -- this is the
  ONLY caller of that function and of `SolutionPack.install/4` with an `Owner`.
  Every name the manifest lists in `manages_entity_types` must be among the entity
  definitions the pack inserted, else `{:error, {:pack_install_failed,
  {:managed_type_not_in_pack, name}}}` and everything rolls back.

  ## Ownership stamp (GH #2590 / REQ-501 R2, decision 0054 D6)

  The same `Owner` (`version`, `manifest_hash` filled by `module_owner/1`) makes
  `SolutionPack.install/4` create the pack's PROCESS definitions through
  `Letflow.Definitions.create_owned/3`: each version row is stamped in its INSERT with the
  module id, version, manifest hash and the hash of its graph. This is the ONLY path that
  stamps a row. `tenant_modules.manifest_hash` records the same manifest hash. A module
  installed before R2 has no installed hash (NULL, OQ-R7: no backfill); it is reinstalled or
  upgraded, not reconstructed. Nothing consumes the stamp yet (activation checks are R3).

  ## Ledger storage (REQ-711, decision 0073 A6)

  When the compiled manifest has the `:ledger` key, `install/3` and `reactivate/3` create the
  partitions of every ledger id it declares through `Letflow.Ledger.Storage.ensure/2`, in the same
  transaction (install: after the `tenant_modules` row and before `on_install`; reactivate: after the
  status change and before the audit entry). It is never done inside a posting. A refusal makes
  install return `{:error, :module_install_ddl_failed}` and reactivate return
  `{:error, {:ledger_contract, reason}}`, with everything rolled back. Uninstall drops no table or partition.

  OUT OF SCOPE (0039 D5, REQ-402's own BUILDS): installing several modules
  in dependency order in one request (solution install, REQ-415); settings
  writes to an already-installed module (REQ-414); purging an uninstalled module's data.

  ## Status (decision 0066, REQ-578)

  A `tenant_modules` row is `:active` or `:uninstalled`. `uninstall/3` and `reactivate/3` flip
  that status (the row, its settings, version and manifest hash stay), each in one transaction with
  the transition's own audit entry and with ONE ROW OF THE UPGRADE JOURNAL: `kind: :uninstall` for the
  uninstall and `kind: :reactivate` for the reactivation (decision 0066 D7, REQ-640's journal), each
  with the actor and the rationale; a failed journal write rolls the transition back like a failed
  audit write. `uninstall/3` also deletes the tenant's process BINDING rows of
  the module's own pack keys (T-4877, design `docs/bp/tenant-process-binding.md` section 5), one
  `process_binding_changed` audit entry per deleted row; the copies, the stamped definitions and
  every other module's bindings stay, and `reactivate/3` does not restore the bindings. `list_installed/1`, `installed?/2`, `installed_manifest_hash/2`,
  `put_settings/3` and the dependency check of `install/3` see an uninstalled row as not installed;
  `install/3` of it stays `{:error, :already_installed}` (reactivate, not reinstall).
  `list_all/1` reads rows of any status (scope declarations keep their pre-uninstall filters, D3).

  ## Open work (REQ-627, decision 0066 D8 slice 2)

  `uninstall/3` refuses with `{:open_work_exists, %{open_instances: n, open_tasks: m}}` while an `:active`
  instance projection or a `:pending` task of an `:active` instance belongs to a definition whose
  `owner_module` is this module (the stamp decides, not the name). The counts are plain reads taken after
  the row is locked FOR UPDATE; a start of a stamped definition share-locks the same row (see
  `Letflow.Modules.StartGate`), so start and uninstall serialize on it. Both take the `tenant_modules` lock
  before the audit chain (decision 0061 class 6), so no order is added. No data row is deleted except the binding rows named above.

  The HTTP routes for both transitions are gated by `uninstall_enabled?/0` (default off); the two
  functions themselves do not read the flag.
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Ecto.Multi
  alias Letflow.Audit
  alias Letflow.Definitions.SolutionPack
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.EventStore.Registry.JsonSchema
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.EnsureSeeds
  alias Letflow.Modules.InstallContext
  alias Letflow.Modules.TenantModule
  alias Letflow.Modules.TenantModuleUpgrade
  alias Letflow.Repo

  @type opts :: [prefix: String.t(), rationale: String.t()]

  @type install_error ::
          {:error, :unknown_module}
          | {:error, :rationale_required}
          | {:error, :already_installed}
          | {:error, {:dependency_not_installed, module_id :: String.t()}}
          | {:error,
             {:pack_install_failed,
              SolutionPack.install_error() | {:managed_type_not_in_pack, String.t()}}}
          | {:error, {:on_install_failed, term()}}
          | {:error, :module_install_ddl_failed}
          | {:error, Ecto.Changeset.t()}

  @doc """
  Every module currently installed in the tenant identified by
  `opts[:prefix]`, ordered by `installed_at` ascending. Raises if `:prefix`
  is missing from `opts` — a tenant-scoped call with no prefix is a
  programmer error, not a runtime `{:error, ...}` case.
  """
  @spec list_installed(opts()) :: [TenantModule.t()]
  def list_installed(opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    Repo.all(
      from(m in TenantModule, where: m.status == :active, order_by: [asc: m.installed_at]),
      prefix: prefix
    )
  end

  @doc """
  Every `tenant_modules` row of the tenant, whatever its status, ordered by `installed_at`.
  Only for readers that must keep their pre-uninstall behaviour for an uninstalled module
  (decision 0066 D3: scope declarations). Raises without `:prefix`, like `list_installed/1`.
  """
  @spec list_all(opts()) :: [TenantModule.t()]
  def list_all(opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    Repo.all(from(m in TenantModule, order_by: [asc: m.installed_at]), prefix: prefix)
  end

  @doc """
  The `:modules_uninstall_enabled` flag of `:letflow` (REQ-578), default false. Off, the uninstall
  and reactivate routes answer like an unknown route and `uninstall/3` is not reached from HTTP.
  """
  @spec uninstall_enabled?() :: boolean()
  def uninstall_enabled?,
    do: Application.get_env(:letflow, :modules_uninstall_enabled, false) == true

  @type transition_error ::
          {:error, :rationale_required}
          | {:error, :not_installed}
          | {:error, :upgrade_required}
          | {:error, {:dependents_installed, [String.t()]}}
          | {:error,
             {:open_work_exists,
              %{open_instances: non_neg_integer(), open_tasks: non_neg_integer()}}}
          | {:error, {:dependency_not_installed, module_id :: String.t()}}
          | {:error, {:ledger_contract, atom()}}

  @doc """
  Soft-uninstalls `module_id` (decision 0066 D2): the row stays, its status becomes
  `:uninstalled`. `{:error, :not_installed}` when there is no active row;
  `{:error, {:dependents_installed, ids}}` (sorted) when an active module depends on it.
  `{:error, {:open_work_exists, %{open_instances: n, open_tasks: m}}}` when an active instance or a pending
  task of a definition stamped with this module exists (REQ-627).
  Needs a non-blank `opts[:rationale]`. Writes exactly one audit entry in the same transaction.
  """
  @spec uninstall(String.t(), Ecto.UUID.t(), opts()) ::
          {:ok, TenantModule.t()} | transition_error()
  def uninstall(module_id, actor_id, opts) do
    transition(
      module_id,
      actor_id,
      opts,
      :active,
      :uninstalled,
      :uninstall,
      &check_uninstallable/2,
      "module.uninstall"
    )
  end

  @doc """
  Reactivates an uninstalled `module_id`. `{:error, :not_installed}` when there is no
  uninstalled row; `{:error, {:dependency_not_installed, dep}}` when a dependency is not active;
  `{:error, :upgrade_required}` when the row's manifest hash is missing or differs from the
  compiled one (or the module is gone from the catalog). Needs a non-blank `opts[:rationale]`.
  Writes exactly one audit entry in the same transaction.
  """
  @spec reactivate(String.t(), Ecto.UUID.t(), opts()) ::
          {:ok, TenantModule.t()} | transition_error()
  def reactivate(module_id, actor_id, opts) do
    transition(
      module_id,
      actor_id,
      opts,
      :uninstalled,
      :active,
      :reactivate,
      &check_reactivatable/2,
      "module.reactivate"
    )
  end

  # The audit step is not rescued: a database failure raises out of `Repo.transaction/1`, which
  # has rolled back the status change (REQ-578 criterion 9).
  defp transition(module_id, actor_id, opts, from, to, kind, check_fun, action) do
    prefix = Keyword.fetch!(opts, :prefix)

    with {:ok, rationale} <- fetch_rationale(opts) do
      Multi.new()
      |> Multi.run(:row, fn repo, _changes -> lock_row(repo, module_id, from, prefix) end)
      |> Multi.run(:check, fn _repo, %{row: row} -> check_fun.(row, prefix) end)
      |> Multi.update(:status, fn %{row: row} -> TenantModule.status_changeset(row, to) end,
        prefix: prefix
      )
      |> maybe_ledger_storage_step(module_id, prefix, to)
      |> maybe_unbind_step(module_id, actor_id, prefix, to)
      |> Multi.run(:journal, fn repo, %{row: row} ->
        write_journal_row(repo, module_id, actor_id, rationale, kind, from, to, row, prefix)
      end)
      |> Multi.run(:audit, fn repo, %{row: row} ->
        Audit.insert_entry(
          repo,
          %{
            actor_id: actor_id,
            action: action,
            resource_type: "tenant_module",
            resource_id: row.id,
            before_state: %{"module_id" => module_id, "status" => Atom.to_string(from)},
            after_state: %{
              "module_id" => module_id,
              "status" => Atom.to_string(to),
              "rationale" => rationale
            }
          },
          prefix
        )
      end)
      |> Repo.transaction()
      |> case do
        {:ok, %{status: tenant_module}} -> {:ok, tenant_module}
        {:error, _step, reason, _changes} -> {:error, reason}
      end
    end
  end

  # Decision 0066 D7: the journal row of the transition, in the same transaction as the status
  # change and the audit entry (one row per uninstall, one per reactivate). The version does not
  # change, so `from_version` and `to_version` are the stored one; the transition itself is in
  # `touches`. The journal write is not rescued either: a failure rolls the whole transition back.
  defp write_journal_row(repo, module_id, actor_id, rationale, kind, from, to, row, prefix) do
    now = DateTime.utc_now()

    %TenantModuleUpgrade{}
    |> TenantModuleUpgrade.changeset(%{
      module_id: module_id,
      from_version: row.version,
      to_version: row.version,
      kind: kind,
      state: :done,
      actor_id: actor_id,
      rationale: rationale,
      started_at: now,
      finished_at: now,
      touches: %{"status_from" => Atom.to_string(from), "status_to" => Atom.to_string(to)}
    })
    |> repo.insert(prefix: prefix)
  end

  # REQ-711: reactivation (never uninstall) makes sure the module's ledger partitions exist; they
  # normally do, and `ensure/2` is then a catalog read without DDL.
  defp maybe_ledger_storage_step(multi, module_id, prefix, :active) do
    Multi.run(multi, :ledger_storage, fn _repo, _changes ->
      with {:ok, entry_module} <- Catalog.fetch(module_id),
           :ok <- ensure_ledger_storage(entry_module, prefix) do
        {:ok, :done}
      else
        {:error, :not_found} -> {:error, :upgrade_required}
        {:error, {:ledger_contract, _}} = error -> error
      end
    end)
  end

  defp maybe_ledger_storage_step(multi, _module_id, _prefix, _to), do: multi

  # T-4877 (process binding B7, design `docs/bp/tenant-process-binding.md` section 5, function 12):
  # uninstalling a module deletes the bindings of ITS process keys (the pack's `definitions`), and
  # nothing else: the copies stay ordinary definitions, other modules' bindings stay. Reactivation
  # does not restore them.
  defp maybe_unbind_step(multi, module_id, actor_id, prefix, :uninstalled) do
    Multi.run(multi, :unbind, fn repo, _changes ->
      {:ok, unbind_module_keys(repo, module_id, actor_id, prefix)}
    end)
  end

  defp maybe_unbind_step(multi, _module_id, _actor_id, _prefix, _to), do: multi

  defp unbind_module_keys(repo, module_id, actor_id, prefix),
    do:
      Letflow.Definitions.Bindings.remove_keys(
        repo,
        prefix,
        module_process_keys(module_id),
        actor_id
      )

  defp module_process_keys(module_id) do
    with {:ok, entry_module} <- Catalog.fetch(module_id),
         pack_path when is_binary(pack_path) <- Map.get(entry_module.manifest(), :pack),
         {:ok, %{} = document} <- read_pack_document(pack_path) do
      for %{"process_key" => key} <- List.wrap(document["definitions"]), is_binary(key), do: key
    else
      _no_pack -> []
    end
  end

  # The ledger ids come only from the compiled manifest (Catalog rule 18 validated them), the prefix
  # only from `opts[:prefix]`. A manifest without the `:ledger` key runs no statement. Ids are unique
  # and sorted byte-wise, so two installs create them in the same order. Never called from a posting.
  defp ensure_ledger_storage(entry_module, prefix) do
    entry_module.manifest()
    |> Map.get(:ledger, %{})
    |> Map.values()
    |> Enum.flat_map(fn %{ledger_ids: {:fixed, ids}} -> ids end)
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.reduce_while(:ok, fn ledger_id, :ok ->
      case Letflow.Ledger.Storage.ensure(prefix, ledger_id) do
        :ok -> {:cont, :ok}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  defp install_ledger_storage(module_id, entry_module, prefix) do
    case ensure_ledger_storage(entry_module, prefix) do
      :ok ->
        :ok

      {:error, {:ledger_contract, reason}} ->
        Logger.error(
          "module install failed: ledger storage refused " <>
            "(trace_id=#{Logger.metadata()[:trace_id]} module_id=#{module_id} reason=#{reason})"
        )

        {:error, :module_install_ddl_failed}
    end
  end

  defp lock_row(repo, module_id, status, prefix) do
    query =
      from(m in TenantModule,
        where: m.module_id == ^module_id and m.status == ^status,
        lock: "FOR UPDATE"
      )

    case repo.one(query, prefix: prefix) do
      nil -> {:error, :not_installed}
      %TenantModule{} = row -> {:ok, row}
    end
  end

  defp check_uninstallable(row, prefix) do
    with {:ok, _} <- check_no_dependents(row, prefix), do: check_no_open_work(row, prefix)
  end

  # REQ-627: open work is decided by the ownership stamp (`process_definitions.owner_module`), never
  # by a definition name. Plain count reads after the `:row` step holds the module row FOR UPDATE; each
  # is its own READ COMMITTED statement, so a start that held the share lock and committed while this
  # transaction waited is visible. They take no row lock (decision 0061: no `P_x` lock from here).
  defp check_no_open_work(%TenantModule{module_id: module_id}, prefix) do
    instances =
      from(p in InstanceProjection,
        join: d in ProcessDefinition,
        on: d.id == p.definition_id,
        where: p.status == :active and d.owner_module == ^module_id,
        select: count(p.instance_id)
      )
      |> Repo.one(prefix: prefix)

    tasks =
      from(t in Task,
        join: p in InstanceProjection,
        on: p.instance_id == t.instance_id,
        join: d in ProcessDefinition,
        on: d.id == p.definition_id,
        where: t.status == :pending and p.status == :active and d.owner_module == ^module_id,
        select: count(t.id)
      )
      |> Repo.one(prefix: prefix)

    if instances + tasks > 0,
      do: {:error, {:open_work_exists, %{open_instances: instances, open_tasks: tasks}}},
      else: {:ok, :no_open_work}
  end

  # An active row whose module left the catalog contributes nothing: its depends_on is unknown.
  defp check_no_dependents(%TenantModule{module_id: module_id}, prefix) do
    dependents =
      from(m in TenantModule, where: m.status == :active and m.module_id != ^module_id)
      |> Repo.all(prefix: prefix)
      |> Enum.filter(fn %TenantModule{module_id: other} ->
        case Catalog.fetch(other) do
          {:ok, entry} -> module_id in entry.manifest().depends_on
          {:error, :not_found} -> false
        end
      end)
      |> Enum.map(& &1.module_id)
      |> Enum.sort()

    case dependents do
      [] -> {:ok, :no_dependents}
      ids -> {:error, {:dependents_installed, ids}}
    end
  end

  defp check_reactivatable(%TenantModule{module_id: module_id, manifest_hash: hash}, prefix) do
    case Catalog.fetch(module_id) do
      {:error, :not_found} ->
        {:error, :upgrade_required}

      {:ok, entry_module} ->
        with :ok <- check_dependencies_installed(entry_module, prefix),
             {:ok, compiled} when is_binary(hash) and compiled == hash <-
               Catalog.manifest_hash(module_id) do
          {:ok, :reactivatable}
        else
          {:error, {:dependency_not_installed, _dep}} = error -> error
          _hash_differs -> {:error, :upgrade_required}
        end
    end
  end

  @doc """
  Installs `module_id` into the tenant identified by `opts[:prefix]`, as
  `actor_id`. See moduledoc and design §3.3/§3.4 for the full transaction
  structure and rollback semantics.
  """
  @spec install(module_id :: String.t(), actor_id :: Ecto.UUID.t(), opts()) ::
          {:ok, TenantModule.t()} | install_error()
  def install(module_id, actor_id, opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    with {:ok, rationale} <- fetch_rationale(opts),
         {:ok, entry_module} <- fetch_installable_module(module_id) do
      owner = ManagedTypes.module_owner(entry_module)

      install_transaction(module_id, fn ->
        with :ok <- check_not_already_installed(module_id, prefix),
             :ok <- check_dependencies_installed(entry_module, prefix),
             {:ok, pack_entity_definition_ids} <-
               maybe_install_pack(entry_module, actor_id, opts, owner),
             :ok <- check_managed_types_in_pack(owner, pack_entity_definition_ids),
             {:ok, tenant_module} <- insert_tenant_module(entry_module, owner, prefix),
             :ok <- install_ledger_storage(module_id, entry_module, prefix),
             ctx = %InstallContext{
               actor_id: actor_id,
               rationale: rationale,
               tenant_prefix: prefix,
               pack_entity_definition_ids: pack_entity_definition_ids
             },
             :ok <- maybe_run_on_install(entry_module, prefix, tenant_module.settings, ctx) do
          tenant_module
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  # GH #2540: a database error raised by DDL (column promotion, entity table creation)
  # inside the install transaction, or reported by the promotion as `{:ddl_failed, _}`,
  # becomes the typed `:module_install_ddl_failed`. The transaction has already rolled back
  # every write. Logged once here, with the trace id from the Logger metadata, the module id
  # and the SQLSTATE only: never the exception message (it can carry SQL, schema and
  # table names) and never record values (INV-8).
  defp install_transaction(module_id, fun) do
    case Repo.transaction(fun) do
      {:error, {:on_install_failed, {:promotion_failed, _type, _attribute, {:ddl_failed, error}}}} ->
        ddl_failed(module_id, error)

      result ->
        result
    end
  rescue
    error in Postgrex.Error -> ddl_failed(module_id, error)
  end

  defp ddl_failed(module_id, error) do
    Logger.error(
      "module install failed: database error during DDL " <>
        "(trace_id=#{Logger.metadata()[:trace_id]} module_id=#{module_id} sqlstate=#{sqlstate(error)})"
    )

    {:error, :module_install_ddl_failed}
  end

  defp sqlstate(%Postgrex.Error{postgres: %{code: code}}), do: code
  defp sqlstate(_other), do: :unknown

  @doc """
  Whether `module_id` is installed for the tenant identified by
  `opts[:prefix]` (REQ-404, design
  `lib/letflow/design/req404-module-router-mount.md` §2) -- backs
  `Letflow.Routers.Modules`' D5 install gate. Raises if `:prefix` is
  missing from `opts`, the same "programmer error, not a runtime
  `{:error, ...}` case" convention `list_installed/1` already uses.

  A single indexed-lookup `Repo.exists?/2` query, the same shape
  `install/3`'s own internal dependency check already uses (see
  `module_installed?/2` below) -- not `list_installed/1` + membership check,
  which would load every installed row just to answer a boolean.
  """
  @spec installed?(module_id :: String.t(), opts()) :: boolean()
  def installed?(module_id, opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    module_installed?(module_id, prefix)
  end

  @doc """
  The deploy-skew gate's single query (decision 0055 D5): the stored data version of `module_id`
  when it is active for the tenant at `opts[:prefix]`, else `:not_installed`. ONE round trip, the
  same indexed lookup as `installed?/2`, so the mount's INV-5 timing parity holds. Raises on a
  missing `:prefix` like `installed?/2`.
  """
  @spec gate_state(module_id :: String.t(), opts()) ::
          :not_installed | {:installed, version :: String.t() | nil}
  def gate_state(module_id, opts) do
    {state, _settings} = gate_row(module_id, opts)
    state
  end

  @doc """
  `gate_state/2` with the settings of the same active row (`nil` when not installed), in the same
  single query, so that a later step of the request (the role overlay, T-4613) need not read the
  row again.
  """
  @spec gate_row(module_id :: String.t(), opts()) ::
          {:not_installed | {:installed, version :: String.t() | nil}, settings :: map() | nil}
  def gate_row(module_id, opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    query =
      from(m in TenantModule,
        where: m.module_id == ^module_id and m.status == :active,
        select: {m.version, m.settings},
        limit: 1
      )

    case Repo.all(query, prefix: prefix) do
      [] -> {:not_installed, nil}
      [{version, settings} | _] -> {{:installed, version}, settings}
    end
  end

  @doc """
  Pure verdict of the deploy-skew gate for a manifest and a stored data version (decision 0055 D5).
  `:ahead` when the stored version is above the build's `:version` (every module); `:too_old` when the
  manifest declares `:min_data_version` and the stored version is below it (or unparsable, fail
  closed); else `:ok`. An unparsable stored version with no declared minimum is served. Never raises.
  """
  @spec version_verdict(manifest :: map(), stored :: term()) :: :ok | :too_old | :ahead
  def version_verdict(manifest, stored) when is_map(manifest) do
    stored_v = parse_version(stored)
    build_v = parse_version(Map.get(manifest, :version))
    min_v = parse_version(Map.get(manifest, :min_data_version))
    min_declared? = Map.has_key?(manifest, :min_data_version)

    cond do
      stored_v != nil and build_v != nil and Version.compare(stored_v, build_v) == :gt -> :ahead
      not min_declared? -> :ok
      stored_v == nil or min_v == nil -> :too_old
      Version.compare(stored_v, min_v) == :lt -> :too_old
      true -> :ok
    end
  end

  defp parse_version(value) when is_binary(value) do
    case Version.parse(value) do
      {:ok, v} -> v
      :error -> nil
    end
  end

  defp parse_version(_), do: nil

  @doc """
  Creates the pack's entity definition `name` (inactive, stamped with the module's `managed_by`)
  in a tenant that has `module_id` installed but lacks it (REQ-582; used by
  `Letflow.Entities.ManagedTypes.AssignmentDefinition`). Writes no `tenant_modules` or
  `solution_pack_installs` row and never activates. `name` must be one of the manifest's
  `manages_entity_types`. Schema source: `opts[:prefix]` only (INV-1). The caller owns the
  surrounding transaction (this opens a nested one, which joins it).
  """
  @spec ensure_pack_entity_definition(
          module_id :: String.t(),
          name :: String.t(),
          actor_id :: Ecto.UUID.t(),
          opts()
        ) :: {:ok, Letflow.Entities.EntityDefinition.t()} | {:error, term()}
  def ensure_pack_entity_definition(module_id, name, actor_id, opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    with {:ok, entry_module} <- fetch_module(module_id),
         true <- module_installed?(module_id, prefix) or {:error, :module_not_installed},
         manifest = entry_module.manifest(),
         true <- name in manifest.manages_entity_types or {:error, :not_a_managed_type},
         pack_path when is_binary(pack_path) <- manifest.pack || {:error, :not_a_managed_type},
         {:ok, document} <- read_pack_document(pack_path),
         owner = ManagedTypes.module_owner(entry_module),
         {:ok, [created]} <-
           SolutionPack.install_entity_definitions(document, [name], actor_id, opts, owner) do
      {:ok, created}
    else
      {:error, _reason} = error -> error
    end
  end

  @doc """
  Creates the next (inactive) version of the pack's entity definition `name` from `definition_json`,
  a string-keyed map the caller derived from the tenant's own ACTIVE definition (REQ-594: the exam
  analytics release step; a tenant's stripped foreign keys and extra fields must survive, so the
  pack file is not the source). `owner_kind` is `:module` (stamped with the module's `managed_by`)
  or `:tenant` (an unstamped tenant type). Never activates. Nil-valued keys are dropped first: the
  stored JSON holds `search_strategy: null` and the like, which the pack parser would refuse or keep.
  This is the only other caller of `ManagedTypes.module_owner/1` besides `install/3`. Schema source:
  `opts[:prefix]` only (INV-1); the caller owns the surrounding transaction.
  """
  @spec upgrade_entity_definition_version(
          module_id :: String.t(),
          name :: String.t(),
          definition_json :: map(),
          owner_kind :: :module | :tenant,
          actor_id :: Ecto.UUID.t(),
          opts()
        ) :: {:ok, Letflow.Entities.EntityDefinition.t()} | {:error, term()}
  def upgrade_entity_definition_version(
        module_id,
        name,
        definition_json,
        owner_kind,
        actor_id,
        opts
      )
      when owner_kind in [:module, :tenant] and is_map(definition_json) do
    prefix = Keyword.fetch!(opts, :prefix)

    with {:ok, entry_module} <- fetch_module(module_id),
         true <- module_installed?(module_id, prefix) or {:error, :module_not_installed},
         manifest = entry_module.manifest(),
         true <- name in manifest.manages_entity_types or {:error, :not_a_managed_type},
         pack_path when is_binary(pack_path) <- manifest.pack || {:error, :not_a_managed_type},
         {:ok, document} <- read_pack_document(pack_path),
         {:ok, document} <- replace_entity_json(document, name, strip_nils(definition_json)),
         owner =
           if(owner_kind == :module, do: ManagedTypes.module_owner(entry_module), else: :tenant),
         {:ok, [created]} <-
           SolutionPack.install_entity_definitions(document, [name], actor_id, opts, owner) do
      {:ok, created}
    else
      {:error, _reason} = error -> error
    end
  end

  @doc """
  REQ-770 (`Letflow.ModuleUpgrade.Apply`, inside the caller's transaction): writes the definitions of a
  module upgrade that has no data steps. `selection` is `%{entities: [name], processes: [{key,
  pack_version}], to_version: version}`, derived by the caller from a fresh upgrade plan:

  1. creates the inactive, stamped entity-definition versions for `selection.entities` (new types and
     new versions only; a type whose logical shape the tenant already stores is left as it is),
  2. activates each of them in the order given, `rationale` verbatim into the activation trail,
  3. creates the selected process definitions as stamped DRAFTS (never activated),
  4. ensures the module's ledger storage (the same call as install and reactivate).

  Returns `{:ok, %{entity_versions: n, process_drafts: ["key@version"], ledger_ids: n,
  compiled_manifest_hash: hash}}`, `{:error, {:activation_refused, name, reason}}`,
  `{:error, :storage_refused}` or `{:error, reason}`. Runs `Letflow.Modules.EnsureSeeds` (the answer's
  `:seeds`) without re-running `on_install/3` and writes no `tenant_modules` row.
  Schema source: `opts[:prefix]` only (INV-1).
  """
  @spec apply_upgrade_pack(
          module_id :: String.t(),
          actor_id :: Ecto.UUID.t(),
          rationale :: String.t(),
          selection :: map(),
          opts()
        ) :: {:ok, map()} | {:error, term()}
  def apply_upgrade_pack(module_id, actor_id, rationale, selection, opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    with {:ok, entry_module} <- fetch_module(module_id),
         manifest = entry_module.manifest(),
         owner = ManagedTypes.module_owner(entry_module),
         {:ok, document} <- upgrade_pack_document(manifest),
         {:ok, seeds} <- EnsureSeeds.run(entry_module, owner, actor_id, rationale, prefix),
         {:ok, created} <-
           upgrade_entity_versions(document, selection.entities, actor_id, prefix, owner),
         :ok <- activate_upgraded(created, actor_id, rationale, prefix),
         {:ok, reactivated} <-
           reactivate_stored_shapes(
             document,
             selection.entities -- created,
             actor_id,
             rationale,
             prefix
           ),
         {:ok, ledger_ids} <- upgrade_ledger_storage(entry_module, prefix) do
      {:ok,
       %{
         seeds: seeds,
         entity_versions: length(created) + reactivated + length(seeds["entity_definitions"]),
         process_drafts: seeds["process_drafts"],
         ledger_ids: ledger_ids,
         compiled_manifest_hash: owner.manifest_hash
       }}
    end
  end

  @doc """
  T-2217: the supported repair of a tenant installed at an older module version (and the same step
  `apply_upgrade_pack/5` and the boot upgrade run): creates what the current build's install would
  have created and the tenant lacks, see `Letflow.Modules.EnsureSeeds`. Its own transaction (joins a
  caller's). `{:ok, report}`, `{:error, :unknown_module | :module_not_installed}` or
  `{:error, reason}` with everything rolled back. Schema source: `opts[:prefix]` only (INV-1).
  """
  @spec ensure_module_seeds(String.t(), Ecto.UUID.t(), String.t(), opts()) ::
          {:ok, map()} | {:error, term()}
  def ensure_module_seeds(module_id, actor_id, rationale, opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    with {:ok, entry_module} <- fetch_module(module_id),
         true <- module_installed?(module_id, prefix) or {:error, :module_not_installed} do
      owner = ManagedTypes.module_owner(entry_module)

      Repo.transaction(fn ->
        # Share upgrade's exclusion key so a boot repair or admin request cannot race an apply.
        %{rows: [[locked?]]} =
          Repo.query!("SELECT pg_try_advisory_xact_lock(hashtextextended($1, 0))", [
            prefix <> ":" <> module_id
          ])

        unless locked?, do: Repo.rollback(:upgrade_running)

        case EnsureSeeds.run(entry_module, owner, actor_id, rationale, prefix) do
          {:ok, report} -> report
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc "Runs only the module's additive seed hook, under the supplied tenant prefix."
  @spec ensure_seeds(module(), String.t(), Ecto.UUID.t()) :: :ok | {:error, term()}
  def ensure_seeds(entry_module, prefix, actor_id) do
    if function_exported?(entry_module, :ensure_seeds, 2),
      do: entry_module.ensure_seeds(prefix, %{actor_id: actor_id}),
      else: :ok
  end

  defp upgrade_pack_document(manifest) do
    case Map.get(manifest, :pack) do
      pack_path when is_binary(pack_path) -> read_pack_document(pack_path)
      _no_pack -> {:ok, %{}}
    end
  end

  # The names (in `names` order) of the versions created. A type whose logical shape the tenant already
  # stores (a description or display-name change, a reordering) gets no new version: the stored text stays.
  defp upgrade_entity_versions(_document, [], _actor_id, _prefix, _owner), do: {:ok, []}

  defp upgrade_entity_versions(document, names, actor_id, prefix, owner) do
    case SolutionPack.install_entity_definitions(
           document,
           names,
           actor_id,
           [prefix: prefix, skip_existing_shape: true],
           owner
         ) do
      {:ok, created} ->
        created_names = MapSet.new(created, & &1.name)
        {:ok, Enum.filter(names, &MapSet.member?(created_names, &1))}

      {:error, _reason} = error ->
        error
    end
  end

  defp activate_upgraded(names, actor_id, rationale, prefix) do
    Enum.reduce_while(names, :ok, fn name, :ok ->
      case Letflow.Entities.Definitions.activate_definition(name, actor_id, rationale, prefix) do
        {:ok, _activated} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, {:activation_refused, name, reason_code(reason)}}}
      end
    end)
  end

  # After a rollback the newer shape is stored as an INACTIVE row, so `skip_existing_shape` creates
  # nothing for it; the upgrade must make that row the active one again. A row that is already
  # active (a description-only change, a reordering) is left alone.
  defp reactivate_stored_shapes(_document, [], _actor_id, _rationale, _prefix), do: {:ok, 0}

  defp reactivate_stored_shapes(document, names, actor_id, rationale, prefix) do
    with {:ok, rows} <- SolutionPack.existing_shape_rows(document, names, prefix: prefix) do
      Enum.reduce_while(rows, {:ok, 0}, fn row, {:ok, count} ->
        if active_row?(row, prefix) do
          {:cont, {:ok, count}}
        else
          case Letflow.Entities.Definitions.activate_definition_row(
                 row,
                 actor_id,
                 rationale,
                 prefix
               ) do
            {:ok, _activated} ->
              {:cont, {:ok, count + 1}}

            {:error, reason} ->
              {:halt, {:error, {:activation_refused, row.name, reason_code(reason)}}}
          end
        end
      end)
    end
  end

  defp active_row?(row, prefix) do
    case Letflow.Entities.Definitions.get_active_definition_by_name(row.name, prefix) do
      {:ok, %{id: id}} -> id == row.id
      _other -> false
    end
  end

  # A closed shape for the failure: never a changeset, exception or SQL text (INV-8).
  defp reason_code(reason) when is_atom(reason), do: reason
  defp reason_code({code, _detail}) when is_atom(code), do: code
  defp reason_code(_other), do: :unknown

  defp upgrade_ledger_storage(entry_module, prefix) do
    case ensure_ledger_storage(entry_module, prefix) do
      :ok ->
        {:ok,
         entry_module.manifest()
         |> Map.get(:ledger, %{})
         |> Map.values()
         |> Enum.flat_map(fn %{ledger_ids: {:fixed, ids}} -> ids end)
         |> Enum.uniq()
         |> length()}

      {:error, {:ledger_contract, reason}} ->
        Logger.error("module upgrade: ledger storage refused (reason=#{inspect(reason)})")
        {:error, :storage_refused}
    end
  end

  defp replace_entity_json(%{"entity_definitions" => entries} = document, name, definition_json)
       when is_list(entries) do
    if Enum.any?(entries, &(is_map(&1) and &1["name"] == name)) do
      replaced =
        Enum.map(entries, fn
          %{"name" => ^name} = entry -> Map.put(entry, "definition_json", definition_json)
          other -> other
        end)

      {:ok, %{document | "entity_definitions" => replaced}}
    else
      {:error, :not_a_managed_type}
    end
  end

  defp replace_entity_json(_document, _name, _definition_json),
    do: {:error, :invalid_pack_document}

  defp strip_nils(%{} = map) when not is_struct(map) do
    for {key, value} <- map, value != nil, into: %{}, do: {key, strip_nils(value)}
  end

  defp strip_nils(list) when is_list(list), do: Enum.map(list, &strip_nils/1)
  defp strip_nils(other), do: other

  @doc """
  Updates the `settings` of the installed module identified by `module_id`
  in the tenant identified by `opts[:prefix]` (REQ-414).

  Validation order:
  1. Module must be known to `Catalog` — if not, `{:error, {:module_not_installed, module_id}}`.
  2. An active `tenant_modules` row must exist for `module_id` in the tenant schema —
     if not, `{:error, {:module_not_installed, module_id}}`.
  3. A PROTECTED key (a role-grant store of `Letflow.Api.TenantGrants`, or a key of
     `Catalog.owned_setting_keys/1`) keeps its stored value: omitted it is carried over, sent with
     the stored value it is accepted (a screen echoes the map it read), sent with any other value
     is `{:error, {:protected_setting, key}}`. These keys have their own guarded and audited
     writers (T-5449); `opts[:own_keys]` names the ones the caller is that writer of.
  4. The other keys must conform to the manifest's `settings_schema`:
     - If `settings_schema` is `nil`, only an empty map is accepted;
       any other returns `{:error, {:settings_validation_failed, :no_schema}}`.
     - If `settings_schema` is a map, validates with the existing
       `Letflow.EventStore.Registry.JsonSchema.validate/2`; any violations
       return `{:error, {:settings_validation_failed, violations}}`.
  5. The row's `settings` field is updated and one `module.settings_changed` audit entry is
     appended in the same transaction (`opts[:actor_id]`, `opts[:trace_id]`). The entry names the
     module and the changed keys, never a value.

  Schema source: `opts[:prefix]` only (INV-1) — never a body field.
  """
  @spec put_settings(String.t(), map(), keyword()) ::
          {:ok, TenantModule.t()}
          | {:error, {:module_not_installed, String.t()}}
          | {:error, {:protected_setting, String.t()}}
          | {:error, {:settings_validation_failed, term()}}
          | {:error, :audit_failed}
  def put_settings(module_id, settings, opts \\ []) do
    prefix = Keyword.fetch!(opts, :prefix)

    with {:ok, entry_module} <- fetch_module_for_settings(module_id) do
      Repo.transaction(fn ->
        write_settings(module_id, entry_module, settings, prefix, opts)
      end)
      |> case do
        {:ok, result} -> result
        {:error, reason} -> {:error, reason}
      end
    end
  end

  @doc """
  Whether `put_settings/3` of `document` would leave `stored` (the row's settings, or `nil`) as it
  is: a protected key the document omits is carried over, so it is no difference (T-5449). A caller
  that skips unchanged writes asks here (the bundle import, REQ-552 criterion 6).
  """
  @spec settings_unchanged?(String.t(), map() | nil, map()) :: boolean()
  def settings_unchanged?(module_id, stored, document) do
    stored = stored || %{}
    carried = Map.take(stored, protected_setting_keys(module_id))
    Map.merge(carried, document) == stored
  end

  # The row is locked so the stored protected values carried over cannot be stale.
  defp write_settings(module_id, entry_module, settings, prefix, opts) do
    with {:ok, row} <- lock_settings_row(module_id, prefix),
         stored = row.settings || %{},
         protected = protected_setting_keys(module_id) -- Keyword.get(opts, :own_keys, []),
         :ok <- check_protected(settings, stored, protected),
         free = Map.drop(settings, protected),
         :ok <- validate_settings(free, entry_module.manifest().settings_schema),
         next = Map.merge(free, Map.take(stored, protected)),
         {:ok, updated} <-
           row
           |> TenantModule.settings_changeset(%{settings: next})
           |> Repo.update(prefix: prefix) do
      audit_settings(updated, stored, next, prefix, opts)
      {:ok, updated}
    end
  end

  defp changed_keys(before, next) do
    (Map.keys(before) ++ Map.keys(next))
    |> Enum.uniq()
    |> Enum.filter(&(Map.fetch(before, &1) != Map.fetch(next, &1)))
    |> Enum.sort()
  end

  defp protected_setting_keys(module_id) do
    grant_keys =
      for {^module_id, key, _kind, _permissions} <- Letflow.Api.TenantGrants.stores(), do: key

    Enum.uniq(grant_keys ++ Catalog.owned_setting_keys(module_id))
  end

  defp check_protected(settings, stored, protected) do
    changed =
      Enum.find(protected, fn key ->
        Map.has_key?(settings, key) and Map.fetch(stored, key) != Map.fetch(settings, key)
      end)

    if changed, do: {:error, {:protected_setting, changed}}, else: :ok
  end

  defp lock_settings_row(module_id, prefix) do
    query = from(m in TenantModule, where: m.module_id == ^module_id, lock: "FOR UPDATE")

    case Repo.one(query, prefix: prefix) do
      %TenantModule{status: :active} = row -> {:ok, row}
      _ -> {:error, {:module_not_installed, module_id}}
    end
  end

  # Key names only: a value can be a secret reference, and an AuditRead holder (TENANT_AUDITOR)
  # need not hold ModulesManage. A failed append rolls the settings write back.
  defp audit_settings(row, before, next, prefix, opts) do
    entry = %{
      actor_id: Keyword.get(opts, :actor_id),
      action: "module.settings_changed",
      resource_type: "tenant_module",
      resource_id: row.id,
      before_state: %{"module_id" => row.module_id},
      after_state: %{"module_id" => row.module_id, "changed_keys" => changed_keys(before, next)},
      trace_id: Keyword.get(opts, :trace_id)
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> Repo.rollback(:audit_failed)
    end
  end

  @doc """
  The manifest hash recorded when `module_id` was installed in the tenant identified by
  `opts[:prefix]` (GH #2590 / REQ-501 R2).

  `{:error, :not_installed}` when no `tenant_modules` row exists or it is uninstalled, and
  `{:error, :no_installed_hash}` when the row predates the column (OQ-R7: no backfill, so
  such a module has no installed hash until it is reinstalled or upgraded). Nothing in core
  consumes it yet; the activation check (R3) and the run-time check (R4) are its readers.
  Raises without `:prefix`, like `list_installed/1`.
  """
  @spec installed_manifest_hash(module_id :: String.t(), opts()) ::
          {:ok, String.t()} | {:error, :not_installed | :no_installed_hash}
  def installed_manifest_hash(module_id, opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    case Repo.get_by(TenantModule, [module_id: module_id], prefix: prefix) do
      nil -> {:error, :not_installed}
      %TenantModule{status: :uninstalled} -> {:error, :not_installed}
      %TenantModule{manifest_hash: hash} when is_binary(hash) -> {:ok, hash}
      %TenantModule{manifest_hash: nil} -> {:error, :no_installed_hash}
    end
  end

  @doc """
  REQ-769: the installed manifest hash and the accepted earlier hashes of `module_id` in
  `opts[:prefix]`, from one row read, no lock. Same `:not_installed` / `:no_installed_hash` rules as
  `installed_manifest_hash/2`. A stamp is valid when its hash equals `installed` or is in `accepted`.
  """
  @spec install_hashes(module_id :: String.t(), opts()) ::
          {:ok, %{installed: String.t(), accepted: [String.t()]}}
          | {:error, :not_installed | :no_installed_hash}
  def install_hashes(module_id, opts) do
    prefix = Keyword.fetch!(opts, :prefix)

    case Repo.get_by(TenantModule, [module_id: module_id], prefix: prefix) do
      nil ->
        {:error, :not_installed}

      %TenantModule{status: :uninstalled} ->
        {:error, :not_installed}

      %TenantModule{manifest_hash: hash, accepted_manifest_hashes: accepted}
      when is_binary(hash) ->
        {:ok, %{installed: hash, accepted: accepted || []}}

      %TenantModule{manifest_hash: nil} ->
        {:error, :no_installed_hash}
    end
  end

  defp fetch_module_for_settings(module_id) do
    case Catalog.fetch(module_id) do
      {:ok, entry_module} -> {:ok, entry_module}
      {:error, :not_found} -> {:error, {:module_not_installed, module_id}}
    end
  end

  # nil schema: only accept an empty settings map.
  defp validate_settings(settings, nil) when map_size(settings) == 0, do: :ok
  defp validate_settings(_settings, nil), do: {:error, {:settings_validation_failed, :no_schema}}

  # Non-nil schema: delegate to the existing JSON Schema validator.
  defp validate_settings(settings, schema) do
    case JsonSchema.validate(settings, schema) do
      [] -> :ok
      failures -> {:error, {:settings_validation_failed, failures}}
    end
  end

  # REQ-893: a module behind a release flag that is off is an unknown module to the install.
  defp fetch_installable_module(module_id) do
    case Catalog.fetch_installable(module_id) do
      {:ok, entry_module} -> {:ok, entry_module}
      {:error, :not_found} -> {:error, :unknown_module}
    end
  end

  defp fetch_module(module_id) do
    case Catalog.fetch(module_id) do
      {:ok, entry_module} -> {:ok, entry_module}
      {:error, :not_found} -> {:error, :unknown_module}
    end
  end

  defp check_not_already_installed(module_id, prefix) do
    case Repo.get_by(TenantModule, [module_id: module_id], prefix: prefix) do
      nil -> :ok
      %TenantModule{} -> {:error, :already_installed}
    end
  end

  defp check_dependencies_installed(entry_module, prefix) do
    entry_module.manifest().depends_on
    |> Enum.find(fn dep_id -> not module_installed?(dep_id, prefix) end)
    |> case do
      nil -> :ok
      missing_dep_id -> {:error, {:dependency_not_installed, missing_dep_id}}
    end
  end

  # Shared by check_dependencies_installed/2 (install/3's own dependency
  # check) and the public installed?/2 above -- both ask the identical
  # question ("does a tenant_modules row for this module_id exist in this
  # tenant's schema?"), so both share this one query shape.
  defp module_installed?(module_id, prefix) do
    Repo.exists?(
      from(m in TenantModule, where: m.module_id == ^module_id and m.status == :active),
      prefix: prefix
    )
  end

  # Returns the entity definitions THIS install's pack inserted, `%{name => id}`
  # (0052 D6: on_install/3 may activate only these; empty without a pack).
  defp maybe_install_pack(entry_module, actor_id, opts, owner) do
    case entry_module.manifest().pack do
      nil ->
        {:ok, %{}}

      pack_path ->
        with {:ok, document} <- read_pack_document(pack_path),
             {:ok, install_result} <- SolutionPack.install(document, actor_id, opts, owner) do
          {:ok,
           Map.new(install_result.installed_entity_definitions, fn installed ->
             {installed.name, installed.new_entity_definition_id}
           end)}
        else
          {:error, reason} -> {:error, {:pack_install_failed, reason}}
        end
    end
  end

  # REQ-496 (design §2.7): a declared managed type the pack did not insert (or any
  # declared type when the module has no pack) fails the install. Sorted, so the
  # reported name is deterministic.
  defp check_managed_types_in_pack(owner, pack_entity_definition_ids) do
    owner.manages
    |> Enum.sort()
    |> Enum.find(&(not Map.has_key?(pack_entity_definition_ids, &1)))
    |> case do
      nil -> :ok
      name -> {:error, {:pack_install_failed, {:managed_type_not_in_pack, name}}}
    end
  end

  @doc "REQ-768: the raw decoded pack document (string keys) at `pack_path` under `priv/`; read-only."
  @spec read_pack_document(String.t()) :: {:ok, map()} | {:error, term()}
  def read_pack_document(pack_path) do
    path = Path.join(Application.app_dir(:letflow, "priv"), pack_path)

    with {:ok, contents} <- File.read(path) do
      Jason.decode(contents)
    end
  end

  # The manifest hash recorded here is the SAME value the pack's process definitions were
  # stamped with (`owner.manifest_hash`: one `Catalog.manifest_hash/1` call per install).
  defp insert_tenant_module(entry_module, owner, prefix) do
    attrs = %{
      module_id: entry_module.manifest().id,
      version: entry_module.manifest().version,
      installed_at: DateTime.truncate(DateTime.utc_now(), :microsecond),
      settings: %{},
      manifest_hash: owner.manifest_hash
    }

    %TenantModule{}
    |> TenantModule.insert_changeset(attrs)
    |> Repo.insert(prefix: prefix)
  end

  @doc """
  Decision 0052 D3: the install rationale from `opts`, verbatim once it is known to be non-blank. Shared with
  `Letflow.Modules.Solutions.install/3`, which checks it before installing any
  module so a solution install with no rationale writes nothing.
  """
  @spec fetch_rationale(keyword()) :: {:ok, String.t()} | {:error, :rationale_required}
  def fetch_rationale(opts) do
    case Keyword.get(opts, :rationale) do
      rationale when is_binary(rationale) ->
        case String.trim(rationale) do
          "" -> {:error, :rationale_required}
          _non_blank -> {:ok, rationale}
        end

      _other ->
        {:error, :rationale_required}
    end
  end

  # 0052 D3: `on_install/3` is preferred; a module exporting both arities runs ONLY /3.
  defp maybe_run_on_install(entry_module, prefix, settings, ctx) do
    result =
      cond do
        function_exported?(entry_module, :on_install, 3) ->
          entry_module.on_install(prefix, settings, ctx)

        function_exported?(entry_module, :on_install, 2) ->
          entry_module.on_install(prefix, settings)

        true ->
          :ok
      end

    case result do
      :ok -> :ok
      {:error, reason} -> {:error, {:on_install_failed, reason}}
    end
  end
end
