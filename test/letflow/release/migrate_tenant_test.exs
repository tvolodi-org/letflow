defmodule Letflow.Release.MigrateTenantTest do
  @moduledoc """
  T-3441 (P3) -- `Letflow.Release.migrate_tenant/1` and
  `Letflow.TenantProvisioning.replay_migrations_for_schema/1`: the operator's per-tenant
  migration for ONE restored schema.

  Like `test/letflow/tenant_provisioning_test.exs`, this file switches the Repo to
  Sandbox `:auto` mode: `Ecto.Migrator` needs a second, independent connection, which a
  sandboxed connection cannot give it. The schemas and the rows created here are real
  and are dropped again in `on_exit/1`.
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureIO
  import Ecto.Query, only: [from: 2]

  alias Letflow.Identity.Tenant
  alias Letflow.Release
  alias Letflow.Repo
  alias Letflow.TenantProvisioning
  alias Letflow.TenantProvisioning.Registration
  alias Letflow.Test.SandboxAutoMode

  setup do
    SandboxAutoMode.enter_auto_mode!(Letflow.Repo)

    # Registered FIRST so it runs LAST (ExUnit runs on_exit/1 callbacks in LIFO
    # order): the cleanup below still needs :auto mode active to commit its own
    # DROP SCHEMA / delete_all work.
    on_exit(fn -> SandboxAutoMode.exit_auto_mode!(Letflow.Repo) end)

    tenant_a = insert_tenant!()
    tenant_b = insert_tenant!()
    schema_a = provision!(tenant_a.id)
    schema_b = provision!(tenant_b.id)

    on_exit(fn -> cleanup([tenant_a, tenant_b]) end)

    %{tenant_a: tenant_a, tenant_b: tenant_b, schema_a: schema_a, schema_b: schema_b}
  end

  defp opts, do: [halt: false, start: false]

  defp insert_tenant! do
    %Tenant{}
    |> Tenant.create_changeset(
      %{
        slug: Letflow.TenantSlugFixture.unique_slug("t3441"),
        display_name: "T-3441 Migrate Tenant"
      },
      :disabled
    )
    |> Repo.insert!()
  end

  defp provision!(tenant_id) do
    assert {:ok, %Registration{schema_name: schema_name}} =
             TenantProvisioning.provision_tenant_schema(tenant_id)

    schema_name
  end

  defp cleanup(tenants) do
    for tenant <- tenants do
      {:ok, schema_name} = TenantProvisioning.schema_name_for_tenant(tenant.id)
      Repo.query!(~s(DROP SCHEMA IF EXISTS "#{schema_name}" CASCADE))
      Repo.delete_all(from(r in Registration, where: r.tenant_id == ^tenant.id))
      Repo.delete_all(from(t in Tenant, where: t.id == ^tenant.id))
    end
  end

  defp table_count(schema_name) do
    %{rows: [[count]]} =
      Repo.query!(
        "SELECT count(*) FROM information_schema.tables WHERE table_schema = $1",
        [schema_name]
      )

    count
  end

  describe "migrate_tenant/2" do
    test "replays for the named tenant only, and reports the version before and after", %{
      tenant_a: tenant_a,
      tenant_b: tenant_b,
      schema_a: schema_a,
      schema_b: schema_b
    } do
      # a provisioned but never migrated schema: no schema_migrations table yet
      assert TenantProvisioning.tenant_migration_version(schema_a) == 0
      assert table_count(schema_a) == 0

      {result, out} = with_io(fn -> Release.migrate_tenant(schema_a, opts()) end)

      assert {:ok, summary} = result
      assert summary.schema_name == schema_a
      assert summary.version_before == 0
      assert summary.version_after > 0
      assert out =~ "TENANT_MIGRATION schema=#{schema_a}"
      assert out =~ "version_before=0 version_after=#{summary.version_after}"

      # the named tenant's schema now carries the tenant-scoped tables
      assert table_count(schema_a) > 0

      assert %Registration{migrations_applied_at: %NaiveDateTime{}} =
               Repo.get_by(Registration, tenant_id: tenant_a.id)

      # ...and NO other schema was touched: the second tenant is still empty and
      # unmigrated (the boot-time replay, replay_all_pending/0, would have migrated it)
      assert table_count(schema_b) == 0
      assert TenantProvisioning.tenant_migration_version(schema_b) == 0
      assert is_nil(Repo.get_by(Registration, tenant_id: tenant_b.id).migrations_applied_at)
    end

    test "a second run applies nothing and reports the same version before and after", %{
      schema_a: schema_a
    } do
      assert {:ok, first} = Release.migrate_tenant(schema_a, opts())
      assert first.applied != []

      assert {:ok, second} = Release.migrate_tenant(schema_a, opts())
      assert second.applied == []
      assert second.version_before == first.version_after
      assert second.version_after == first.version_after
    end

    test "a schema name outside the registry is refused and never executed" do
      unknown = "tenant_" <> String.duplicate("a", 32)

      {result, out} = with_io(fn -> Release.migrate_tenant(unknown, opts()) end)

      assert {:error, :not_in_registry} = result
      assert out =~ "ERROR not_in_registry"
      refute out =~ "TENANT_MIGRATION"
    end

    test "a failed registry read is a token, never an exception" do
      # a NUL byte makes PostgreSQL itself refuse the registry read, the FIRST query of the replay
      name = "tenant_" <> <<0>>

      assert {:error, :schema_unreadable} =
               TenantProvisioning.replay_migrations_for_schema(name)

      {result, out} = with_io(fn -> Release.migrate_tenant(name, opts()) end)

      assert {:error, :schema_unreadable} = result
      assert out == "ERROR schema_unreadable\n"
    end

    test "the replay inside a transaction of the calling process cannot see the table it creates",
         %{tenant_a: tenant_a, schema_a: schema_a} do
      # The trap `docs/anti-patterns.md` records: the migrator runs each migration in its
      # own Task, i.e. on its own connection, so the CREATE of the tenant's
      # `schema_migrations` table stays uncommitted on the caller's connection and the
      # replay dies on the version INSERT, not on the CREATE. That is why the operator
      # entry point replays OUTSIDE a transaction and takes the advisory lock as a
      # SESSION lock on a checked-out connection (`replay_for_tenant/2`).
      #
      # `replay_migrations/2` rescues the raise, so the transaction function returns a
      # value and the transaction COMMITS: the table the migrator created stays, empty.
      result = Repo.transaction(fn -> TenantProvisioning.replay_migrations(tenant_a.id) end)

      # The reason is what matters; the transaction's own wrapper is not the subject.
      {_status, reason} = result
      assert {:error, {:migration_failed, error}} = reason
      # A Postgrex error carries its text in `postgres`, not in the `:message` field.
      assert Exception.message(error) =~ "schema_migrations"

      # The failed run applied no version: the tenant's own version is still 0.
      assert TenantProvisioning.tenant_migration_version(schema_a) == 0
    end
  end
end
