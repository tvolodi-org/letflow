defmodule Letflow.Modules.MesCore.BatchReport do
  @moduledoc """
  Read model of the batch report of `mes_core` (MES M8): the content of ONE printable record of a batch.

  Practice followed: the executed batch record is reviewed as one document (21 CFR 211.188 and 211.192
  production record review; ISO 9001 clause 7.5 documented information; ISA-88 batch report). Core content:
  the batch header, the work order, the recipe version it ran under, the QC samples with their result lines
  and decisions, and the deviations with their signatures. Customisation points: the layout and the company
  header are a print form definition (not built here), and the signature meanings are the module's own (four
  keys, `Letflow.Modules.MesCore.Deviations.meanings/0`) and the deviation classes are the tenant's own (M9).

  * `read/2`: the report of one batch record of the tenant prefix, or `{:error, :batch_not_found}`. Every
    row is read through the tenant prefix, so another tenant's batch is not found (INV-1, INV-5).
  * `build/5`: the pure assembly of the same map from the rows already read (used by `read/2` and by tests).

  Content that is NOT in the report yet: consumed and produced stock lines (M4 postings, not joined here) and
  the e-signature identity proofing (a GMP-like signature object only, see MES M9).

  The four list builders are public (`@doc false`) so the lot certificate (`Certificate`, REQ-937) reuses them.

  Read only. The route is `GET /batches/:batch_id/report` of `Letflow.Modules.MesCore.Router`, behind the
  permission `MesBatchReportRead` (REQ-933).
  """

  alias Letflow.Modules.MesCore.Recipes
  alias Letflow.Modules.ReadApi

  @batch "mes_batch_record"
  @order "mes_work_order"
  @version "mes_recipe_version"
  @sample "mes_qc_sample"
  @result "mes_qc_result"
  @dev "mes_deviation"
  @sig "mes_signature"

  @doc "The report of one batch record, or `{:error, :batch_not_found}`."
  @spec read(String.t(), term()) :: {:ok, map()} | {:error, :batch_not_found}
  def read(prefix, batch_id) when is_binary(prefix) do
    with {:ok, bid} <- Recipes.fetch(prefix, batch_id, @batch, :batch_not_found),
         {:ok, batch} <- get(prefix, bid, @batch, :batch_not_found),
         {:ok, order} <- get(prefix, batch["work_order_id"], @order, :batch_not_found),
         {:ok, version} <- get(prefix, order["recipe_version_id"], @version, :batch_not_found) do
      samples = Recipes.rows(prefix, @sample, "batch_record_id", bid)
      devs = Recipes.rows(prefix, @dev, "work_order_id", batch["work_order_id"])

      {:ok,
       build(
         %{id: bid, fields: batch},
         %{id: batch["work_order_id"], fields: order},
         version,
         samples,
         results_of(prefix, samples),
         devs_of(prefix, devs)
       )}
    end
  end

  @doc """
  The pure assembly. `samples` are `{record_id, field_values}` rows; `results` maps a sample id to its result
  rows; `devs` are `{%{id: id, sigs: rows}, field_values}` pairs. `read/2` produces all of them.
  """
  @spec build(map(), map(), map(), [{String.t(), map()}], map(), [{map(), map()}]) :: map()
  def build(batch, order, version, samples, results, devs) do
    %{
      "batch" => %{
        "batch_no" => batch.fields["batch_no"],
        "lot_code" => batch.fields["lot_code"],
        "quantity" => batch.fields["quantity"],
        "recorded_by" => batch.fields["recorded_by"],
        "recorded_at" => batch.fields["recorded_at"]
      },
      "work_order" => %{
        "number" => order.fields["number"],
        "status" => order.fields["status"],
        "quantity" => order.fields["quantity"],
        "uom_id" => order.fields["uom_id"],
        "product_item_id" => order.fields["product_item_id"]
      },
      "recipe_version" => %{
        "version_no" => version["version_no"],
        "status" => version["status"],
        "approved_by" => version["approved_by"],
        "approved_at" => version["approved_at"]
      },
      "qc_samples" => qc_samples(samples, results),
      "deviations" => deviations(devs)
    }
  end

  @doc false
  def qc_samples(samples, results) do
    samples
    |> Enum.sort_by(fn {_, fv} -> fv["sample_no"] || 0 end)
    |> Enum.map(fn {sid, fv} ->
      %{
        "sample_no" => fv["sample_no"],
        "status" => fv["status"],
        "decided_by" => fv["decided_by"],
        "decided_at" => fv["decided_at"],
        "decision_note" => fv["decision_note"],
        "results" =>
          results
          |> Map.get(sid, [])
          |> Enum.sort_by(fn {_, r} -> r["line_no"] || 0 end)
          |> Enum.map(fn {_, r} ->
            Map.take(r, [
              "line_no",
              "parameter",
              "value",
              "limit_min",
              "limit_max",
              "unit",
              "in_limits"
            ])
          end)
      }
    end)
  end

  @doc false
  def deviations(devs) do
    devs
    |> Enum.sort_by(fn {_dev, fv} -> fv["deviation_no"] || 0 end)
    |> Enum.map(fn {dev, fv} ->
      %{
        "deviation_no" => fv["deviation_no"],
        "category" => fv["category"],
        "description" => fv["description"],
        "status" => fv["status"],
        "signatures" =>
          dev
          |> Map.get(:sigs, [])
          |> Enum.sort_by(fn {_, s} -> s["signed_at"] || "" end)
          |> Enum.map(fn {_, s} -> Map.take(s, ["signer_id", "meaning", "signed_at"]) end)
      }
    end)
  end

  @doc false
  def results_of(prefix, samples) do
    Map.new(samples, fn {sid, _} -> {sid, Recipes.rows(prefix, @result, "sample_id", sid)} end)
  end

  @doc false
  def devs_of(prefix, devs) do
    Enum.map(devs, fn {did, fv} ->
      {%{id: did, sigs: Recipes.rows(prefix, @sig, "deviation_id", did)}, fv}
    end)
  end

  defp get(prefix, id, type, reason) do
    case is_binary(id) && ReadApi.lookup(prefix, id, [type]) do
      {:ok, %{"entity_type" => ^type} = m} -> {:ok, Map.drop(m, ["record_id", "entity_type"])}
      _ -> {:error, reason}
    end
  end
end
