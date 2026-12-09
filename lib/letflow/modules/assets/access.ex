defmodule Letflow.Modules.Assets.Access do
  @moduledoc """
  GH #3892 / REQ-750: the guard of the asset card write routes. `check/1` returns
  `{:ok, %{prefix: prefix, actor_id: uuid}}` only when the principal is an interactive OIDC user (an
  API token is a different kind), holds `AssetsCardWrite` through one of its roles, and the permission
  is granted tenant-wide (`Letflow.Api.Scope.allowed_set/2` is `{:ok, :all}`). Everything else, a scope
  error included (`ScopeSetError` fails closed, INV-8), is `:error`, which the router turns into the
  404 of a tenant without the module (INV-5). The `authz_*` macro of the router has already answered
  403 to a caller whose roles do not hold the permission at all.

  The tenant is `principal.prefix`, derived from the token by the plug stack, never from the request.
  Same shape as `Letflow.Modules.Stock.Access`, fixed to one permission. The body is
  `Letflow.Api.ModuleGuard.check/2` (CORE slice S8).
  """

  alias Letflow.Api.ModuleGuard

  @permission :AssetsCardWrite

  @doc """
  GH #3890 / #3891 (C10): the guard of the document routes, same body as `Stock.Access.check/2`.
  `purpose` is `:read` (`AssetsRead`), `:post` (`AssetsPost`), `:reverse` (`AssetsReverse`),
  `:count_order` (`AssetsCountOrder`, REQ-816), `:count_record` (`AssetsCountRecord`, K2) or
  `:approve` (`AssetsApprove`, T-2506) or `:withdraw` (`AssetsWithdraw`, T-3663). A scoped principal
  and an API token get `:error` (the 404 of a tenant without the module): scoped posting is not built.
  """
  @spec permission(:read | :post | :reverse | :count_order | :count_record | :approve | :withdraw) ::
          atom()
  def permission(:read), do: :AssetsRead
  def permission(:post), do: :AssetsPost
  def permission(:reverse), do: :AssetsReverse
  def permission(:count_order), do: :AssetsCountOrder
  def permission(:count_record), do: :AssetsCountRecord
  def permission(:approve), do: :AssetsApprove
  def permission(:withdraw), do: :AssetsWithdraw

  @spec check(
          Plug.Conn.t(),
          :read | :post | :reverse | :count_order | :count_record | :approve | :withdraw
        ) ::
          {:ok, %{prefix: String.t(), actor_id: String.t()}} | :error
  def check(%Plug.Conn{} = conn, purpose)
      when purpose in [:read, :post, :reverse, :count_order, :count_record, :approve, :withdraw],
      do: guard(conn, permission(purpose))

  @spec check(Plug.Conn.t()) :: {:ok, %{prefix: String.t(), actor_id: String.t()}} | :error
  def check(%Plug.Conn{} = conn), do: guard(conn, @permission)

  defp guard(conn, permission), do: ModuleGuard.check(conn, permission)
end
