defmodule Letflow.Routers.Dictionaries do
  @moduledoc """
  The reference dictionary routes, mounted at `/dictionaries` by `Letflow.Plugs.ApiPipeline`
  (T-4745, slice 1 of 3; BP-PLATFORM-68).

  | Route | Policy key -> permission | Scope class | Answers |
  |---|---|---|---|
  | `GET /:dictionary` (`?all=true` lists hidden values too) | `:MyAccessRead` | `:self_service` (ruling `SEC-4745-dictionaries`) | 200 `{"items": [...]}`; `all=true` needs `:TenantSettingsManage` tenant-wide, else 403 |
  | `GET /usage/:dictionary` (T-4788; which module fields use the dictionary) | `:TenantSettingsManage` | `:tenant_wide` | 200 `{"fields": [{"module","entity_type","field"}], "countries": [code]}`; 404 |
  | `GET /:dictionary/:code` (a hidden value stays readable) | `:MyAccessRead` | `:self_service` (ruling `SEC-4745-dictionary-value`) | 200 item; 404 |
  | `POST /:dictionary` (body `code`, `names`, optional `sort`) | `:TenantSettingsManage` | `:tenant_wide` | 201 item; 422 |
  | `PUT /:dictionary/:code` (body `names`, `sort`, `active`; hide = `active: false`) | `:TenantSettingsManage` | `:tenant_wide` | 200 item; 404; 409 `system_value_read_only`; 422 |

  Each item is exactly `dictionary`, `code`, `names` (`kk`, `ru`, `en`), `origin` (`system` | `tenant`),
  `active`, `sort`, `version` (the seed version of a system value, `null` for a tenant value). The tenant
  comes only from the DB-resolved `scoped_opts` (INV-1); no route takes a tenant identifier (INV-10).
  Writers check the permission tenant-wide first and answer one uniform
  403 (INV-5). The dictionary lists are reference data, not secrets; the submitted text is never echoed.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.Api.Scope
  alias Letflow.Dictionaries

  authz_get "/:dictionary", :MyAccessRead, scope: :self_service do
    conn = Plug.Conn.fetch_query_params(conn)

    case wants_all?(conn) do
      false ->
        reply_list(conn, false)

      true ->
        case Scope.require_tenant_wide(conn, :TenantSettingsManage) do
          {:ok, conn} -> reply_list(conn, true)
          {:error, conn, _} -> Response.forbidden(conn, "insufficient permissions")
        end
    end
  end

  # Declared before `/:dictionary/:code`: "usage" is no dictionary, so the path is unambiguous.
  authz_get "/usage/:dictionary", :TenantSettingsManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      case Dictionaries.usage(conn.params["dictionary"]) do
        {:ok, usage} ->
          Response.ok(conn, %{
            "fields" =>
              Enum.map(usage.fields, fn f ->
                %{"module" => f.module, "entity_type" => f.entity_type, "field" => f.field}
              end),
            "countries" => usage.countries
          })

        {:error, _} ->
          Response.not_found(conn)
      end
    end)
  end

  authz_get "/:dictionary/:code", :MyAccessRead, scope: :self_service do
    case Dictionaries.get(prefix(conn), conn.params["dictionary"], conn.params["code"]) do
      {:ok, value} -> Response.ok(conn, item(value))
      {:error, _} -> Response.not_found(conn)
    end
  end

  authz_post "/:dictionary", :TenantSettingsManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      case Dictionaries.create(prefix(conn), conn.params["dictionary"], body(conn), actor(conn)) do
        {:ok, value} -> Response.created(conn, item(value))
        {:error, reason} -> reply_error(conn, reason)
      end
    end)
  end

  authz_put "/:dictionary/:code", :TenantSettingsManage, scope: :tenant_wide do
    guarded(conn, fn conn ->
      case Dictionaries.update(
             prefix(conn),
             conn.params["dictionary"],
             conn.params["code"],
             body(conn),
             actor(conn)
           ) do
        {:ok, value} -> Response.ok(conn, item(value))
        {:error, reason} -> reply_error(conn, reason)
      end
    end)
  end

  authz_unmatched(:ordinary)

  defp reply_list(conn, all?) do
    case Dictionaries.list(prefix(conn), conn.params["dictionary"], all: all?) do
      {:ok, values} -> Response.ok(conn, %{"items" => Enum.map(values, &item/1)})
      {:error, _} -> Response.not_found(conn)
    end
  end

  defp wants_all?(conn),
    do: Plug.Conn.fetch_query_params(conn).params["all"] in ["true", "1"]

  defp guarded(conn, fun) do
    case Scope.require_tenant_wide(conn, :TenantSettingsManage) do
      {:ok, conn} -> fun.(conn)
      {:error, conn, _} -> Response.forbidden(conn, "insufficient permissions")
    end
  end

  defp actor(conn), do: %{user_id: conn.assigns.auth_context.user_id, trace_id: nil}

  defp item(v) do
    %{
      "dictionary" => v.dictionary,
      "code" => v.code,
      "names" => v.names,
      "origin" => Atom.to_string(v.origin),
      "active" => v.active,
      "sort" => v.sort,
      "version" => v.version
    }
  end

  @codes [
    :value_code_invalid,
    :value_code_taken,
    :value_names_invalid,
    :value_sort_invalid,
    :value_body_invalid
  ]

  defp reply_error(conn, :system_value_read_only),
    do: Response.conflict(conn, "system_value_read_only")

  defp reply_error(conn, {reason, _}) when reason in [:dictionary_unknown, :value_not_found],
    do: Response.not_found(conn)

  defp reply_error(conn, {reason, field}) when reason in @codes and is_binary(field),
    do: Response.unprocessable_with(conn, Atom.to_string(reason), %{"field" => field})

  defp reply_error(conn, _other), do: Response.internal_error(conn)

  defp body(conn) do
    case conn.body_params do
      %{} = params -> Map.delete(params, "_json")
      _ -> %{}
    end
  end

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
end
