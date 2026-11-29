defmodule Letflow.Scheduler.PurgedTenantSweepsTest do
  @moduledoc """
  T-3248: the scheduler's per-tenant sweeps must skip a purged tenant quietly.

  `Letflow.TenantPurge` drops a tenant's schema AND deletes its `tenant_schemas`
  registration row in one transaction, so a sweep that read its schema list a
  moment earlier can still name a tenant whose schema is already gone; the query
  then raises `Postgrex.Error` with the code `:undefined_table`.

  Every sweep below used to answer that raise with a WARNING per tick, per
  tenant -- on QA, where the runner purges its own tenants at the end of every
  smoke, that is a log storm. A purged tenant is now skipped quietly (one debug
  line); a tenant that is still registered and active without its schema is a
  real defect and is logged as an error, never swallowed.

  One test per sweep:
    * the timer poll (`Scheduler.claim_due_timer_ids/2`),
    * the event-retirement sweep (`Scheduler.run_retention_sweep/1`),
    * the partition-maintenance sweep (`Scheduler.run_partition_maintenance_sweep/1`),
    * the scheduled-job sweep (`Letflow.Scheduler.ScheduledJobSweep.run/3`).

  `async: false` for the same reason every other tenant-schema test is:
  `TenantFixture.provisioned_tenant!/1` switches the sandbox to `:auto` mode (a
  real, non-sandboxed schema must exist for `DROP SCHEMA` to have anything real to
  drop).
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureLog
  import Ecto.Query, only: [from: 2]

  alias Letflow.Scheduler
  alias Letflow.Scheduler.ScheduledJobSweep
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.Registration

  # The purge's end state: the schema is dropped AND the registration row is
  # deleted (the purge does both in one transaction).
  defp purged_tenant!(prefix) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: prefix)

    Repo.query!(~s(DROP SCHEMA IF EXISTS "#{tenant.schema_name}" CASCADE))

    Repo.delete_all(from(r in Registration, where: r.schema_name == ^tenant.schema_name))

    tenant
  end

  describe "the timer poll" do
    test "a purged tenant is skipped quietly: no ids, no warning, no error line" do
      %{schema_name: schema_name} = purged_tenant!("t3248-sweep-timers")

      log =
        capture_log([level: :debug], fn ->
          assert Scheduler.claim_due_timer_ids(schema_name, 10) == []
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      assert log =~ schema_name
      refute log =~ "[warning]"
      refute log =~ "[error]"
    end
  end

  describe "the event-retirement sweep" do
    test "a purged tenant is skipped quietly: the benign answer, no warning, no error line" do
      %{schema_name: schema_name} = purged_tenant!("t3248-sweep-retention")

      log =
        capture_log([level: :debug], fn ->
          assert Scheduler.run_retention_sweep(schema_name) ==
                   {:error, {:schema_unavailable, schema_name}}
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      refute log =~ "[warning]"
      refute log =~ "[error]"
    end
  end

  describe "the partition-maintenance sweep" do
    test "a purged tenant is skipped quietly: the benign answer, no warning, no error line" do
      %{schema_name: schema_name} = purged_tenant!("t3248-sweep-partitions")

      log =
        capture_log([level: :debug], fn ->
          assert Scheduler.run_partition_maintenance_sweep(schema_name) ==
                   {:error, {:schema_unavailable, schema_name}}
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      refute log =~ "[warning]"
      refute log =~ "[error]"
    end
  end

  describe "the scheduled-job sweep" do
    test "a purged tenant is skipped quietly: the sweep answers :ok, no warning, no error line" do
      %{schema_name: schema_name} = purged_tenant!("t3248-sweep-jobs")

      log =
        capture_log([level: :debug], fn ->
          assert ScheduledJobSweep.run(schema_name) == :ok
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      refute log =~ "[warning]"
      refute log =~ "[error]"
    end
  end
end
