defmodule Letflow.Api.TenantCustomRoles do
  @moduledoc """
  T-4693 (tenant-defined roles 1/3, owner decision 15 Dec 2026, standard RBAC): the ONE reader and
  writer of the tenant table `tenant_custom_roles`.

  A custom role is NOT a `Letflow.Api.Authorization.role()` atom: the closed role list is unchanged.
  It is a NAMED BUNDLE of permissions. A group is bound to its name through the ordinary role
  registry (`tenant_role`, kind `:platform_role`), a user reaches it through that group, and the
  request edge (`Letflow.Plugs.Authorize`) turns the names a user holds into
  `AccessContext.user_grants`, which `Authorization.evaluate_access/2` checks next to the role
  matrix.

  Decisions (standard RBAC practice):

    * the bundle is clamped to `Authorization.grantable_custom/0` -- ON WRITE (an atom outside the
      closed list is REFUSED, never dropped silently into a wider or different role) and ON READ
      (`grants_for/2` clamps again, so a row written by other means can never widen);
    * the name follows the role registry's name rules and may not be a built-in role name (trimmed
      and case folded) nor any `tenant_role` name already in use (`tenant_role.name` is unique; a
      process-routing role name is refused here, and the registry refuses the reverse);
    * the name is immutable: `update/4` changes the bundle only;
    * a role bound to a group cannot be deleted (`:role_in_use`): unbind first;
    * every write has one audit line (`tenant_custom_role.changed`, before and after state);
    * resolution fails closed: a read error, a missing row or an unknown name is NO permission.

  The routes (`/tenant/custom-roles`, slice 2) call this module.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Api.Authorization
  alias Letflow.Api.TenantCustomRoles.Row
  alias Letflow.Audit
  alias Letflow.Identity.RoleRegistry
  alias Letflow.Identity.TenantRole
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  require Logger

  @type item :: %{name: String.t(), permissions: [String.t()]}
  @type actor :: %{required(:user_id) => term(), optional(:trace_id) => term()}
  @type error ::
          :invalid_role_name
          | :name_is_a_built_in_role
          | :name_in_use
          | :role_not_found
          | :role_in_use
          | :invalid_permissions
          | {:permission_not_grantable, [String.t()]}

  @doc "Every custom role of the tenant, by name."
  @spec list(String.t()) :: [item()]
  def list(prefix) when is_binary(prefix) do
    Repo.all(from(r in Row, order_by: r.name), prefix: prefix) |> Enum.map(&item/1)
  end

  @spec get(String.t(), String.t()) :: {:ok, item()} | {:error, :role_not_found}
  def get(prefix, name) when is_binary(prefix) and is_binary(name) do
    case Repo.get_by(Row, [name: name], prefix: prefix) do
      nil -> {:error, :role_not_found}
      row -> {:ok, item(row)}
    end
  end

  @doc "Does the tenant hold a custom role of exactly this name? (Used by the role registry.)"
  @spec exists?(String.t(), String.t()) :: boolean()
  def exists?(prefix, name) when is_binary(prefix) and is_binary(name),
    do: Repo.exists?(from(r in Row, where: r.name == ^name), prefix: prefix)

  @spec create(String.t(), String.t(), term(), actor()) :: {:ok, item()} | {:error, error()}
  def create(prefix, name, permissions, actor) when is_binary(prefix) do
    transact(prefix, fn ->
      with :ok <- check_name(prefix, name),
           {:ok, bundle} <- check_permissions(permissions) do
        {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(prefix)

        row =
          Repo.insert!(
            %Row{tenant_id: tenant_id, name: name, permissions: bundle},
            prefix: prefix
          )

        audit!(prefix, row.id, nil, row, actor)
        item(row)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @spec update(String.t(), String.t(), term(), actor()) :: {:ok, item()} | {:error, error()}
  def update(prefix, name, permissions, actor) when is_binary(prefix) and is_binary(name) do
    transact(prefix, fn ->
      with {:ok, row} <- fetch_row(prefix, name),
           {:ok, bundle} <- check_permissions(permissions) do
        new = row |> Ecto.Changeset.change(permissions: bundle) |> Repo.update!(prefix: prefix)
        audit!(prefix, row.id, row, new, actor)
        item(new)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Deletes a custom role. Refused with `:role_in_use` while a group is bound to it, unless
  `unbind: true`: then the binding is removed in the same transaction and the audit line says so
  (`after_state` = `%{deleted: true, unbound_groups: n}`).
  """
  @spec delete(String.t(), String.t(), actor(), keyword()) :: {:ok, item()} | {:error, error()}
  def delete(prefix, name, actor, opts \\ []) when is_binary(prefix) and is_binary(name) do
    unbind? = Keyword.get(opts, :unbind, false) == true

    transact(prefix, fn ->
      with {:ok, row} <- fetch_row(prefix, name),
           {:ok, unbound} <- release_bindings(prefix, name, unbind?) do
        Repo.delete!(row, prefix: prefix)
        after_state = if unbound > 0, do: %{deleted: true, unbound_groups: unbound}, else: nil
        audit!(prefix, row.id, row, after_state, actor)
        item(row)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  The permissions the user gets from the tenant-defined roles among `role_strings` (the names the
  request holds: built-in names are skipped, so no query is made for a user with built-in roles
  only). Clamped to `Authorization.grantable_custom/0`, unioned, sorted. FAILS CLOSED: a read
  error or an unknown name gives no permission.
  """
  @spec grants_for(term(), term()) :: [atom()]
  def grants_for(role_strings, prefix) when is_list(role_strings) and is_binary(prefix) do
    names =
      role_strings
      |> Enum.filter(&(is_binary(&1) and not Authorization.builtin_role_name?(&1)))
      |> Enum.uniq()

    if names == [] do
      []
    else
      from(r in Row, where: r.name in ^names, select: r.permissions)
      |> Repo.all(prefix: prefix)
      |> List.flatten()
      |> Authorization.sanitize_custom()
    end
  rescue
    _db_error in [Postgrex.Error, DBConnection.ConnectionError, Ecto.QueryError] ->
      Logger.warning("tenant_custom_roles_read_failed")
      []
  end

  def grants_for(_role_strings, _prefix), do: []

  # --- internals ---

  defp fetch_row(prefix, name) do
    case Repo.one(from(r in Row, where: r.name == ^name, lock: "FOR UPDATE"), prefix: prefix) do
      nil -> {:error, :role_not_found}
      row -> {:ok, row}
    end
  end

  defp check_name(prefix, name) do
    cond do
      not is_binary(name) ->
        {:error, :invalid_role_name}

      RoleRegistry.validate_role_name(name) != :ok ->
        {:error, :invalid_role_name}

      String.trim(name) != name ->
        {:error, :invalid_role_name}

      Authorization.builtin_role_name?(name) ->
        {:error, :name_is_a_built_in_role}

      exists?(prefix, name) ->
        {:error, :name_in_use}

      Repo.exists?(from(t in TenantRole, where: t.name == ^name), prefix: prefix) ->
        {:error, :name_in_use}

      true ->
        :ok
    end
  end

  # `{:ok, n}`: n bindings were removed (unbind) or none existed; refused while bound otherwise.
  defp release_bindings(prefix, name, unbind?) do
    query = from(t in TenantRole, where: t.name == ^name)

    cond do
      not Repo.exists?(query, prefix: prefix) ->
        {:ok, 0}

      unbind? ->
        {n, _} = Repo.delete_all(query, prefix: prefix)
        {:ok, n}

      true ->
        {:error, :role_in_use}
    end
  end

  @doc "Per custom role name, the number of groups bound to it (`tenant_role.name` is unique: 0 or 1)."
  @spec bound_counts(String.t()) :: %{String.t() => non_neg_integer()}
  def bound_counts(prefix) when is_binary(prefix) do
    from(t in TenantRole,
      join: r in Row,
      on: r.name == t.name,
      group_by: t.name,
      select: {t.name, count(t.id)}
    )
    |> Repo.all(prefix: prefix)
    |> Map.new()
  end

  # Refuses (never silently widens or narrows) a bundle that carries anything outside the closed list.
  defp check_permissions(list) when is_list(list) do
    names = Enum.map(list, &permission_name/1)
    allowed = Enum.map(Authorization.grantable_custom(), &Atom.to_string/1)

    cond do
      Enum.any?(names, &is_nil/1) -> {:error, :invalid_permissions}
      (bad = Enum.uniq(names) -- allowed) != [] -> {:error, {:permission_not_grantable, bad}}
      true -> {:ok, Enum.filter(allowed, &(&1 in names))}
    end
  end

  defp check_permissions(_other), do: {:error, :invalid_permissions}

  defp permission_name(p) when is_binary(p), do: p
  defp permission_name(p) when is_atom(p) and not is_nil(p), do: Atom.to_string(p)
  defp permission_name(_other), do: nil

  defp item(%Row{} = row) do
    allowed = Authorization.grantable_custom() |> Enum.map(&Atom.to_string/1)
    %{name: row.name, permissions: Enum.filter(allowed, &(&1 in row.permissions))}
  end

  defp row_state(nil), do: nil
  defp row_state(%{deleted: true} = state), do: state
  defp row_state(%Row{} = row), do: %{name: row.name, permissions: row.permissions}

  defp audit!(prefix, row_id, old, new, actor) do
    {:ok, _} =
      Ecto.Multi.new()
      |> Audit.append_multi(
        :audit,
        %{
          actor_id: actor.user_id,
          action: "tenant_custom_role.changed",
          resource_type: "tenant_custom_role",
          resource_id: row_id,
          before_state: row_state(old),
          after_state: row_state(new),
          trace_id: Map.get(actor, :trace_id)
        },
        prefix
      )
      |> Repo.transaction()

    :ok
  end

  # One writer at a time per tenant: the name checks read two tables.
  defp transact(prefix, fun) do
    Repo.transaction(fn ->
      Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", ["tenant_custom_roles:" <> prefix])

      fun.()
    end)
  end
end
