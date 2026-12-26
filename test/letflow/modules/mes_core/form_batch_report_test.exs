defmodule Letflow.Modules.MesCore.FormBatchReportTest do
  @moduledoc "REQ-934 part 2: `Letflow.Modules.MesCore.FormBatchReport.data/2`, the pure mapper (no database)."

  use ExUnit.Case, async: true

  alias Letflow.Modules.MesCore.FormBatchReport

  defp report(samples, devs) do
    %{
      "batch" => %{
        "batch_no" => 3,
        "lot_code" => "L1",
        "quantity" => "10",
        "recorded_by" => "u",
        "recorded_at" => "t"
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
        "approved_at" => "b"
      },
      "qc_samples" => samples,
      "deviations" => devs
    }
  end

  test "P1 mapper: pure, same input same map; a report with no sample and no deviation gives empty sections" do
    r = report([], [])
    assert FormBatchReport.data(r, :ru) == FormBatchReport.data(r, :ru)
    d = FormBatchReport.data(r, :en)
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
            "status" => "decided",
            "decided_by" => "dby",
            "decided_at" => "dat",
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
            "category" => "cat",
            "description" => "desc",
            "status" => "open",
            "signatures" => [%{"signer_id" => "s", "meaning" => "m", "signed_at" => "sat"}]
          }
        ]
      )

    d = FormBatchReport.data(r, :en)

    assert d == %{
             "batch_no" => "3",
             "lot_code" => "L1",
             "batch_quantity" => "10",
             "recorded_by" => "u",
             "recorded_at" => "t",
             "work_order_number" => "WO-1",
             "work_order_status" => "in_progress",
             "work_order_quantity" => "10",
             "work_order_uom_id" => "x",
             "work_order_product_item_id" => "y",
             "recipe_version_no" => "1",
             "recipe_version_status" => "approved",
             "recipe_version_approved_by" => "a",
             "recipe_version_approved_at" => "b",
             "qc_samples" => [
               %{
                 "sample_no" => "2",
                 "status" => "decided",
                 "decided_by" => "dby",
                 "decided_at" => "dat",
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
                 "in_limits" => "true"
               }
             ],
             "deviations" => [
               %{
                 "deviation_no" => "4",
                 "category" => "cat",
                 "description" => "desc",
                 "status" => "open"
               }
             ],
             "signatures" => [
               %{
                 "deviation_no" => "4",
                 "signer_id" => "s",
                 "meaning" => "m",
                 "signed_at" => "sat"
               }
             ]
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
            "signatures" => [%{"signer_id" => "s", "meaning" => "m"}]
          }
        ]
      )

    d = FormBatchReport.data(r, :kk)

    assert [
             %{
               "sample_no" => "2",
               "line_no" => "1",
               "parameter" => "pH",
               "in_limits" => "true",
               "unit" => ""
             }
           ] = d["qc_results"]

    assert [%{"deviation_no" => "4", "signer_id" => "s", "meaning" => "m", "signed_at" => ""}] =
             d["signatures"]
  end
end
