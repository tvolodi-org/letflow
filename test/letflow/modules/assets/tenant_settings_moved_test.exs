Code.require_file("counts_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.TenantSettingsMovedTest do
  @moduledoc """
  T-4820 (D-277): the assets count and reminder settings and the HR `unlinked_kinds` live in the
  tenant settings (closed vocabulary, one validation, the admin settings screen). The module readers
  take the tenant key first and fall back to the legacy module-row value, so a company that never
  moved its values keeps them.
  """

  use Letflow.DataCase, async: false

  alias Letflow.AssetsCountsFixture, as: F
  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.TenantSettings
  alias Letflow.Modules.Assets.Settings, as: AssetsSettings
  alias Letflow.Modules.Hr.Settings, as: HrSettings
  alias Letflow.TenantProvisioning

  setup do
    ctx = D.setup!([:a])
    {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(ctx.schema)
    {:ok, Map.put(ctx, :tenant_id, tenant_id)}
  end

  defp put_tenant_settings!(tenant_id, attrs) do
    {:ok, tenant} = Identity.get_tenant(tenant_id)

    cs =
      Tenant.settings_changeset(tenant, %{"settings" => Map.merge(tenant.settings || %{}, attrs)})

    assert cs.valid?, inspect(cs.errors)
    Repo.update!(cs)
  end

  test "M-1: an unmoved company keeps its legacy module-row values", ctx do
    F.put_setting!(ctx.schema, "count_signer_role", "chief")
    F.put_setting!(ctx.schema, "count_freeze_limit_minutes", 300)
    F.put_setting!(ctx.schema, "expiry_reminder_lead_days", 14)

    assert AssetsSettings.count_signer_role(ctx.schema) == "chief"
    assert AssetsSettings.count_freeze_limit_minutes(ctx.schema) == 300
    assert AssetsSettings.expiry_lead_days(ctx.schema) == 14
  end

  test "M-2: the tenant key wins over the legacy value", ctx do
    F.put_setting!(ctx.schema, "count_signer_role", "chief")
    F.put_setting!(ctx.schema, "count_freeze_limit_minutes", 300)
    F.put_setting!(ctx.schema, "expiry_reminder_lead_days", 14)

    put_tenant_settings!(ctx.tenant_id, %{
      "assets.count_signer_role" => "director",
      "assets.count_freeze_limit_minutes" => 60,
      "assets.expiry_lead_days" => 7
    })

    assert AssetsSettings.count_signer_role(ctx.schema) == "director"
    assert AssetsSettings.count_freeze_limit_minutes(ctx.schema) == 60
    assert AssetsSettings.expiry_lead_days(ctx.schema) == 7
  end

  test "M-3: with neither value the defaults apply", ctx do
    assert AssetsSettings.count_signer_role(ctx.schema) == "accountant"
    assert AssetsSettings.count_freeze_limit_minutes(ctx.schema) == 120
    assert AssetsSettings.expiry_lead_days(ctx.schema) == nil
  end

  test "M-4: the HR unlinked kinds read the tenant key, then the legacy row, then the default",
       ctx do
    assert HrSettings.unlinked_kinds(ctx.schema) == [
             "bonus",
             "weekend_work",
             "overtime",
             "business_trip",
             "transfer"
           ]

    put_tenant_settings!(ctx.tenant_id, %{"hr.unlinked_kinds" => []})
    assert HrSettings.unlinked_kinds(ctx.schema) == []
  end

  test "M-5: the validation of the four keys is the same as the legacy one", ctx do
    {:ok, tenant} = Identity.get_tenant(ctx.tenant_id)
    ok = fn st -> Tenant.settings_changeset(tenant, %{"settings" => st}).valid? end

    assert ok.(%{"assets.count_signer_role" => "x"})
    assert ok.(%{"assets.count_freeze_limit_minutes" => 5760})
    assert ok.(%{"assets.expiry_lead_days" => 3650})
    assert ok.(%{"hr.unlinked_kinds" => ["bonus"]})
    # nil clears a key
    assert ok.(%{"assets.expiry_lead_days" => nil})

    for bad <- [
          %{"assets.count_signer_role" => ""},
          %{"assets.count_signer_role" => String.duplicate("a", 129)},
          %{"assets.count_signer_role" => 7},
          %{"assets.count_freeze_limit_minutes" => 0},
          %{"assets.count_freeze_limit_minutes" => 5761},
          %{"assets.count_freeze_limit_minutes" => "60"},
          %{"assets.expiry_lead_days" => 0},
          %{"assets.expiry_lead_days" => 3651},
          %{"hr.unlinked_kinds" => ["No pe!"]},
          %{"hr.unlinked_kinds" => ["cancellation"]},
          %{"hr.unlinked_kinds" => ["bonus", "bonus"]},
          %{"hr.unlinked_kinds" => "bonus"}
        ] do
      refute ok.(bad), inspect(bad)
    end
  end

  test "M-6: the readers ignore an invalid stored tenant value" do
    assert TenantSettings.assets_count_signer_role(%{"assets.count_signer_role" => ""}) == nil

    assert TenantSettings.assets_count_freeze_limit_minutes(%{
             "assets.count_freeze_limit_minutes" => 0
           }) == nil

    assert TenantSettings.assets_expiry_lead_days(nil) == nil
    assert TenantSettings.hr_unlinked_kinds(%{}) == nil
  end
end
