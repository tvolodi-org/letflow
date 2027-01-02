Code.require_file("../modules/assets/assets_fixture.exs", __DIR__)
Code.require_file("../modules/catalog_items/catalog_items_fixture.exs", __DIR__)
Code.require_file("../modules/mes_core/batch_fixture.exs", __DIR__)

defmodule Letflow.ModuleUpgrade.PreviousPackTest do
  @moduledoc """
  T-1882 (PM D-139): a module version bump must be proven by an upgrade from the PREVIOUS released
  pack, through the real tenant routes. Each case below installs the current module on a committed
  tenant, puts the old entity shapes (the pack kept under `test/fixtures/previous_packs/`) in place of
  the current ones, sets the module row to the old version and runs `POST .../upgrade/plan` and
  `POST .../upgrade` as a tenant admin. The old shapes go in BEFORE any record is written, so the
  `decimal_strict` gate never sees records of a removed strict field.

  Limits (named, not hidden): only entity definitions are rolled back to the old shape; process
  definitions and settings stay current, so the plan shows entity-type changes only. Stock and
  locations hold no records in these cases (their writers need documents and masters); the records
  cases are catalog_items 0.3.0 (`upgrade_from_030_test.exs`) and assets 0.9.0
  (`assets/upgrade_from_090_test.exs`).

  `G1` is the guard: it pins, per module, the current version the upgrade tests were last run for.
  A version bump fails it until a new previous-pack case exists and the pin is moved. P1..P7 the
  cases, G1 the guard. `async: false` (committed tenants).
  """

  use Letflow.DataCase, async: false

  import Letflow.CatalogItemsFixture, only: [uom!: 2, item!: 3]

  import Plug.Conn
  import Plug.Test
  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.SolutionPack
  alias Letflow.Entities.Definitions
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.MesCore
  alias Letflow.Modules.TenantModule
  alias Letflow.TenantProvisioning.ColumnPromotion

  @old_hash String.duplicate("9", 64)
  @dir Path.expand("../../fixtures/previous_packs", __DIR__)

  # The money fields of the asset card carry `queried: true` since module `assets` 0.39.0
  # (L-15 S4); a tenant that installed the module earlier has no column for them.
  @money_attributes ~w(acquisition_cost accumulated_depreciation book_value)

  # The upgrade pairs with a test behind them: {module, old version, fixture, current version}.
  @pairs [
    {"assets", "0.28.0", "assets_0_28_0.json", "0.39.0"},
    {"catalog_items", "0.2.0", "catalog_items_0_2_0.json", "0.9.0"},
    {"locations", "0.4.0", "locations_0_4_0.json", "0.5.0"},
    {"stock", "0.10.0", "stock_0_10_0.json", "0.36.0"},
    {"stock", "0.14.0", "stock_0_14_0.json", "0.36.0"},
    {"codes", "0.3.0", "codes_0_3_0.json", "0.7.0"},
    {"org", "0.2.0", "org_0_2_0.json", "0.7.0"},
    {"org", "0.3.0", "org_0_3_0.json", "0.7.0"},
    {"org", "0.4.0", "org_0_4_0.json", "0.7.0"},
    {"org", "0.5.0", "org_0_5_0.json", "0.7.0"},
    {"org", "0.6.0", "org_0_6_0.json", "0.7.0"},
    {"mes_core", "0.1.0", "mes_core_0_1_0.json", "0.21.0"},
    {"hr", "0.12.0", "hr_0_12_0.json", "0.19.0"},
    {"hr", "0.13.0", "hr_0_13_0.json", "0.19.0"},
    {"hr", "0.14.0", "hr_0_14_0.json", "0.19.0"},
    {"hr", "0.15.0", "hr_0_15_0.json", "0.19.0"},
    {"hr", "0.16.0", "hr_0_16_0.json", "0.19.0"},
    {"hr", "0.17.0", "hr_0_17_0.json", "0.19.0"},
    {"hr", "0.18.0", "hr_0_18_0.json", "0.19.0"}
  ]

  # The current version each module's upgrade test was last run for (G1). A first release has no
  # previous pack and is pinned as such.
  @tested %{
    "assets" => "0.39.0",
    "catalog_items" => "0.9.0",
    "codes" => "0.7.0",
    "locations" => "0.5.0",
    "org" => "0.7.0",
    "stock" => "0.36.0",
    "exam" => "0.1.0",
    "mes_core" => "0.21.0",
    "procurement" => "0.1.0",
    "maintenance" => "0.10.0",
    "hr" => "0.19.0"
  }

  setup do
    fx = Letflow.AssetsFixture.installed_tenant!("t1882p")
    slug = Repo.get!(Identity.Tenant, fx.tenant_id).slug

    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "t1882p-#{Ecto.UUID.generate()}",
        display_name: "T-1882 test user",
        email: "t1882p-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: fx.schema_name)

    {:ok, %{plaintext: tok}} =
      Identity.create_token(user.id, %{roles: ["TENANT_ADMIN"], expires_at: nil},
        prefix: fx.schema_name
      )

    %{schema: fx.schema_name, tok: tok, slug: slug, tenant_id: fx.tenant_id}
  end

  defp downgrade!(schema, module_id, version, fixture) do
    {:ok, entry} = Catalog.fetch(module_id)
    document = @dir |> Path.join(fixture) |> File.read!() |> Jason.decode!()
    owner = ManagedTypes.owner_for!(entry)
    actor = Ecto.UUID.generate()

    # A type whose old shape equals the active one has nothing to roll back (and the shape index
    # refuses a duplicate row).
    names =
      for %{"name" => name, "logical_shape_version" => shape} <- document["entity_definitions"],
          name in Map.get(entry.manifest(), :manages_entity_types, []),
          differs?(name, shape, schema),
          do: name

    created =
      if names == [] do
        []
      else
        {:ok, created} =
          SolutionPack.install_entity_definitions(
            document,
            names,
            actor,
            [prefix: schema],
            owner
          )

        created
      end

    for name <- names, Enum.any?(created, &(&1.name == name)) do
      {:ok, _} = Definitions.activate_definition(name, actor, "T-1882 old shape", schema)
    end

    {1, _} =
      Repo.update_all(
        from(m in TenantModule, where: m.module_id == ^module_id),
        [set: [version: version, manifest_hash: @old_hash]],
        prefix: schema
      )

    names
  end

  # mes_core 0.1.0 was an empty shell: its module row existed and no recipe type did. The row is put in
  # place as 0.1.0 directly (the install of the current version would create the recipe types first);
  # its dependencies (org, catalog_items, locations, codes, stock) are installed by the fixture (T-3795).
  defp ensure_installed!(schema, "mes_core") do
    unless Repo.exists?(from(m in TenantModule, where: m.module_id == "mes_core"), prefix: schema) do
      Repo.insert!(
        %TenantModule{
          module_id: "mes_core",
          version: "0.1.0",
          installed_at: DateTime.utc_now(),
          manifest_hash: @old_hash,
          status: :active
        },
        prefix: schema
      )
    end
  end

  defp ensure_installed!(schema, module_id) do
    unless Repo.exists?(from(m in TenantModule, where: m.module_id == ^module_id), prefix: schema) do
      {:ok, _} =
        Letflow.Modules.Installs.install(module_id, Ecto.UUID.generate(),
          prefix: schema,
          rationale: "T-1882 previous pack upgrade"
        )
    end
  end

  # The SHAPE decides, not the text: the `(tenant, name, logical shape)` index refuses a second row
  # with the same shape, and a description (or a display name) is no part of the logical shape. A
  # type whose old definition differs from the active one only in those cannot be rolled back, and
  # does not need to be: the upgrade of such a type changes nothing and the stored text stays. That
  # is the rule the product applies itself (`reject_existing_shape/2` of
  # lib/letflow/definitions/solution_pack.ex); REQ-935 part 4 moved the pack description of
  # mes_signature, which is such a type.
  defp differs?(name, shape, schema) do
    {:ok, active} = Definitions.get_active_definition_by_name(name, schema)
    Base.encode16(active.logical_shape_version, case: :lower) != shape
  end

  defp post_json(ctx, path, body) do
    conn(:post, path, Jason.encode!(body))
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer " <> ctx.tok)
    |> put_req_header("x-tenant-slug", ctx.slug)
    |> Letflow.Router.call(Letflow.Router.init([]))
  end

  # L-15 S4: a tenant that installed assets 0.28.0 has no money column in its `assets_card`
  # table. The upgrade creates none for a newly queried field (the additive ensure never alters
  # a table that exists) and registers no promotion for it, so the allowlist resolves the field
  # as a JSON field and a report reads it from the record's own `field_values`. The fixture
  # installed the CURRENT module, whose table carries the three money columns; dropping them
  # (and their promotions) holds the shape of an installed-earlier tenant.
  defp drop_money_columns!(ctx) do
    for attribute <- @money_attributes do
      Repo.query!(
        ~s|ALTER TABLE "#{ctx.schema}".entity_assets_card DROP COLUMN IF EXISTS "#{attribute}"|,
        []
      )
    end

    Repo.delete_all(
      from(cp in ColumnPromotion,
        where:
          cp.tenant_id == ^ctx.tenant_id and cp.entity_type == "assets_card" and
            cp.attribute in ^@money_attributes
      )
    )
  end

  # The aggregate route answers the sum of a strict decimal as its canonical text; the shape of
  # `Decimal.parse/1` differs with the version of the decimal library, so every shape is accepted.
  defp decimal_eq?(value, expected) do
    Decimal.equal?(to_decimal!(value), Decimal.new(expected))
  end

  defp to_decimal!(%Decimal{} = value), do: value

  defp to_decimal!(value) when is_binary(value) do
    case Decimal.parse(value) do
      {decimal, ""} -> decimal
      {:ok, decimal} -> decimal
      {:ok, decimal, ""} -> decimal
      other -> raise "not a decimal: #{inspect(other)}"
    end
  end

  defp upgrade!(ctx, module_id) do
    plan = post_json(ctx, "/api/v1/tenant/modules/#{module_id}/upgrade/plan", %{})
    assert plan.status == 200, plan.resp_body
    report = Jason.decode!(plan.resp_body)
    assert report["upgrade_path_available"] == true
    refute report["up_to_date"]

    conn =
      post_json(ctx, "/api/v1/tenant/modules/#{module_id}/upgrade", %{
        "plan_hash" => report["plan_hash"],
        "rationale" => "T-1882 previous pack upgrade"
      })

    assert conn.status == 200, conn.resp_body
    report
  end

  for {{module_id, old, fixture, current}, i} <- Enum.with_index(@pairs, 1) do
    @tag timeout: 120_000
    test "P#{i} #{module_id} #{old} -> #{current} upgrades through the routes", ctx do
      module_id = unquote(module_id)
      ensure_installed!(ctx.schema, module_id)
      _names = downgrade!(ctx.schema, module_id, unquote(old), unquote(fixture))
      report = upgrade!(ctx, module_id)
      assert report["from_version"] == unquote(old)
      assert report["to_version"] == unquote(current)

      m = Repo.get_by!(TenantModule, [module_id: module_id], prefix: ctx.schema)
      {:ok, entry} = Catalog.fetch(module_id)
      assert m.version == entry.manifest().version
      assert m.version == unquote(current)

      again = post_json(ctx, "/api/v1/tenant/modules/#{module_id}/upgrade/plan", %{})
      assert Jason.decode!(again.resp_body)["up_to_date"] == true
    end
  end

  @tag timeout: 180_000
  test "P9 mes_core 0.1.0 (empty shell) -> 0.21.0: the recipe writers work after the upgrade",
       ctx do
    ensure_installed!(ctx.schema, "mes_core")
    _ = downgrade!(ctx.schema, "mes_core", "0.1.0", "mes_core_0_1_0.json")

    assert {:error, _} = Definitions.get_active_definition_by_name("mes_recipe", ctx.schema)

    report = upgrade!(ctx, "mes_core")
    assert report["from_version"] == "0.1.0" and report["to_version"] == "0.21.0"
    assert {:ok, _} = Definitions.get_active_definition_by_name("mes_recipe", ctx.schema)
    assert {:ok, _} = Definitions.get_active_definition_by_name("mes_work_order", ctx.schema)
    assert {:ok, _} = Definitions.get_active_definition_by_name("mes_batch_record", ctx.schema)
    assert {:ok, _} = Definitions.get_active_definition_by_name("mes_deviation", ctx.schema)
    assert {:ok, _} = Definitions.get_active_definition_by_name("mes_signature", ctx.schema)
    assert {:ok, _} = Definitions.get_active_definition_by_name("mes_qc_sample", ctx.schema)
    assert {:ok, _} = Definitions.get_active_definition_by_name("mes_qc_result", ctx.schema)

    opts = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end
    uom = uom!(ctx.schema, "KG-P9")
    flour = item!(ctx.schema, "FLOUR-P9", uom.record_id)
    bread = item!(ctx.schema, "BREAD-P9", uom.record_id)

    assert {:ok, recipe} =
             MesCore.create_recipe(
               ctx.schema,
               %{"code" => "R-P9", "name" => "Bread", "product_item_id" => bread.record_id},
               opts.()
             )

    assert {:ok, v} = MesCore.create_version(ctx.schema, recipe["record_id"], opts.())

    assert {:ok, %{"line_no" => 1}} =
             MesCore.add_line(
               ctx.schema,
               v["record_id"],
               %{"item_id" => flour.record_id, "uom_id" => uom.record_id, "quantity" => "1"},
               opts.()
             )

    assert {:ok, %{"status" => "approved"}} =
             MesCore.approve_version(ctx.schema, v["record_id"], opts.())
  end

  @tag timeout: 180_000
  test "REQ-928 AC6 mes_core 0.7.0 -> 0.21.0 keeps real records, adds the batch ledger storage and rolls back",
       ctx do
    {:ok, _} =
      Letflow.Modules.Installs.install("mes_core", Ecto.UUID.generate(),
        prefix: ctx.schema,
        rationale: "REQ-928 previous pack"
      )

    uom = uom!(ctx.schema, "KG-AC6").record_id

    m = %{
      uom: uom,
      item: item!(ctx.schema, "BREAD-AC6", uom).record_id,
      lot_item: item!(ctx.schema, "FLOUR-AC6", uom).record_id
    }

    batch = Letflow.MesBatchFixture.batch!(ctx.schema, m)
    records = mes_records(ctx.schema)

    assert records |> Enum.map(&hd/1) |> Enum.uniq() ==
             ~w(mes_batch_record mes_recipe mes_recipe_line mes_recipe_version mes_work_order)

    # a 0.7.0 tenant has no batch ledger partitions
    for table <- Map.values(Letflow.Ledger.Storage.partition_names("mes_core:batch")) do
      Repo.query!(~s(DROP TABLE "#{ctx.schema}"."#{table}" CASCADE))
    end

    assert [] == downgrade!(ctx.schema, "mes_core", "0.7.0", "mes_core_0_7_0.json")

    plan = post_json(ctx, "/api/v1/tenant/modules/mes_core/upgrade/plan", %{})
    report = Jason.decode!(plan.resp_body)
    assert report["from_version"] == "0.7.0" and report["to_version"] == "0.21.0"
    assert report["steps"] == [] and report["data_steps"] == []
    assert report["missing_ledger_storage"] == ["mes_core:batch"]

    upgrade!(ctx, "mes_core")
    assert Letflow.Ledger.Storage.missing(ctx.schema, ["mes_core:batch"]) == []

    assert Repo.get_by!(TenantModule, [module_id: "mes_core"], prefix: ctx.schema).version ==
             "0.21.0"

    assert mes_records(ctx.schema) == records

    # a batch event posts for the pre-upgrade batch on the new ledger storage
    alias Letflow.MesBatchFixture, as: B
    definition = B.activate!(ctx.schema, [B.mes_line()])
    task = B.start!(ctx.schema, definition, B.mes_vars(batch, "produce"))
    holder = Letflow.Support.TokenMintFixture.role_holder!(ctx.schema, ["TENANT_ADMIN"])
    assert {:ok, _} = B.complete(ctx.schema, task, holder)
    assert Letflow.LedgerPostFixture.ledger_counts(ctx.schema) != {0, 0, 0, 0}

    back =
      post_json(ctx, "/api/v1/tenant/modules/mes_core/rollback", %{
        "target_version" => "0.7.0",
        "rationale" => "REQ-928 rollback"
      })

    assert back.status == 200, back.resp_body

    assert Repo.get_by!(TenantModule, [module_id: "mes_core"], prefix: ctx.schema).version ==
             "0.7.0"

    assert mes_records(ctx.schema) == records
  end

  @tag timeout: 180_000
  test "REQ-929 AC10 mes_core 0.8.0 -> 0.21.0 imports the movement process and adds no storage",
       ctx do
    {:ok, _} =
      Letflow.Modules.Installs.install("mes_core", Ecto.UUID.generate(),
        prefix: ctx.schema,
        rationale: "REQ-929 previous pack"
      )

    _ = downgrade!(ctx.schema, "mes_core", "0.8.0", "mes_core_0_8_0.json")

    plan = post_json(ctx, "/api/v1/tenant/modules/mes_core/upgrade/plan", %{})
    report = Jason.decode!(plan.resp_body)
    assert report["from_version"] == "0.8.0" and report["to_version"] == "0.21.0"
    assert report["data_steps"] == [] and report["missing_ledger_storage"] == []

    upgrade!(ctx, "mes_core")

    assert Repo.get_by!(TenantModule, [module_id: "mes_core"], prefix: ctx.schema).version ==
             "0.21.0"

    assert Repo.exists?(
             from(d in Letflow.Definitions.ProcessDefinition,
               where: d.name == "mes_batch_movement"
             ),
             prefix: ctx.schema
           )
  end

  defp mes_records(schema) do
    %{rows: rows} =
      Repo.query!(
        ~s|SELECT entity_type, record_id::text, field_values FROM "#{schema}".entity_record_latest WHERE entity_type LIKE 'mes\\_%' AND NOT deleted ORDER BY 1, 2|
      )

    rows
  end

  @tag timeout: 180_000
  test "DA2 upgrade preserves existing cards and accepts new attributes", ctx do
    # REQ-777: the write-off header of 0.35.0 carries the three commission fields, so its shape
    # differs from the one of the 0.28.0 pack and the downgrade rolls it back too.
    assert ["assets_card", "assets_writeoff"] =
             downgrade!(ctx.schema, "assets", "0.28.0", "assets_0_28_0.json")

    # Hold the physical shape of a tenant that installed the module earlier (L-15 S4): its
    # `assets_card` table has no money column, so the field is read through the JSONB path.
    drop_money_columns!(ctx)

    actor = Ecto.UUID.generate()
    opts = fn -> %{actor_id: actor, idempotency_key: Ecto.UUID.generate()} end
    cards = Letflow.Modules.Assets.Cards

    assert {:ok, old} =
             cards.create_card(
               ctx.schema,
               %{
                 "inventory_number" => "DA2-UP",
                 "name" => "Existing asset",
                 "kind" => "fixed",
                 "acquisition_cost" => "123.45"
               },
               opts.()
             )

    report = upgrade!(ctx, "assets")
    assert report["from_version"] == "0.28.0"
    assert report["to_version"] == "0.39.0"

    assert {:ok, unchanged} =
             Letflow.Modules.ReadApi.lookup(ctx.schema, old["record_id"], ["assets_card"])

    assert unchanged == old

    # The money field of a card written BEFORE the upgrade is totalled by a report after it: the
    # upgrade changed nothing of the stored value, so the sum of the field is the card's own.
    conn =
      post_json(ctx, "/api/v1/entities/query/aggregate", %{
        "entity_type" => "assets_card",
        "aggregates" => [%{"fn" => "sum", "field" => "acquisition_cost"}]
      })

    assert conn.status == 200, conn.resp_body

    assert [%{"values" => %{"sum_acquisition_cost" => total}}] =
             Jason.decode!(conn.resp_body)["results"]

    assert decimal_eq?(total, "123.45")

    assert {:ok, updated} =
             cards.update_card(
               ctx.schema,
               old["record_id"],
               %{
                 "manufacturer" => "Upgrade Works",
                 "model" => "M29",
                 "serial_number" => "SN-UP",
                 "useful_life_months" => 60,
                 "commissioning_date" => "2026-11-16"
               },
               opts.()
             )

    assert updated["manufacturer"] == "Upgrade Works" and updated["useful_life_months"] == 60
    assert updated["inventory_number"] == old["inventory_number"]
    again = post_json(ctx, "/api/v1/tenant/modules/assets/upgrade/plan", %{})
    assert Jason.decode!(again.resp_body)["up_to_date"]
  end

  test "G1 every module's current version is the one its upgrade test was last run for" do
    current =
      Catalog.all_manifests()
      |> Enum.reject(&String.starts_with?(&1.id, "fixture"))
      |> Map.new(&{&1.id, &1.version})
      |> Map.drop(["runtime_demo"])

    assert current == @tested,
           "a module version changed: add or refresh its previous-pack upgrade test " <>
             "(test/fixtures/previous_packs, PreviousPackTest and, where the module holds records, " <>
             "an upgrade test with real records), then move the pin. got #{inspect(current)}"

    for {module_id, _old, _fixture, version} <- @pairs do
      assert Map.fetch!(@tested, module_id) == version
    end
  end
end
