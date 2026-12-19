defmodule Letflow.Modules.Menu do
  @moduledoc """
  The side menu as data (T-4630, slice 1 of `docs/bp/platform-side-menu.md`): the menu records
  of the installed modules that one caller may see.

  A module declares its records in the optional manifest key `:menu` (checked by
  `Letflow.Modules.Catalog.validate/2`); nothing is stored in the database. The answer is built
  per request from the compiled manifests, the company's active modules and the caller's
  permissions, both resolved by the caller of this function (`Letflow.Routers.Me`).

  `modules` names every installed module that declares records, also when none of them is
  visible to this caller: the web shell takes a module's items from `items` only. T-4711: the
  web keeps no list of its own for any module, so a module without `:menu` has no menu entry.

  A record without `route` and `permission` is a group (T-4631, slice 2). An item or a group names
  its group in `parent`. `groups` holds only the groups that have at least one item visible to
  this caller, directly or in a sub-group.

  Filtering is presentation only. The pages and their routes check the permission again.
  """

  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Module, as: Contract

  @typedoc "The answer of `GET /me/menu`."
  @type answer :: %{String.t() => [String.t()] | [map()]}

  @doc """
  `installed_ids` are the module ids active in the caller's company (their order is kept),
  `permissions` the caller's effective permission names, `manifests` the registered manifests.
  Within a module the items are ordered by the record's `order`.
  """
  @spec for_caller([String.t()], [String.t()], [Contract.manifest()]) :: answer()
  def for_caller(installed_ids, permissions, manifests \\ Catalog.all_manifests()) do
    held = MapSet.new(permissions)
    by_id = Map.new(manifests, &{&1.id, Map.get(&1, :menu, [])})

    declared =
      for id <- installed_ids, records = Map.get(by_id, id, []), records != [], do: {id, records}

    answered =
      for {id, records} <- declared do
        {groups, items} = Enum.split_with(records, &group?/1)

        visible =
          items
          |> Enum.filter(&MapSet.member?(held, Atom.to_string(&1.permission)))
          |> Enum.sort_by(& &1.order)

        parents = Map.new(groups, &{&1.key, Map.get(&1, :parent)})

        used =
          visible
          |> Enum.flat_map(&ancestors(Map.get(&1, :parent), parents, []))
          |> MapSet.new()

        kept =
          groups
          |> Enum.filter(&MapSet.member?(used, &1.key))
          |> Enum.sort_by(& &1.order)

        {Enum.map(kept, &record_json(id, &1)), Enum.map(visible, &item_json(id, &1))}
      end

    %{
      "modules" => Enum.map(declared, &elem(&1, 0)),
      "groups" => Enum.flat_map(answered, &elem(&1, 0)),
      "items" => Enum.flat_map(answered, &elem(&1, 1))
    }
  end

  defp group?(record), do: not Map.has_key?(record, :route)

  # The group keys above a record; stops on a loop (the catalog refuses one).
  defp ancestors(nil, _parents, seen), do: seen

  defp ancestors(key, parents, seen) do
    if key in seen, do: seen, else: ancestors(Map.get(parents, key), parents, [key | seen])
  end

  defp record_json(module_id, record) do
    json = %{
      "key" => record.key,
      "module" => module_id,
      "order" => record.order,
      "label" => record.label
    }

    case Map.get(record, :parent) do
      nil -> json
      parent -> Map.put(json, "parent", parent)
    end
  end

  defp item_json(module_id, record) do
    module_id
    |> record_json(record)
    |> Map.merge(%{"route" => record.route, "permission" => Atom.to_string(record.permission)})
  end
end
