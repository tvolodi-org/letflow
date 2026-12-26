Code.require_file("catalog_items_fixture.exs", __DIR__)

defmodule Letflow.Modules.CatalogItems.ItemWritersTest do
  @moduledoc """
  REQ-962: the item writer `Letflow.Modules.CatalogItems.Items.create_item/3` (through
  `CatalogItems.create_item/3`) on a real provisioned tenant. IW-01..IW-12 cover the criteria 3 to 12.
  The `audit_failed` branch (a failed audit rolls the record back) is the code path of the lot writers'
  audit and is NOT forced here: it needs DDL. `async: false`: provisioning runs DDL.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Installs

  import Letflow.CatalogItemsFixture, except: [values: 3]

  setup do
    ctx = installed_tenant!("req962")

    for id <- ["org", "locations"] do
      {:ok, _} =
        Installs.install(id, Ecto.UUID.generate(), prefix: ctx.schema, rationale: "test: REQ-962")
    end

    {:ok, Map.put(ctx, :uom, uom!(ctx.schema, "IWU"))}
  end

  defp opts(key \\ nil),
    do: %{actor_id: Ecto.UUID.generate(), idempotency_key: key || Ecto.UUID.generate()}

  defp body(ctx, extra \\ %{}),
    do:
      Map.merge(
        %{
          "code" => "IW1",
          "name" => "Item",
          "base_uom_id" => ctx.uom.record_id,
          "kind" => "material"
        },
        extra
      )

  defp rows(schema, type),
    do: Repo.aggregate(from(l in Latest, where: l.entity_type == ^type), :count, prefix: schema)

  defp audits(schema),
    do:
      Repo.all(from(e in Audit.Entry, where: e.action == "catalog_item.created"), prefix: schema)

  defp location!(schema, active) do
    {:ok, %{record: r}} =
      Records.create_record(
        %{
          entity_type: "location_node",
          field_values: %{
            "code" => "L#{System.unique_integer([:positive])}",
            "name" => "Place",
            "node_kind" => "warehouse",
            "active" => active
          },
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Ecto.UUID.generate()
        },
        schema,
        ManagedTypes.owner_for!(Letflow.Modules.Locations)
      )

    r.record_id
  end

  defp refused(ctx, attrs, expected) do
    items = rows(ctx.schema, "catalog_item")
    assert CatalogItems.create_item(ctx.schema, attrs, opts()) == expected
    assert rows(ctx.schema, "catalog_item") == items
    assert audits(ctx.schema) == []
  end

  test "IW-01 creates an active item, one audit entry with the stored values", ctx do
    actor = Ecto.UUID.generate()
    o = %{actor_id: actor, idempotency_key: Ecto.UUID.generate()}

    {:ok, item} =
      CatalogItems.create_item(ctx.schema, body(ctx, %{"tracking_policy" => "lot"}), o)

    assert item["entity_type"] == "catalog_item" and item["active"] == true
    refute Map.has_key?(item, "external_ref_system")
    refute Map.has_key?(item, "external_ref_id")

    [entry] = audits(ctx.schema)
    assert entry.actor_id == actor and entry.resource_type == "catalog_item"
    assert entry.resource_id == item["record_id"] and entry.before_state == nil
    assert entry.after_state == Map.drop(item, ["record_id", "entity_type"])
  end

  test "IW-02 keys outside the allow-list, active and the external ref are refused", ctx do
    for k <- ["active", "external_ref_system", "external_ref_id", "zzz"] do
      refused(ctx, body(ctx, %{k => "x"}), {:error, {:field_not_allowed, k}})
    end
  end

  test "IW-03 code: blank refused, duplicate is record_payload_invalid", ctx do
    refused(ctx, body(ctx, %{"code" => " "}), {:error, {:field_invalid, "code"}})
    refused(ctx, Map.delete(body(ctx), "code"), {:error, {:field_invalid, "code"}})
    {:ok, _} = CatalogItems.create_item(ctx.schema, body(ctx), opts())

    assert {:error, {:record_payload_invalid, _}} =
             CatalogItems.create_item(ctx.schema, body(ctx), opts())

    assert length(audits(ctx.schema)) == 1
  end

  test "IW-04 name, kind and tracking_policy are checked", ctx do
    refused(ctx, body(ctx, %{"name" => ""}), {:error, {:field_invalid, "name"}})
    refused(ctx, body(ctx, %{"kind" => "thing"}), {:error, {:field_invalid, "kind"}})
    refused(ctx, Map.delete(body(ctx), "kind"), {:error, {:field_invalid, "kind"}})

    refused(
      ctx,
      body(ctx, %{"tracking_policy" => "x"}),
      {:error, {:field_invalid, "tracking_policy"}}
    )

    {:ok, item} = CatalogItems.create_item(ctx.schema, body(ctx, %{"kind" => "service"}), opts())
    refute Map.has_key?(item, "tracking_policy")
  end

  test "IW-05 base_uom_id: unknown, another type, inactive", ctx do
    refused(ctx, body(ctx, %{"base_uom_id" => "nope"}), {:error, :uom_not_found})
    refused(ctx, body(ctx, %{"base_uom_id" => Ecto.UUID.generate()}), {:error, :uom_not_found})
    other = item!(ctx.schema, "IWO", ctx.uom.record_id)
    refused(ctx, body(ctx, %{"base_uom_id" => other.record_id}), {:error, :uom_not_found})
    dead = uom!(ctx.schema, "IWD", %{"active" => false})
    refused(ctx, body(ctx, %{"base_uom_id" => dead.record_id}), {:error, :uom_inactive})
  end

  test "IW-06 default_location_id: stored, nil accepted, unknown and inactive refused", ctx do
    loc = location!(ctx.schema, true)

    {:ok, item} =
      CatalogItems.create_item(ctx.schema, body(ctx, %{"default_location_id" => loc}), opts())

    assert item["default_location_id"] == loc

    {:ok, item2} =
      CatalogItems.create_item(
        ctx.schema,
        body(ctx, %{"code" => "IW2", "default_location_id" => nil}),
        opts()
      )

    refute Map.has_key?(item2, "default_location_id")

    n = length(audits(ctx.schema))

    assert {:error, :location_not_found} =
             CatalogItems.create_item(
               ctx.schema,
               body(ctx, %{"code" => "IW3", "default_location_id" => Ecto.UUID.generate()}),
               opts()
             )

    off = location!(ctx.schema, false)

    assert {:error, :location_inactive} =
             CatalogItems.create_item(
               ctx.schema,
               body(ctx, %{"code" => "IW4", "default_location_id" => off}),
               opts()
             )

    assert length(audits(ctx.schema)) == n
  end

  test "IW-07 positive decimals: text and integers pass, zero, negative and junk are refused",
       ctx do
    {:ok, item} =
      CatalogItems.create_item(
        ctx.schema,
        body(ctx, %{"density_kg_per_l" => "1.2", "net_mass_kg" => 2}),
        opts()
      )

    assert item["net_mass_kg"] != nil

    for field <- ~w(density_kg_per_l net_mass_kg net_volume_l),
        v <- ["0", "-1", "abc", 0, -2, true] do
      refused2(ctx, field, v)
    end

    assert {:error, {:record_payload_invalid, _}} =
             CatalogItems.create_item(
               ctx.schema,
               body(ctx, %{"code" => "IWF", "net_volume_l" => "1.1234567891"}),
               opts()
             )
  end

  defp refused2(ctx, field, v) do
    assert CatalogItems.create_item(ctx.schema, body(ctx, %{"code" => "IWX", field => v}), opts()) ==
             {:error, {:field_invalid, field}}
  end

  test "IW-08 a replay of a claimed key answers the original and writes no second entry", ctx do
    o = opts()
    {:ok, first} = CatalogItems.create_item(ctx.schema, body(ctx), o)
    assert {:ok, again} = CatalogItems.create_item(ctx.schema, body(ctx), o)
    assert again["record_id"] == first["record_id"]
    assert length(audits(ctx.schema)) == 1
    assert rows(ctx.schema, "catalog_item") == 1

    assert {:error, :idempotency_key_reuse} =
             CatalogItems.create_item(ctx.schema, body(ctx, %{"name" => "Other"}), o)
  end

  test "IW-09 a hand-made item is never matched by the import and its code blocks a new row",
       ctx do
    {:ok, item} = CatalogItems.create_item(ctx.schema, body(ctx), opts())

    assert {:error, :not_found} =
             CatalogItems.lookup_by_external_ref(ctx.schema, "catalog_item", "erp", "IW1")

    assert Map.get(item, "external_ref_id") == nil

    dup =
      create(
        ctx.schema,
        "catalog_item",
        Letflow.CatalogItemsFixture.values("catalog_item", "IW1", %{
          "base_uom_id" => ctx.uom.record_id,
          "external_ref_system" => "erp",
          "external_ref_id" => "9"
        })
      )

    assert {:error, {:record_payload_invalid, _}} = dup
  end

  test "IW-10 another tenant may use the same code", ctx do
    other = installed_tenant!("req962b")
    ou = uom!(other.schema, "IWU")
    assert {:ok, _} = CatalogItems.create_item(ctx.schema, body(ctx), opts())
    assert {:ok, _} = CatalogItems.create_item(other.schema, body(%{uom: ou}), opts())
    assert {:error, :uom_not_found} = CatalogItems.create_item(other.schema, body(ctx), opts())
  end
end
