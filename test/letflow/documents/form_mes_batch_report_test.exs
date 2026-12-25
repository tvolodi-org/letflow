defmodule Letflow.Documents.FormMesBatchReportTest do
  @moduledoc """
  T-5077 (REQ-934 part 1, BP-MES-19): the batch report of the MES module ships as a WORKING print
  form — the layout `priv/print_forms/mes_batch_report.json` holds no wording, only catalog keys,
  and every one of them is a non-empty text in ru, kk and en, so the form prints in the three
  languages of the product (the working forms among them, as the asset and the stock acts).

  The texts live in `priv/print_forms/messages.json` under the `mes_batch_report.` prefix; the kk
  wording is a machine draft, so a kk print carries the draft notice of the catalog. The form is
  listed in the KZ pack of the shipped forms, so `FormPrint.forms()` and
  `CountryPack.print_forms("KZ")` are the same list.

  The layout is DATA: it names the row sources of its four tables (`qc_samples`, `qc_results`,
  `deviations`, `signatures`) and the data keys of its fields. The mapper of the print route (the
  next slice) fills them from the report map of
  `Letflow.Modules.MesCore.BatchReport.read/2`; the sample data below is that contract.
  """
  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.CountryPack
  alias Letflow.Documents.FormPrint

  @form "mes_batch_report"
  @prefix "mes_batch_report."

  # The label keys of the layout: the label of a block, the label of a cell of a boxed pair and
  # the label of a column of a table.
  defp label_keys(layout) do
    layout["blocks"]
    |> Enum.flat_map(fn
      %{"type" => "table"} = b -> Enum.map(b["columns"], & &1["label"])
      %{"type" => "boxed_pairs"} = b -> Enum.map(b["cells"], & &1["label"])
      b -> List.wrap(b["label"])
    end)
  end

  defp tables(layout), do: Enum.filter(layout["blocks"], &(&1["type"] == "table"))

  # The data keys of the layout: the key of a field, the key of a cell of a boxed pair and the
  # row source of a table.
  defp data_keys(layout) do
    layout["blocks"]
    |> Enum.flat_map(fn
      %{"type" => "field"} = b -> [b["key"]]
      %{"type" => "boxed_pairs"} = b -> Enum.map(b["cells"], & &1["key"])
      %{"type" => "table"} = b -> [b["rows"]]
      _ -> []
    end)
  end

  # The sample data of the form: the data keys of the layout and the row keys of its four tables.
  defp data do
    %{
      "batch_no" => "B-2026-0001",
      "lot_code" => "LOT-1",
      "batch_quantity" => "100.000000000",
      "recorded_by" => "operator-1",
      "recorded_at" => "2026-12-24 10:00:00",
      "work_order_number" => "WO-2026-0001",
      "work_order_status" => "IN_PROGRESS",
      "work_order_quantity" => "120.000000000",
      "work_order_uom_id" => "pcs",
      "work_order_product_item_id" => "ITEM-1",
      "recipe_version_no" => "3",
      "recipe_version_status" => "APPROVED",
      "recipe_version_approved_by" => "qa-1",
      "recipe_version_approved_at" => "2026-12-23 09:00:00",
      "qc_samples" => [
        %{
          "sample_no" => "S-1",
          "status" => "RELEASED",
          "decided_by" => "qa-1",
          "decided_at" => "2026-12-24 11:00:00",
          "decision_note" => "within limits"
        }
      ],
      "qc_results" => [
        %{
          "sample_no" => "S-1",
          "line_no" => "1",
          "parameter" => "density",
          "value" => "1.02",
          "limit_min" => "1.00",
          "limit_max" => "1.05",
          "unit" => "g/cm3",
          "in_limits" => "yes"
        }
      ],
      "deviations" => [
        %{
          "deviation_no" => "D-1",
          "category" => "temperature",
          "description" => "peak above the limit",
          "status" => "CLOSED"
        }
      ],
      "signatures" => [
        %{
          "deviation_no" => "D-1",
          "signer_id" => "qa-1",
          "meaning" => "verified",
          "signed_at" => "2026-12-24 12:00:00"
        }
      ]
    }
  end

  test "T1 every label key of the layout is a non-empty text in ru, kk and en" do
    {:ok, layout} = FormPrint.layout(@form)
    cat = FormPrint.catalog()
    keys = label_keys(layout)

    assert keys != []

    # the layout holds no wording: every label is a key of THIS form's own group of the catalog
    assert Enum.all?(keys, &String.starts_with?(&1, @prefix))

    for key <- keys do
      entry = cat[key]
      assert is_binary(entry["ru"]) and entry["ru"] != "", key
      assert is_binary(entry["kk"]) and entry["kk"] != "", key
      assert is_binary(entry["en"]) and entry["en"] != "", key
      # the kk wording of a working form is a machine draft
      assert entry["kk_status"] == "machine_draft", key
    end
  end

  test "T1b the layout names the row sources of its four tables and the data keys of its fields" do
    {:ok, layout} = FormPrint.layout(@form)

    assert Enum.map(tables(layout), & &1["rows"]) == [
             "qc_samples",
             "qc_results",
             "deviations",
             "signatures"
           ]

    # every column of a table is a key of the rows of that table (the contract of the mapper)
    for b <- tables(layout), row <- data()[b["rows"]] do
      for c <- b["columns"], do: assert(Map.has_key?(row, c["key"]), c["key"])
    end

    # every data key of the layout is a key of the data (no field prints from nowhere)
    for key <- data_keys(layout), do: assert(Map.has_key?(data(), key), key)
  end

  test "T2 the form ships in the KZ pack and prints in ru, kk and en" do
    assert @form in FormPrint.forms()
    assert @form in CountryPack.print_forms("KZ")
    assert FormPrint.forms() == CountryPack.print_forms("KZ")

    {:ok, layout} = FormPrint.layout(@form)
    cat = FormPrint.catalog()

    assert FormPrint.languages(layout, cat, %{}) == ["ru", "kk", "en"]

    for lang <- ["ru", "kk", "en"] do
      assert {:ok, pdf} = FormPrint.build(@form, data(), lang, :pdf)
      assert pdf =~ "%PDF"
      assert {:ok, docx} = FormPrint.build(@form, data(), lang, :docx)
      assert byte_size(docx) > 0
    end

    # the kk wording is a machine draft: a kk print carries the draft notice of the catalog
    assert {:notice, notice} = List.last(FormPrint.resolve(layout, data(), "kk", cat))
    assert notice == cat["draft_notice"]["kk"]
    refute Enum.any?(FormPrint.resolve(layout, data(), "ru", cat), &match?({:notice, _}, &1))
  end

  test "T2b a language the form has no text for is refused, and no bytes are printed" do
    {:ok, layout} = FormPrint.layout(@form)
    cat = FormPrint.catalog()

    without_en = Map.new(cat, fn {key, entry} -> {key, Map.delete(entry, "en")} end)

    refute "en" in FormPrint.languages(layout, without_en, %{})
    assert FormPrint.languages(layout, without_en, %{}) == ["ru", "kk"]

    assert {:error, :lang_not_supported} =
             FormPrint.build(@form, data(), "en", :pdf, catalog: without_en)

    assert {:error, :lang_not_supported} =
             FormPrint.build(@form, data(), "en", :docx, catalog: without_en)

    # the form still prints in the languages it has
    assert {:ok, _pdf} = FormPrint.build(@form, data(), "ru", :pdf, catalog: without_en)
  end
end
