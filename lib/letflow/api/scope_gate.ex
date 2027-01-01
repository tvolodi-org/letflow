defmodule Letflow.Api.ScopeGate do
  @moduledoc """
  The ONLY conn-level entry through which a handler applies the caller's scope (a handler of a
  `:filter` or `{:resolver, _}` route, and the one shaped `:self_service` handler, `GET
  /entities/definitions/active/:name`, SEC-526-R01) (REQ-518 PR 2c-i-b / GH #2535; design
  `lib/letflow/design/req518-compiler-scope-filter.md` 3.5, decision 0051 D6).

    * `scope_set/2` -- the caller's expanded allowed node set for the route's permission, as
      `t:Letflow.Entities.Query.Types.scope_set/0`, for `Letflow.Entities.Query.Compiler`;
    * `resource_allowed?/3` -- one resource's allow/deny (`Letflow.Api.Scope.allowed?/3`);
    * `mode/1` -- the per-request scope-enforcement mode;
    * `scope_set_for_holders/3` (roles stage 0 S0-2; `scope_set_for_role/3` before) and `f1_principal/2`
      -- the task approver rule F1 (REQ-518 PR 2d, design C.2 to C.4): the set of the roles holding
      one permission, and the principal the engine path re-checks.

  ## Not `on` means no read

  `Letflow.Plugs.AuthPipeline` stores the tenant's mode in `auth_context.scope_enforcement`.
  Unless it is `:on` (`:off`, `:shadow`, key absent) the functions return `:all` / `true` and
  issue NO query, so behaviour for a tenant that is not `on` is byte-identical to today.

  ## The "scope applied" marker and the conn

  Every call sets `conn.private[:letflow_scope_applied]`. `Letflow.Api.Scope.Enforce` registers a
  before-send check on `:filter` and `{:resolver, _}` routes that turns a 2xx response sent
  WITHOUT the marker into the detail-free 500 (REQ-518 SEC ruling R-4). That check is DETECTIVE
  only: it detects a handler that omitted the gate; it does not make a response safe, and the
  marker proves "gate called", not "result applied". Handlers must therefore continue with the
  conn these functions RETURN: it is the conn that is finally sent, and a handler that drops it
  loses the marker and gets a (fail-closed) false 500.

  ## Memo

  The set is memoised in `conn.private` per permission, so a request reads the allowed node set
  at most once however often the gate is called (AC 5). Grants themselves are the existing
  per-request memo of `Letflow.Api.Scope.principal_from_conn/1`.

  ## Failure is loud (INV-8, SEC C-1 and F-1)

  A failure while computing the set -- `Letflow.Api.Scope.ScopeSetError` from the node
  expansion, or ANY other raise, exit or throw (for example a database error from the grants or
  node reads) -- is re-raised as `ScopeSetError`, which `Letflow.Plugs.ApiPipeline` answers with
  the detail-free 500. One constant log line `scope_set_failed reason=<atom>` per occurrence (no
  ids, no tenant, no values). Never `:all`, never a partial set, never a silent `:none`.
  """

  alias Letflow.Api.Authorization
  alias Letflow.Api.Scope
  alias Letflow.Api.Scope.ScopeSetError
  alias Letflow.Entities.Query.Types

  require Logger

  @marker :letflow_scope_applied
  @memo :letflow_scope_sets

  @doc """
  Whether a `scope_set/2` or `resource_allowed?/3` call marked this conn. The single owner of the
  marker key; `Letflow.Api.Scope.Enforce` reads it only through this function.
  """
  @spec applied?(Plug.Conn.t()) :: boolean()
  def applied?(%Plug.Conn{} = conn), do: Map.get(conn.private, @marker) == true

  @doc "The per-request scope-enforcement mode (`:off` when the context or key is absent)."
  @spec mode(Plug.Conn.t()) :: :off | :shadow | :on
  def mode(%Plug.Conn{} = conn) do
    case conn.assigns |> Map.get(:auth_context, %{}) |> Map.get(:scope_enforcement) do
      :on -> :on
      :shadow -> :shadow
      _off_or_absent -> :off
    end
  end

  @doc """
  The caller's allowed node set for the permission of `policy_key` (see the moduledoc). Not `on`
  -> `{conn, :all}` with no query. `:on` -> `Letflow.Api.Scope.allowed_set/2` (a request without
  a principal gets `:none`).
  """
  @spec scope_set(Plug.Conn.t(), policy_key :: atom()) :: {Plug.Conn.t(), Types.scope_set()}
  def scope_set(%Plug.Conn{} = conn, policy_key) when is_atom(policy_key) do
    conn = Plug.Conn.put_private(conn, @marker, true)

    case mode(conn) do
      :on -> memoised_set(conn, Authorization.required_permission(policy_key))
      _not_on -> {conn, :all}
    end
  end

  @doc """
  Whether the caller may act on `resource_scope` under the permission of `policy_key`
  (`Letflow.Api.Scope.allowed?/3`). Not `on` -> `{conn, true}` with no query; no principal ->
  `false`.
  """
  @spec resource_allowed?(Plug.Conn.t(), policy_key :: atom(), Scope.resource_scope()) ::
          {Plug.Conn.t(), boolean()}
  def resource_allowed?(%Plug.Conn{} = conn, policy_key, resource_scope)
      when is_atom(policy_key) do
    conn = Plug.Conn.put_private(conn, @marker, true)

    case mode(conn) do
      :on ->
        permission = Authorization.required_permission(policy_key)

        guarded(fn ->
          case Scope.principal_from_conn(conn) do
            {:ok, conn, principal} ->
              decision = Scope.allowed?(principal, permission, resource_scope)
              {conn, match?({:allow, _basis}, decision)}

            {:error, :no_principal} ->
              {conn, false}
          end
        end)

      _not_on ->
        {conn, true}
    end
  end

  @doc """
  REQ-518 PR 2d (design C.2, C.3): the allowed node set for the approver rule F1. Not `on` ->
  `{conn, :all}` with no query. `:on` -> `:all` when the caller holds the route permission of
  `policy_key` tenant-wide (the RA-13 exemption, predicate exactly
  `Letflow.Api.Scope.allowed?(principal, permission, :tenant_wide)`, nothing role-name based);
  otherwise `Letflow.Api.Scope.allowed_set_for_role/2` for the ONE role `role`. A request without
  a principal gets `:none`. Memoised per permission and role; failures are loud like `scope_set/2`.

  No route calls it since roles stage 0 S0-2 (the task routes ask `scope_set_for_holders/3`);
  removed together with the compiled role list (stage 6).
  """
  @spec scope_set_for_role(Plug.Conn.t(), policy_key :: atom(), role :: String.t()) ::
          {Plug.Conn.t(), Types.scope_set()}
  def scope_set_for_role(%Plug.Conn{} = conn, policy_key, role)
      when is_atom(policy_key) and is_binary(role) do
    conn = Plug.Conn.put_private(conn, @marker, true)

    case mode(conn) do
      :on -> memoised_set(conn, {Authorization.required_permission(policy_key), role})
      _not_on -> {conn, :all}
    end
  end

  @doc """
  Roles stage 0 S0-2 (decision 0088): `scope_set_for_role/3` by permission. Same behaviour (not `on`
  -> `{conn, :all}` with no query; RA-13 exemption first), but the grants that count are those of the
  caller's roles holding `holder_permission` (`Letflow.Api.Scope.allowed_set_for_holders/2`), not of
  a role named in code. Memoised per route permission and holder permission.
  """
  @spec scope_set_for_holders(Plug.Conn.t(), policy_key :: atom(), holder_permission :: atom()) ::
          {Plug.Conn.t(), Types.scope_set()}
  def scope_set_for_holders(%Plug.Conn{} = conn, policy_key, holder_permission)
      when is_atom(policy_key) and is_atom(holder_permission) do
    conn = Plug.Conn.put_private(conn, @marker, true)

    case mode(conn) do
      :on ->
        memoised_set(
          conn,
          {:holders, Authorization.required_permission(policy_key), holder_permission}
        )

      _not_on ->
        {conn, :all}
    end
  end

  @doc """
  T-1317 / D-093: the allowed node set for `policy_key` computed as if the caller did not hold role
  `excluded` (a role whose grant of the permission is narrower in purpose than the route, such as
  STOREKEEPER's import). Not `on` -> `{conn, :all}`. Without the exclusion the tenant-wide scope of
  that role would widen another role's scoped grant through the union (`Scope.combine/1`).

  No route calls it since roles stage 0 S0-1 (the import route asks for `EntitiesRecordsImportAnyType`
  instead); removed together with the compiled role list (stage 6).
  """
  @spec scope_set_without_role(Plug.Conn.t(), policy_key :: atom(), excluded :: atom()) ::
          {Plug.Conn.t(), Types.scope_set()}
  def scope_set_without_role(%Plug.Conn{} = conn, policy_key, excluded)
      when is_atom(policy_key) and is_atom(excluded) do
    conn = Plug.Conn.put_private(conn, @marker, true)

    case mode(conn) do
      :on ->
        memoised_set(
          conn,
          {:without_role, Authorization.required_permission(policy_key), excluded}
        )

      _not_on ->
        {conn, :all}
    end
  end

  @doc """
  REQ-518 PR 2d (design C.4): the principal the engine path hands to the in-transaction F1
  re-check: `:off` when the tenant is not `on` (the F1 branch is selected ONLY by the
  per-request flag, AC 16, and then no query is issued), `{:enforce, principal}` when it is.
  `on` without a principal fails closed: it raises `ScopeSetError` (detail-free 500), so the
  engine step can never be skipped silently. Marks the conn like `scope_set/2`.
  """
  @spec f1_principal(Plug.Conn.t(), policy_key :: atom()) ::
          {Plug.Conn.t(), Letflow.Tasks.f1()}
  def f1_principal(%Plug.Conn{} = conn, policy_key) when is_atom(policy_key) do
    conn = Plug.Conn.put_private(conn, @marker, true)

    case mode(conn) do
      :on ->
        guarded(fn ->
          case Scope.principal_from_conn(conn) do
            {:ok, conn, principal} -> {conn, {:enforce, principal}}
            {:error, :no_principal} -> fail(:no_principal)
          end
        end)

      _not_on ->
        {conn, :off}
    end
  end

  defp memoised_set(conn, key) do
    memo = Map.get(conn.private, @memo, %{})

    case Map.fetch(memo, key) do
      {:ok, set} ->
        {conn, set}

      :error ->
        {conn, set} = guarded(fn -> compute_set(conn, key) end)
        {Plug.Conn.put_private(conn, @memo, Map.put(memo, key, set)), set}
    end
  end

  defp compute_set(conn, key) do
    case Scope.principal_from_conn(conn) do
      {:ok, conn, principal} ->
        {:ok, set} = set_for(principal, key)
        {conn, set}

      {:error, :no_principal} ->
        {conn, :none}
    end
  end

  defp set_for(principal, {:without_role, permission, excluded}) do
    Scope.allowed_set(%{principal | roles: List.delete(principal.roles, excluded)}, permission)
  end

  defp set_for(principal, {:holders, permission, holder_permission}) do
    case Scope.allowed?(principal, permission, :tenant_wide) do
      {:allow, _basis} -> {:ok, :all}
      {:deny, _reason} -> Scope.allowed_set_for_holders(principal, holder_permission)
    end
  end

  defp set_for(principal, {permission, role}) do
    case Scope.allowed?(principal, permission, :tenant_wide) do
      {:allow, _basis} -> {:ok, :all}
      {:deny, _reason} -> Scope.allowed_set_for_role(principal, role)
    end
  end

  defp set_for(principal, permission), do: Scope.allowed_set(principal, permission)

  # SEC F-1: a database error (or any raise, exit, throw) while reading grants or nodes must
  # give the Letflow detail-free 500, not the server's crash response, so it is re-raised as the
  # one exception `ApiPipeline.handle_errors/2` maps. `ScopeSetError` already logged its line.
  defp guarded(fun) do
    fun.()
  rescue
    e in ScopeSetError -> reraise e, __STACKTRACE__
    _other -> fail(:read_failed)
  catch
    _kind, _reason -> fail(:read_failed)
  end

  defp fail(reason) do
    Logger.error("scope_set_failed reason=#{reason}")
    raise ScopeSetError, reason: reason
  end
end
