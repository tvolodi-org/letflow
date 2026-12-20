defmodule Letflow.Modules.Stock.FormActTest do
  @moduledoc """
  T-4733: the mapper of the three stock acts (transfer, hand over, return) for the platform print
  engine `Letflow.Documents.FormPrint`. Pure: the issued version content and the names in, the data
  map of one act out.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Stock.CountPaperwork
  alias Letflow.Modules.Stock.FormAct

  @org_a "00000000-0000-0000-0000-0000000000a1"
  @org_b "00000000-0000-0000-0000-0000000000a2"
  @loc_a "00000000-0000-0000-0000-0000000000b1"
  @loc_b "00000000-0000-0000-0000-0000000000b2"
  @emp_a "00000000-0000-0000-0000-0000000000c1"
  @emp_b "00000000-0000-0000-0000-0000000000c2"
  @item "00000000-0000-0000-0000-0000000000d1"
  @uom "00000000-0000-0000-0000-0000000000d2"
  @gone "cccccccc-0000-0000-0000-000000000003"

  defp header("return") do
    %{
      "from_org_unit_id" => @org_b,
      "org_unit_id" => @org_a,
      "from_location_id" => @loc_b,
      "to_location_id" => @loc_a,
      "from_responsible_id" => @emp_b,
      "to_responsible_id" => @emp_a
    }
  end

  defp header(_kind) do
    %{
      "org_unit_id" => @org_a,
      "to_org_unit_id" => @org_b,
      "from_location_id" => @loc_a,
      "to_location_id" => @loc_b,
      "from_responsible_id" => @emp_a,
      "to_responsible_id" => @emp_b
    }
  end

  defp issued(kind, lines \\ nil) do
    lines =
      lines ||
        [
          %{
            "line_no" => 1,
            "catalog_item_id" => @item,
            "catalog_uom_id" => @uom,
            "quantity" => "4.000000000"
          }
        ]

    header = header(kind) |> Map.put("event_time", "2026-11-04T05:00:00Z")

    %{
      number_label: "TR-2026-000007",
      version_no: 2,
      issued_at: "2026-11-04T05:00:00Z",
      content: %{"kind" => kind, "header" => header, "lines" => lines}
    }
  end

  defp names do
    %{
      timezone: "Asia/Almaty",
      offsets: %{issued_at: 18_000, event_time: 18_000},
      org_units: %{
        @org_a => %{code: "UA", name: "Alpha"},
        @org_b => %{code: "UB", name: "Beta"}
      },
      locations: %{
        @loc_a => %{code: "LA", name: "ShelfA"},
        @loc_b => %{code: "LB", name: "ShelfB"}
      },
      employees: %{
        @emp_a => %{full_name: "Anna Alpha", code: "E-1"},
        @emp_b => %{full_name: "Boris Beta", code: "E-2"}
      },
      items: %{@item => %{code: "I1", name: "Widget"}},
      uoms: %{@uom => %{code: "pcs", name: "Pieces"}},
      lots: %{}
    }
  end

  test "F1 the head, the two sides and the two signer rows of a transfer" do
    data = FormAct.data(issued("transfer"), names(), "transfer", :en)

    assert data["number"] == "TR-2026-000007"
    assert data["version"] == "2"
    assert data["issued_at"] == "2026-11-04 10:00 (UTC+05:00)"
    assert data["event_time"] == "2026-11-04 10:00 (UTC+05:00)"
    assert data["hide_note"] == true

    assert [org, place, person] = data["sides"]
    assert org["what"] == "Organisation unit"
    assert org["from"] == "UA Alpha" and org["to"] == "UB Beta"
    assert place["what"] == "Location"
    assert place["from"] == "LA ShelfA" and place["to"] == "LB ShelfB"
    assert person["what"] == "Responsible"
    assert person["from"] == "Anna Alpha E-1" and person["to"] == "Boris Beta E-2"

    assert [line] = data["lines"]
    assert line["line_no"] == "1"
    assert line["item"] == "I1 Widget"
    assert line["unit"] == "pcs — Pieces"
    assert line["quantity"] == "4"

    assert [one, two] = data["signers"]
    assert one["role"] == "Handed over by" and one["full_name"] == "Anna Alpha"
    assert one["code"] == "E-1" and one["signature"] == "" and one["date"] == ""
    assert two["role"] == "Received by" and two["full_name"] == "Boris Beta"
  end

  test "F2 the return prints the returning side as the from side" do
    data = FormAct.data(issued("return"), names(), "return", :ru)

    [org, _place, person] = data["sides"]
    assert org["from"] == "UB Beta" and org["to"] == "UA Alpha"
    assert person["from"] == "Boris Beta E-2" and person["to"] == "Anna Alpha E-1"

    [one, two] = data["signers"]
    assert one["role"] == "Сдал" and one["full_name"] == "Boris Beta"
    assert two["role"] == "Принял" and two["full_name"] == "Anna Alpha"
  end

  test "F3 the quantity is the stored decimal text of the language" do
    issued = issued("transfer", [%{"quantity" => "0.000000001"}])

    assert FormAct.data(issued, names(), "transfer", :ru)["lines"] |> hd() |> Map.get("quantity") ==
             "0,000000001"

    assert FormAct.data(issued, names(), "transfer", :kk)["lines"] |> hd() |> Map.get("quantity") ==
             "0,000000001"

    assert FormAct.data(issued, names(), "transfer", :en)["lines"] |> hd() |> Map.get("quantity") ==
             "0.000000001"
  end

  test "F4 an id that cannot be resolved prints the words of its kind, never the id" do
    header = %{
      "org_unit_id" => @gone,
      "to_org_unit_id" => @gone,
      "from_location_id" => @gone,
      "from_responsible_id" => @gone
    }

    lines = [%{"catalog_item_id" => @gone, "catalog_uom_id" => @gone, "catalog_lot_id" => @gone}]
    doc = %{content: %{"kind" => "transfer", "header" => header, "lines" => lines}}

    for lang <- [:ru, :kk, :en] do
      data = FormAct.data(doc, %{uoms: %{}}, "transfer", lang)
      words = fn key -> FormPrint.catalog_text(FormPrint.catalog(), key, Atom.to_string(lang)) end

      assert [line] = data["lines"]
      assert line["item"] == words.("stock_act.unknown_item")
      assert line["lot"] == words.("stock_act.unknown_lot")
      assert line["unit"] == CountPaperwork.unknown_unit(lang)

      [org, place, person] = data["sides"]
      assert org["from"] == words.("stock_act.unknown_org_unit")
      assert place["from"] == words.("stock_act.unknown_location")
      assert person["from"] == words.("stock_act.unknown_employee")

      assert [signer, other] = data["signers"]
      assert signer["full_name"] == words.("stock_act.unknown_employee")
      assert other["full_name"] == ""
      refute inspect(data, limit: :infinity) =~ @gone
    end
  end

  test "F5 an absent id prints as empty text, not as the words of its kind" do
    doc = %{content: %{"kind" => "transfer", "header" => %{}, "lines" => []}}
    data = FormAct.data(doc, %{}, "transfer", :en)

    assert [org, place, person] = data["sides"]
    assert org["from"] == "" and place["from"] == "" and person["from"] == ""
    assert [one, two] = data["signers"]
    assert one["full_name"] == "" and two["full_name"] == ""
  end

  test "F5b a malformed header and lines never raise (INV-8)" do
    doc = %{content: %{"kind" => "transfer", "header" => nil, "lines" => "bad"}}

    for lang <- [:ru, :kk, :en] do
      data = FormAct.data(doc, %{}, "transfer", lang)
      assert data["lines"] == []

      assert {:ok, "%PDF-" <> _} =
               FormPrint.build("stock_act_transfer", data, Atom.to_string(lang), :pdf)
    end
  end

  test "F6 the mapper is pure: no database, no clock, no process" do
    src = File.read!("lib/letflow/modules/stock/form_act.ex")
    refute src =~ "Repo"
    refute src =~ "Ledger"
    refute src =~ "attach_artefact"
  end
end
