defmodule Letflow.Routers.PublicReadHandles do
  @moduledoc """
  REQ-352 (design §13.2) -- the generic, kind-agnostic authenticated issue
  route for `Letflow.PublicRead.issue_handle/4`. Mounted under
  `Letflow.Plugs.ApiPipeline` at `/public-read-handles` (tenant-scoped,
  authenticated) -- this is **not** a public route and mounts nowhere near
  `/api/public`.

  | Handler | Method/path              | Delegate                                | Auth                        | Response |
  |---------|--------------------------|------------------------------------------|-----------------------------|----------|
  | issue   | `POST /public-read-handles` | `Letflow.PublicRead.issue_handle/4` | `:PublicReadHandlesIssue` | `201`, `{"handle" => plaintext}` |
  | revoke  | `POST /public-read-handles/revoke` | `Letflow.PublicRead.revoke_handle/3` | `:PublicReadHandlesIssue` | `204`; `404` unknown or another tenant's |

  `tenant_id` is read only from `conn.assigns.auth_context.tenant_id` --
  never from the request body (INV-1), matching every other authenticated
  tenant-scoped write in this codebase.

  `kind` in the request body is **not** validated against the kind registry
  (`Letflow.PublicRead.fetch_kind/1`) by this route -- a kind need not yet
  have a projection registered at the moment a handle is issued for it
  (issuance and public exposure are independent steps; a handle issued for
  an as-yet-unregistered kind simply 404s at read time until the kind is
  registered). Deliberate, per design §13.2 -- do not add this check.

  Role grant for `:PublicReadHandlesIssue` is deliberately left to the
  requirement that authors the first concrete issue path consuming this
  permission (per the design's §13.1) -- this module does not decide which
  role(s) hold it.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Response
  alias Letflow.PublicRead

  authz_post "/", :PublicReadHandlesIssue do
    handle_issue(conn)
  end

  # T-5450: the body names the handle (the issuer holds nothing else of it). Same permission as
  # issue: who may make a link may withdraw it.
  authz_post "/revoke", :PublicReadHandlesIssue do
    handle_revoke(conn)
  end

  authz_unmatched(:ordinary)

  defp handle_issue(conn) do
    tenant_id = conn.assigns.auth_context.tenant_id
    params = conn.body_params

    kind = Map.get(params, "kind")
    resource_id = Map.get(params, "resource_id")

    # A malformed expiry is refused: reading it as "no expiry" made a link that never ends.
    case parse_expires_at(Map.get(params, "expires_at")) do
      {:ok, expires_at} ->
        issue(conn, tenant_id, kind, resource_id, expires_at)

      :error ->
        Response.unprocessable(
          conn,
          "expires_at must be an ISO 8601 date and time with an offset"
        )
    end
  end

  defp issue(conn, tenant_id, kind, resource_id, expires_at) do
    case PublicRead.issue_handle(tenant_id, kind, resource_id, expires_at: expires_at) do
      {:ok, %{handle: plaintext}} ->
        Response.created(conn, %{"handle" => plaintext})

      {:error, %Ecto.Changeset{}} ->
        Response.bad_request(conn, "invalid public read handle request")

      {:error, {:transaction_failed, _exception}} ->
        Response.internal_error(conn)
    end
  end

  defp handle_revoke(conn) do
    auth = conn.assigns.auth_context

    case Map.get(conn.body_params, "handle") do
      handle when is_binary(handle) and byte_size(handle) in 1..200 ->
        case PublicRead.revoke_handle(auth.tenant_id, handle, Map.get(auth, :user_id)) do
          :ok -> Response.no_content(conn)
          {:error, :not_found} -> Response.not_found(conn)
          {:error, :revoke_failed} -> Response.internal_error(conn)
        end

      _other ->
        Response.unprocessable(conn, "handle is required")
    end
  end

  defp parse_expires_at(nil), do: {:ok, nil}

  defp parse_expires_at(value) when is_binary(value) and byte_size(value) <= 40 do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> {:ok, datetime}
      {:error, _reason} -> :error
    end
  end

  defp parse_expires_at(_value), do: :error
end
