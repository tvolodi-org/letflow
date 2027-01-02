defmodule Letflow.TenantModuleUpgradesMigrationTest do
  @moduledoc """
  GH #3578 / REQ-640 criteria 6-8 (tests T1..T8): the tenant migration that creates the empty
  `tenant_module_upgrades` journal table, its schema, provisioning registration and isolation.
  `async: false` (tenant provisioning and DDL).

  T2 was amended by T-5737 (decision 0066 D7): the kinds `uninstall` and `reactivate` exist since
  the uninstall record, so the column takes four kinds and refuses a fifth.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Modules.TenantModuleUpgrade
  alias Letflow.Repo.Migrations.CreateTenantModuleUpgrades
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning

  @version 20_261_101_100_001
  @columns ~w(id module_id from_version to_version kind state plan_hash actor_id rationale step_id
              step_cursor steps_done touches catchup_from_seq runner_id epoch heartbeat_at
              started_at finished_at error_code)

  setup do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "r640-mig")
    {:ok, schema: tenant.schema_name, tenant_id: tenant.tenant_id}
  end

  defp column_names(schema) do
    %{rows: rows} =
      Repo.query!(
        "SELECT column_name FROM information_schema.columns " <>
          "WHERE table_schema = $1 AND table_name = 'tenant_module_upgrades'",
        [schema]
      )

    rows |> List.flatten() |> Enum.sort()
  end

  defp attrs(over \\ %{}),
    do:
      Map.merge(
        %{
          module_id: "catalog_items",
          from_version: "0.1.0",
          to_version: "0.2.0",
          kind: :upgrade,
          state: :planned
        },
        over
      )

  test "T1 exactly the 20 columns and no tenant_id", %{schema: schema} do
    assert column_names(schema) == Enum.sort(@columns)
    assert length(@columns) == 20
    refute "tenant_id" in column_names(schema)
  end

  test "T2 the four kinds are accepted, a fifth is refused", %{schema: schema} do
    # Decision 0066 D7 (T-5737, slice L02-C): the uninstall record added the kinds `uninstall`
    # and `reactivate` to the column the upgrade record created with two.
    for kind <- [:upgrade, :rollback, :uninstall, :reactivate] do
      cs = TenantModuleUpgrade.changeset(%TenantModuleUpgrade{}, attrs(%{kind: kind}))
      assert cs.valid?
      assert {:ok, _} = Repo.insert(cs, prefix: schema)
    end

    cs = TenantModuleUpgrade.changeset(%TenantModuleUpgrade{}, attrs(%{kind: :bogus}))
    refute cs.valid?
    assert {:error, _} = Repo.insert(cs, prefix: schema)
    assert length(Repo.all(TenantModuleUpgrade, prefix: schema)) == 4
  end

  test "T3 five states accepted, a sixth is refused", %{schema: schema} do
    for state <- [:planned, :running, :failed, :done, :abandoned] do
      cs = TenantModuleUpgrade.changeset(%TenantModuleUpgrade{}, attrs(%{state: state}))
      assert {:ok, _} = Repo.insert(cs, prefix: schema)
    end

    refute TenantModuleUpgrade.changeset(%TenantModuleUpgrade{}, attrs(%{state: :bogus})).valid?
    assert length(Repo.all(TenantModuleUpgrade, prefix: schema)) == 5
  end

  test "T4 upgrade and rollback round-trip with defaults", %{schema: schema} do
    for kind <- [:upgrade, :rollback] do
      cs =
        TenantModuleUpgrade.changeset(
          %TenantModuleUpgrade{},
          attrs(%{kind: kind, touches: %{"a" => 1}})
        )

      assert {:ok, row} = Repo.insert(cs, prefix: schema)
      back = Repo.get!(TenantModuleUpgrade, row.id, prefix: schema)
      assert back.kind == kind
      assert back.epoch == 1
      assert back.steps_done == []
      assert back.touches == %{"a" => 1}
    end
  end

  test "T5 registered in the manifest, fresh tenant has it, replay restores a missing one", %{
    schema: schema,
    tenant_id: tenant_id
  } do
    # later migrations append after it (REQ-692 added CreateLedgerPerLedgerIdKeys, REQ-710
    # CreateLedgerPartitionedTables, REQ-711 MoveLedgerFksToPartitions, REQ-626 CreateProcurementAttachments,
    # REQ-577 CreateEntityTypeWriteAccessTables, REQ-635 CreateEntityScopeDeclarations, REQ-623, REQ-624, REQ-603, T-1389, T-2040 attachments, T-2133 upload_events, T-2588 AddActorKindToAuditEntries,
    # T-2589 CreatePlatformStepDispatches, T-2597 CreateOutboundDestinations, T-3580 CreateStockVoicePosting,
    # T-4745 CreateDictionaryValues, T-4776 CreateHrCalendar, T-4832 WidenOfficialFormTemplateFormIdChk, T-4907 AttachmentsDocumentKind, T-5158 AddStandardVersionToOfficialFormTemplates, T-5365 CreateOfficialFormConstants, T-5366 DropHrCompanySignerStartUnique, T-5441 BackfillHrTypeRestrictions after)
    manifest = TenantProvisioning.tenant_scoped_migrations()
    assert {@version, CreateTenantModuleUpgrades} = Enum.at(manifest, -56)

    assert {20_261_104_100_001, Letflow.Repo.Migrations.CreateLedgerPerLedgerIdKeys} =
             Enum.at(manifest, -55)

    assert {20_261_104_200_001, Letflow.Repo.Migrations.CreateLedgerPartitionedTables} =
             Enum.at(manifest, -54)

    assert {20_261_104_300_001, Letflow.Repo.Migrations.MoveLedgerFksToPartitions} =
             Enum.at(manifest, -53)

    assert {20_261_105_300_001, Letflow.Repo.Migrations.OpenDocumentArtefactHashWriteOnce} =
             Enum.at(manifest, -49)

    assert {20_261_105_400_001, Letflow.Repo.Migrations.AddPrintOverridePinToDocumentVersions} =
             Enum.at(manifest, -48)

    assert {20_261_105_500_001, Letflow.Repo.Migrations.CreatePurgeRequestsAndDeleteGuards} =
             Enum.at(manifest, -47)

    assert {20_261_106_100_001, Letflow.Repo.Migrations.AddAcceptedManifestHashesToTenantModules} =
             Enum.at(manifest, -45)

    assert {20_261_106_200_001, Letflow.Repo.Migrations.RaisePostingLegCap} =
             Enum.at(manifest, -44)

    assert column_names(schema) != []

    Repo.query!(~s(DROP TABLE "#{schema}".tenant_module_upgrades))
    Repo.query!(~s(DELETE FROM "#{schema}".schema_migrations WHERE version = $1), [@version])
    assert column_names(schema) == []

    assert {:ok, _} = TenantProvisioning.replay_migrations(tenant_id)
    assert column_names(schema) == Enum.sort(@columns)
    assert Repo.all(TenantModuleUpgrade, prefix: schema) == []
  end

  test "T6 a row in tenant A is invisible in tenant B; no public table", %{schema: a} do
    b = TenantFixture.provisioned_tenant!(slug_prefix: "r640-mb").schema_name
    cs = TenantModuleUpgrade.changeset(%TenantModuleUpgrade{}, attrs())
    assert {:ok, _} = Repo.insert(cs, prefix: a)
    assert length(Repo.all(TenantModuleUpgrade, prefix: a)) == 1
    assert Repo.all(TenantModuleUpgrade, prefix: b) == []

    %{rows: rows} =
      Repo.query!(
        "SELECT 1 FROM information_schema.tables WHERE table_schema = 'public' " <>
          "AND table_name = 'tenant_module_upgrades'"
      )

    assert rows == []
  end

  test "T7 the fixture table list carries the table" do
    assert "tenant_module_upgrades" in TenantFixture.expected_tenant_tables()

    assert Enum.count(TenantFixture.expected_tenant_tables(), &(&1 == "tenant_module_upgrades")) ==
             1
  end

  test "T8 only the schema, the provisioning list and moduledocs mention the table in lib" do
    hits =
      "lib/**/*.ex"
      |> Path.wildcard()
      |> Enum.filter(&(File.read!(&1) =~ "tenant_module_upgrades"))
      |> Enum.sort()

    # T-5737 added `lib/letflow/modules/upgrade_journal.ex`: the journal READ of the tenant's own
    # rows (decision 0066 D7 slice 4). It names the table in its moduledoc and reaches it only
    # through the schema module, so the rule of T8 (no lib file touches the table but through the
    # schema) still holds.
    assert hits == [
             "lib/letflow/modules/tenant_module_upgrade.ex",
             "lib/letflow/modules/upgrade_journal.ex",
             "lib/letflow/tenant_provisioning.ex"
           ]
  end
end
