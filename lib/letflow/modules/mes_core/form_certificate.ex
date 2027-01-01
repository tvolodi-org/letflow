defmodule Letflow.Modules.MesCore.FormCertificate do
  @moduledoc """
  MES M11b (BP-MES-22) and T-5536: the data of the certificate of quality of a lot for the platform print
  engine `Letflow.Documents.FormPrint`. Pure: the certificate map of
  `Letflow.Modules.MesCore.Certificate.read/2` and the names of
  `Letflow.Modules.MesCore.PrintNames.certificate/3` in, the data map of the shipped form `mes_certificate`
  out (`priv/print_forms/mes_certificate.json`). No database and no clock here.

  It is a paper for the customer: no id, no code word and no server time (`PrintWords`). The standard layout
  prints the company, the lot, the produced batches, the results with their limits, the conclusion and a line
  for signature and stamp. The quality status of a lot with no decided sample is «Решение не принято», never
  the stored status (an absent one reads as released).

  The deviations, the signatures on them, the notes to decisions and the other fields of the first version are
  not on the standard paper; they stay in this map (the `template_only` blocks of the layout), so a company
  template can print them.
  """

  alias Letflow.Documents.PrintValues
  alias Letflow.Modules.MesCore.PrintWords

  @form "mes_certificate"
  @langs [:ru, :kk, :en]

  @doc "The id of the shipped form."
  @spec form() :: String.t()
  def form, do: @form

  @doc "The data map of one certificate for `Letflow.Documents.FormPrint`."
  @spec data(map(), map(), :ru | :kk | :en) :: map()
  def data(certificate, names, lang)
      when is_map(certificate) and is_map(names) and lang in @langs do
    lot = map(certificate["lot"])
    batches = list(certificate["batches"])
    samples = list(certificate["qc_samples"])
    devs = list(certificate["deviations"])
    release = map(certificate["release"])
    item = PrintWords.item(names, lot["item_id"], lang)
    results = Enum.flat_map(samples, &result_rows(&1, lang))
    decided? = release != %{}

    release_status =
      if decided?,
        do: PrintWords.status("quality", release["quality_status"], lang),
        else: PrintWords.word("mes_print.undecided", lang)

    company = Map.get(names, :company) || %{}

    %{
      "org_name" => company_name(company, lang),
      "org_bin" => PrintValues.text(company[:bin]),
      "lot_code" => PrintValues.text(lot["code"]),
      "item_id" => item,
      "quality_status" =>
        if(decided?,
          do: PrintWords.status("quality", lot["quality_status"], lang),
          else: release_status
        ),
      "batches" => Enum.map(batches, &batch_row(&1, item, lot["code"], names, lang)),
      "qc_samples" => Enum.map(samples, &sample_row(&1, names, lang)),
      "qc_results" => results,
      "deviations" => Enum.map(devs, &deviation_row(&1, lang)),
      "signatures" => Enum.flat_map(devs, &signature_rows(&1, names, lang)),
      "release_decided_by" => PrintWords.person(names, release["decided_by"], lang),
      "release_decided_at" => PrintWords.time(names, release["decided_at"], lang),
      "release_decision_note" => PrintValues.text(release["decision_note"]),
      "release_quality_status" => release_status,
      "signature_stamp" => "",
      "hide_batches" => batches == [],
      "hide_results" => results == [],
      "one_batch" => length(batches) == 1,
      "one_sample" => length(batches) == 1 and length(samples) == 1,
      "undecided" => not decided?
    }
  end

  # The full name in the language of the paper, else the single name of the record.
  defp company_name(company, lang) do
    local = %{kk: company[:name_kk], ru: company[:name_ru]}[lang]
    if local in [nil, ""], do: PrintValues.text(company[:name]), else: local
  end

  defp batch_row(batch, item, lot_code, names, lang) do
    quantity = PrintValues.number(batch["quantity"], lang)
    unit = PrintWords.unit(names, batch["unit"], lang)

    %{
      "item" => item,
      "lot_code" => PrintValues.text(lot_code),
      "quantity_unit" => [quantity, unit] |> Enum.reject(&(&1 == "")) |> Enum.join(" "),
      "produced_at" => PrintWords.date(names, batch["recorded_at"], lang),
      "batch_no" => PrintValues.text(batch["batch_no"]),
      "work_order_number" => PrintValues.text(batch["work_order_number"]),
      "quantity" => quantity,
      "unit" => unit
    }
  end

  defp sample_row(sample, names, lang) do
    %{
      "batch_no" => PrintValues.text(sample["batch_no"]),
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
        "batch_no" => PrintValues.text(sample["batch_no"]),
        "sample_no" => PrintValues.text(sample["sample_no"]),
        "line_no" => PrintValues.text(r["line_no"]),
        "parameter" => PrintValues.text(r["parameter"]),
        "value" => PrintValues.number(r["value"], lang),
        "limits" => PrintWords.limits(r["limit_min"], r["limit_max"], lang),
        "limit_min" => PrintValues.number(r["limit_min"], lang),
        "limit_max" => PrintValues.number(r["limit_max"], lang),
        # The unit of a result line is the unit of the measurement; the unit of a batch is the unit of
        # the work order, so the two travel under their own keys.
        "result_unit" => PrintWords.measured_unit(r["unit"], lang),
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
