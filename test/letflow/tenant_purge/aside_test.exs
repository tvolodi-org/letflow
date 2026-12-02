defmodule Letflow.TenantPurge.AsideTest do
  @moduledoc """
  T-3444 (P7 of the one-tenant restore): the aside copy of a restored tenant schema, which a purge
  of the tenant drops and the sweep removes after its drop-after date. Fixture tenants and a
  scratch database only.

  `async: false`: provisioning flips the sandbox to `:auto`, and the platform-tenant pin and the
  provisioner setting are VM-global. The sweep is global, so its counts are lower bounds.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Identity.Tenant
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioner.Config
  alias Letflow.TenantProvisioner.Lifecycle
  alias Letflow.TenantProvisioner.Sweep
  alias Letflow.TenantPurge
  alias Letflow.TenantPurge.Aside

  @day 86_400

  setup do
    platform = TenantFixture.provisioned_tenant!(slug_prefix: "t3444-plat")
    Fixture.pin!(platform.tenant_id)
    previous = Application.get_env(:letflow, Letflow.TenantProvisioner)
    Application.put_env(:letflow, Letflow.TenantProvisioner, retention_days: 30)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:letflow, Letflow.TenantProvisioner, previous),
        else: Application.delete_env(:letflow, Letflow.TenantProvisioner)
    end)

    %{platform: platform}
  end

  # --- helpers ---------------------------------------------------------------

  defp tenant!, do: TenantFixture.provisioned_tenant!(slug_prefix: "t3444-v")

  # An aside copy of `schema` holding one row of "tenant data", dropped again on exit.
  defp aside!(schema, kind \\ "aside", date \\ "20261101") do
    name = "#{kind}_#{date}_#{schema}"
    Repo.query!(~s(CREATE SCHEMA "#{name}"))
    Repo.query!(~s|CREATE TABLE "#{name}".events (payload text)|)
    Repo.query!(~s|INSERT INTO "#{name}".events VALUES ('tenant data')|)

    on_exit(fn ->
      Letflow.Test.SandboxAutoMode.enter_auto_mode!(Letflow.Repo)
      Repo.query!(~s(DROP SCHEMA IF EXISTS "#{name}" CASCADE))
    end)

    name
  end

  defp schema_exists?(name) do
    Repo.query!("SELECT 1 FROM pg_namespace WHERE nspname = $1", [name]).rows != []
  end

  # --- purge -----------------------------------------------------------------

  defp deletable!(v) do
    id = v.tenant_id
    Repo.update_all(from(t in Tenant, where: t.id == ^id), set: [status: :inactive])

    Repo.insert!(%Lifecycle{
      tenant_id: id,
      lifecycle: "suspended",
      tier: "demo",
      language: "en",
      deletion_requested_at: DateTime.add(DateTime.utc_now(), -31 * @day, :second)
    })

    on_exit(fn ->
      Letflow.Test.SandboxAutoMode.enter_auto_mode!(Letflow.Repo)
      Repo.delete_all(from(l in Lifecycle, where: l.tenant_id == ^id))
    end)

    id
  end

  describe "purge" do
    test "P1 a purge after a restore leaves no aside copy of that tenant" do
      v = tenant!()
      neighbour = tenant!()
      aside = aside!(v.schema_name)
      failed = aside!(v.schema_name, "failed", "20261201T101112Z")
      kept = aside!(neighbour.schema_name)

      assert {:ok, :purged} = TenantPurge.purge(deletable!(v), :provisioner)

      refute schema_exists?(v.schema_name)
      refute schema_exists?(aside)
      refute schema_exists?(failed)
      assert schema_exists?(kept)
      assert schema_exists?(neighbour.schema_name)
    end

    test "P2 a refused purge keeps the aside copy" do
      v = tenant!()
      aside = aside!(v.schema_name)
      id = deletable!(v)

      Repo.update_all(from(t in Tenant, where: t.id == ^id), set: [status: :active])

      assert {:error, :not_eligible} = TenantPurge.purge(id, :provisioner)
      assert schema_exists?(aside)
    end
  end

  describe "the sweep" do
    test "S1 removes a copy after its drop-after date, not on or before it", %{platform: platform} do
      v = tenant!()
      old = aside!(v.schema_name, "aside", "20261101")
      failed = aside!(v.schema_name, "failed", "20261102T000000Z")
      young = aside!(v.schema_name, "aside", "20261103")
      undated = aside!(v.schema_name, "aside", "99999999")
      platforms = aside!(platform.schema_name, "aside", "20261101")

      # keep 14 days: the copy of 1 Nov is kept through 15 Nov
      Sweep.run(now: ~U[2026-11-15 23:59:59Z])
      assert schema_exists?(old)

      Sweep.run(now: ~U[2026-11-17 00:00:00Z])
      refute schema_exists?(old)
      refute schema_exists?(failed)
      assert schema_exists?(young)
      # no readable date, and the platform tenant: left for the operator
      assert schema_exists?(undated)
      assert schema_exists?(platforms)
      assert schema_exists?(v.schema_name)
    end

    test "S2 the keep time is the setting (7 days on QA)" do
      v = tenant!()
      aside = aside!(v.schema_name, "aside", "20261101")
      Application.put_env(:letflow, Letflow.TenantProvisioner, restore_aside_keep_days: 7)

      assert %{dropped: dropped, failed: 0} = Aside.sweep(now: ~U[2026-11-09 00:00:00Z])
      assert dropped >= 1
      refute schema_exists?(aside)
    end

    test "S3 a fault of the aside step does not change the tenant counters" do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert %{failed: 0} = Sweep.run(aside: fn _opts -> raise "secret detail" end)
        end)

      assert log =~ "aside copy sweep failed (reason=RuntimeError)"
      refute log =~ "secret detail"
    end
  end

  describe "the setting" do
    test "C1 default 14 days, parsed, bounded, read by runtime.exs" do
      assert Config.restore_aside_keep_days() == 14
      var = "LETFLOW_RESTORE_ASIDE_KEEP_DAYS"

      assert {:ok, %{provisioner: [restore_aside_keep_days: 7]}} =
               Config.parse(%{var => "7"}, :test)

      for bad <- ["0", "3651", "x"] do
        assert {:error, ^var} = Config.parse(%{var => bad}, :test)
      end

      [_, list] =
        Regex.run(~r/provisioner_env =\s*~w\((.*?)\)/s, File.read!("config/runtime.exs"))

      assert list =~ var
      assert File.read!("deploy/.env.example") =~ var
    end
  end
end
