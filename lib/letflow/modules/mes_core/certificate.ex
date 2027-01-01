defmodule Letflow.Modules.MesCore.Certificate do
  @moduledoc """
  Read model of the certificate of quality of ONE lot of `mes_core` (REQ-937 part 1, MES M11, BP-MES-22):
  the lot, the batch records of that lot, their QC samples with result lines and decisions, the deviations
  of their work orders with signatures, and the release decision.

  Practice followed: the certificate of analysis, 21 CFR 211.188 / 211.192 (batch record review) and
  ISO 9001 clause 8.6 (release of products). The lists are built by the builders of
  `Letflow.Modules.MesCore.BatchReport` (the same rows, the same order), so the two documents cannot disagree.

  The lot is the anchor. A lot code is unique per item only (`uq_catalog_lot_item_id_code`), so a batch
  belongs to the lot only when its `lot_code` equals the lot code AND its work order's `product_item_id`
  equals the lot's `item_id`. Samples are those of the kept batches, deviations those of their distinct work
  orders (a work order with two batches lists its deviations once). Each sample line carries its `batch_no`
  (the sample number is per batch) and samples are ordered by `{batch_no, sample_no}`.

  The release is the decision of the sample with the greatest `decided_at`; it carries the lot's own
  `quality_status` (absent reads `released`, REQ-920 D2). No decided sample: `nil`.

  Read only: every read goes through the tenant prefix; no write, no clock. The route is
  `GET /lots/:lot_id/certificate` of `Letflow.Modules.MesCore.Router` (REQ-937 part 2, `MesCertificateRead`).
  """

  alias Letflow.Modules.MesCore.BatchReport
  alias Letflow.Modules.MesCore.Recipes
  alias Letflow.Modules.ReadApi

  @batch "mes_batch_record"
  @order "mes_work_order"
  @sample "mes_qc_sample"
  @dev "mes_deviation"
  @lot "catalog_lot"

  @doc "The certificate of one lot, or `{:error, :lot_not_found}`."
  @spec read(String.t(), term()) :: {:ok, map()} | {:error, :lot_not_found}
  def read(prefix, lot_id) when is_binary(prefix) do
    with true <- is_binary(lot_id),
         {:ok, %{"entity_type" => @lot} = lot} <- ReadApi.lookup(prefix, lot_id, [@lot]) do
      status = lot["quality_status"] || "released"
      {:ok, build(prefix, lot, status)}
    else
      _ -> {:error, :lot_not_found}
    end
  end

  defp build(prefix, lot, status) do
    batches = batches(prefix, lot)

    samples =
      batches
      |> Enum.flat_map(fn b -> samples_of(prefix, b) end)
      |> Enum.sort_by(&{&1["batch_no"] || 0, &1["sample_no"] || 0})

    order_ids = batches |> Enum.map(& &1.order_id) |> Enum.uniq()

    devs =
      order_ids
      |> Enum.flat_map(&Recipes.rows(prefix, @dev, "work_order_id", &1))
      |> then(&BatchReport.devs_of(prefix, &1))

    %{
      "lot" => %{
        "id" => lot["record_id"],
        "code" => lot["code"],
        "item_id" => lot["item_id"],
        "quality_status" => status
      },
      "batches" =>
        batches
        |> Enum.sort_by(&(&1.batch_no || 0))
        |> Enum.map(
          &%{
            "batch_no" => &1.batch_no,
            "work_order_number" => &1.number,
            "quantity" => &1.quantity,
            "unit" => &1.unit,
            "recorded_at" => &1.recorded_at
          }
        ),
      "qc_samples" => samples,
      "deviations" => BatchReport.deviations(devs),
      "release" => release(samples, status)
    }
  end

  # The batch records of the lot code whose work order makes the lot's item.
  defp batches(prefix, lot) do
    lot_item = lot["item_id"]

    prefix
    |> Recipes.rows(@batch, "lot_code", lot["code"] || "")
    |> Enum.flat_map(fn {bid, fv} ->
      case order(prefix, fv["work_order_id"]) do
        %{"product_item_id" => item} = o when item == lot_item ->
          [
            %{
              id: bid,
              order_id: fv["work_order_id"],
              batch_no: fv["batch_no"],
              quantity: fv["quantity"],
              recorded_at: fv["recorded_at"],
              number: o["number"],
              unit: o["uom_id"]
            }
          ]

        _ ->
          []
      end
    end)
  end

  defp order(prefix, id) when is_binary(id) do
    case ReadApi.lookup(prefix, id, [@order]) do
      {:ok, %{"entity_type" => @order} = o} -> o
      _ -> nil
    end
  end

  defp order(_prefix, _id), do: nil

  defp samples_of(prefix, b) do
    rows = Recipes.rows(prefix, @sample, "batch_record_id", b.id)

    rows
    |> BatchReport.qc_samples(BatchReport.results_of(prefix, rows))
    |> Enum.map(&Map.put(&1, "batch_no", b.batch_no))
  end

  defp release(samples, status) do
    samples
    |> Enum.filter(&is_binary(&1["decided_at"]))
    |> Enum.max_by(& &1["decided_at"], fn -> nil end)
    |> case do
      nil ->
        nil

      s ->
        %{
          "decided_by" => s["decided_by"],
          "decided_at" => s["decided_at"],
          "decision_note" => s["decision_note"],
          "quality_status" => status
        }
    end
  end
end
