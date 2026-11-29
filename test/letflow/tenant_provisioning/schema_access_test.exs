defmodule Letflow.TenantProvisioning.SchemaAccessTest do
  @moduledoc """
  T-3248: the shared per-tenant schema guard.

  A tenant's Postgres schema is dropped by `Letflow.TenantPurge`, which drops the
  schema AND deletes the `tenant_schemas` registration row in ONE transaction. A
  background sweep that read its schema list a moment earlier can therefore still
  name a tenant whose schema is already gone, and its query raises
  `Postgrex.Error` with the code `:undefined_table`.

  `Letflow.TenantProvisioning.SchemaAccess.with_tenant_schema/2` is the one place
  that decides what such a raise means:

    * a purged tenant (no registration row any more) -> `:gone`: ONE debug line,
      no error line, no crash -- the sweep skips the tenant and serves the others;
    * a tenant that is still registered and active -> `{:error, :schema_unavailable}`
      plus an ERROR line: a real defect, never swallowed;
    * any other exception -> re-raised unchanged, so the caller's own handling
      stays in charge.

  `async: false` for the same reason every other tenant-schema test is: the
  `TenantFixture.provisioned_tenant!/1` call switches the sandbox to `:auto` mode
  (a real, non-sandboxed schema must exist for `DROP SCHEMA` to have anything real
  to drop), and in `:auto` mode each statement is its own transaction -- which is
  also how the production sweep sees it.
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureLog
  import Ecto.Query, only: [from: 2]

  alias Letflow.Scheduler.Timer
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.Registration
  alias Letflow.TenantProvisioning.SchemaAccess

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

  # One query against the tenant's own schema: the `undefined_table` raise the
  # sweeps meet when the schema is gone. The prefix is a parameter, never
  # interpolated into SQL (INV-7).
  defp query_tenant_table(schema_name) do
    Repo.all(from(t in Timer, select: t.id), prefix: schema_name)
  end

  describe "with_tenant_schema/2 -- a healthy tenant" do
    test "runs the function and answers its value" do
      %{schema_name: schema_name} =
        TenantFixture.provisioned_tenant!(slug_prefix: "t3248-schema-access-healthy")

      assert {:ok, :ran} = SchemaAccess.with_tenant_schema(schema_name, fn -> :ran end)
    end
  end

  describe "with_tenant_schema/2 -- a purged tenant" do
    test "is skipped quietly: one debug line, no error line" do
      %{schema_name: schema_name} = purged_tenant!("t3248-schema-access-purged")

      log =
        capture_log([level: :debug], fn ->
          assert :gone =
                   SchemaAccess.with_tenant_schema(schema_name, fn ->
                     query_tenant_table(schema_name)
                   end)
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      assert log =~ schema_name
      refute log =~ "[error]"
      refute log =~ "tenant schema unavailable"
    end
  end

  describe "with_tenant_schema/2 -- a registered, active tenant whose schema is gone" do
    test "is a defect: an error line, and the answer is not a quiet skip" do
      %{schema_name: schema_name} = tenant_with_vanished_schema!("t3248-schema-access-defect")

      log =
        capture_log([level: :debug], fn ->
          assert {:error, :schema_unavailable} =
                   SchemaAccess.with_tenant_schema(schema_name, fn ->
                     query_tenant_table(schema_name)
                   end)
        end)

      assert log =~ "tenant schema unavailable"
      assert log =~ schema_name
      assert log =~ "[error]"
    end
  end

  describe "with_tenant_schema/2 -- an error that is not a missing schema" do
    test "is re-raised unchanged, so the caller's own handling stays in charge" do
      assert_raise ArgumentError, "boom", fn ->
        SchemaAccess.with_tenant_schema("tenant_0000000000000000000000000000000", fn ->
          raise ArgumentError, "boom"
        end)
      end
    end
  end

  describe "classify_error/2" do
    test "answers :other for an error that is not a missing schema, and logs nothing" do
      log =
        capture_log([level: :debug], fn ->
          assert :other =
                   SchemaAccess.classify_error(
                     "tenant_0000000000000000000000000000000",
                     %RuntimeError{message: "boom"}
                   )
        end)

      refute log =~ "tenant schema"
    end

    test "answers :gone for a purged tenant and :schema_unavailable for a live one" do
      %{schema_name: purged} = purged_tenant!("t3248-schema-access-classify-purged")
      %{schema_name: live} = tenant_with_vanished_schema!("t3248-schema-access-classify-live")

      gone =
        %Postgrex.Error{
          postgres: %{
            code: :undefined_table,
            message: "relation service_task_dispatches does not exist"
          }
        }

      capture_log([level: :debug], fn ->
        assert :gone = SchemaAccess.classify_error(purged, gone)
        assert :schema_unavailable = SchemaAccess.classify_error(live, gone)
      end)
    end
  end
end
