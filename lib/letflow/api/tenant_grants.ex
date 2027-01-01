defmodule Letflow.Api.TenantGrants do
  @moduledoc """
  T-4555 (owner D-276 point 1, 14 Dec 2026): the per-tenant, per-ROLE permission overlay.

  T-1570 (D-097) built this overlay for one role and one module (the STOREKEEPER's asset access).
  T-4555 generalises it: the tenant administrator grants a permission to a ROLE, and every user
  who holds that role gets it -- the normal model of the product. The HR module follows it: the
  Chief HR Officer list of T-4405 (a parallel list of people) is gone, and `:HrAccess` is granted
  through this overlay like every other permission.

  `Letflow.Api.Authorization` stays pure: it takes the overlay as an explicit input value
  (`AccessContext.role_overlay`, `role_allows?/3`, `has_permission_in_scope?/4`) and clamps it to the
  closed `Authorization.grantable/0`. This module is the only reader and writer of the data, at the
  request edge. The tenant is `prefix` only (INV-1), never a request field. A missing, uninstalled or
  unreadable row, or a stored value outside the closed list, reads as no grant (fail closed).

  ## Where the grants are stored

  One store per module, in the tenant's own row of that module (`tenant_modules.settings`):

  | module | key | shape |
  |---|---|---|
  | `assets` | `storekeeper_grants` | the list of the STOREKEEPER's asset permissions (T-1570, unchanged) |
  | a module with an `access.json` | the file's `grants_key` | the map `role => [permission]` of the module's `restricted` permissions (T-4555, T-4645); for `hr` the key is `role_grants` |

  The assets store keeps its shape and its key: the `assets` manifest declares that key in its
  settings schema, and a module's manifest is a contract with the tenants that installed it (a
  changed manifest hash asks every tenant of that module for an upgrade). The HR module declares no
  settings schema, so its row carries the new map.

  A tenant may only grant what it has installed: the HR permissions appear in the editor only with
  the `hr` module, and a grant of a permission of a module that is not installed is refused
  (`:not_installed`). Module upgrades never write the keys, so an upgrade cannot widen or narrow a
  tenant. Existing tenants have no key and stay off until switched on; tenants that install `assets`
  after this change get the default (`default_storekeeper/0`) from `Assets.on_install/3`.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Api.Authorization
  alias Letflow.Audit
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  require Logger

  # {module_id, key, kind, permissions}: where a permission group is stored and in which shape.
  # The assets store is the core's own; every other store is declared by its module in
  # `priv/modules/<id>/access.json` (T-4645, D-286), always as a map `role => [permission]`.
  @assets_store {"assets", "storekeeper_grants", :list, [:AssetsRead, :AssetsPost]}

  @doc "The grants a new tenant gets: read and post (not reverse, reconcile or card write)."
  @spec default_storekeeper() :: [String.t()]
  def default_storekeeper, do: ["AssetsRead", "AssetsPost"]

  @doc "The stores of the overlay: `{module_id, key, kind, permissions}`."
  @spec stores() :: [tuple()]
  def stores do
    module_stores =
      for {module_id, key, permissions} <- Catalog.grant_stores(),
          do: {module_id, key, :map, permissions}

    [@assets_store | module_stores]
  end

  @doc "The module that owns a grantable permission, or `nil`."
  @spec permission_module(atom()) :: String.t() | nil
  def permission_module(permission) when is_atom(permission) do
    Enum.find_value(stores(), fn {module_id, _key, _kind, permissions} ->
      if permission in permissions, do: module_id
    end)
  end

  @doc """
  The role atom of a name in the closed set of grantable roles, or `nil` (a platform role, an
  unknown name and a name that is not a string are all `nil`).
  """
  @spec role_from_string(term()) :: atom() | nil
  def role_from_string(name) when is_binary(name),
    do: Enum.find(Map.keys(Authorization.grantable()), &(Atom.to_string(&1) == name))

  def role_from_string(_other), do: nil

  @doc """
  The overlay of the assets store's settings map (strings to atoms through the closed list only).
  Pure: no query and no tenant. The tenant-wide overlay is `load/1`; this is the one map of the
  assets store, which holds the STOREKEEPER's asset permissions.
  """
  @spec overlay_from_settings(term()) :: Authorization.role_overlay()
  def overlay_from_settings(%{"storekeeper_grants" => list}) when is_list(list) do
    allowed = elem(@assets_store, 3)
    atoms = for a <- allowed, Atom.to_string(a) in list, do: a
    Authorization.sanitize_overlay(%{STOREKEEPER: atoms})
  end

  def overlay_from_settings(_other), do: %{}

  @doc "The overlay of the tenant schema `prefix`; `%{}` (baseline) on any doubt."
  @spec load(String.t()) :: Authorization.role_overlay()
  def load(prefix) when is_binary(prefix),
    do: load_modules(prefix, Enum.map(stores(), &elem(&1, 0)))

  def load(_other), do: %{}

  @doc """
  `load/1` only for the permissions the caller's roles may hold at all (saves a query per request
  for everyone else).
  """
  @spec load_for([atom()], String.t()) :: Authorization.role_overlay()
  def load_for(roles, prefix) when is_list(roles) and is_binary(prefix),
    do: load_modules(prefix, module_ids_for(roles))

  def load_for(_roles, _prefix), do: %{}

  @typedoc "Settings maps of active `tenant_modules` rows this request has already read, by module id."
  @type preloaded :: %{optional(String.t()) => map() | nil}

  @doc """
  The overlay of one request, read lazily (T-4613): nothing is queried until
  `Letflow.Api.Authorization.role_allows?/3` asks about a permission that one of `roles` may be
  granted and does not hold anyway. Only the store of that permission is read, once per returned
  value (memoised in the calling process, one slot per process). `preloaded` carries the settings
  of rows an earlier step of the same request has loaded; such a store issues no query.
  `%{}` when no role of the caller may be granted anything.
  """
  @spec lazy_for([atom()], String.t(), preloaded()) :: Authorization.role_overlay_input()
  def lazy_for(roles, prefix, preloaded \\ %{}) when is_list(roles) and is_binary(prefix) do
    case module_ids_for(roles) do
      [] ->
        %{}

      module_ids ->
        ref = make_ref()

        fn
          :all ->
            load_memoised(ref, prefix, module_ids, preloaded)

          permission ->
            owner = permission_module(permission)
            ids = Enum.filter(module_ids, &(&1 == owner))
            load_memoised(ref, prefix, ids, preloaded)
        end
    end
  end

  @doc "The whole overlay map of a request's (possibly lazy) overlay; `%{}` for anything else."
  @spec resolve(term()) :: Authorization.role_overlay()
  def resolve(fun) when is_function(fun, 1), do: fun.(:all)
  def resolve(overlay) when is_map(overlay), do: overlay
  def resolve(_other), do: %{}

  defp load_memoised(ref, prefix, module_ids, preloaded) do
    loaded =
      case Process.get({__MODULE__, :request_memo}) do
        {^ref, stores} -> stores
        _other_request -> %{}
      end

    loaded =
      Enum.reduce(module_ids, loaded, fn module_id, acc ->
        Map.put_new_lazy(acc, module_id, fn -> load_modules(prefix, [module_id], preloaded) end)
      end)

    Process.put({__MODULE__, :request_memo}, {ref, loaded})

    loaded
    |> Map.take(module_ids)
    |> Map.values()
    |> Enum.reduce(%{}, &merge_overlays(&2, &1))
  end

  defp merge_overlays(left, right),
    do: Map.merge(left, right, fn _role, a, b -> Enum.uniq(a ++ b) end)

  defp module_ids_for(roles) do
    wanted = roles |> Enum.flat_map(&Map.get(Authorization.grantable(), &1, [])) |> Enum.uniq()

    stores()
    |> Enum.filter(fn {_m, _k, _kind, perms} -> Enum.any?(perms, &(&1 in wanted)) end)
    |> Enum.map(&elem(&1, 0))
    |> Enum.uniq()
  end

  @doc "The stored grants of the tenant as strings, `role => [permission]`, in `grantable/0` order."
  @spec roles(Authorization.role_overlay()) :: %{String.t() => [String.t()]}
  def roles(overlay) when is_map(overlay) do
    Map.new(overlay, fn {role, permissions} ->
      {Atom.to_string(role), Enum.map(permissions, &Atom.to_string/1)}
    end)
  end

  @doc """
  The permissions a role may be granted by this tenant: the closed set of `Authorization.grantable/0`
  narrowed to the modules the tenant has installed (the HR permissions appear only with the `hr`
  module). `nil` for a role that is not grantable at all (a platform role included).
  """
  @spec grantable_for(atom(), [String.t()]) :: [String.t()] | nil
  def grantable_for(role, installed) when is_atom(role) and is_list(installed) do
    case Map.fetch(Authorization.grantable(), role) do
      {:ok, permissions} ->
        permissions
        |> Enum.filter(&(permission_module(&1) in installed))
        |> Enum.map(&Atom.to_string/1)

      :error ->
        nil
    end
  end

  @doc """
  Replaces the whole list of one role (strings) with the given permissions, keeping every other
  role's list, and appends an audit entry in the same transaction. An atom outside the closed set
  of `grantable/0` is refused (`{:error, :invalid_grants}`); a role that may not be granted anything
  (a platform role included) is refused the same way; a permission of a module the tenant has not
  installed is refused (`:not_installed`).
  """
  @spec put_role(String.t(), atom(), [String.t()], map()) ::
          {:ok, [String.t()]} | {:error, :not_installed | :invalid_grants | term()}
  def put_role(prefix, role, permissions, actor)
      when is_binary(prefix) and is_atom(role) and is_list(permissions) do
    with {:ok, allowed} <- allowed_for(role),
         {:ok, atoms} <- check_permissions(allowed, permissions),
         :ok <- check_installed(prefix, atoms) do
      do_put(prefix, role, permissions, actor)
    end
  end

  def put_role(_prefix, _role, _permissions, _actor), do: {:error, :invalid_grants}

  defp allowed_for(role) do
    case Map.fetch(Authorization.grantable(), role) do
      {:ok, allowed} -> {:ok, allowed}
      :error -> {:error, :invalid_grants}
    end
  end

  defp check_permissions(allowed, permissions) do
    allowed_strings = Enum.map(allowed, &Atom.to_string/1)

    if Enum.all?(permissions, &is_binary/1) and Enum.all?(permissions, &(&1 in allowed_strings)),
      do: {:ok, Enum.filter(allowed, &(Atom.to_string(&1) in permissions))},
      else: {:error, :invalid_grants}
  end

  # A tenant may only grant what it has installed: a permission of a module that is not installed
  # is refused (`:not_installed`, the route answers 404). An empty list asks for nothing, so it is
  # never refused for a missing module.
  defp check_installed(prefix, atoms) do
    installed = installed(prefix)

    if Enum.all?(atoms, &(permission_module(&1) in installed)),
      do: :ok,
      else: {:error, :not_installed}
  end

  # The stores this role may hold permissions of: the assets store only for the STOREKEEPER (the
  # only role the closed set gives the asset permissions to), the HR store for every grantable role.
  defp role_stores(role) do
    Enum.filter(stores(), fn {_m, _k, _kind, perms} ->
      Enum.any?(perms, &(&1 in Map.get(Authorization.grantable(), role, [])))
    end)
  end

  # One transaction (T-5450): the rows are locked, changed and audited together, so a failed audit
  # write leaves no unaudited grant and two writers of one row cannot overwrite each other. All rows
  # are locked before the first write (the audit chain lock is taken by the first entry).
  defp do_put(prefix, role, permissions, actor) do
    Repo.transaction(fn ->
      stores = role_stores(role)

      rows =
        Map.new(stores, fn {module_id, _key, _kind, _perms} ->
          {module_id, fetch_row(prefix, module_id, "FOR UPDATE")}
        end)

      Enum.each(stores, fn {module_id, key, kind, perms} ->
        names = Enum.map(perms, &Atom.to_string/1)
        mine = Enum.filter(permissions, &(&1 in names))

        case write_store(prefix, rows[module_id], key, kind, role, mine, actor) do
          {:ok, _} -> :ok
          {:error, reason} -> Repo.rollback(reason)
        end
      end)

      permissions
    end)
  rescue
    error ->
      Logger.error("tenant_grants_put_failed kind=#{inspect(error.__struct__)}")
      {:error, :grants_write_failed}
  end

  # Writes one store: the whole list of the role in it (the list store replaces the whole list, the
  # map store replaces the role's entry). An empty entry of a module that is not installed is
  # nothing to clear -- the store is left alone.
  defp write_store(_prefix, nil, _key, _kind, _role, [], _actor), do: {:ok, :nothing}

  defp write_store(_prefix, nil, _key, _kind, _role, _permissions, _actor),
    do: {:error, :not_installed}

  defp write_store(prefix, row, key, kind, role, permissions, actor) do
    settings = next_settings(row.settings || %{}, key, kind, role, permissions)

    case row
         |> TenantModule.settings_changeset(%{settings: settings})
         |> Repo.update(prefix: prefix) do
      {:ok, _} -> audit(prefix, row, role, permissions, actor)
      {:error, why} -> {:error, why}
    end
  end

  # The list store (the STOREKEEPER's asset permissions) and the map store (role => permissions).
  # An empty list takes the key away (the same rule as the map store's empty entry): the store is
  # then as it was before the module was installed.
  defp next_settings(settings, key, :list, _role, permissions) do
    if permissions == [],
      do: Map.delete(settings, key),
      else: Map.put(settings, key, Enum.sort(permissions))
  end

  defp next_settings(settings, key, :map, role, permissions) do
    stored =
      case Map.get(settings, key) do
        map when is_map(map) -> map
        _ -> %{}
      end

    next =
      if permissions == [],
        do: Map.delete(stored, Atom.to_string(role)),
        else: Map.put(stored, Atom.to_string(role), Enum.sort(permissions))

    Map.put(settings, key, next)
  end

  defp audit(prefix, row, role, permissions, actor) do
    attrs = %{
      actor_id: actor.user_id,
      action: "tenant.role_grants_changed",
      resource_type: "tenant_role_grants",
      resource_id: row.module_id,
      before_state: %{"role" => Atom.to_string(role)},
      after_state: %{
        "role" => Atom.to_string(role),
        "permissions" => Enum.sort(permissions),
        "credential" => Map.get(actor, :credential),
        "trace_id" => Map.get(actor, :trace_id)
      },
      trace_id: Map.get(actor, :trace_id)
    }

    case Audit.insert_entry(Repo, attrs, prefix) do
      {:ok, _} -> {:ok, permissions}
      {:error, reason} -> {:error, {:audit_failed, reason}}
    end
  end

  # The overlay of every module that holds grantable permissions, merged.
  defp load_modules(prefix, module_ids, preloaded \\ %{}) when is_list(module_ids) do
    Enum.reduce(stores(), %{}, fn {module_id, key, kind, perms}, acc ->
      if module_id in module_ids do
        settings = settings_of(prefix, module_id, preloaded)
        merge_overlays(acc, store_overlay(settings, key, kind, perms))
      else
        acc
      end
    end)
  rescue
    error ->
      Logger.error("tenant_grants_load_failed kind=#{inspect(error.__struct__)}")
      %{}
  end

  defp settings_of(prefix, module_id, preloaded) do
    case Map.fetch(preloaded, module_id) do
      {:ok, settings} ->
        settings || %{}

      :error ->
        case fetch_row(prefix, module_id) do
          nil -> nil
          row -> row.settings || %{}
        end
    end
  end

  defp store_overlay(settings, key, kind, perms) do
    case settings do
      nil ->
        %{}

      settings ->
        kept = Enum.filter(perms, &(Atom.to_string(&1) in stored_values(settings, key, kind)))

        case kind do
          :list -> if kept == [], do: %{}, else: %{STOREKEEPER: kept}
          :map -> overlay_of(settings, key, kept)
        end
    end
  end

  # The stored permission names of one store.
  defp stored_values(settings, key, :list) do
    case Map.get(settings, key) do
      list when is_list(list) -> list
      _ -> []
    end
  end

  defp stored_values(settings, key, :map) do
    case Map.get(settings, key) do
      map when is_map(map) ->
        Enum.flat_map(map, fn {_role, list} -> if is_list(list), do: list, else: [] end)

      _ ->
        []
    end
  end

  # The map store: every role of the stored map, narrowed to the closed list of that role.
  defp overlay_of(settings, key, _kept) do
    stored =
      case Map.get(settings, key) do
        map when is_map(map) -> map
        _ -> %{}
      end

    Enum.reduce(Authorization.grantable(), %{}, fn {role, allowed}, acc ->
      case Map.get(stored, Atom.to_string(role)) do
        list when is_list(list) ->
          kept = Enum.filter(allowed, &(Atom.to_string(&1) in list))
          if kept == [], do: acc, else: Map.put(acc, role, kept)

        _ ->
          acc
      end
    end)
  end

  @doc "The module ids installed in the tenant (active rows)."
  @spec installed(String.t()) :: [String.t()]
  def installed(prefix) when is_binary(prefix) do
    Repo.all(
      from(t in TenantModule,
        where: t.status == :active,
        select: t.module_id
      ),
      prefix: prefix
    )
  rescue
    _ -> []
  end

  def installed(_prefix), do: []

  @doc """
  Seeds the default into a freshly installed tenant row (called by `Assets.on_install/3` when the
  settings carry no key). Never overwrites an existing key.
  """
  @spec seed_default(String.t()) :: :ok | {:error, term()}
  def seed_default(prefix) when is_binary(prefix) do
    case fetch_row(prefix, "assets") do
      %TenantModule{settings: settings} = row ->
        settings = settings || %{}

        if Map.has_key?(settings, "storekeeper_grants") do
          :ok
        else
          row
          |> TenantModule.settings_changeset(%{
            settings: Map.put(settings, "storekeeper_grants", default_storekeeper())
          })
          |> Repo.update(prefix: prefix)
          |> case do
            {:ok, _} -> :ok
            {:error, reason} -> {:error, reason}
          end
        end

      nil ->
        :ok
    end
  end

  defp fetch_row(prefix, module_id),
    do: Repo.get_by(TenantModule, [module_id: module_id, status: :active], prefix: prefix)

  defp fetch_row(prefix, module_id, "FOR UPDATE") do
    Repo.one(
      from(t in TenantModule,
        where: t.module_id == ^module_id and t.status == :active,
        lock: "FOR UPDATE"
      ),
      prefix: prefix
    )
  end
end
