defmodule Letflow.Routers.ApprovalRoutes do
  @moduledoc """
  The approval route routes, mounted at `/approval-routes` by `Letflow.Plugs.ApiPipeline`
  (T-4219, BP-PLATFORM-39 part A, owner OK D-253; T-4220: `stages` holds 0..5 ordered stages).

  | Route | Policy key -> permission | Scope class | Answers |
  |---|---|---|---|
  | `GET /` | `:ApprovalRoutesManage` | `:tenant_wide` | 200 `{"items": [...]}` |
  | `PUT /:module` (body `stages` list, `reason` string; replaces the whole route) | `:ApprovalRoutesManage` | `:tenant_wide` | 200 item; 422 `invalid_body` / `invalid_reason` / `unknown_module` / `too_many_stages` / `stage_conflict` / `invalid_stage` / `invalid_how_many` / `unknown_role` / `not_enough_holders` / `unknown_user`; 409 `concurrent_change`; 500 |

  Each item is exactly `module_id`, `installed`, `stages`, `changed_by`, `changed_by_name`, `changed_at`,
  `reason`. The handler checks, first, an interactive credential (`:oidc`) and `:ApprovalRoutesManage`
  tenant-wide (`Letflow.Api.Scope.require_tenant_wide/2`); every refusal answers the same 403
  `insufficient permissions` body (INV-5). The tenant comes only from the DB-resolved `scoped_opts`
  (INV-1); no route takes a tenant identifier (INV-10). The submitted reason and role names are never echoed.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.Api.Scope
  alias Letflow.Approval.Routes

  authz_get "/", :ApprovalRoutesManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      Response.ok(conn, %{"items" => Enum.map(Routes.list(prefix(conn)), &item/1)})
    end)
  end

  authz_put "/:module", :ApprovalRoutesManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      actor = %{user_id: conn.assigns.auth_context.user_id, trace_id: nil}

      case Routes.put_route(prefix(conn), conn.params["module"], body(conn), actor) do
        {:ok, saved} -> Response.ok(conn, item(saved))
        {:error, reason} -> reply_error(conn, reason)
      end
    end)
  end

  authz_unmatched(:ordinary)

  defp guarded(conn, fun) do
    with true <- Map.get(conn.assigns.auth_context, :credential) == :oidc,
         {:ok, conn} <- Scope.require_tenant_wide(conn, :ApprovalRoutesManage) do
      fun.(conn)
    else
      _ -> Response.forbidden(conn, "insufficient permissions")
    end
  end

  defp item(i) do
    %{
      "module_id" => i.module_id,
      "installed" => i.installed,
      "stages" => i.stages,
      "changed_by" => i.changed_by,
      "changed_by_name" => i.changed_by_name,
      "changed_at" => i.changed_at,
      "reason" => i.reason
    }
  end

  @codes [
    :invalid_body,
    :invalid_reason,
    :unknown_module,
    :too_many_stages,
    :stage_conflict,
    :invalid_stage,
    :invalid_how_many,
    :unknown_role,
    :not_enough_holders,
    :unknown_user
  ]

  # Fixed text per reason: the submitted text is never echoed.
  defp reply_error(conn, code) when code in @codes,
    do: Response.unprocessable(conn, Atom.to_string(code))

  defp reply_error(conn, :conflict), do: Response.conflict(conn, "concurrent_change")
  defp reply_error(conn, _other), do: Response.internal_error(conn)

  defp body(conn) do
    case conn.body_params do
      %{} = params -> Map.delete(params, "_json")
      _ -> %{}
    end
  end

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
end
