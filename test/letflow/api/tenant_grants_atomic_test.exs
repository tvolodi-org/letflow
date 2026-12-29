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

  test "when the audit entry cannot be written the grant is not stored", %{prefix: prefix} do
    Repo.query!(~s|ALTER TABLE "#{prefix}".audit_entries RENAME TO audit_entries_gone|)

    assert {:error, _reason} = put(prefix)
    assert settings(prefix) == %{}

    Repo.query!(~s|ALTER TABLE "#{prefix}".audit_entries_gone RENAME TO audit_entries|)
    assert {:ok, ["AssetsRead"]} = put(prefix)
    assert settings(prefix) == %{"storekeeper_grants" => ["AssetsRead"]}
  end
end
