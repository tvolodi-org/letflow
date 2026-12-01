defmodule Letflow.PlatformFunctions.ShippedModuleAuthority do
  @moduledoc """
  The ONE narrow path by which the module SYSTEM activator (`Letflow.Modules.ProcessActivator`,
  no role) may sign a `module_call` (T-3555, decision 0094 amendment C). All must hold: the
  definition ROW carries the whole owner stamp and its body hash is the `graph_hash/1` of the
  row's graph (the module's unmodified shipped definition); the entry is of THAT module, with a
  permission the module itself declares, never a core one (a core call needs the shipped row
  only). Activation asks `for_row/2`, every run asks `accepts?/3`. A person is untouched.
  """

  alias Letflow.Api.Authorization
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.ProcessActivator
  alias Letflow.PlatformFunctions.Entry

  @doc "True when `user_id` is the id of the module system activator."
  @spec system_activator?(term()) :: boolean()
  def system_activator?(user_id), do: user_id == ProcessActivator.id()

  @doc """
  The authority as it counts for `row`. The system activator's `catalogue_permissions` are
  REPLACED by those of the row's module entries when the row covers EVERY one, else by none.
  Any other activator is returned unchanged.
  """
  @spec for_row(term(), map()) :: term()
  def for_row(%{user_id: user_id} = activator, row) do
    if system_activator?(user_id),
      do: Map.put(activator, :catalogue_permissions, signable_permissions(row)),
      else: activator
  end

  def for_row(activator, _row), do: activator

  @doc "The run-time question: the system user is still untouched and `row` covers `entry`."
  @spec accepts?(map(), Entry.t(), String.t()) :: boolean()
  def accepts?(row, %Entry{} = entry, prefix),
    do: ProcessActivator.intact?(prefix) and covers?(row, entry)

  defp signable_permissions(%{graph: graph_map} = row) do
    with {:ok, %Graph{nodes: nodes}} <- Graph.from_map(graph_map),
         entries = permission_entries(nodes),
         true <- Enum.all?(entries, &covers?(row, &1)) do
      entries |> Enum.map(&Atom.to_string(&1.permission)) |> Enum.uniq() |> Enum.sort()
    else
      _not_covered -> []
    end
  end

  defp permission_entries(nodes) do
    for {_node, call} <- ModuleCalls.declared_nodes(nodes),
        {:ok, %Entry{permission: permission} = entry} <- [ModuleCalls.entry(call)],
        permission != nil,
        do: entry
  end

  defp covers?(row, %Entry{} = entry) do
    case shipped_by(row) do
      {:ok, module_id} ->
        Entry.core?(entry) or
          (Entry.module_id(entry) == module_id and
             own_permission?(module_id, entry.permission))

      :none ->
        false
    end
  end

  defp shipped_by(%{graph: graph_map} = row) when is_map(graph_map) do
    with {:ok, %{module_id: module_id, body_hash: body_hash}} <- OwnerStamp.from_row(row),
         true <- OwnerStamp.graph_hash(graph_map) == body_hash do
      {:ok, module_id}
    else
      _not_shipped -> :none
    end
  end

  defp shipped_by(_row), do: :none

  defp own_permission?(module_id, permission) do
    case Catalog.fetch(module_id) do
      {:ok, entry_module} ->
        permission in entry_module.manifest().permissions and
          permission not in Authorization.core_permissions()

      {:error, :not_found} ->
        false
    end
  end
end
