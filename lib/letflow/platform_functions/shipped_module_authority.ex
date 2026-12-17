defmodule Letflow.PlatformFunctions.ShippedModuleAuthority do
  @moduledoc """
  How the module SYSTEM activator (no role) may sign a `module_call` (decision 0094 amendment
  C): every call, a core one too, needs an unmodified shipped row (whole owner stamp, body hash =
  `graph_hash/1`), and a module call that module's own declared permission. A person is untouched.
  """

  alias Letflow.Api.Authorization
  alias Letflow.Definitions.{Graph, ModuleCalls, OwnerStamp}
  alias Letflow.Modules.{Catalog, ProcessActivator}
  alias Letflow.PlatformFunctions.Entry

  @doc "Replaces the system activator's permissions by what `row` covers, or marks it refused."
  @spec for_row(term(), map()) :: term()
  def for_row(%{user_id: user_id} = activator, row) do
    if user_id == ProcessActivator.id(),
      do: Map.merge(activator, signable(row)),
      else: activator
  end

  def for_row(activator, _row), do: activator

  @doc "The run-time question: the system user is still untouched and `row` covers `entry`."
  @spec accepts?(map(), Entry.t(), String.t()) :: boolean()
  def accepts?(row, %Entry{} = entry, prefix),
    do: ProcessActivator.intact?(prefix) and covers?(row, entry)

  defp signable(%{graph: graph_map} = row) do
    with {:ok, %Graph{nodes: nodes}} <- Graph.from_map(graph_map),
         calls = ModuleCalls.declared_nodes(nodes),
         entries = for({_, call} <- calls, {:ok, e} <- [ModuleCalls.entry(call)], do: e),
         true <- Enum.all?(entries, &covers?(row, &1)) do
      held = for %{permission: p} <- entries, p != nil, uniq: true, do: Atom.to_string(p)
      %{catalogue_permissions: Enum.sort(held)}
    else
      _not_covered -> %{catalogue_permissions: [], module_calls_refused: true}
    end
  end

  defp covers?(%{graph: graph_map} = row, %Entry{} = entry) when is_map(graph_map) do
    with {:ok, %{module_id: id, body_hash: hash}} <- OwnerStamp.from_row(row),
         true <- OwnerStamp.graph_hash(graph_map) == hash do
      Entry.core?(entry) or (Entry.module_id(entry) == id and own?(id, entry.permission))
    else
      _not_shipped -> false
    end
  end

  defp covers?(_row, _entry), do: false

  defp own?(module_id, permission) do
    case Catalog.fetch(module_id) do
      {:ok, module} ->
        permission in Catalog.permissions_of(module.manifest()) and
          not Catalog.restricted_permission?(permission) and
          permission not in Authorization.core_permissions()

      {:error, :not_found} ->
        false
    end
  end
end
