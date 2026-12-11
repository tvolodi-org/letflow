defmodule Letflow.Routers.NumberSequences do
  @moduledoc """
  The tenant number sequence definition routes, mounted at `/number-sequences` by
  `Letflow.Plugs.ApiPipeline` (REQ-575, GH #3263).

  | Route | Policy key -> permission | Scope class |
  |---|---|---|
  | `POST /` (body `key`, `entity_type`, `prefix`, `padding`, `period`) | `:NumberSequencesManage` | `:tenant_wide` |
  | `GET /` | `:NumberSequencesManage` | `:tenant_wide` |
  | `PUT /:key/counter` (body `counter` integer, `reason` text) | `:HrAccess` | `:tenant_wide` |

  `POST /` answers 201 with the definition (`suffix` is optional: letters,
  digits or `/`, up to 8, written after the number), `GET /` 200 `{"items": [...]}` ordered by key (an
  empty list when the tenant has none). The response carries no `tenant_id`; `GET /` carries the last
  used number of the current period as `counter`.

  `PUT /:key/counter` (T-4374, HR build slice 3, D-262 item 4) sets that counter. It is the Chief HR
  Officer's action, not the administrator's: it needs `:HrAccess`, which no built-in role holds and the
  tenant administrator may grant. 200 `{"key", "period", "old", "new"}`; 404 for an unknown key; 422
  `invalid_counter` / `invalid_reason` / `below_issued` (a value below the highest number already issued).
  Every edit writes an audit line (who, series, old, new, reason).

  The tenant comes only from the DB-resolved `auth_context` and `conn.assigns.scoped_opts`
  (INV-1); no route takes a tenant identifier, the body is reduced to the five definition keys
  before it reaches the context, and a `tenant_id` in the body or query is never read (INV-10).
  The permission is checked first at `Letflow.Plugs.Authorize`, before the body is looked at, so
  a caller without `:NumberSequencesManage` gets the same 403 for a valid and an invalid POST
  (INV-5). A refusal is a 422 with a fixed text that echoes no submitted value and writes neither
  a definition nor an audit entry.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.NumberSequences

  @definition_keys ~w(key entity_type prefix padding period suffix)

  authz_post "/", :NumberSequencesManage, scope: :tenant_wide do
    attrs = Map.take(body(conn), @definition_keys)
    actor = %{user_id: actor_id(conn), trace_id: conn.assigns[:trace_id]}

    case NumberSequences.create_definition_audited(attrs, actor, prefix(conn)) do
      {:ok, definition} -> Response.created(conn, render(definition))
      {:error, reason} -> error(conn, reason)
    end
  end

  authz_get "/", :NumberSequencesManage, scope: :tenant_wide do
    definitions = NumberSequences.list_definitions(prefix(conn))
    counters = NumberSequences.current_counters(definitions, prefix(conn))

    items =
      Enum.map(definitions, fn d ->
        d |> render() |> Map.put("counter", Map.get(counters, d.id))
      end)

    Response.ok(conn, %{"items" => items})
  end

  authz_put "/:key/counter", :HrAccess, scope: :tenant_wide do
    params = body(conn)
    actor = %{user_id: actor_id(conn), trace_id: conn.assigns[:trace_id]}

    case NumberSequences.set_counter(
           key,
           Map.get(params, "counter"),
           Map.get(params, "reason"),
           actor,
           prefix(conn)
         ) do
      {:ok, result} ->
        Response.ok(conn, Map.new(result, fn {k, v} -> {Atom.to_string(k), v} end))

      {:error, :not_found} ->
        Response.not_found(conn)

      {:error, :invalid_value} ->
        Response.unprocessable(conn, "invalid_counter")

      {:error, :invalid_reason} ->
        Response.unprocessable(conn, "invalid_reason")

      {:error, :below_issued} ->
        Response.unprocessable(conn, "below_issued")

      {:error, _other} ->
        Response.internal_error(conn)
    end
  end

  authz_unmatched(:ordinary)

  # Fixed text per reason. One text for a managed, append-only or unknown type, so the answer
  # does not reveal whether a type exists.
  defp error(conn, %Ecto.Changeset{}),
    do: Response.unprocessable(conn, "invalid number sequence definition")

  defp error(conn, :entity_type_managed), do: type_error(conn)
  defp error(conn, {:entity_append_only, _type}), do: type_error(conn)
  defp error(conn, {:entity_type_not_found, _type}), do: type_error(conn)

  # Anything else (transaction failure, tenant lookup): the detail-free 500 (INV-8).
  defp error(conn, _other), do: Response.internal_error(conn)

  defp type_error(conn), do: Response.unprocessable(conn, "entity type cannot be numbered")

  defp render(d) do
    %{
      "id" => d.id,
      "key" => d.key,
      "entity_type" => d.entity_type,
      "prefix" => d.prefix,
      "padding" => d.padding,
      "period" => d.period,
      "suffix" => d.suffix,
      "inserted_at" => d.inserted_at
    }
  end

  defp body(conn) do
    case conn.body_params do
      %{} = params -> Map.delete(params, "_json")
      _ -> %{}
    end
  end

  defp prefix(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)
  defp actor_id(conn), do: conn.assigns.auth_context.user_id
end
