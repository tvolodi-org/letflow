defmodule Letflow.Modules.MesCore.FormCertificate do
  @moduledoc """
  MES M11b (BP-MES-22): the data of the certificate of quality of a lot for the platform print engine
  `Letflow.Documents.FormPrint`. Pure: the certificate map of `Letflow.Modules.MesCore.Certificate.read/2` in,
  the data map of the shipped form `mes_certificate` out (`priv/print_forms/mes_certificate.json`). No
  database, no clock and no wording here: the labels and the notice of a machine-drafted language are in the
  form and its catalog (`priv/print_forms/messages.json`).

  Ids and times print as the certificate gives them (no lookup). An empty `qc_samples` or `deviations`
  section prints as an empty table, never as a word. The result lines and the signatures are flattened to
  one table each, one row per line, keyed by the sample number or the deviation number; the sample number
  is per batch, so the batch number travels with it.

  The release of the lot (the newest decided sample) prints as the release block; a lot whose samples
  carry no decision has no release, and its block prints blank (never a pass word).

  Not printed (open items): the consumed and produced stock lines and the e-signature identity proof.
  """

  @form "mes_certificate"
  @langs [:ru, :kk, :en]

  @doc "The id of the shipped form."
  @spec form() :: String.t()
  def form, do: @form

  @doc "The data map of one certificate for `Letflow.Documents.FormPrint`."
  @spec data(map(), :ru | :kk | :en) :: map()
  def data(certificate, lang) when is_map(certificate) and lang in @langs do
    lot = map(certificate["lot"])
    samples = list(certificate["qc_samples"])
    devs = list(certificate["deviations"])
    release = map(certificate["release"])

    %{
      "lot_code" => text(lot["code"]),
      "item_id" => text(lot["item_id"]),
      "quality_status" => text(lot["quality_status"]),
      "batches" =>
        Enum.map(
          list(certificate["batches"]),
          &row(&1, ~w(batch_no work_order_number quantity unit))
        ),
      "qc_samples" =>
        Enum.map(
          samples,
          &row(&1, ~w(batch_no sample_no status decided_by decided_at decision_note))
        ),
      "qc_results" => Enum.flat_map(samples, &result_rows/1),
      "deviations" => Enum.map(devs, &row(&1, ~w(deviation_no category description status))),
      "signatures" => Enum.flat_map(devs, &signature_rows/1),
      "release_decided_by" => text(release["decided_by"]),
      "release_decided_at" => text(release["decided_at"]),
      "release_decision_note" => text(release["decision_note"]),
      "release_quality_status" => text(release["quality_status"])
    }
  end

  defp result_rows(sample) do
    no = text(sample["sample_no"])
    batch = text(sample["batch_no"])

    for r <- list(sample["results"]) do
      r
      |> row(~w(line_no parameter value limit_min limit_max in_limits))
      # The unit of a result line is the unit of the measurement; the unit of a batch is the unit of
      # the work order, so the two travel under their own keys.
      |> Map.put("result_unit", text(map(r)["unit"]))
      |> Map.put("sample_no", no)
      |> Map.put("batch_no", batch)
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
