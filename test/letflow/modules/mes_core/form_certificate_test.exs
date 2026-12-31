defmodule Letflow.Modules.MesCore.FormCertificateTest do
  @moduledoc """
  T-5505 (BP-MES-22): `Letflow.Modules.MesCore.FormCertificate.data/2`, the pure mapper of the
  certificate of quality of a lot (no database), and the shape of the shipped form `mes_certificate`.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.MesCore.FormCertificate

  defp certificate(samples \\ [], devs \\ [], release \\ nil) do
    %{
      "lot" => %{
        "id" => "l1",
        "code" => "L1",
        "item_id" => "i1",
        "quality_status" => "released"
      },
      "batches" => [
        %{"batch_no" => 1, "work_order_number" => "WO-1", "quantity" => "10", "unit" => "pcs"}
      ],
      "qc_samples" => samples,
      "deviations" => devs,
      "release" => release
    }
  end

  test "P1 mapper: pure, same input same map; a lot with no sample, no deviation and no release gives empty sections" do
    c = certificate()
    assert FormCertificate.data(c, :ru) == FormCertificate.data(c, :ru)
    d = FormCertificate.data(c, :en)
    assert d["lot_code"] == "L1" and d["item_id"] == "i1" and d["quality_status"] == "released"
    assert d["qc_samples"] == [] and d["qc_results"] == []
    assert d["deviations"] == [] and d["signatures"] == []
    assert d["release_decided_by"] == "" and d["release_quality_status"] == ""
    assert FormCertificate.form() == "mes_certificate"
  end

  test "P1 every field of the certificate reaches the layout: the whole map by equality, every layout key present" do
    c =
      certificate(
        [
          %{
            "batch_no" => 1,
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
        ],
        %{
          "decided_by" => "rby",
          "decided_at" => "rat",
          "decision_note" => "rnote",
          "quality_status" => "released"
        }
      )

    d = FormCertificate.data(c, :en)

    assert d == %{
             "lot_code" => "L1",
             "item_id" => "i1",
             "quality_status" => "released",
             "batches" => [
               %{
                 "batch_no" => "1",
                 "work_order_number" => "WO-1",
                 "quantity" => "10",
                 "unit" => "pcs"
               }
             ],
             "qc_samples" => [
               %{
                 "batch_no" => "1",
                 "sample_no" => "2",
                 "status" => "decided",
                 "decided_by" => "dby",
                 "decided_at" => "dat",
                 "decision_note" => "note"
               }
             ],
             "qc_results" => [
               %{
                 "batch_no" => "1",
                 "sample_no" => "2",
                 "line_no" => "1",
                 "parameter" => "pH",
                 "value" => "7",
                 "limit_min" => "6",
                 "limit_max" => "8",
                 "result_unit" => "u",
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
             ],
             "release_decided_by" => "rby",
             "release_decided_at" => "rat",
             "release_decision_note" => "rnote",
             "release_quality_status" => "released"
           }

    {:ok, layout} = Letflow.Documents.FormPrint.layout(FormCertificate.form())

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

  test "P1 the result lines and the signatures are flattened with the number of their parent" do
    c =
      certificate(
        [
          %{
            "batch_no" => 3,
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

    d = FormCertificate.data(c, :kk)

    assert [
             %{
               "batch_no" => "3",
               "sample_no" => "2",
               "line_no" => "1",
               "parameter" => "pH",
               "in_limits" => "true",
               "result_unit" => ""
             }
           ] = d["qc_results"]

    assert [%{"deviation_no" => "4", "signer_id" => "s", "meaning" => "m", "signed_at" => ""}] =
             d["signatures"]
  end

  test "P1 every label of the shipped form is a text in ru, kk and en" do
    {:ok, layout} = Letflow.Documents.FormPrint.layout(FormCertificate.form())
    cat = Letflow.Documents.FormPrint.catalog()

    keys =
      for b <- layout["blocks"],
          k <-
            [b["label"]] ++
              Enum.flat_map(b["cells"] || [], &[&1["label"]]) ++
              Enum.flat_map(b["columns"] || [], &[&1["label"]]),
          k != nil,
          do: k

    assert keys != []

    for k <- keys do
      for lang <- ["ru", "kk", "en"] do
        assert Map.has_key?(cat[k], lang), "#{k} has no #{lang} text"
        assert is_binary(cat[k][lang]) and cat[k][lang] != "", "#{k} has an empty #{lang} text"
      end
    end
  end
end
