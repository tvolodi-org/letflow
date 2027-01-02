defmodule Letflow.Modules.UpgradeJournalTest do
  @moduledoc """
  Decision 0066 D8 slice 4 (task T-5737, slice L02-C of
  `docs/status/item-audit-L-01-L-02-L-03-L-04.md`): the kinds `uninstall` and `reactivate` in the
  per-tenant upgrade journal.

  Changed source files:

  - `lib/letflow/modules/tenant_module_upgrade.ex` — the two kinds of the `kind` column.
  - `lib/letflow/modules/installs.ex` — the journal row of each transition.
  - `lib/letflow/modules/upgrade_journal.ex` — the read of the tenant's own rows.
  - `lib/letflow/routers/tenant_modules.ex` — the read route.
  - `lib/letflow/module_upgrade/rollback.ex` — the "rolled back" rule in one place.

    J1  an uninstall writes exactly one journal row: kind `:uninstall`, the actor, the rationale.
    J1b a reactivate writes exactly one journal row: kind `:reactivate`, the actor, the rationale.
    J1c a refusal writes no journal row and leaves the status as it was.
    J2  the kinds are registered for a new tenant: the journal table of a fresh tenant takes both.
    J3  the journal read shows both rows with their kind, actor and rationale.
    J4  the read route shows them over HTTP; a role without `:ModulesManage` gets 403.
    J5  a newer uninstall row does not hide an older rollback row (the fleet's rule).

  Dispatch: the real `Letflow.Modules.Installs` and the real `Letflow.Routers.TenantModules.call/2`.
  `async: false`: tenant provisioning needs the sandbox in auto mode.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query
  import Plug.Conn
  import Plug.Test

  alias Letflow.ModuleUpgrade.Rollback
  alias Letflow.Modules.Installs
  alias Letflow.Modules.TenantModule
  alias Letflow.Modules.TenantModuleUpgrade
  alias Letflow.Modules.UpgradeJournal
  alias Letflow.TenantFixture

  @opts Letflow.Routers.TenantModules.init([])
  @why "test: decision 0066 D8 slice 4 journal"
  @module_id "fixture"

  setup do
    %{tenant_id: tenant_id, schema_name: prefix} =
      TenantFixture.provisioned_tenant!(slug_prefix: "req-journal")

    {:ok, _row} =
      Installs.install(@module_id, Ecto.UUID.generate(), prefix: prefix, rationale: @why)

    %{tenant_id: tenant_id, prefix: prefix}
  end

  defp rows(prefix, module_id \\ @module_id) do
    from(u in TenantModuleUpgrade, where: u.module_id == ^module_id, order_by: [asc: u.id])
    |> Repo.all(prefix: prefix)
  end

  defp uninstall!(prefix, actor_id, rationale \\ @why) do
    Installs.uninstall(@module_id, actor_id, prefix: prefix, rationale: rationale)
  end

  defp reactivate!(prefix, actor_id, rationale \\ @why) do
    Installs.reactivate(@module_id, actor_id, prefix: prefix, rationale: rationale)
  end

  defp call(tenant_id, roles, path) do
    conn(:get, path)
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: roles
    })
    |> assign(:trace_id, "req-journal-trace")
    |> Letflow.Routers.TenantModules.call(@opts)
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)

  describe "J1 -- the journal row of each transition" do
    test "J1: the uninstall writes exactly one row of kind :uninstall with the actor and the rationale",
         ctx do
      actor_id = Ecto.UUID.generate()

      assert {:ok, %TenantModule{status: :uninstalled}} = uninstall!(ctx.prefix, actor_id)

      assert [row] = rows(ctx.prefix)
      assert row.kind == :uninstall
      assert row.state == :done
      assert row.actor_id == actor_id
      assert row.rationale == @why
      assert row.module_id == @module_id
      assert row.touches == %{"status_from" => "active", "status_to" => "uninstalled"}
      assert row.started_at && row.finished_at
    end

    test "J1b: the reactivate writes exactly one row of kind :reactivate, beside the uninstall row",
         ctx do
      actor_id = Ecto.UUID.generate()

      assert {:ok, _row} = uninstall!(ctx.prefix, actor_id)
      assert {:ok, %TenantModule{status: :active}} = reactivate!(ctx.prefix, actor_id)

      assert [reactivate_row, uninstall_row] = Enum.sort_by(rows(ctx.prefix), & &1.kind)
      assert uninstall_row.kind == :uninstall
      assert reactivate_row.kind == :reactivate
      assert reactivate_row.state == :done
      assert reactivate_row.actor_id == actor_id
      assert reactivate_row.rationale == @why
      assert reactivate_row.touches == %{"status_from" => "uninstalled", "status_to" => "active"}
    end

    test "J1c: a refusal writes no journal row and leaves the status as it was", ctx do
      actor_id = Ecto.UUID.generate()

      assert {:error, :rationale_required} = uninstall!(ctx.prefix, actor_id, "  ")
      assert rows(ctx.prefix) == []

      assert Repo.get_by!(TenantModule, [module_id: @module_id], prefix: ctx.prefix).status ==
               :active

      assert {:ok, _row} = uninstall!(ctx.prefix, actor_id)
      assert [one] = rows(ctx.prefix)

      # a second uninstall finds no active row: no second journal row
      assert {:error, :not_installed} = uninstall!(ctx.prefix, actor_id)
      assert rows(ctx.prefix) == [one]
    end
  end

  describe "J2 -- the kinds are registered for a new tenant" do
    test "J2: the journal table of a fresh tenant takes both kinds and is in the provisioning list",
         ctx do
      assert Enum.any?(
               Letflow.TenantProvisioning.tenant_scoped_migrations(),
               fn {_version, migration} ->
                 migration == Letflow.Repo.Migrations.CreateTenantModuleUpgrades
               end
             )

      assert "tenant_module_upgrades" in TenantFixture.expected_tenant_tables()

      for kind <- [:uninstall, :reactivate] do
        assert %TenantModuleUpgrade{} =
                 %TenantModuleUpgrade{}
                 |> TenantModuleUpgrade.changeset(%{
                   module_id: @module_id,
                   from_version: "0.1.0",
                   to_version: "0.1.0",
                   kind: kind,
                   state: :done
                 })
                 |> Repo.insert!(prefix: ctx.prefix)
      end

      assert Enum.sort(Enum.map(rows(ctx.prefix), & &1.kind)) == [:reactivate, :uninstall]
    end
  end

  describe "J3 -- the journal read" do
    test "J3: the read shows both rows with their kind, actor and rationale", ctx do
      actor_id = Ecto.UUID.generate()
      assert {:ok, _row} = uninstall!(ctx.prefix, actor_id)
      assert {:ok, _row} = reactivate!(ctx.prefix, actor_id)

      entries = UpgradeJournal.list(@module_id, prefix: ctx.prefix)

      assert length(entries) == 2
      assert Enum.map(entries, & &1["kind"]) |> Enum.sort() == ["reactivate", "uninstall"]

      uninstall_entry = Enum.find(entries, &(&1["kind"] == "uninstall"))
      assert uninstall_entry["state"] == "done"
      assert uninstall_entry["actor_id"] == actor_id
      assert uninstall_entry["rationale"] == @why
      assert uninstall_entry["status_from"] == "active"
      assert uninstall_entry["status_to"] == "uninstalled"
      assert uninstall_entry["module_id"] == @module_id

      reactivate_entry = Enum.find(entries, &(&1["kind"] == "reactivate"))
      assert reactivate_entry["state"] == "done"
      assert reactivate_entry["actor_id"] == actor_id
      assert reactivate_entry["rationale"] == @why
      assert reactivate_entry["status_from"] == "uninstalled"
      assert reactivate_entry["status_to"] == "active"
    end

    test "J3b: the newest row comes first", ctx do
      # an older row of another kind: the read orders by the start of the row, not by the kind
      older = DateTime.add(DateTime.utc_now(), -3600, :second)

      %TenantModuleUpgrade{}
      |> TenantModuleUpgrade.changeset(%{
        module_id: @module_id,
        from_version: "0.1.0",
        to_version: "0.2.0",
        kind: :upgrade,
        state: :planned,
        started_at: older
      })
      |> Repo.insert!(prefix: ctx.prefix)

      assert {:ok, _row} = uninstall!(ctx.prefix, Ecto.UUID.generate())

      assert [first, second] = UpgradeJournal.list(@module_id, prefix: ctx.prefix)
      assert first["kind"] == "uninstall"
      assert second["kind"] == "upgrade"
    end

    test "J3c: the read of another module of the same tenant is empty, and no lease field leaves it",
         ctx do
      assert {:ok, _row} = uninstall!(ctx.prefix, Ecto.UUID.generate())

      assert UpgradeJournal.list("no-such-module", prefix: ctx.prefix) == []

      [entry] = UpgradeJournal.list(@module_id, prefix: ctx.prefix)

      for field <- [
            "step_cursor",
            "runner_id",
            "epoch",
            "heartbeat_at",
            "steps_done",
            "catchup_from_seq",
            "plan_hash",
            "touches"
          ] do
        refute Map.has_key?(entry, field), "the read must not expose #{field}"
      end
    end
  end

  describe "J4 -- the read route" do
    test "J4: the route answers 200 with the rows; a role without :ModulesManage gets 403", ctx do
      actor_id = Ecto.UUID.generate()
      assert {:ok, _row} = uninstall!(ctx.prefix, actor_id)

      conn = call(ctx.tenant_id, ["TENANT_ADMIN"], "/#{@module_id}/journal")
      assert conn.status == 200

      body = json(conn)
      assert body["module_id"] == @module_id
      assert [entry] = body["items"]
      assert entry["kind"] == "uninstall"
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

  describe "J5 -- the fleet's rolled-back rule" do
    test "J5: a newer uninstall row does not hide an older rollback row", ctx do
      now = DateTime.utc_now()

      # the upgrade row is older than the rollback row: the rollback is the newest UPGRADE or
      # ROLLBACK row of the module
      for {kind, offset} <- [{:upgrade, -7200}, {:rollback, -3600}] do
        at = DateTime.add(now, offset, :second)

        %TenantModuleUpgrade{}
        |> TenantModuleUpgrade.changeset(%{
          module_id: @module_id,
          from_version: "0.1.0",
          to_version: "0.1.0",
          kind: kind,
          state: :done,
          actor_id: Ecto.UUID.generate(),
          rationale: @why,
          started_at: at,
          finished_at: at
        })
        |> Repo.insert!(prefix: ctx.prefix)
      end

      # the uninstall row is the newest one, but it is not an upgrade outcome
      assert {:ok, _row} = uninstall!(ctx.prefix, Ecto.UUID.generate())

      assert Rollback.rolled_back?(@module_id, ctx.prefix)
    end
  end
end
