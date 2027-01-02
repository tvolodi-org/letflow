defmodule Letflow.Routers.TenantModulesJournalTest do
  @moduledoc """
  Decision 0066 D7 slice 4 (task T-5737, slice L02-C of
  `docs/status/item-audit-L-01-L-02-L-03-L-04.md`): the read route of the tenant's own upgrade
  journal, `GET /api/v1/tenant/modules/:module_id/journal`.

    J4  the route answers 200 with the rows; a role without `:ModulesManage` gets 403.
    J4b an unknown module id answers the router's not-found.

  Changed source files:

  - `lib/letflow/routers/tenant_modules.ex` — the read route.
  - `lib/letflow/api/authorization.ex` — the policy key `:ModulesManage` of the route.
  - `lib/letflow/modules/upgrade_journal.ex` — the read the route answers from.
  - `lib/letflow/modules/installs.ex` — the journal row of the uninstall this route shows.

  Dispatch: real `Letflow.Routers.TenantModules.call/2`, the convention of the other
  `test/letflow/routers/tenant_modules_*_test.exs` files. `async: false`: tenant provisioning needs
  the sandbox in auto mode.
  """

  use Letflow.DataCase, async: false

  import Plug.Conn
  import Plug.Test

  alias Letflow.Modules.Installs
  alias Letflow.TenantFixture

  @opts Letflow.Routers.TenantModules.init([])
  @why "test: decision 0066 D7 slice 4 journal route"
  @trace "req-journal-route-trace-id"
  @module_id "fixture"

  setup do
    %{tenant_id: tenant_id, schema_name: prefix} =
      TenantFixture.provisioned_tenant!(slug_prefix: "req-journal-route")

    {:ok, _row} =
      Installs.install(@module_id, Ecto.UUID.generate(), prefix: prefix, rationale: @why)

    %{tenant_id: tenant_id, prefix: prefix}
  end

  defp call(tenant_id, roles, path) do
    conn(:get, path)
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: roles
    })
    |> assign(:trace_id, @trace)
    |> Letflow.Routers.TenantModules.call(@opts)
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)

  test "J4: the route answers 200 with the rows; a role without :ModulesManage gets 403", ctx do
    actor_id = Ecto.UUID.generate()

    assert {:ok, _row} =
             Installs.uninstall(@module_id, actor_id, prefix: ctx.prefix, rationale: @why)

    conn = call(ctx.tenant_id, ["TENANT_ADMIN"], "/#{@module_id}/journal")
    assert conn.status == 200

    body = json(conn)
    assert body["module_id"] == @module_id
    assert [entry] = body["items"]
    assert entry["kind"] == "uninstall"
    assert entry["state"] == "done"
    assert entry["rationale"] == @why

    for role <- ["TENANT_USER", "TENANT_AUDITOR", "TASK_WORKER"] do
      denied = call(ctx.tenant_id, [role], "/#{@module_id}/journal")
      assert denied.status == 403, role
    end
  end

  test "J4b: an unknown module id answers the router's not-found", ctx do
    conn = call(ctx.tenant_id, ["TENANT_ADMIN"], "/no-such-module/journal")
    assert conn.status == 404
  end
end
