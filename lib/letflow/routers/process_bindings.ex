defmodule Letflow.Routers.ProcessBindings do
  @moduledoc """
  The process binding routes, mounted at `/process-bindings` by `Letflow.Plugs.ApiPipeline`
  (T-4861, process binding B2, owner OK D-253; design `docs/bp/tenant-process-binding.md` section 5,
  function 4).

  | Route | Policy key -> permission | Scope class | Answers |
  |---|---|---|---|
  | `GET /` | `:ProcessBindingsManage` | `:tenant_wide` | 200 `{"items": [...]}` (the bound keys, by key) |
  | `PUT /:standard_key` (body `definition_id`, `reason`, `based_on_version`) | `:ProcessBindingsManage` | `:tenant_wide` | 200 item; 404 unknown key or unknown/foreign copy; 422 `invalid_body` / `invalid_reason` / `locked_node_changed` / `copy_not_of_this_key` |
  | `DELETE /:standard_key` | `:ProcessBindingsManage` | `:tenant_wide` | 200 item (the removed binding); 404 no binding for the key |

  Each item is exactly `standard_key`, `definition_id`, `based_on_key`, `based_on_version`, `changed_by`,
  `changed_at`, `reason`. The handler checks, first, an interactive credential (`:oidc`) and
  `:ProcessBindingsManage` tenant-wide (`Letflow.Api.Scope.require_tenant_wide/2`); every refusal answers the
  same 403 `insufficient permissions` body (INV-5). A key that no module's stamped definition names and a
  copy id that is not this tenant's answer the same 404 (INV-5). The tenant comes only from the DB-resolved
  `scoped_opts` (INV-1); no route takes a tenant identifier (INV-10). `Bindings.bind/4` and `unbind/3`
  write the row and the audit entry in one `Ecto.Multi`. A body that is not a JSON object is refused 422
  `invalid_body` before any key is read (INV-8). The submitted reason is never echoed.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.Api.Scope
  alias Letflow.Definitions.Bindings

  authz_get "/", :ProcessBindingsManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      Response.ok(conn, %{"items" => Enum.map(Bindings.list(prefix(conn)), &item/1)})
    end)
  end

  authz_put "/:standard_key", :ProcessBindingsManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      case body(conn) do
        %{} = attrs ->
          case Bindings.bind(prefix(conn), conn.params["standard_key"], attrs, actor(conn)) do
            {:ok, saved} -> Response.ok(conn, item(saved))
            {:error, reason} -> reply_error(conn, reason)
          end

        _not_an_object ->
          Response.unprocessable(conn, "invalid_body")
      end
    end)
  end

  authz_delete "/:standard_key", :ProcessBindingsManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      case Bindings.unbind(prefix(conn), conn.params["standard_key"], actor(conn)) do
        {:ok, removed} -> Response.ok(conn, item(removed))
        {:error, reason} -> reply_error(conn, reason)
      end
    end)
  end

  authz_unmatched(:ordinary)

  defp guarded(conn, fun) do
    with true <- Map.get(conn.assigns.auth_context, :credential) == :oidc,
         {:ok, conn} <- Scope.require_tenant_wide(conn, :ProcessBindingsManage) do
      fun.(conn)
    else
      _ -> Response.forbidden(conn, "insufficient permissions")
    end
  end

  defp actor(conn), do: %{user_id: conn.assigns.auth_context.user_id, trace_id: nil}

  defp item(row) do
    %{
      "standard_key" => row.standard_key,
      "definition_id" => row.definition_id,
      "based_on_key" => row.based_on_key,
      "based_on_version" => row.based_on_version,
      "changed_by" => row.changed_by,
      "changed_at" => row.changed_at,
      "reason" => row.reason
    }
  end

  # Fixed text per reason: the submitted text is never echoed.
  defp reply_error(conn, :not_found), do: Response.not_found(conn)

  defp reply_error(conn, code) when code in [:locked_node_changed, :copy_not_of_this_key],
    do: Response.unprocessable(conn, Atom.to_string(code))

  defp reply_error(conn, {:invalid, %Ecto.Changeset{errors: errors}}) do
    if Keyword.has_key?(errors, :reason),
      do: Response.unprocessable(conn, "invalid_reason"),
      else: Response.unprocessable(conn, "invalid_body")
  end

  defp reply_error(conn, _other), do: Response.internal_error(conn)

  # A JSON array or scalar arrives as `"_json"`; a body that is not an object is `nil`.
  defp body(conn) do
    case conn.body_params do
      %{"_json" => _} -> nil
      %{} = params -> params
      _ -> nil
    end
  end

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
end
