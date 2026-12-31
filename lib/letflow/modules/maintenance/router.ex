defmodule Letflow.Modules.Maintenance.Router do
  @moduledoc """
  REQ-894 / GH #4806 (CMMS slice 1 part 2): the work request routes of module `maintenance`, mounted
  by `Letflow.Routers.Modules` at `/api/v1/modules/maintenance`. A thin layer over
  `Letflow.Modules.Maintenance.Requests`.

  | Route | Permission | Delegate | Ok |
  |---|---|---|---|
  | `POST /requests` (body `asset_card_id`, `description`, `urgency`, `idempotency_key`) | `MaintenanceRequestCreate` | `Requests.create/3` | 201 request view |
  | `GET /requests` (`status`, `limit`, `cursor`) | `MaintenanceRead` | `Requests.list/2` | 200 `rows, next_cursor` |
  | `GET /requests/:id` | `MaintenanceRead` | `Requests.get/2` | 200 request view |
  | `POST /requests/:id/reject` (body `reason`) | `MaintenanceOrderManage` | `Requests.reject/4` | 200 request view |
  | `POST /requests/:id/photos` (multipart, REQ-895) | `MaintenanceRequestCreate` | `Photos.upload/1` | 201 photo |
  | `GET /requests/:id/photos` (REQ-895) | `MaintenanceRead` | `Photos.list/1` | 200 `photos` |
  | `GET /requests/:id/photos/:photo_id/original`, `.../thumbnail` (REQ-895) | `MaintenanceRead` | `Photos.content/2` | 200 stored bytes |
  | `POST /orders` (body `request_id` or `asset_card_id`, `description`, `urgency`; `assignee_user_id`, `idempotency_key`) (REQ-896) | `MaintenanceOrderManage` | `Orders.create/3` | 201 order view |
  | `POST /orders/:id/assign` (body `user_id`) (REQ-896) | `MaintenanceOrderManage` | `Orders.assign/4` | 200 order view |
  | `GET /orders` (`status`, `asset_card_id`, `limit`, `cursor`) (REQ-896) | `MaintenanceRead` | `Orders.list/2` | 200 `rows, next_cursor` |
  | `GET /orders/:id` (REQ-896; the done and close record of REQ-897 in the view) | `MaintenanceRead` | `Orders.get/2` | 200 order view |
  | `POST /classes` (body `code`, `name`, `work_types`, `idempotency_key`) (M-6, REQ-914) | `MaintenancePlanManage` | `Classes.create/3` | 201 class view |
  | `GET /classes` (`active`, `limit`, `cursor`) | `MaintenanceRead` | `Classes.list/2` | 200 `rows, next_cursor` |
  | `GET /classes/:id` | `MaintenanceRead` | `Classes.get/2` | 200 class view with `card_count` |
  | `PUT /classes/:id` (the whole document: `name`, `work_types`, `active`) | `MaintenancePlanManage` | `Classes.update/4` | 200 class view |
  | `PUT /classes/:id/plan` (body exactly `status`: `active`, `paused` or `ended`) (M-7 B, REQ-916) | `MaintenancePlanManage` | `Plans.set_status/4` | 200 class view with `plan_status`; 409 `plan_ended` |
  | `GET /plans/due` (`from`, `until`, optional `class_id`; at most 62 days) (M-10, REQ-925) | `MaintenanceRead` | `Plans.due_items/3` | 200 `today, truncated, rows`; 422 `invalid_range` |
  | `POST /plans/run` (no body; the caller also needs `MaintenanceOrderManage`, else 403) (M-7 B) | `MaintenancePlanManage` | `Plans.run/2` | 200 run result |
  | `PUT /cards/:card_id/class` (body `class_id` or null, `exceptions`) | `MaintenancePlanManage` | `Classes.link_card/4` | 200 link view |
  | `GET /cards/:card_id/class` (the stored link of the card: its class, its exceptions, the date of the link) | `MaintenanceRead` | `Classes.card_class/2` | 200 link view; 404 for a card of another tenant |
  | `POST /cards/:card_id/plan/move` (body `work_key`, `due_date`, `new_date`, optional `scope` `this_date`/`series` and `reason`; the caller also needs `MaintenanceOrderManage`) (M-9, REQ-924) | `MaintenancePlanManage` | `Plans.move_due/4` | 200 move view; 409 `plan_not_active`, `order_not_redatable`; 422 `new_date_in_past`, `new_date_before_last`, `new_date_after_next`, `due_date_not_next`, `work_key_unknown` |
  | `GET /cards/:card_id/plan` (`from`, `until`) | `MaintenanceRead` | `Classes.card_plan/3` | 200 plan |
  | `GET /settings` | `MaintenanceRead` | `Settings.combine_mode/1` | 200 `combine_mode` |
  | `PUT /settings` (body exactly `combine_mode`) | `MaintenancePlanManage` | `Settings.put_combine_mode/3` | 200 `combine_mode`, one audit entry |

  | `POST /meters` (body `asset_card_id`, `code`, `unit`, `name`, `idempotency_key`) (M-8, REQ-923) | `MaintenancePlanManage` | `Meters.create/3` | 201 meter view |
  | `GET /cards/:card_id/meters` | `MaintenanceRead` | `Meters.list_for_card/2` | 200 `card, meters` |
  | `POST /meters/:id/readings` (body `value`, `read_at`, `note`, `correction`, `idempotency_key`) | `MaintenanceMeterReadingEnter` | `Meters.enter_reading/4` | 201 reading view |
  | `GET /meters/:id/readings` (`limit`, `cursor`) | `MaintenanceRead` | `Meters.readings/3` | 200 `rows, next_cursor` |

  M-8 refusals: 409 `meter_code_taken`, `meter_limit_reached`; 422 `meter_code_invalid`, `unit_invalid`,
  `value_invalid`, `value_below_last`, `read_at_invalid`, `read_at_in_future`, `read_at_before_last`,
  `note_required`, `note_too_long`.

  M-6 notes: the setting is written by this module's `PUT /settings` only. The generic `PUT /api/v1/tenant/modules/maintenance/settings`
  (`ModulesManage`) REFUSES a change of `combine_mode`; omitted or echoed unchanged it keeps its stored value (the module declares the key it owns; owner rule 15 Dec 2026: one way to do a thing).
  Refusals of M-6: 409 `class_code_taken`, `card_has_class`, `definition_not_active` (not yet upgraded to
  0.7.0); 422 `code_invalid`, `name_required`, `work_types_invalid`, `work_type_invalid`,
  `work_type_key_duplicate`, `asset_card_not_found`, `asset_card_inactive`, `class_not_found`,
  `class_inactive`, `exception_invalid`, `invalid_range`, `combine_mode_invalid`,
  `invalid_order_type`, `invalid_planned_date`.

  Guards, in this order: the release flag (`Letflow.Modules.Maintenance.enabled?/0`; off answers the
  404 of an unknown path on every route, also for a tenant that installed the module while the flag
  was on), the `authz_*` permission check (403 for a role that does not hold the atom), then
  `Letflow.Modules.Maintenance.Access.check/2`: only an interactive, tenant-wide holder passes. Any
  other caller (an API token, an org-scoped grant) gets the 404 of an unknown request on a read by
  id or a write and an empty list on `GET /requests` (fail closed; org-scoped access is a later
  slice). The tenant is `conn.assigns.scoped_opts` through the guard and the actor the token's user
  (INV-1, INV-10): no route takes either from the path or body.

  Refusals: not found (malformed, unknown and other tenant's ids, one body) 404; 409
  `request_not_new` and `idempotency_key_reuse`; 422 with a fixed `reason` (`asset_card_not_found`,
  `asset_card_inactive`, `asset_card_no_org_unit`, `description_required`, `description_too_long`,
  `invalid_urgency`, `reason_required`, `invalid_filter`, `field_not_allowed`, `field_invalid`);
  409 `definition_not_active` and `order_not_assignable` (REQ-896); 422 also `order_source_invalid`, `assignee_not_found`; `audit_failed` is 500. The photo routes' own refusals are in `Letflow.Modules.Maintenance.Photos`.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Error
  alias Letflow.Api.Response
  alias Letflow.Modules.Maintenance
  alias Letflow.Modules.Maintenance.Access
  alias Letflow.Modules.Maintenance.Classes
  alias Letflow.Modules.Maintenance.Meters
  alias Letflow.Modules.Maintenance.Orders
  alias Letflow.Modules.Maintenance.Photos
  alias Letflow.Modules.Maintenance.Plans
  alias Letflow.Modules.Maintenance.Requests
  alias Letflow.Modules.Maintenance.Settings
  alias Letflow.Modules.RouterKit

  @not_found [:not_found]

  authz_post "/requests", :MaintenanceRequestCreate do
    guarded(conn, :create, fn conn, access ->
      case RouterKit.pop_key(conn.body_params) do
        {:ok, key, attrs} ->
          render(
            conn,
            Requests.create(access.prefix, attrs, %{
              actor_id: access.actor_id,
              idempotency_key: key
            }),
            201
          )

        {:error, _} = error ->
          render(conn, error, 201)
      end
    end)
  end

  authz_get "/requests", :MaintenanceRead do
    if Maintenance.enabled?() do
      case Access.check(conn, :read) do
        {:ok, access} ->
          params = Plug.Conn.fetch_query_params(conn).query_params
          render(conn, Requests.list(access.prefix, params), 200)

        :error ->
          Response.send_json(conn, 200, %{rows: [], next_cursor: nil})
      end
    else
      Response.not_found(conn)
    end
  end

  authz_get "/requests/:id", :MaintenanceRead do
    guarded(conn, :read, fn conn, access ->
      render(conn, Requests.get(access.prefix, conn.params["id"]), 200)
    end)
  end

  authz_post "/requests/:id/reject", :MaintenanceOrderManage do
    guarded(conn, :manage, fn conn, access ->
      case reject_reason(conn.body_params) do
        {:ok, reason} ->
          render(
            conn,
            Requests.reject(access.prefix, conn.params["id"], reason, %{actor_id: access.actor_id}),
            200
          )

        {:error, _} = error ->
          render(conn, error, 200)
      end
    end)
  end

  # REQ-895: photos of a request; Photos owns the guard order (flag, tenant-wide guard, lookup) and
  # the refusal map (409 request_not_new on an upload after the request left `new`).
  authz_post "/requests/:id/photos", :MaintenanceRequestCreate do
    Photos.upload(conn)
  end

  authz_get "/requests/:id/photos", :MaintenanceRead do
    Photos.list(conn)
  end

  authz_get "/requests/:id/photos/:photo_id/original", :MaintenanceRead do
    Photos.content(conn, :original)
  end

  authz_get "/requests/:id/photos/:photo_id/thumbnail", :MaintenanceRead do
    Photos.content(conn, :thumbnail)
  end

  # REQ-896: work orders. Same guard order as the request routes; Orders owns the rules.
  authz_post "/orders", :MaintenanceOrderManage do
    guarded(conn, :manage, fn conn, access ->
      case RouterKit.pop_key(conn.body_params) do
        {:ok, key, attrs} ->
          render(conn, Orders.create(access.prefix, attrs, order_opts(conn, access, key)), 201)

        {:error, _} = error ->
          render(conn, error, 201)
      end
    end)
  end

  authz_get "/orders", :MaintenanceRead do
    if Maintenance.enabled?() do
      case Access.check(conn, :read) do
        {:ok, access} ->
          params = Plug.Conn.fetch_query_params(conn).query_params
          render(conn, Orders.list(access.prefix, params), 200)

        :error ->
          Response.send_json(conn, 200, %{rows: [], next_cursor: nil})
      end
    else
      Response.not_found(conn)
    end
  end

  authz_get "/orders/:id", :MaintenanceRead do
    guarded(conn, :read, fn conn, access ->
      render(conn, Orders.get(access.prefix, conn.params["id"]), 200)
    end)
  end

  authz_post "/orders/:id/assign", :MaintenanceOrderManage do
    guarded(conn, :manage, fn conn, access ->
      case assign_user(conn.body_params) do
        {:ok, user_id} ->
          render(
            conn,
            Orders.assign(
              access.prefix,
              conn.params["id"],
              user_id,
              order_opts(conn, access, nil)
            ),
            200
          )

        {:error, _} = error ->
          render(conn, error, 200)
      end
    end)
  end

  # M-6 (REQ-914): classes, card links, the derived plan and the combine setting.
  authz_post "/classes", :MaintenancePlanManage do
    guarded(conn, :plan, fn conn, access ->
      case RouterKit.pop_key(conn.body_params) do
        {:ok, key, attrs} ->
          render(conn, Classes.create(access.prefix, attrs, plan_opts(access, key)), 201)

        {:error, _} = error ->
          render(conn, error, 201)
      end
    end)
  end

  authz_get "/classes", :MaintenanceRead do
    if Maintenance.enabled?() do
      case Access.check(conn, :read) do
        {:ok, access} ->
          params = Plug.Conn.fetch_query_params(conn).query_params
          render(conn, Classes.list(access.prefix, params), 200)

        :error ->
          Response.send_json(conn, 200, %{rows: [], next_cursor: nil})
      end
    else
      Response.not_found(conn)
    end
  end

  authz_get "/classes/:id", :MaintenanceRead do
    guarded(conn, :read, fn conn, access ->
      render(conn, Classes.get(access.prefix, conn.params["id"]), 200)
    end)
  end

  authz_put "/classes/:id", :MaintenancePlanManage do
    guarded(conn, :plan, fn conn, access ->
      with_map_body(conn, fn attrs ->
        render(
          conn,
          Classes.update(access.prefix, conn.params["id"], attrs, plan_opts(access, nil)),
          200
        )
      end)
    end)
  end

  authz_put "/cards/:card_id/class", :MaintenancePlanManage do
    guarded(conn, :plan, fn conn, access ->
      with_map_body(conn, fn attrs ->
        render(
          conn,
          Classes.link_card(access.prefix, conn.params["card_id"], attrs, plan_opts(access, nil)),
          200
        )
      end)
    end)
  end

  # M-6: the stored link of a card with its per-card exceptions. Read only, the permission of the
  # sibling read routes; a card of another tenant answers the 404 of an unknown id.
  authz_get "/cards/:card_id/class", :MaintenanceRead do
    guarded(conn, :read, fn conn, access ->
      render(conn, Classes.card_class(access.prefix, conn.params["card_id"]), 200)
    end)
  end

  authz_put "/classes/:id/plan", :MaintenancePlanManage do
    guarded(conn, :plan, fn conn, access ->
      with_status_body(conn, fn status ->
        render(
          conn,
          Plans.set_status(access.prefix, conn.params["id"], status, plan_opts(access, nil)),
          200
        )
      end)
    end)
  end

  authz_post "/plans/run", :MaintenancePlanManage do
    guarded(conn, :plan, fn conn, access ->
      with {:ok, _} <- Access.check(conn, :manage),
           :ok <- empty_body(conn.body_params) do
        render(conn, Plans.run(access.prefix, order_opts(conn, access, nil)), 200)
      else
        :error ->
          Response.forbidden(conn, "permission MaintenanceOrderManage required")

        {:error, _} = error ->
          render(conn, error, 200)
      end
    end)
  end

  # M-10 (REQ-925): the read-only calendar of due work. Reads only; the plan engine's own arithmetic.
  authz_get "/plans/due", :MaintenanceRead do
    if Maintenance.enabled?() do
      case Access.check(conn, :read) do
        {:ok, access} ->
          params = Plug.Conn.fetch_query_params(conn).query_params
          render(conn, Plans.due_items(access.prefix, params, %{}), 200)

        :error ->
          Response.send_json(conn, 200, %{rows: [], truncated: false, today: nil})
      end
    else
      Response.not_found(conn)
    end
  end

  authz_post "/cards/:card_id/plan/move", :MaintenancePlanManage do
    guarded(conn, :plan, fn conn, access ->
      with {:ok, _} <- Access.check(conn, :manage) do
        render(
          conn,
          Plans.move_due(
            access.prefix,
            conn.params["card_id"],
            conn.body_params,
            order_opts(conn, access, nil)
          ),
          200
        )
      else
        :error -> Response.forbidden(conn, "permission MaintenanceOrderManage required")
      end
    end)
  end

  authz_get "/cards/:card_id/plan", :MaintenanceRead do
    guarded(conn, :read, fn conn, access ->
      params = Plug.Conn.fetch_query_params(conn).query_params
      render(conn, Classes.card_plan(access.prefix, conn.params["card_id"], params), 200)
    end)
  end

  authz_get "/settings", :MaintenanceRead do
    guarded(conn, :read, fn conn, access ->
      Response.send_json(conn, 200, %{"combine_mode" => Settings.combine_mode(access.prefix)})
    end)
  end

  authz_put "/settings", :MaintenancePlanManage do
    guarded(conn, :plan, fn conn, access ->
      case conn.body_params do
        %{"combine_mode" => mode} = body when map_size(body) == 1 ->
          result = Settings.put_combine_mode(access.prefix, mode, access.actor_id)
          render(conn, with({:ok, m} <- result, do: {:ok, %{"combine_mode" => m}}), 200)

        %{} = body ->
          case Enum.find(Map.keys(body), &(&1 != "combine_mode")) do
            nil -> render(conn, {:error, :combine_mode_invalid}, 200)
            key -> render(conn, {:error, {:field_not_allowed, key}}, 200)
          end

        _other ->
          render(conn, {:error, :combine_mode_invalid}, 200)
      end
    end)
  end

  # M-8 (REQ-923): meters and hand-entered readings. The reading route is checked by the narrow atom.
  authz_post "/meters", :MaintenancePlanManage do
    guarded(conn, :plan, fn conn, access ->
      case RouterKit.pop_key(conn.body_params) do
        {:ok, key, attrs} ->
          render(conn, Meters.create(access.prefix, attrs, plan_opts(access, key)), 201)

        {:error, _} = error ->
          render(conn, error, 201)
      end
    end)
  end

  authz_get "/cards/:card_id/meters", :MaintenanceRead do
    guarded(conn, :read, fn conn, access ->
      render(conn, Meters.list_for_card(access.prefix, conn.params["card_id"]), 200)
    end)
  end

  authz_post "/meters/:id/readings", :MaintenanceMeterReadingEnter do
    guarded(conn, :meter_reading, fn conn, access ->
      case RouterKit.pop_key(conn.body_params) do
        {:ok, key, attrs} ->
          render(
            conn,
            Meters.enter_reading(access.prefix, conn.params["id"], attrs, plan_opts(access, key)),
            201
          )

        {:error, _} = error ->
          render(conn, error, 201)
      end
    end)
  end

  authz_get "/meters/:id/readings", :MaintenanceRead do
    guarded(conn, :read, fn conn, access ->
      params = Plug.Conn.fetch_query_params(conn).query_params
      render(conn, Meters.readings(access.prefix, conn.params["id"], params), 200)
    end)
  end

  authz_unmatched(:ordinary)

  defp plan_opts(access, key), do: %{actor_id: access.actor_id, idempotency_key: key}

  # INV-8: a non-object body is a 422, never a crash.
  defp with_map_body(conn, fun) do
    case conn.body_params do
      %{} = attrs -> fun.(attrs)
      _other -> render(conn, {:error, :work_types_invalid}, 200)
    end
  end

  # `PUT /classes/:id/plan`: the body is exactly `{"status": ...}`.
  defp with_status_body(conn, fun) do
    case conn.body_params do
      %{"status" => status} = body when map_size(body) == 1 ->
        fun.(status)

      %{} = body ->
        case Enum.find(Map.keys(body), &(&1 != "status")) do
          nil -> render(conn, {:error, :plan_status_invalid}, 200)
          key -> render(conn, {:error, {:field_not_allowed, key}}, 200)
        end

      _other ->
        render(conn, {:error, :plan_status_invalid}, 200)
    end
  end

  # `POST /plans/run` takes no body: any key is refused.
  defp empty_body(body) when body == %{}, do: :ok

  defp empty_body(%{} = body),
    do: {:error, {:field_not_allowed, body |> Map.keys() |> Enum.sort() |> hd() |> to_string()}}

  defp empty_body(_other), do: :ok

  defp order_opts(conn, access, key) do
    %{
      actor_id: access.actor_id,
      idempotency_key: key,
      activator: Letflow.Api.Context.activator(conn),
      actor_roles: Map.get(conn.assigns.auth_context, :roles) || []
    }
  end

  defp assign_user(%{"user_id" => user_id} = body) when map_size(body) == 1, do: {:ok, user_id}

  defp assign_user(%{} = body) do
    case Enum.find(Map.keys(body), &(&1 != "user_id")) do
      nil -> {:error, :assignee_not_found}
      key -> {:error, {:field_not_allowed, key}}
    end
  end

  defp assign_user(_other), do: {:error, :assignee_not_found}

  # The flag first, then the tenant-wide guard; both refusals are the 404 of an unknown path.
  defp guarded(conn, purpose, fun) do
    with true <- Maintenance.enabled?(),
         {:ok, access} <- Access.check(conn, purpose) do
      fun.(conn, access)
    else
      _ -> Response.not_found(conn)
    end
  end

  defp reject_reason(%{"reason" => reason} = body) when map_size(body) == 1, do: {:ok, reason}

  defp reject_reason(%{} = body) do
    case Enum.find(Map.keys(body), &(&1 != "reason")) do
      nil -> {:error, :reason_required}
      key -> {:error, {:field_not_allowed, key}}
    end
  end

  defp reject_reason(_other), do: {:error, :reason_required}

  defp render(conn, {:error, :request_not_new}, _status) do
    problem = Error.conflict("request refused")
    Response.send_problem(conn, %{problem | extensions: %{"reason" => "request_not_new"}})
  end

  defp render(conn, {:error, reason}, _status)
       when reason in [
              :definition_not_active,
              :order_not_assignable,
              :class_code_taken,
              :meter_code_taken,
              :meter_limit_reached,
              :card_has_class,
              :plan_ended,
              :plan_not_active,
              :order_not_redatable
            ] do
    problem = Error.conflict("request refused")
    Response.send_problem(conn, %{problem | extensions: %{"reason" => Atom.to_string(reason)}})
  end

  defp render(conn, result, status),
    do: RouterKit.render(conn, result, status, "maintenance", @not_found)
end
