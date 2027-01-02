Code.require_file("assets_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.ReportTotalsTest do
  @moduledoc """
  L-15 S4 (`docs/status/item-audit-L-15.md` section S4): **a report can total a quantity or an
  amount**.

  Only a field with `queried: true` is allowlisted
  (`Letflow.Entities.Query.Allowlist.load/2`), so before this change no saved report could total a
  money field or a quantity: the three money fields of the asset card
  (`priv/modules/assets/entity_definitions/assets_card.json`) and the quantity, price and value of
  the stock receipt line (`priv/modules/stock/entity_definitions/stock_receipt_line.json`) carry
  `queried: true` since module `assets` 0.39.0 and module `stock` 0.36.0.

  The tests below:

  - T1: a saved report over the asset card sums `acquisition_cost`, and the aggregate route
    (`POST /api/v1/entities/query/aggregate`) replays it to the total;
  - T2: the same report sums the other two money fields and groups by `kind`;
  - T3: a field that stays `queried: false` (`depreciation_rate`) is still refused with the 422
    `field_not_allowed` of today -- the change narrows nothing a grant depends on;
  - T4: the shipped "Asset list" report carries the summary of
    `docs/assets/government-lists.md` section 3 (grouped by `kind`, with `count` and the three
    sums) and its replay through the aggregate route gives the totals per kind;
  - T5: the stock receipt line's quantity, price and value are summed the same way.

  `async: false`: real committed tenants (the module install promotes the columns).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsFixture, as: Fx
  alias Letflow.Entities.Views
  alias Letflow.Entities.Views.View
  alias Letflow.Modules.Assets.Reports
  alias Letflow.Support.ScopeOnFixture, as: On
  alias Letflow.Support.TokenMintFixture

  @role "TENANT_ADMIN"

  setup do
    fx = Fx.installed_tenant!("l15s4")
    {:ok, fx: fx, schema: fx.schema_name}
  end

  defp aggregate(fx, body) do
    user = TokenMintFixture.role_holder!(fx.schema_name, [@role])

    On.call(
      Letflow.Routers.Entities,
      :post,
      "/query/aggregate",
      fx,
      user.id,
      [@role],
      :off,
      body
    )
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp decimal?(value, expected) do
    Decimal.equal?(to_decimal!(value), to_decimal!(expected))
  end

  # The aggregate route answers the sum of a strict decimal as its canonical text; the shape of
  # `Decimal.parse/1` differs with the version of the decimal library, so every shape is accepted.
  defp to_decimal!(%Decimal{} = value), do: value

  defp to_decimal!(value) when is_binary(value) do
    case Decimal.parse(value) do
      {decimal, ""} -> decimal
      {:ok, decimal} -> decimal
      {:ok, decimal, ""} -> decimal
      other -> raise "not a decimal: #{inspect(other)}"
    end
  end

  defp view!(schema, name, body) do
    body = Map.merge(%{"kind" => "report", "entity_type" => "assets_card", "name" => name}, body)
    {:ok, view} = Views.create(schema, Ecto.UUID.generate(), body)
    view
  end

  # ═══════════════════════════════════════════════════════════════════════
  # AC1/AC3 -- a report can total a quantity or an amount
  # ═══════════════════════════════════════════════════════════════════════

  test "T1 a saved report sums a money field of the asset card; the aggregate route gives the total",
       %{fx: fx, schema: schema} do
    Fx.card!(schema, "INV-1", %{"acquisition_cost" => "100.00"})
    Fx.card!(schema, "INV-2", %{"acquisition_cost" => "200.00"})

    view =
      view!(schema, "Acquisition cost total", %{
        "aggregates" => [%{"fn" => "sum", "field" => "acquisition_cost"}]
      })

    conn =
      aggregate(fx, %{
        "entity_type" => "assets_card",
        "aggregates" => view.aggregates
      })

    assert conn.status == 200, conn.resp_body
    assert [%{"values" => %{"sum_acquisition_cost" => total}}] = body_of(conn)["results"]
    assert decimal?(total, "300")
  end

  test "T2 the same report sums the other two money fields and groups by kind",
       %{fx: fx, schema: schema} do
    Fx.card!(schema, "INV-1", %{
      "kind" => "fixed",
      "acquisition_cost" => "100.00",
      "accumulated_depreciation" => "10.00",
      "book_value" => "90.00"
    })

    Fx.card!(schema, "INV-2", %{
      "kind" => "intangible",
      "acquisition_cost" => "50.00",
      "accumulated_depreciation" => "5.00",
      "book_value" => "45.00"
    })

    view =
      view!(schema, "Card totals by kind", %{
        "group_by" => [%{"field" => "kind"}],
        "aggregates" => [
          %{"fn" => "count"},
          %{"fn" => "sum", "field" => "acquisition_cost"},
          %{"fn" => "sum", "field" => "accumulated_depreciation"},
          %{"fn" => "sum", "field" => "book_value"}
        ]
      })

    conn =
      aggregate(fx, %{
        "entity_type" => "assets_card",
        "group_by" => view.group_by,
        "aggregates" => view.aggregates
      })

    assert conn.status == 200, conn.resp_body

    results =
      body_of(conn)["results"]
      |> Enum.sort_by(& &1["group"]["kind"])

    assert [
             %{"group" => %{"kind" => "fixed"}, "values" => fixed},
             %{"group" => %{"kind" => "intangible"}, "values" => intangible}
           ] = results

    assert decimal?(fixed["sum_acquisition_cost"], "100")
    assert decimal?(fixed["sum_accumulated_depreciation"], "10")
    assert decimal?(fixed["sum_book_value"], "90")
    assert decimal?(intangible["sum_acquisition_cost"], "50")
    assert decimal?(intangible["sum_book_value"], "45")
  end

  # ═══════════════════════════════════════════════════════════════════════
  # AC4 -- a field that stays queried: false is still refused
  # ═══════════════════════════════════════════════════════════════════════

  test "T3 a field that stays queried: false is still refused with 422 field_not_allowed",
       %{fx: fx, schema: schema} do
    Fx.card!(schema, "INV-1", %{"depreciation_rate" => "10.00"})

    conn =
      aggregate(fx, %{
        "entity_type" => "assets_card",
        "aggregates" => [%{"fn" => "sum", "field" => "depreciation_rate"}]
      })

    assert conn.status == 422, conn.resp_body
    assert body_of(conn)["detail"] =~ "field is not queryable"
    assert body_of(conn)["detail"] =~ "depreciation_rate"
  end

  # ═══════════════════════════════════════════════════════════════════════
  # AC5 -- the shipped report follows the change
  # ═══════════════════════════════════════════════════════════════════════

  test "T4 the shipped Asset list report carries the summary of the spec and totals per kind",
       %{fx: fx, schema: schema} do
    Fx.card!(schema, "INV-1", %{
      "kind" => "fixed",
      "acquisition_cost" => "100.00",
      "accumulated_depreciation" => "10.00",
      "book_value" => "90.00"
    })

    Fx.card!(schema, "INV-2", %{"kind" => "fixed", "acquisition_cost" => "200.00"})

    [view] = Repo.all(from(v in View, where: v.entity_type == "assets_card"), prefix: schema)
    body = Reports.asset_list_body()

    assert view.aggregates == body["aggregates"]
    assert view.group_by == [%{"field" => "kind"}]

    assert [
             %{"fn" => "count"},
             %{"fn" => "sum", "field" => "acquisition_cost"},
             %{"fn" => "sum", "field" => "accumulated_depreciation"},
             %{"fn" => "sum", "field" => "book_value"}
           ] = view.aggregates

    conn =
      aggregate(fx, %{
        "entity_type" => "assets_card",
        "group_by" => view.group_by,
        "aggregates" => view.aggregates
      })

    assert conn.status == 200, conn.resp_body
    assert [%{"group" => %{"kind" => "fixed"}, "values" => values}] = body_of(conn)["results"]
    assert decimal?(values["sum_acquisition_cost"], "300")
    assert values["count_none"] == 2
  end

  # ═══════════════════════════════════════════════════════════════════════
  # AC1 -- the stock receipt line totals its quantity, price and value
  # ═══════════════════════════════════════════════════════════════════════

  test "T5 a report over the stock receipt line sums its quantity, its price and its value",
       %{fx: fx, schema: schema} do
    owner = Letflow.Entities.ManagedTypes.owner_for!(Letflow.Modules.Stock)

    {:ok, %{record: header}} =
      Letflow.Entities.Records.create_record(
        %{
          entity_type: "stock_receipt",
          field_values: %{
            "document_id" => Ecto.UUID.generate(),
            "event_time" => "2027-01-02T09:00:00Z",
            "org_unit_id" => Ecto.UUID.generate(),
            "location_id" => Ecto.UUID.generate(),
            "responsible_id" => Ecto.UUID.generate()
          },
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Ecto.UUID.generate()
        },
        schema,
        owner
      )

    {:ok, _} =
      Letflow.Entities.Records.create_record(
        %{
          entity_type: "stock_receipt_line",
          field_values: %{
            "header_id" => header.record_id,
            "org_unit_id" => Ecto.UUID.generate(),
            "line_no" => 1,
            "catalog_item_id" => Ecto.UUID.generate(),
            "catalog_uom_id" => Ecto.UUID.generate(),
            "quantity" => "5.000",
            "unit_price" => "3.000",
            "line_value" => "15.000"
          },
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Ecto.UUID.generate()
        },
        schema,
        owner
      )

    view =
      view!(schema, "Receipt line totals", %{
        "entity_type" => "stock_receipt_line",
        "aggregates" => [
          %{"fn" => "sum", "field" => "quantity"},
          %{"fn" => "sum", "field" => "unit_price"},
          %{"fn" => "sum", "field" => "line_value"}
        ]
      })

    conn =
      aggregate(fx, %{
        "entity_type" => "stock_receipt_line",
        "aggregates" => view.aggregates
      })

    assert conn.status == 200, conn.resp_body
    assert [%{"values" => values}] = body_of(conn)["results"]
    assert decimal?(values["sum_quantity"], "5")
    assert decimal?(values["sum_unit_price"], "3")
    assert decimal?(values["sum_line_value"], "15")
  end
end
