defmodule Letflow.Modules.MesCore.FormBatchReportTest do
  @moduledoc "REQ-934 part 2: `Letflow.Modules.MesCore.FormBatchReport.data/3`, the pure mapper (no database)."

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.MesCore.FormBatchReport

  @at "2026-12-30T20:30:00Z"
  @names %{
    items: %{"y" => %{code: "FG-1", name: "Paste"}},
    uoms: %{"x" => %{code: "kg", name: "Kilogram"}},
    people: %{
      "u" => "Operator O.",
      "a" => "Approver A.",
      "dby" => "Decider D.",
      "s" => "Signer S."
    },
    offsets: %{"2026-12-30T20:30:00Z" => 18_000}
  }

  defp report(samples, devs) do
    %{
      "batch" => %{
        "batch_no" => 3,
        "lot_code" => "L1",
        "quantity" => "10",
        "recorded_by" => "u",
        "recorded_at" => @at
      },
      "work_order" => %{
        "number" => "WO-1",
        "status" => "in_progress",
        "quantity" => "10",
        "uom_id" => "x",
        "product_item_id" => "y"
      },
      "recipe_version" => %{
        "version_no" => 1,
        "status" => "approved",
        "approved_by" => "a",
        "approved_at" => @at
      },
      "qc_samples" => samples,
      "deviations" => devs
    }
  end

  test "P1 mapper: pure, same input same map; a report with no sample and no deviation gives empty sections" do
    r = report([], [])
    assert FormBatchReport.data(r, @names, :ru) == FormBatchReport.data(r, @names, :ru)
    d = FormBatchReport.data(r, @names, :en)
    assert d["batch_no"] == "3" and d["lot_code"] == "L1"
    assert d["qc_samples"] == [] and d["qc_results"] == []
    assert d["deviations"] == [] and d["signatures"] == []
    assert FormBatchReport.form() == "mes_batch_report"
  end

  test "P1 every field of the report reaches the layout: whole map by equality, every layout key present" do
    r =
      report(
        [
          %{
            "sample_no" => 2,
            "status" => "released",
            "decided_by" => "dby",
            "decided_at" => @at,
            "decision_note" => "note",
            "results" => [
              %{
                "line_no" => 1,
                "parameter" => "pH",
                "value" => "7",
                "limit_min" => "6",
                "limit_max" => "8",
                "unit" => "u",
                "in_limits" => true
              }
            ]
          }
        ],
        [
          %{
            "deviation_no" => 4,
            "category" => "equipment",
            "description" => "desc",
            "status" => "open",
            "signatures" => [%{"signer_id" => "s", "meaning" => "verified", "signed_at" => @at}]
          }
        ]
      )

    d = FormBatchReport.data(r, @names, :en)

    time = "2026-12-31 01:30 (UTC+05:00)"

    assert d == %{
             "batch_no" => "3",
             "lot_code" => "L1",
             "batch_quantity" => "10",
             "recorded_by" => "Operator O.",
             "recorded_at" => time,
             "work_order_number" => "WO-1",
             "work_order_status" => "In progress",
             "work_order_quantity" => "10",
             "work_order_uom_id" => "kg",
             "work_order_product_item_id" => "FG-1 – Paste",
             "recipe_version_no" => "1",
             "recipe_version_status" => "Approved",
             "recipe_version_approved_by" => "Approver A.",
             "recipe_version_approved_at" => time,
             "qc_samples" => [
               %{
                 "sample_no" => "2",
                 "status" => "Released",
                 "decided_by" => "Decider D.",
                 "decided_at" => time,
                 "decision_note" => "note"
               }
             ],
             "qc_results" => [
               %{
                 "sample_no" => "2",
                 "line_no" => "1",
                 "parameter" => "pH",
                 "value" => "7",
                 "limit_min" => "6",
                 "limit_max" => "8",
                 "unit" => "u",
                 "in_limits" => "Yes"
               }
             ],
             "deviations" => [
               %{
                 "deviation_no" => "4",
                 "category" => "Equipment",
                 "description" => "desc",
                 "status" => "Open"
               }
             ],
             "signatures" => [
               %{
                 "deviation_no" => "4",
                 "signer_id" => "Signer S.",
                 "meaning" => "Verified this record",
                 "signed_at" => time
               }
             ],
             "hide_qc_samples" => false,
             "hide_qc_results" => false,
             "hide_deviations" => false,
             "hide_signatures" => false
           }

    {:ok, layout} = Letflow.Documents.FormPrint.layout(FormBatchReport.form())

    for block <- layout["blocks"] do
      case block do
        %{"type" => "boxed_pairs", "cells" => cells} ->
          for %{"key" => k} <- cells, do: assert(Map.has_key?(d, k), "missing #{k}")

        %{"type" => "table", "rows" => rows, "columns" => cols} ->
          [row] = d[rows]
          for %{"key" => k} <- cols, do: assert(Map.has_key?(row, k), "#{rows}: missing #{k}")

        _ ->
          :ok
      end
    end
  end

  test "P1 results and signatures are flattened with the number of their parent" do
    r =
      report(
        [
          %{
            "sample_no" => 2,
            "status" => "open",
            "results" => [%{"line_no" => 1, "parameter" => "pH", "in_limits" => true}]
          }
        ],
        [
          %{
            "deviation_no" => 4,
            "category" => "c",
            "signatures" => [%{"signer_id" => "s", "meaning" => "verified"}]
          }
        ]
      )

    d = FormBatchReport.data(r, @names, :kk)

    assert [
             %{
               "sample_no" => "2",
               "line_no" => "1",
               "parameter" => "pH",
               "in_limits" => "Иә",
               "unit" => ""
             }
           ] = d["qc_results"]

    assert [%{"deviation_no" => "4", "signer_id" => "Signer S.", "signed_at" => ""}] =
             d["signatures"]
  end

  test "P1 words and names in ru, kk and en; an unknown code or id never prints itself" do
    r =
      report(
        [%{"sample_no" => 1, "status" => "held", "decided_by" => "nobody-1", "results" => []}],
        [%{"deviation_no" => 1, "category" => "zzz_code", "status" => "closed"}]
      )

    for {lang, status, unknown, person, order} <- [
          {:ru, "Задержана", "неизвестное значение", "неизвестный сотрудник", "В работе"},
          {:kk, "Ұсталды", "белгісіз мән", "белгісіз қызметкер", "Орындалуда"},
          {:en, "Held", "unknown value", "unknown employee", "In progress"}
        ] do
      d = FormBatchReport.data(r, @names, lang)
      assert [%{"status" => ^status, "decided_by" => ^person}] = d["qc_samples"]
      assert [%{"category" => ^unknown}] = d["deviations"]
      assert d["work_order_status"] == order
    end
  end

  test "P1 a section without rows is not printed, nor is its heading" do
    {:ok, layout} = FormPrint.layout(FormBatchReport.form())
    data = FormBatchReport.data(report([], []), @names, :en)
    model = FormPrint.resolve(layout, data, "en", FormPrint.catalog())

    refute Enum.any?(model, &match?({:table, _}, &1))

    for heading <- ["QC samples", "QC results", "Deviations", "Signatures on deviations"] do
      refute {:text, heading} in model
    end

    assert {:text, "Work order"} in model
  end
end
