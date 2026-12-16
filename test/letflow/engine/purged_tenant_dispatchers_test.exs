defmodule Letflow.Engine.PurgedTenantDispatchersTest do
  @moduledoc """
  T-3248: the per-tenant dispatchers must skip a purged tenant quietly.

  The two dispatchers that walk a tenant list of their own -- the script-task
  dispatch outbox and the record-trigger outbox -- and the notification runner
  that walks the registry, all meet the same condition: the tenant's schema is
  gone (purged: the schema dropped AND the `tenant_schemas` row deleted in one
  transaction) while the list still names it. The query then raises
  `Postgrex.Error` with the code `:undefined_table`.

  Before this change the two outboxes answered that raise with an ERROR line per
  cycle, per tenant -- on QA, where the runner purges its own tenants at the end
  of every smoke, that is a log storm. A purged tenant is now skipped quietly
  (one debug line); a tenant that is still registered and active without its
  schema is a real defect and is logged as an error, never swallowed.

  One test per dispatcher:
    * the script-task dispatch outbox (`Letflow.Engine.ScriptTaskDispatcher.run_tick/2`),
    * the notification runner (`Letflow.Engine.NotifyStepRunner.run_due/2`),
    * the record-trigger outbox worker (`Letflow.RecordTriggers.Worker.run_tick/2`).

  `async: false` for the same reason every other tenant-schema test is:
  `TenantFixture.provisioned_tenant!/1` switches the sandbox to `:auto` mode (a
  real, non-sandboxed schema must exist for `DROP SCHEMA` to have anything real to
  drop).
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureLog
  import Ecto.Query, only: [from: 2]

  alias Letflow.Engine.NotifyStepRunner
  alias Letflow.Engine.ScriptTaskDispatcher
  alias Letflow.RecordTriggers
  alias Letflow.RecordTriggers.Worker
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.Registration

  setup do
    # fetch_env, not get_env: the configured value is false, which `if` would read as unset
    previous = Application.fetch_env(:letflow, :record_triggers_enabled)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:letflow, :record_triggers_enabled, value)
        :error -> Application.delete_env(:letflow, :record_triggers_enabled)
      end
    end)

    :ok
  end

  # The purge's end state: the schema is dropped AND the registration row is
  # deleted (the purge does both in one transaction).
  defp purged_tenant!(prefix) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: prefix)

    Repo.query!(~s(DROP SCHEMA IF EXISTS "#{tenant.schema_name}" CASCADE))

    Repo.delete_all(from(r in Registration, where: r.schema_name == ^tenant.schema_name))

    tenant
  end

  # The defect's end state: the schema is gone but the registration row (and the
  # active tenant behind it) is still there.
  defp tenant_with_vanished_schema!(prefix) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: prefix)

    Repo.query!(~s(DROP SCHEMA IF EXISTS "#{tenant.schema_name}" CASCADE))

    tenant
  end

  describe "the script-task dispatch outbox" do
    test "a purged tenant is skipped quietly: no error line, the cycle answers its summary" do
      %{schema_name: schema_name} = purged_tenant!("t3248-outbox-script")

      log =
        capture_log([level: :debug], fn ->
          assert {%{tenants: 1}, 1} = ScriptTaskDispatcher.run_tick([schema_name], 0)
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      refute log =~ "[error]"
      refute log =~ "script task step caught"
    end
  end

  describe "the record-trigger outbox worker" do
    test "a purged tenant is skipped quietly: no error line, the cycle answers its summary" do
      Application.put_env(:letflow, :record_triggers_enabled, true)

      %{schema_name: schema_name} = purged_tenant!("t3248-outbox-records")

      log =
        capture_log([level: :debug], fn ->
          assert {%{tenants: 1}, 1} = Worker.run_tick([schema_name], 0)
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      refute log =~ "[error]"
      refute log =~ "record trigger step caught"
    end
  end

  describe "the notification runner" do
    test "a purged tenant is skipped quietly: no error line" do
      %{schema_name: schema_name} = purged_tenant!("t3248-outbox-notify")

      log =
        capture_log([level: :debug], fn ->
          assert {:error, :notify_step_raised} = NotifyStepRunner.run_due(schema_name, 10)
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      refute log =~ "[error]"
    end

    test "a registered, active tenant without its schema is a defect: an error line, never swallowed" do
      %{schema_name: schema_name} = tenant_with_vanished_schema!("t3248-outbox-notify-defect")

      log =
        capture_log([level: :debug], fn ->
          assert {:error, :notify_step_raised} = NotifyStepRunner.run_due(schema_name, 10)
        end)

      assert log =~ "tenant schema unavailable"
      assert log =~ "[error]"
    end
  end

  describe "the record-trigger outbox worker -- a registered tenant without its schema" do
    test "is a defect: an error line, never swallowed" do
      Application.put_env(:letflow, :record_triggers_enabled, true)

      %{schema_name: schema_name} = tenant_with_vanished_schema!("t3248-outbox-records-defect")

      log =
        capture_log([level: :debug], fn ->
          assert {%{tenants: 1}, 1} = Worker.run_tick([schema_name], 0)
        end)

      assert log =~ "tenant schema unavailable"
      assert log =~ "[error]"
    end
  end

  describe "the record-trigger feature switch" do
    test "is restored by the fixture: the worker is disabled by default" do
      refute RecordTriggers.enabled?()
    end
  end
end
