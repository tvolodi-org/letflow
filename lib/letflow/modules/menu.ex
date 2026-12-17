defmodule Letflow.Modules.Menu do
  @moduledoc """
  The side menu as data (T-4630, slice 1 of `docs/bp/platform-side-menu.md`): the menu records
  of the installed modules that one caller may see.

  A module declares its records in the optional manifest key `:menu` (checked by
  `Letflow.Modules.Catalog.validate/2`); nothing is stored in the database. The answer is built
  per request from the compiled manifests, the company's active modules and the caller's
  permissions, both resolved by the caller of this function (`Letflow.Routers.Me`).

  `modules` names every installed module that declares records, also when none of them is
  visible to this caller: the web shell takes such a module's items from `items` and keeps its
  own list only for the modules that are not named.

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

    items =
      for {id, records} <- declared,
          record <- Enum.sort_by(records, & &1.order),
          MapSet.member?(held, Atom.to_string(record.permission)),
          do: item_json(id, record)

    %{"modules" => Enum.map(declared, &elem(&1, 0)), "items" => items}
  end

  defp item_json(module_id, record) do
    %{
      "key" => record.key,
      "module" => module_id,
      "order" => record.order,
      "route" => record.route,
      "permission" => Atom.to_string(record.permission),
      "label" => record.label
    }
  end
end
