defmodule Letflow.Modules.Stock.FormZ2Test do
  @moduledoc "T-1416 (E5b), design test Z1: the Z-2 data map from an issued issue document (pure)."

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Stock.FormZ2

  @unit "u-1"

  defp issued(header \\ %{}, lines \\ nil) do
    %{
      number_label: "ISS-5",
      content: %{
        "kind" => "issue",
        "header" =>
          Map.merge(
            %{
              "org_unit_id" => @unit,
              "responsible_id" => "e-1",
              "event_time" => "2026-11-05T21:30:00+00:00"
            },
            header
          ),
        "lines" =>
          lines ||
            [
              %{
                "line_no" => 2,
                "catalog_item_id" => "i-2",
                "catalog_uom_id" => "m-1",
                "quantity" => "2"
              },
              %{
                "line_no" => 1,
                "catalog_item_id" => "i-1",
                "catalog_uom_id" => "m-1",
                "quantity" => "1.5"
              }
            ]
      }
    }
  end

  defp names do
    %{
      offsets: %{event_time: 6 * 3600},
      legal_entities: %{@unit => %{name: "ТОО Ромашка", bin: "123456789012"}},
      employees: %{"e-1" => %{full_name: "Иванов И.", code: "E1"}},
      items: %{"i-1" => %{code: "B-1", name: "Болт"}, "i-2" => %{code: "G-2", name: "Гайка"}},
      uoms: %{"m-1" => %{code: "PCS", name: "шт"}}
    }
  end

  test "Z1 fills what Letflow holds" do
    d = FormZ2.data(issued(), names())

    assert %{
             "org_name" => "ТОО Ромашка",
             "sender" => "ТОО Ромашка",
             "org_bin" => "123456789012",
             "number" => "ISS-5",
             "date" => "06.11.2026",
             "responsible" => "Иванов И.",
             "released" => "Иванов И."
           } = d

    assert [
             %{
               "no" => "1",
               "name" => "Болт",
               "nom" => "B-1",
               "unit" => "шт",
               "qty_issued" => "1.5"
             },
             %{"no" => "2", "name" => "Гайка", "nom" => "G-2", "qty_issued" => "2"}
           ] = d["lines"]

    for k <- ~w(receiver transport ttn words_qty words_sum allowed_by chief_acc received) do
      refute Map.has_key?(d, k), k
    end
  end

  test "Z1 total through the engine: 1.5 + 2 = 3.5; an invalid quantity blanks it" do
    {:ok, layout} = FormPrint.layout("z2")

    total = fn issued ->
      model = FormPrint.resolve(layout, FormZ2.data(issued, names()), "ru", FormPrint.catalog())
      {:table, t} = List.keyfind(model, :table, 0)
      t.total["qty_issued"]
    end

    assert total.(issued()) == "3.5"
    bad = [%{"line_no" => 1, "catalog_item_id" => "i-1", "quantity" => "many"}]
    assert total.(issued(%{}, bad)) == ""
  end

  defp priced(no, quantity, extra),
    do:
      Map.merge(
        %{
          "line_no" => no,
          "catalog_item_id" => "i-1",
          "catalog_uom_id" => "m-1",
          "quantity" => quantity
        },
        extra
      )

  defp money(price, rate), do: %{"unit_price" => price, "vat_rate" => rate}

  defp totals(lines) do
    {:ok, layout} = FormPrint.layout("z2")
    data = FormZ2.data(issued(%{}, lines), names())
    model = FormPrint.resolve(layout, data, "ru", FormPrint.catalog())
    {:table, t} = List.keyfind(model, :table, 0)
    Map.take(t.total, ~w(price sum_vat vat))
  end

  test "Z2 columns 7 to 9 and the totals of 8 and 9 (REQ-778)" do
    lines = [
      priced(1, "3.000000000", money("1250.500000000", "16")),
      priced(2, "2.500000000", money("99.990000000", "5")),
      priced(3, "1.000000000", money("10.000000000", "none")),
      priced(4, "4.000000000", %{})
    ]

    cells =
      for l <- FormZ2.data(issued(%{}, lines), names())["lines"],
          do: {l["price"], l["sum_vat"], l["vat"]}

    assert cells == [
             {"1250.50", "4351.74", "600.24"},
             {"99.99", "262.48", "12.50"},
             {"10.00", "10.00", nil},
             {nil, nil, nil}
           ]

    assert totals(lines) == %{"price" => "x", "sum_vat" => "4624.22", "vat" => "612.74"}
  end

  test "Z2 the zero rate prints 0.00; no priced line leaves the columns and totals as before" do
    zero = [priced(1, "2", money("5", "0"))]

    assert [%{"price" => "5.00", "sum_vat" => "10.00", "vat" => "0.00"}] =
             FormZ2.data(issued(%{}, zero), names())["lines"]

    assert totals([priced(1, "4", %{})]) == %{"price" => "x", "sum_vat" => "x", "vat" => "x"}
  end

  test "Z2 a large amount keeps every digit" do
    lines = [priced(1, "999999999999999.000000000", money("999999999999999.000000000", "16"))]

    assert [%{"sum_vat" => sum, "vat" => vat}] =
             FormZ2.data(issued(%{}, lines), names())["lines"]

    assert vat == "159999999999999680000000000000.16"
    assert sum == "1159999999999997680000000000001.16"
  end

  test "Z2 the company template keeps the two VAT totals and samples them as numbers" do
    {:ok, keys} = Letflow.Documents.FormTemplate.Keys.for_form("z2")
    known = Letflow.Documents.FormTemplate.Keys.known(keys)

    for column <- ~w(sum_vat vat),
        do: assert(Enum.any?(known, &(&1 =~ ~r/total\.\d+\.#{column}$/)), column)

    {:ok, %{"lines" => [first | _]}} = Letflow.Documents.FormTemplate.Sample.data("z2")
    assert first["sum_vat"] == "1.000000000" and first["vat"] == "1.000000000"
  end

  test "Z1 missing names and header values give blanks, never an id" do
    d =
      FormZ2.data(
        issued(%{"org_unit_id" => "zzz", "responsible_id" => "zzz", "event_time" => "garbage"}),
        names()
      )

    assert d["org_name"] == "" and d["org_bin"] == "" and d["responsible"] == ""
    assert d["date"] == "garbage"

    empty = FormZ2.data(%{content: %{}}, %{})
    assert %{"org_name" => "", "number" => "", "date" => "", "lines" => []} = empty

    unknown = FormZ2.data(issued(), %{})
    assert [%{"name" => "", "nom" => "", "unit" => ""} | _] = unknown["lines"]
  end
end
