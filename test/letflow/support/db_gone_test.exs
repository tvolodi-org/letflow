defmodule Letflow.Test.DbGoneTest do
  @moduledoc """
  T-3333: the tolerance of the tenant teardowns for a database that is gone.

  The extended CI runs of 2026-11-29 (runs 46216797851 and 46215226961) were red
  with three different single-test failures that had nothing to do with the tests
  themselves:

    * `test/letflow/definitions/promotion_plan_classifier_test.exs:41` --
      "** (RuntimeError) could not lookup Ecto repo Letflow.Repo because it was
      not started", raised from `Letflow.TenantFixture.teardown/2` in an
      `on_exit` callback;
    * `test/letflow/modules/exam/notifications_test.exs:524` --
      "** (DBConnection.ConnectionError) tcp recv: closed", raised from
      `test/support/exam_fixtures.ex:90` in an `on_exit` callback;
    * `test/letflow/routers/gh2718_attachment_instance_check_test.exs:389` --
      the same "tcp recv: closed", raised from `Letflow.TenantFixture.teardown/2`
      in an `on_exit` callback.

  All three are the same shape: the CI partition watchdog TERMs a partition that
  overran `TEST_PARALLEL_PARTITION_TIMEOUT_S` (1800 s), the BEAM stops the Repo
  under the test that happens to be running, and that test's cleanup then fails
  against a database that is no longer there. The red lands on the test that was
  running; it says nothing about that test's own assertion.

  The tests below prove the fix: a teardown whose database is gone does not
  raise, and a teardown that fails for any OTHER reason still fails.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.ExamFixtures
  alias Letflow.TenantFixture
  alias Letflow.Test.DbGone
  alias Letflow.Test.DeadRepo

  describe "gone?/1" do
    test "a closed connection is a gone database" do
      assert DbGone.gone?(%DBConnection.ConnectionError{message: "tcp recv: closed"})
    end

    test "a repo that was never started is a gone database" do
      assert DbGone.gone?(%RuntimeError{
               message:
                 "could not lookup Ecto repo Letflow.Repo because it was not started or it does not exist"
             })
    end

    test "every other failure is NOT a gone database" do
      refute DbGone.gone?(%RuntimeError{message: "boom"})
      refute DbGone.gone?(%Postgrex.Error{postgres: %{code: :foreign_key_violation}})
    end
  end

  describe "run/1" do
    test "a gone database is swallowed and logged" do
      assert :ok =
               DbGone.run(fn ->
                 raise DBConnection.ConnectionError, "tcp recv: closed"
               end)
    end

    test "a repo that was stopped is swallowed and logged too" do
      assert :ok =
               DbGone.run(fn ->
                 raise "could not lookup Ecto repo Letflow.Repo because it was not started or it does not exist"
               end)
    end

    test "every other failure is re-raised with its own message" do
      assert_raise RuntimeError, "boom", fn -> DbGone.run(fn -> raise "boom" end) end
    end
  end

  describe "the tenant teardown with a database that is gone" do
    test "the tenant fixture's teardown does not raise (T-3333)" do
      tenant = TenantFixture.provisioned_tenant!(slug_prefix: "req3333-gone")

      assert :ok =
               DeadRepo.with_outage(fn ->
                 TenantFixture.teardown_tenant(tenant.tenant_id, {__MODULE__, "gone"})
               end)
    end

    test "the teardown still drops the schema and the rows when the database is there (T-3333)" do
      tenant = TenantFixture.provisioned_tenant!(slug_prefix: "req3333-there")

      assert :ok = TenantFixture.teardown_tenant(tenant.tenant_id, {__MODULE__, "there"})

      %{rows: rows} =
        Repo.query!("SELECT 1 FROM information_schema.schemata WHERE schema_name = $1", [
          tenant.schema_name
        ])

      assert rows == []

      refute Repo.exists?(from(t in Letflow.Identity.Tenant, where: t.id == ^tenant.tenant_id))
    end
  end

  describe "the exam tenant teardown with a database that is gone" do
    test "the exam fixture's teardown does not raise (T-3333)" do
      fx = ExamFixtures.provisioned_tenant_with_exam_definitions("req3333-exam")

      assert :ok =
               DeadRepo.with_outage(fn -> ExamFixtures.teardown_tenant(fx.tenant_id) end)
    end
  end
end
