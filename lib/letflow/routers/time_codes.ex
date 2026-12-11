defmodule Letflow.Routers.TimeCodes do
  @moduledoc """
  The time-code table routes, mounted at `/time-codes` by `Letflow.Plugs.ApiPipeline`
  (HR build slice 5, B2, T-4401, D-276; design `docs/bp/hr/codes-table.md` section 5; BP-PLATFORM-51/52).

  | Route | Policy key -> permission | Scope class | Answers |
  |---|---|---|---|
  | `GET /` | `:TimeCodesManage` | `:tenant_wide` | 200 `{"items": [...]}` (every system kind) |
  | `PUT /:kind` (body `code`, `legend`, `counts_as_worked`, `in_totals`; keys left out keep the effective value) | `:TimeCodesManage` | `:tenant_wide` | 200 item; 422 `time_kind_unknown` / `time_code_invalid` / `time_code_taken` / `time_legend_too_long` / `time_code_required_for_totals` with `field` (and `other_kind` for `time_code_taken`) |
  | `DELETE /:kind` (back to the country default) | `:TimeCodesManage` | `:tenant_wide` | 200 item (the default row); 422 `time_kind_unknown` |

  Each item is exactly `kind`, `code`, `legend`, `counts_as_worked`, `in_totals`, `source`
  (`default` or `tenant`). The handler checks, first, an interactive credential (`:oidc`) and
  `:TimeCodesManage` tenant-wide (`Letflow.Api.Scope.require_tenant_wide/2`); every refusal answers the
  same 403 `insufficient permissions` body (INV-5). The tenant comes only from the DB-resolved
  `scoped_opts` (INV-1); no route takes a tenant identifier (INV-10). The table is configuration, not
  personal data: nothing is masked (D-277).
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.Api.Scope
  alias Letflow.TimeCodes

  authz_get "/", :TimeCodesManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      Response.ok(conn, %{"items" => Enum.map(TimeCodes.table(prefix(conn)), &item/1)})
    end)
  end

  authz_put "/:kind", :TimeCodesManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      case TimeCodes.put_row(prefix(conn), conn.params["kind"], body(conn), actor(conn)) do
        {:ok, saved} -> Response.ok(conn, item(saved))
        {:error, reason} -> reply_error(conn, reason)
      end
    end)
  end

  authz_delete "/:kind", :TimeCodesManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      case TimeCodes.reset_row(prefix(conn), conn.params["kind"], actor(conn)) do
        {:ok, saved} -> Response.ok(conn, item(saved))
        {:error, reason} -> reply_error(conn, reason)
      end
    end)
  end

  authz_unmatched(:ordinary)

  defp guarded(conn, fun) do
    with true <- Map.get(conn.assigns.auth_context, :credential) == :oidc,
         {:ok, conn} <- Scope.require_tenant_wide(conn, :TimeCodesManage) do
      fun.(conn)
    else
      _ -> Response.forbidden(conn, "insufficient permissions")
    end
  end

  defp actor(conn), do: %{user_id: conn.assigns.auth_context.user_id, trace_id: nil}

  defp item(i) do
    %{
      "kind" => i.kind,
      "code" => i.code,
      "legend" => i.legend,
      "counts_as_worked" => i.counts_as_worked,
      "in_totals" => i.in_totals,
      "source" => Atom.to_string(i.source)
    }
  end

  @codes [
    :time_kind_unknown,
    :time_code_invalid,
    :time_code_taken,
    :time_legend_too_long,
    :time_code_required_for_totals
  ]

  # Fixed text per reason plus the field name; the submitted text is never echoed.
  defp reply_error(conn, {reason, field}) when reason in @codes and is_binary(field),
    do: Response.unprocessable_with(conn, Atom.to_string(reason), %{"field" => field})

  defp reply_error(conn, {:time_code_taken, field, other})
       when is_binary(field) and is_binary(other),
       do:
         Response.unprocessable_with(conn, "time_code_taken", %{
           "field" => field,
           "other_kind" => other
         })

  defp reply_error(conn, _other), do: Response.internal_error(conn)

  defp body(conn) do
    case conn.body_params do
      %{} = params -> Map.delete(params, "_json")
      _ -> %{}
    end
  end

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
end
