defmodule Letflow.Modules.MesCore.FormBatchReport do
  @moduledoc """
  MES M8b2 (REQ-934 part 2): the data of the batch report for the platform print engine
  `Letflow.Documents.FormPrint`. Pure: the report map of `Letflow.Modules.MesCore.BatchReport.read/2` and the names in,
  the data map of the shipped form `mes_batch_report` out (`priv/print_forms/mes_batch_report.json`). No
  database, no clock and no wording here: the labels and the notice of a machine-drafted language are in the
  form and its catalog (`priv/print_forms/messages.json`).

  T-5536: no id, no code word and no server time prints (`PrintWords`); the names of
  `Letflow.Modules.MesCore.PrintNames.batch_report/3` come in beside the report. A section without rows is
  not printed, nor is its heading. The result lines and the signatures are flattened to one table each, one
  row per line, keyed by the sample number or the deviation number.

  Not printed (open items): the consumed and produced stock lines and the e-signature identity proof.
  """

  alias Letflow.Documents.PrintValues
  alias Letflow.Modules.MesCore.PrintWords

  @form "mes_batch_report"
  @langs [:ru, :kk, :en]

  @doc "The id of the shipped form."
  @spec form() :: String.t()
  def form, do: @form

  @doc "The data map of one report for `Letflow.Documents.FormPrint`."
  @spec data(map(), map(), :ru | :kk | :en) :: map()
  def data(report, names, lang) when is_map(report) and is_map(names) and lang in @langs do
    batch = map(report["batch"])
    order = map(report["work_order"])
    version = map(report["recipe_version"])
    samples = list(report["qc_samples"])
    devs = list(report["deviations"])
    results = Enum.flat_map(samples, &result_rows(&1, lang))
    signatures = Enum.flat_map(devs, &signature_rows(&1, names, lang))

    %{
      "batch_no" => PrintValues.text(batch["batch_no"]),
      "lot_code" => PrintValues.text(batch["lot_code"]),
      "batch_quantity" => PrintValues.number(batch["quantity"], lang),
      "recorded_by" => PrintWords.person(names, batch["recorded_by"], lang),
      "recorded_at" => PrintWords.time(names, batch["recorded_at"], lang),
      "work_order_number" => PrintValues.text(order["number"]),
      "work_order_status" => PrintWords.status("order", order["status"], lang),
      "work_order_quantity" => PrintValues.number(order["quantity"], lang),
      "work_order_uom_id" => PrintWords.unit(names, order["uom_id"], lang),
      "work_order_product_item_id" => PrintWords.item(names, order["product_item_id"], lang),
      "recipe_version_no" => PrintValues.text(version["version_no"]),
      "recipe_version_status" => PrintWords.status("version", version["status"], lang),
      "recipe_version_approved_by" => PrintWords.person(names, version["approved_by"], lang),
      "recipe_version_approved_at" => PrintWords.time(names, version["approved_at"], lang),
      "qc_samples" => Enum.map(samples, &sample_row(&1, names, lang)),
      "qc_results" => results,
      "deviations" => Enum.map(devs, &deviation_row(&1, lang)),
      "signatures" => signatures,
      "hide_qc_samples" => samples == [],
      "hide_qc_results" => results == [],
      "hide_deviations" => devs == [],
      "hide_signatures" => signatures == []
    }
  end

  defp sample_row(sample, names, lang) do
    %{
      "sample_no" => PrintValues.text(sample["sample_no"]),
      "status" => PrintWords.status("sample", sample["status"], lang),
      "decided_by" => PrintWords.person(names, sample["decided_by"], lang),
      "decided_at" => PrintWords.time(names, sample["decided_at"], lang),
      "decision_note" => PrintValues.text(sample["decision_note"])
    }
  end

  defp result_rows(sample, lang) do
    for r <- list(sample["results"]) do
      %{
        "sample_no" => PrintValues.text(sample["sample_no"]),
        "line_no" => PrintValues.text(r["line_no"]),
        "parameter" => PrintValues.text(r["parameter"]),
        "value" => PrintValues.number(r["value"], lang),
        "limit_min" => PrintValues.number(r["limit_min"], lang),
        "limit_max" => PrintValues.number(r["limit_max"], lang),
        "unit" => PrintWords.measured_unit(r["unit"], lang),
        "in_limits" => PrintWords.yes_no(r["in_limits"], lang)
      }
    end
  end

  defp deviation_row(dev, lang) do
    %{
      "deviation_no" => PrintValues.text(dev["deviation_no"]),
      "category" => PrintWords.status("category", dev["category"], lang),
      "description" => PrintValues.text(dev["description"]),
      "status" => PrintWords.status("deviation", dev["status"], lang)
    }
  end

  defp signature_rows(dev, names, lang) do
    for s <- list(dev["signatures"]) do
      %{
        "deviation_no" => PrintValues.text(dev["deviation_no"]),
        "signer_id" => PrintWords.person(names, s["signer_id"], lang),
        "meaning" => PrintWords.meaning(s["meaning"], lang),
        "signed_at" => PrintWords.time(names, s["signed_at"], lang)
      }
    end
  end

  defp map(%{} = m), do: m
  defp map(_), do: %{}

  defp list(l) when is_list(l), do: Enum.filter(l, &is_map/1)
  defp list(_), do: []
end
