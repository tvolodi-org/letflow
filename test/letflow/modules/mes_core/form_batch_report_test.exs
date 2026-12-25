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
