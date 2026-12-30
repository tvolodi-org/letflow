defmodule Letflow.Definitions.Bindings do
  @moduledoc """
  T-4690 (B1, D-221 Q1 option 1, D-253; design `docs/bp/tenant-process-binding.md` sections 1-3): the
  per-tenant binding of a module's standard process key to the tenant's own copy.

  This slice builds the context only; no module start code reads it yet (B4..B6), so with or without a
  row every process runs as before. `bind/4` and `unbind/3` write the row and ONE audit entry in one
  `Ecto.Multi` (kind `process_binding_changed`, the change log of the design); the row keeps only the
  latest values.

    * `resolve/2` -- `{:bound, definition}` | `:standard` | `{:error, :bound_definition_not_active}`.
      No row = `:standard`. A row whose copy is not `:active` does NOT fall back to the standard.
      Never raises; an unreadable table answers `:standard` (a lagging tenant has no row).
    * `ids_for/2` -- the bound copy's id as a list (empty without a row), for the instance bookkeeping.
    * `eligible?/3` -- may this row run as the copy of `standard_key`: it is the bound row, `:active`,
      `based_on_key` equals the key, and its locked nodes match the standard (`locked_nodes_match?/2`).
    * `locked_nodes_match?/2` -- every node of the copy that carries `module_writes` is IDENTICAL to the
      standard's node of the same id (the "locked node" rule), and every `approval_route` mark of the
      standard is on the copy's node of the same id; the standard is the active stamped
      definition named by the binding's key. A `module_call` node needs no comparison here (its
      authority is the signed activator plus the entry permission, checked at activation and at run).

  Every query carries the tenant `prefix` (INV-1) and bound parameters (INV-7).
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Letflow.Audit
  alias Letflow.Definitions.{ProcessDefinition, ProcessDefinitionBinding}
  alias Letflow.Repo

  @doc """
  Removes the bindings of the given standard keys (module uninstall, T-4877). Only rows whose
  `standard_key` is in `keys` go; copies and other keys stay. Writes one `process_binding_changed`
  audit entry per removed binding (reason `uninstall`), in the caller's transaction. A tenant whose
  binding table does not exist yet (lagging replay) has nothing to remove: returns 0.
  Returns the number removed.
  """
  def remove_keys(_repo, _prefix, [], _actor_id), do: 0

  def remove_keys(repo, prefix, keys, actor_id) when is_list(keys) and is_binary(prefix) do
    {count, rows} =
      repo.delete_all(
        from(b in ProcessDefinitionBinding,
          where: b.standard_key in ^keys,
          select: {b.standard_key, b.definition_id}
        ),
        prefix: prefix
      )

    Enum.each(rows, fn {key, definition_id} ->
      {:ok, _entry} =
        Audit.insert_entry(
          repo,
          audit_attrs(key, definition_id, nil, "uninstall", %{user_id: actor_id}),
          prefix
        )
    end)

    count
  rescue
    exception in Postgrex.Error ->
      if missing_table?(exception), do: 0, else: reraise(exception, __STACKTRACE__)
  end

  @doc "The binding rows of the tenant, ordered by key."
  @spec list(prefix :: String.t()) :: [ProcessDefinitionBinding.t()]
  def list(prefix) when is_binary(prefix) do
    Repo.all(from(b in ProcessDefinitionBinding, order_by: b.standard_key), prefix: prefix)
  rescue
    exception in Postgrex.Error ->
      if missing_table?(exception), do: [], else: reraise(exception, __STACKTRACE__)
  end

  @doc "The binding row of one key, or `nil`."
  @spec get(prefix :: String.t(), standard_key :: String.t()) ::
          ProcessDefinitionBinding.t() | nil
  def get(prefix, standard_key) when is_binary(prefix) and is_binary(standard_key) do
    Repo.one(from(b in ProcessDefinitionBinding, where: b.standard_key == ^standard_key),
      prefix: prefix
    )
  end

  @spec resolve(prefix :: String.t(), standard_key :: String.t()) ::
          {:bound, ProcessDefinition.t()} | :standard | {:error, :bound_definition_not_active}
  def resolve(prefix, standard_key) when is_binary(prefix) and is_binary(standard_key) do
    case get(prefix, standard_key) do
      nil ->
        :standard

      %{definition_id: id} ->
        case Repo.get(ProcessDefinition, id, prefix: prefix) do
          %ProcessDefinition{status: :active} = copy -> {:bound, copy}
          _inactive_or_gone -> {:error, :bound_definition_not_active}
        end
    end
  rescue
    exception in Postgrex.Error ->
      if missing_table?(exception), do: :standard, else: reraise(exception, __STACKTRACE__)
  end

  @spec ids_for(prefix :: String.t(), standard_key :: String.t()) :: [Ecto.UUID.t()]
  def ids_for(prefix, standard_key) when is_binary(prefix) and is_binary(standard_key) do
    case get(prefix, standard_key) do
      nil -> []
      %{definition_id: id} -> [id]
    end
  rescue
    exception in Postgrex.Error ->
      if missing_table?(exception), do: [], else: reraise(exception, __STACKTRACE__)
  end

  # A lagging tenant has no binding table yet: that (and only that) answers "no binding".
  defp missing_table?(%Postgrex.Error{postgres: %{code: :undefined_table}}), do: true
  defp missing_table?(_other), do: false

  @spec eligible?(ProcessDefinition.t(), String.t(), String.t()) :: boolean()
  def eligible?(%ProcessDefinition{id: id, status: :active} = row, standard_key, prefix)
      when is_binary(standard_key) and is_binary(prefix) do
    case get(prefix, standard_key) do
      %{definition_id: ^id, based_on_key: ^standard_key} -> locked_nodes_match?(row, prefix)
      _other -> false
    end
  end

  def eligible?(_row, _standard_key, _prefix), do: false

  @spec locked_nodes_match?(ProcessDefinition.t(), String.t()) :: boolean()
  def locked_nodes_match?(%ProcessDefinition{id: id, graph: graph}, prefix)
      when is_binary(prefix) do
    with %{standard_key: key} <- binding_of(prefix, id),
         %ProcessDefinition{graph: standard_graph} <- standard(prefix, key) do
      locked_equal?(graph, standard_graph)
    else
      _no_binding_or_standard -> false
    end
  end

  @doc """
  The module whose standard the definition `definition_id` is, or ever was, the bound copy of; `nil`
  for a definition that was never bound. The current row first, then the binding audit entries, so a
  run started from a copy keeps the module's approval route after an unbind or re-bind (T-5447).
  """
  @spec module_of_copy(String.t(), Ecto.UUID.t()) :: String.t() | nil
  def module_of_copy(prefix, definition_id) when is_binary(prefix) and is_binary(definition_id) do
    case binding_of(prefix, definition_id) do
      %{standard_key: key} -> module_of_key(prefix, key)
      nil -> prefix |> once_bound_key(definition_id) |> then(&module_of_key(prefix, &1))
    end
  rescue
    exception in Postgrex.Error ->
      if missing_table?(exception), do: nil, else: reraise(exception, __STACKTRACE__)
  end

  defp once_bound_key(prefix, definition_id) do
    Repo.one(
      from(e in Letflow.Audit.Entry,
        where:
          e.action == "process_binding_changed" and
            fragment("?->>'to_definition_id' = ?", e.after_state, ^definition_id),
        select: e.resource_id,
        limit: 1
      ),
      prefix: prefix
    )
  end

  defp module_of_key(_prefix, nil), do: nil

  # Any status: a deprecated standard still names its module.
  defp module_of_key(prefix, key) do
    Repo.one(
      from(d in ProcessDefinition,
        where: d.name == ^key and not is_nil(d.owner_module),
        order_by: [desc: d.created_at, desc: d.id],
        select: d.owner_module,
        limit: 1
      ),
      prefix: prefix
    )
  end

  @doc """
  The run-time owner stamp of a BOUND copy (the copy carries none): the standard's module id, version
  and manifest hash with the copy's own body hash (the locked-node rule replaces the whole-graph body
  check). `nil` for a definition that is not a bound copy whose locked nodes match the standard's.
  """
  @spec run_stamp(map(), String.t()) :: map() | nil
  def run_stamp(%{id: id, graph: graph, owner_module: nil}, prefix)
      when is_binary(prefix) and is_map(graph) do
    with %{standard_key: key} <- binding_of(prefix, id),
         %ProcessDefinition{graph: standard_graph} = standard <- standard(prefix, key),
         true <- locked_equal?(graph, standard_graph),
         {:ok, stamp} <- Letflow.Definitions.OwnerStamp.from_row(standard) do
      %{stamp | body_hash: Letflow.Definitions.OwnerStamp.graph_hash(graph)}
    else
      _not_a_bound_copy -> nil
    end
  rescue
    exception in Postgrex.Error ->
      if missing_table?(exception), do: nil, else: reraise(exception, __STACKTRACE__)
  end

  def run_stamp(_definition, _prefix), do: nil

  defp binding_of(prefix, definition_id) do
    Repo.one(from(b in ProcessDefinitionBinding, where: b.definition_id == ^definition_id),
      prefix: prefix
    )
  end

  # The locked nodes are the SAME set in both graphs and each is identical: a copy that drops or adds a
  # module_writes node is not the standard's posting. Every `approval_route` mark of the standard must
  # also stay on the same node (T-5447): a copy may not drop the module's approval route.
  defp locked_equal?(graph, standard_graph) do
    locked_of(graph) == locked_of(standard_graph) and
      Enum.all?(route_marks(standard_graph), fn {id, mark} -> route_marks(graph)[id] == mark end)
  end

  defp route_marks(graph) do
    for {id, %{"attributes" => %{"approval_route" => mark}}} <- nodes_by_id(graph),
        into: %{},
        do: {id, mark}
  end

  defp locked_of(graph) do
    graph |> nodes_by_id() |> Enum.filter(fn {_id, node} -> locked?(node) end) |> Map.new()
  end

  @doc """
  Binds `standard_key` to the copy `definition_id` (first bind or re-bind). `attrs`: `"reason"`
  (required) and `"based_on_version"` (integer). Returns `{:ok, row}`, `{:error, :not_found}` (unknown
  copy: the same answer for a foreign one, INV-5), `{:error, :copy_not_of_this_key}` (the copy IS the
  standard, i.e. owned by a module),`{:error, :locked_node_changed}` or `{:error, {:invalid, changeset}}`.
  """
  @spec bind(String.t(), String.t(), map(), %{required(:user_id) => Ecto.UUID.t()}) ::
          {:ok, ProcessDefinitionBinding.t()} | {:error, term()}
  def bind(prefix, standard_key, %{"definition_id" => definition_id} = attrs, actor)
      when is_binary(prefix) and is_binary(standard_key) and is_map(actor) do
    with {:ok, copy} <- fetch_copy(prefix, definition_id),
         :ok <- check_copy(copy, standard_key, prefix) do
      existing = get(prefix, standard_key)

      row_attrs = %{
        standard_key: standard_key,
        definition_id: copy.id,
        based_on_key: standard_key,
        based_on_version: Map.get(attrs, "based_on_version"),
        changed_by: actor.user_id,
        changed_at: DateTime.utc_now(),
        reason: Map.get(attrs, "reason")
      }

      changeset =
        ProcessDefinitionBinding.changeset(existing || %ProcessDefinitionBinding{}, row_attrs)

      multi =
        Multi.new()
        |> Multi.insert_or_update(:row, changeset, prefix: prefix)
        |> Audit.append_multi(
          :audit,
          audit_attrs(
            standard_key,
            existing && existing.definition_id,
            copy.id,
            row_attrs.reason,
            actor
          ),
          prefix
        )

      run(multi)
    end
  end

  def bind(_prefix, _key, _attrs, _actor), do: {:error, :not_found}

  @doc "Removes the binding of `standard_key` (the copy stays an ordinary definition). One audit entry."
  @spec unbind(String.t(), String.t(), %{required(:user_id) => Ecto.UUID.t()}) ::
          {:ok, ProcessDefinitionBinding.t()} | {:error, term()}
  def unbind(prefix, standard_key, actor) when is_binary(prefix) and is_binary(standard_key) do
    case get(prefix, standard_key) do
      nil ->
        {:error, :not_found}

      row ->
        Multi.new()
        |> Multi.delete(:row, row, prefix: prefix)
        |> Audit.append_multi(
          :audit,
          audit_attrs(standard_key, row.definition_id, nil, "unbind", actor),
          prefix
        )
        |> run()
    end
  end

  defp run(multi) do
    case Repo.transaction(multi) do
      {:ok, %{row: row}} -> {:ok, row}
      {:error, :row, %Ecto.Changeset{} = cs, _} -> {:error, {:invalid, cs}}
      {:error, _step, reason, _changes} -> {:error, reason}
    end
  end

  defp fetch_copy(prefix, id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} ->
        case Repo.get(ProcessDefinition, uuid, prefix: prefix) do
          nil -> {:error, :not_found}
          copy -> {:ok, copy}
        end

      :error ->
        {:error, :not_found}
    end
  end

  defp fetch_copy(_prefix, _id), do: {:error, :not_found}

  defp check_copy(%ProcessDefinition{owner_module: owner}, _key, _prefix) when not is_nil(owner),
    do: {:error, :copy_not_of_this_key}

  defp check_copy(%ProcessDefinition{graph: graph}, standard_key, prefix) do
    case standard(prefix, standard_key) do
      nil ->
        {:error, :not_found}

      %ProcessDefinition{graph: standard_graph} ->
        ok? = locked_equal?(graph, standard_graph)

        if ok?, do: :ok, else: {:error, :locked_node_changed}
    end
  end

  # The standard of a key: the active definition of that name that a module stamped.
  defp standard(prefix, key) do
    Repo.one(
      from(d in ProcessDefinition,
        where:
          d.name == ^key and d.status == :active and not is_nil(d.owner_module) and
            not is_nil(d.owner_module_version) and not is_nil(d.owner_manifest_hash) and
            not is_nil(d.owner_body_hash),
        order_by: [desc: d.created_at, desc: d.id],
        limit: 1
      ),
      prefix: prefix
    )
  end

  defp nodes_by_id(%{"nodes" => nodes}) when is_list(nodes) do
    for %{"id" => id} = node <- nodes, into: %{}, do: {id, node}
  end

  defp nodes_by_id(_other), do: %{}

  defp locked?(node) do
    case get_in(node, ["attributes", "module_writes"]) do
      list when is_list(list) and list != [] -> true
      _none -> false
    end
  end

  defp audit_attrs(key, from_id, to_id, reason, actor) do
    %{
      actor_id: actor.user_id,
      action: "process_binding_changed",
      resource_type: "process_binding",
      resource_id: key,
      before_state: %{"standard_key" => key, "from_definition_id" => from_id},
      after_state: %{"standard_key" => key, "to_definition_id" => to_id, "reason" => reason},
      trace_id: Map.get(actor, :trace_id)
    }
  end
end
