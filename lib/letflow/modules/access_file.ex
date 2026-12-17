defmodule Letflow.Modules.AccessFile do
  @moduledoc """
  The data file a module declares its permissions in: `priv/modules/<id>/access.json`
  (T-4645, owner D-286, design `docs/bp/platform-module-independence.md` section 3).

  The file says the NAMES of the module's permissions, the KIND of each and, in the optional
  `routes` list (T-4646), the permission each of the module's routes needs. A route is
  `{"method", "path", "permission"}`: the path is relative to the module's mount
  `/modules/<id>`, so a file can only name its own routes. The permission must be one the same
  file declares, except on a `"scope": "resolver"` row (below), which may name a permission the
  module's manifest declares. A route no file and no manifest declares is refused at request time.

  What a kind means is decided in the core, the same for all modules:

    * `ordinary` -- as a permission in a manifest: the company administrator has it.
    * `restricted` -- nobody has it at the start, the administrators too; the company
      administrator may give it to a role of the company (`Authorization.grantable/0`). The
      grants are stored in the module's own `tenant_modules.settings` under `grants_key`.
    * `"concealed": true` -- optional, on either kind: a refused caller is told "not found".

  Two optional keys say what scope the core's route walk (`Letflow.Api.RouteScope`) expects of
  the module's routes (T-4680). Each has one allowed value:

    * `"scope": "resolver"` on a route -- the module's router mounts the route with a scope
      resolver (the resolver itself stays in the module). Such an entry may name a permission the
      file does not declare: then it is a row about a route the module's manifest already declares,
      with the same permission (`Catalog.validate_access/3` checks it), and it adds no policy.
    * `"scope": "tenant_wide"` on the file -- every route under the module's mount must be
      `:tenant_wide`.

  The kinds are a closed list. There is no key for a role: a module never decides who gets
  its permissions. Anything the parser does not know is refused.

  Pure: `parse/1` takes the text and returns the names as strings; it creates no atom, whatever
  the text says. `Letflow.Modules.Catalog` reads the files when it is compiled, makes the atoms
  of the checked-in names there, and a file that does not parse stops the build.
  """

  @kinds %{"ordinary" => :ordinary, "restricted" => :restricted}
  @top_keys ["format", "grants_key", "permissions", "routes", "scope"]
  @entry_keys ["name", "kind", "concealed"]
  @route_keys ["method", "path", "permission", "scope"]
  @methods ["GET", "POST", "PUT", "PATCH", "DELETE"]
  @path_format ~r/\A(\/:?[a-z][a-z0-9_-]*)+\z/
  @name_format ~r/\A[A-Z][A-Za-z0-9]{0,63}\z/
  @key_format ~r/\A[a-z][a-z0-9_]{0,63}\z/

  @type kind :: :ordinary | :restricted
  @type permission :: %{name: String.t(), kind: kind(), concealed: boolean()}
  @type route :: %{
          required(:method) => String.t(),
          required(:path) => String.t(),
          required(:permission) => String.t(),
          optional(:scope) => :resolver
        }
  @type t :: %{
          grants_key: String.t() | nil,
          permissions: [permission()],
          routes: [route()],
          tenant_wide: boolean()
        }

  @doc "Parses the text of an `access.json`; `{:error, {rule, detail}}` names what is wrong."
  @spec parse(String.t()) :: {:ok, t()} | {:error, {atom(), term()}}
  def parse(text) when is_binary(text) do
    with {:ok, %{} = doc} <- decode(text),
         :ok <- known_keys(doc, @top_keys),
         :ok <- format(doc),
         {:ok, tenant_wide} <- tenant_wide(Map.fetch(doc, "scope")),
         {:ok, permissions} <- permissions(Map.get(doc, "permissions")),
         {:ok, grants_key} <- grants_key(Map.get(doc, "grants_key"), permissions),
         {:ok, routes} <- routes(Map.get(doc, "routes", []), permissions) do
      {:ok,
       %{
         grants_key: grants_key,
         permissions: permissions,
         routes: routes,
         tenant_wide: tenant_wide
       }}
    end
  end

  defp tenant_wide(:error), do: {:ok, false}
  defp tenant_wide({:ok, "tenant_wide"}), do: {:ok, true}
  defp tenant_wide({:ok, other}), do: {:error, {:access_invalid_scope, other}}

  defp routes(entries, permissions) when is_list(entries) do
    names = Enum.map(permissions, & &1.name)

    entries
    |> Enum.reduce_while({:ok, []}, fn entry, {:ok, acc} ->
      with {:ok, route} <- route(entry, names),
           false <- Enum.any?(acc, &(&1.method == route.method and &1.path == route.path)) do
        {:cont, {:ok, [route | acc]}}
      else
        true -> {:halt, {:error, {:access_duplicate_route, {entry["method"], entry["path"]}}}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp routes(other, _permissions), do: {:error, {:access_invalid_routes, other}}

  defp route(%{"method" => method, "path" => path, "permission" => permission} = entry, names) do
    with :ok <- known_keys(entry, @route_keys),
         {:ok, scope} <- route_scope(Map.fetch(entry, "scope")),
         :ok <- route_permission_name(scope, permission) do
      cond do
        method not in @methods ->
          {:error, {:access_invalid_route_method, method}}

        not (is_binary(path) and byte_size(path) <= 256 and Regex.match?(@path_format, path)) or
            String.starts_with?(path, "/modules/") ->
          {:error, {:access_invalid_route_path, path}}

        scope == %{} and permission not in names ->
          {:error, {:access_undeclared_route_permission, permission}}

        true ->
          {:ok, Map.merge(scope, %{method: method, path: path, permission: permission})}
      end
    end
  end

  defp route(entry, _names), do: {:error, {:access_invalid_route, entry}}

  defp route_scope(:error), do: {:ok, %{}}
  defp route_scope({:ok, "resolver"}), do: {:ok, %{scope: :resolver}}
  defp route_scope({:ok, other}), do: {:error, {:access_invalid_route_scope, other}}

  # Without a scope the permission must be one of the file's, whose names are already checked.
  defp route_permission_name(scope, _permission) when scope == %{}, do: :ok
  defp route_permission_name(_scope, permission), do: name(permission)

  defp decode(text) do
    case Jason.decode(text) do
      {:ok, %{} = doc} -> {:ok, doc}
      _other -> {:error, {:access_not_an_object, nil}}
    end
  end

  defp known_keys(map, allowed) do
    case Map.keys(map) -- allowed do
      [] -> :ok
      [key | _] -> {:error, {:access_unknown_key, key}}
    end
  end

  defp format(%{"format" => 1}), do: :ok
  defp format(doc), do: {:error, {:access_unsupported_format, Map.get(doc, "format")}}

  defp permissions(entries) when is_list(entries) do
    entries
    |> Enum.reduce_while({:ok, []}, fn entry, {:ok, acc} ->
      with {:ok, permission} <- permission(entry),
           false <- Enum.any?(acc, &(&1.name == permission.name)) do
        {:cont, {:ok, [permission | acc]}}
      else
        true -> {:halt, {:error, {:access_duplicate_permission, entry["name"]}}}
        error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp permissions(other), do: {:error, {:access_invalid_permissions, other}}

  defp permission(%{"name" => name, "kind" => kind} = entry) do
    concealed = Map.get(entry, "concealed", false)

    with :ok <- known_keys(entry, @entry_keys),
         :ok <- name(name),
         {:ok, kind} <- kind(kind),
         :ok <- concealed(concealed) do
      {:ok, %{name: name, kind: kind, concealed: concealed}}
    end
  end

  defp permission(entry), do: {:error, {:access_invalid_permission, entry}}

  defp name(name) do
    if is_binary(name) and byte_size(name) <= 64 and Regex.match?(@name_format, name),
      do: :ok,
      else: {:error, {:access_invalid_permission_name, name}}
  end

  defp kind(kind) do
    case Map.fetch(@kinds, kind) do
      {:ok, atom} -> {:ok, atom}
      :error -> {:error, {:access_unknown_kind, kind}}
    end
  end

  defp concealed(value) when is_boolean(value), do: :ok
  defp concealed(value), do: {:error, {:access_invalid_concealed, value}}

  # A restricted permission is granted to a role, so the file must say where the grants live.
  defp grants_key(key, permissions) do
    restricted? = Enum.any?(permissions, &(&1.kind == :restricted))

    cond do
      is_nil(key) and not restricted? -> {:ok, nil}
      is_binary(key) and Regex.match?(@key_format, key) -> {:ok, key}
      true -> {:error, {:access_invalid_grants_key, key}}
    end
  end
end
