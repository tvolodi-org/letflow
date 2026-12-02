defmodule Letflow.Release.RestoreAuditTest do
  @moduledoc """
  T-3592 (P6 of the one-tenant restore): the audit line of a restore in the PLATFORM tenant's
  chain. Fixture tenants and a scratch database only.

  `async: false`: provisioning flips the sandbox to `:auto`, and the platform-tenant pin and the
  provisioner setting are VM-global.
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureIO
  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.Identity.GroupMember
  alias Letflow.Identity.Group
  alias Letflow.Identity.TenantRole
  alias Letflow.Identity.User
  alias Letflow.Release
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.TenantFixture

  @stamp "20261130T010203Z"
  @sha String.duplicate("ab", 32)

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

  # A user of the platform tenant; `admin?: true` binds the PLATFORM_ADMIN platform role to them.
  defp operator!(prefix, opts) do
    n = System.unique_integer([:positive])

    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "t3444-op-#{n}",
        display_name: "Operator",
        email: "t3444-op-#{n}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: Keyword.get(opts, :status, :active),
        auth_source: :internal
      })
      |> Repo.insert!(prefix: prefix)

    if Keyword.get(opts, :admin?, true) do
      group_id =
        Repo.one(
          from(r in TenantRole,
            where: r.name == "PLATFORM_ADMIN" and r.kind == :platform_role,
            select: r.group_id
          ),
          prefix: prefix
        ) || bind_platform_admin!(prefix)

      %GroupMember{}
      |> Ecto.Changeset.change(%{group_id: group_id, user_id: user.id})
      |> Repo.insert!(prefix: prefix)
    end

    user.id
  end

  defp bind_platform_admin!(prefix) do
    name = "t3444-admins-#{System.unique_integer([:positive])}"

    group =
      %Group{}
      |> Ecto.Changeset.change(%{name: name, display_name: name})
      |> Repo.insert!(prefix: prefix)

    %TenantRole{}
    |> Ecto.Changeset.change(%{name: "PLATFORM_ADMIN", group_id: group.id, kind: :platform_role})
    |> Repo.insert!(prefix: prefix)

    group.id
  end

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

  defp details(extra \\ %{}) do
    Map.merge(
      %{
        set_stamp: @stamp,
        manifest_sha256: @sha,
        from: "2026-11-30T01:02:03Z",
        rows_before: %{"events" => 7, "ledger_entry" => 2},
        rows_after: %{"events" => 4, "ledger_entry" => 2},
        checks: %{"manifest" => "pass", "ledger_replay" => "pass"}
      },
      extra
    )
  end

  defp record(schema, operator, details) do
    with_io(fn ->
      Release.record_tenant_restore(schema, operator, details, halt: false, start: false)
    end)
  end

  defp restored_entries(platform, tenant_id) do
    Repo.all(
      from(e in Entry,
        where: e.action == "platform.tenant.restored" and e.resource_id == ^tenant_id
      ),
      prefix: platform.schema_name
    )
  end

  # --- P6 --------------------------------------------------------------------

  describe "record_tenant_restore/4" do
    test "A1 variant A: the row is in the platform chain and is read back", %{platform: platform} do
      v = tenant!()
      operator = operator!(platform.schema_name, [])

      {result, out} = record(v.schema_name, operator, details())

      assert {:ok, %{aside_name: nil, aside_drop_after: nil}} = result
      assert out =~ "TENANT_RESTORE_AUDIT schema=#{v.schema_name} aside=none drop_after=none"

      assert [entry] = restored_entries(platform, v.tenant_id)
      assert entry.actor_id == operator
      assert entry.actor_kind == "user"
      assert entry.resource_type == "tenant"
      assert entry.before_state == nil

      assert entry.after_state == %{
               "set_stamp" => @stamp,
               "manifest_sha256" => @sha,
               "from" => "2026-11-30T01:02:03Z",
               "rows_before" => %{"events" => 7, "ledger_entry" => 2},
               "rows_after" => %{"events" => 4, "ledger_entry" => 2},
               "aside_name" => nil,
               "aside_drop_after" => nil,
               "checks" => %{"manifest" => "pass", "ledger_replay" => "pass"}
             }

      # the restored tenant's own chain does not carry the operator's line
      assert restored_entries(v, v.tenant_id) == []
    end

    test "A2 variant B: the aside name and its drop-after date follow the setting", %{
      platform: platform
    } do
      v = tenant!()
      operator = operator!(platform.schema_name, [])
      aside = aside!(v.schema_name, "aside", "20261201")

      assert {{:ok, %{aside_drop_after: "2026-12-15"}}, _out} =
               record(v.schema_name, operator, details(%{aside_name: aside}))

      Application.put_env(:letflow, Letflow.TenantProvisioner, restore_aside_keep_days: 7)

      assert {{:ok, %{aside_drop_after: "2026-12-08"}}, out} =
               record(v.schema_name, operator, details(%{aside_name: aside}))

      assert out =~ "aside=#{aside} drop_after=2026-12-08"

      assert Enum.map(restored_entries(platform, v.tenant_id), & &1.after_state["aside_name"]) ==
               [aside, aside]
    end

    test "A3 only an active platform admin of the platform tenant is the actor", %{
      platform: platform
    } do
      v = tenant!()

      refused = [
        operator!(platform.schema_name, admin?: false),
        operator!(platform.schema_name, status: :inactive),
        # an admin binding in the RESTORED tenant's own schema counts for nothing (INV-10)
        operator!(v.schema_name, []),
        Ecto.UUID.generate(),
        "not-a-uuid",
        nil
      ]

      for operator <- refused do
        assert {{:error, :operator_not_platform_admin}, "ERROR operator_not_platform_admin\n"} =
                 record(v.schema_name, operator, details())
      end

      assert restored_entries(platform, v.tenant_id) == []
    end

    test "A4 an unknown schema and the platform tenant are refused", %{platform: platform} do
      operator = operator!(platform.schema_name, [])

      assert {{:error, :not_in_registry}, _} = record("public", operator, details())

      assert {{:error, :platform_tenant_protected}, _} =
               record(platform.schema_name, operator, details())

      assert restored_entries(platform, platform.tenant_id) == []
    end

    test "A6 a failed restore writes no restored line; a committed one writes it", %{
      platform: platform
    } do
      v = tenant!()
      operator = operator!(platform.schema_name, [])
      failed = details(%{checks: %{"manifest" => "pass", "ledger_replay" => "fail"}})

      assert {{:error, :restore_failed}, "ERROR restore_failed\n"} =
               record(v.schema_name, operator, failed)

      assert restored_entries(platform, v.tenant_id) == []
      assert {{:ok, _}, _} = record(v.schema_name, operator, details())
      assert [_one] = restored_entries(platform, v.tenant_id)
    end

    test "A5 nothing but stamps, digests, counts and check verdicts is accepted", %{
      platform: platform
    } do
      v = tenant!()
      other = tenant!()
      operator = operator!(platform.schema_name, [])
      canary = "canary@example.com"
      long = String.duplicate("a", 100_000)

      bad = [
        {:set_stamp, canary},
        {:set_stamp, @stamp <> "\n"},
        {:set_stamp, long},
        {:manifest_sha256, String.upcase(@sha)},
        {:manifest_sha256, long},
        {:from, canary},
        {:from, long},
        {:rows_before, %{"events" => canary}},
        {:rows_before, %{canary => 1}},
        {:rows_before, %{long => 1}},
        {:rows_after, %{"events" => -1}},
        {:rows_after, %{"events" => Integer.pow(10, 30)}},
        {:rows_after, %{}},
        {:rows_after, Map.new(1..65, &{"t#{&1}", &1})},
        {:rows_after, [canary]},
        {:checks, %{"manifest" => canary}},
        {:checks, %{}},
        {:aside_name, canary},
        {:aside_name, long},
        # another tenant's aside copy, and one that does not exist
        {:aside_name, aside!(other.schema_name)},
        {:aside_name, "aside_20261101_#{v.schema_name}"}
      ]

      for {key, value} <- bad do
        {result, out} = record(v.schema_name, operator, details(%{key => value}))
        assert result == {:error, :"invalid_#{key}"}, "accepted #{key}"
        assert out == "ERROR invalid_#{key}\n"
      end

      assert {{:error, :invalid_details}, _} = record(v.schema_name, operator, "nonsense")
      assert restored_entries(platform, v.tenant_id) == []
    end
  end
end
