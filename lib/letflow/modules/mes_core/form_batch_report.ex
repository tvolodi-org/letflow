defmodule Letflow.Modules.MesCore.FormBatchReport do
  @moduledoc """
  MES M8b2 (REQ-934 part 2): the data of the batch report for the platform print engine
  `Letflow.Documents.FormPrint`. Pure: the report map of `Letflow.Modules.MesCore.BatchReport.read/2` in,
  the data map of the shipped form `mes_batch_report` out (`priv/print_forms/mes_batch_report.json`). No
  database, no clock and no wording here: the labels and the notice of a machine-drafted language are in the
  form and its catalog (`priv/print_forms/messages.json`).

  Ids and times print as the report gives them (no lookup). An empty `qc_samples` or `deviations` section
  prints as an empty table, never as a word. The result lines and the signatures are flattened to one table
  each, one row per line, keyed by the sample number or the deviation number.

  Not printed (open items): the consumed and produced stock lines and the e-signature identity proof.
  """

  @form "mes_batch_report"
  @langs [:ru, :kk, :en]

  @doc "The id of the shipped form."
  @spec form() :: String.t()
  def form, do: @form

  @doc "The data map of one report for `Letflow.Documents.FormPrint`."
  @spec data(map(), :ru | :kk | :en) :: map()
  def data(report, lang) when is_map(report) and lang in @langs do
    batch = map(report["batch"])
    order = map(report["work_order"])
    version = map(report["recipe_version"])
    samples = list(report["qc_samples"])
    devs = list(report["deviations"])

    %{
      "batch_no" => text(batch["batch_no"]),
      "lot_code" => text(batch["lot_code"]),
      "batch_quantity" => text(batch["quantity"]),
      "recorded_by" => text(batch["recorded_by"]),
      "recorded_at" => text(batch["recorded_at"]),
      "work_order_number" => text(order["number"]),
      "work_order_status" => text(order["status"]),
      "work_order_quantity" => text(order["quantity"]),
      "work_order_uom_id" => text(order["uom_id"]),
      "work_order_product_item_id" => text(order["product_item_id"]),
      "recipe_version_no" => text(version["version_no"]),
      "recipe_version_status" => text(version["status"]),
      "recipe_version_approved_by" => text(version["approved_by"]),
      "recipe_version_approved_at" => text(version["approved_at"]),
      "qc_samples" =>
        Enum.map(samples, &row(&1, ~w(sample_no status decided_by decided_at decision_note))),
      "qc_results" => Enum.flat_map(samples, &result_rows/1),
      "deviations" => Enum.map(devs, &row(&1, ~w(deviation_no category description status))),
      "signatures" => Enum.flat_map(devs, &signature_rows/1)
    }
  end

  defp result_rows(sample) do
    no = text(sample["sample_no"])

    for r <- list(sample["results"]) do
      r
      |> row(~w(line_no parameter value limit_min limit_max unit in_limits))
      |> Map.put("sample_no", no)
    end
  end

  defp signature_rows(dev) do
    no = text(dev["deviation_no"])

    for s <- list(dev["signatures"]) do
      s |> row(~w(signer_id meaning signed_at)) |> Map.put("deviation_no", no)
    end
  end

  defp row(item, keys) do
    item = map(item)
    Map.new(keys, fn k -> {k, text(item[k])} end)
  end

  defp map(%{} = m), do: m
  defp map(_), do: %{}

  defp list(l) when is_list(l), do: Enum.filter(l, &is_map/1)
  defp list(_), do: []

  defp text(nil), do: ""
  defp text(v) when is_binary(v), do: v
  defp text(v), do: to_string(v)
end
