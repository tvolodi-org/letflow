defmodule Letflow.Api.TenantGrantsAtomicTest do
  @moduledoc """
  T-5450 (audit T-5436, finding 17): a role-grant change and its audit entry are one transaction.

  `async: false`: tenant provisioning switches the sandbox to `:auto`.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Api.TenantGrants
  alias Letflow.Modules.TenantModule
  alias Letflow.TenantFixture

  setup do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t5450-grants")

    Repo.insert!(
      %TenantModule{
        module_id: "assets",
        version: "1.0.0",
        installed_at: DateTime.utc_now(),
        settings: %{}
      },
      prefix: t.schema_name
    )

    {:ok, prefix: t.schema_name}
  end

  defp settings(prefix),
    do: Repo.get_by!(TenantModule, [module_id: "assets"], prefix: prefix).settings

  defp put(prefix),
    do:
      TenantGrants.put_role(prefix, :STOREKEEPER, ["AssetsRead"], %{
        user_id: Ecto.UUID.generate()
      })

  # A third connection holds the row lock while both writers start, so that both are waiting
  # before either may write. Without FOR UPDATE both have then read the same old settings and
  # one role's grant is lost.
  test "two writers of one row keep both grants and both audit entries", %{prefix: prefix} do
    Repo.insert!(
      %TenantModule{
        module_id: "hr",
        version: "1.0.0",
        installed_at: DateTime.utc_now(),
        settings: %{}
      },
      prefix: prefix
    )

    test = self()

    holder =
      Task.async(fn ->
        Repo.transaction(fn ->
          Repo.query!(~s|SELECT 1 FROM "#{prefix}".tenant_modules FOR UPDATE|)
          send(test, :locked)

          receive do
            :release -> :ok
          end
        end)
      end)

    assert_receive :locked, 5_000

    writers =
      for {role, permission} <- [TASK_WORKER: "HrAccess", TENANT_AUDITOR: "HrAccess"] do
        Task.async(fn ->
          TenantGrants.put_role(prefix, role, [permission], %{user_id: Ecto.UUID.generate()})
        end)
      end

    Process.sleep(1_000)
    assert Enum.all?(writers, &(Task.yield(&1, 0) == nil))
    send(holder.pid, :release)
    Task.await(holder)

    assert [{:ok, _}, {:ok, _}] = Task.await_many(writers, 10_000)

    hr = Repo.get_by!(TenantModule, [module_id: "hr"], prefix: prefix)

    assert hr.settings["role_grants"] == %{
             "TASK_WORKER" => ["HrAccess"],
             "TENANT_AUDITOR" => ["HrAccess"]
           }

    assert Repo.query!(~s|SELECT count(*) FROM "#{prefix}".audit_entries
             WHERE resource_id = 'hr'|).rows == [[2]]
  end

  test "when the audit entry cannot be written the grant is not stored", %{prefix: prefix} do
    Repo.query!(~s|ALTER TABLE "#{prefix}".audit_entries RENAME TO audit_entries_gone|)

    assert {:error, _reason} = put(prefix)
    assert settings(prefix) == %{}

    Repo.query!(~s|ALTER TABLE "#{prefix}".audit_entries_gone RENAME TO audit_entries|)
    assert {:ok, ["AssetsRead"]} = put(prefix)
    assert settings(prefix) == %{"storekeeper_grants" => ["AssetsRead"]}
  end
end
