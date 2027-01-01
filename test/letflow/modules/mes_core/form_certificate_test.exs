defmodule Letflow.Modules.MesCore.FormCertificateTest do
  @moduledoc """
  T-5505 (BP-MES-22) and T-5536: `Letflow.Modules.MesCore.FormCertificate.data/3`, the pure mapper of the
  certificate of quality of a lot (no database), and the shipped form `mes_certificate`.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate.Keys
  alias Letflow.Modules.MesCore.FormCertificate

  @names %{
    items: %{"i1" => %{code: "FG-1", name: "Paste"}},
    uoms: %{"u1" => %{code: "kg", name: "Kilogram"}},
    people: %{"p1" => "Aigerim S."},
    offsets: %{"2026-12-30T20:30:00Z" => 18_000},
    company: %{name: "Acme LLP", name_kk: "Акме ЖШС", name_ru: nil, bin: "123456789012"}
  }
  @at "2026-12-30T20:30:00Z"

  defp sample(no, extra \\ %{}) do
    Map.merge(
      %{
        "batch_no" => 1,
        "sample_no" => no,
        "status" => "released",
        "decided_by" => "p1",
        "decided_at" => @at,
        "decision_note" => "note",
        "results" => [
          %{
            "line_no" => 1,
            "parameter" => "pH",
            "value" => "6.800",
            "limit_min" => "6.5",
            "limit_max" => "7.5",
            "unit" => "u",
            "in_limits" => true
          }
        ]
      },
      extra
    )
  end

  defp certificate(samples \\ [sample(1)], release \\ :default, batches \\ 1) do
    release =
      if release == :default,
        do: %{"decided_by" => "p1", "decided_at" => @at, "quality_status" => "released"},
        else: release

    %{
      "lot" => %{"id" => "l1", "code" => "L1", "item_id" => "i1", "quality_status" => "released"},
      "batches" =>
        for n <- 1..batches//1 do
          %{
            "batch_no" => n,
            "work_order_number" => "WO-1",
            "quantity" => "1200.500",
            "unit" => "u1",
            "recorded_at" => @at
          }
        end,
      "qc_samples" => samples,
      "deviations" => [
        %{
          "deviation_no" => 4,
          "category" => "equipment",
          "description" => "mixer stopped",
          "status" => "open",
          "signatures" => [%{"signer_id" => "p1", "meaning" => "approved", "signed_at" => @at}]
        }
      ],
      "release" => release
    }
  end

  defp resolve(cert, lang, names \\ @names) do
    {:ok, layout} = FormPrint.layout(FormCertificate.form())
    data = FormCertificate.data(cert, names, lang)
    FormPrint.resolve(layout, data, Atom.to_string(lang), FormPrint.catalog())
  end

  defp printed(model), do: inspect(model, limit: :infinity, printable_limit: :infinity)

  test "P1 names, words and local dates in ru, kk and en: no id, no code word, no stored time" do
    expected = %{
      ru: [
        "FG-1 – Paste",
        "Aigerim S.",
        "31-12-2026",
        "31-12-2026 01:30 (UTC+05:00)",
        "Да",
        "Выпущено",
        "6,8",
        "6,5 – 7,5"
      ],
      kk: ["Акме ЖШС", "Иә", "Шығарылды", "6,5 – 7,5", "31-12-2026"],
      en: [
        "Acme LLP",
        "Yes",
        "Released",
        "2026-12-31 01:30 (UTC+05:00)",
        "6.5 – 7.5"
      ]
    }

    for {lang, quantity} <- [ru: "1\u00A0200,5 kg", kk: "1\u00A0200,5 kg", en: "1,200.5 kg"] do
      data = FormCertificate.data(certificate(), @names, lang)
      assert [%{"quantity_unit" => ^quantity}] = data["batches"]
    end

    for {lang, words} <- expected do
      text = printed(resolve(certificate(), lang))
      for word <- words, do: assert(text =~ word, "#{lang}: #{word}")

      for code <- [~s("released"), ~s("true"), ~s("i1"), ~s("u1"), ~s("p1"), "T20:30"] do
        refute text =~ code, "#{lang}: #{code}"
      end
    end
  end

  test "P1 the order of the paper: company, title, lot, product, results, conclusion, signature; no inside papers" do
    model = resolve(certificate(), :ru)

    order =
      for item <- model do
        case item do
          {:field, label, _} -> label
          {:title, s} -> s
          {:text, s} -> s
          {:table, _} -> :table
          {:notice, _} -> :notice
        end
      end

    assert order == [
             "Компания",
             "БИН",
             "Сертификат качества",
             "Партия L1",
             "Продукция",
             :table,
             "Результаты контроля качества",
             :table,
             "Заключение",
             "Статус качества",
             "Решение принял",
             "Дата решения",
             "Подпись и печать"
           ]

    refute printed(model) =~ "mixer stopped"
    refute printed(model) =~ "note"
  end

  test "P1 no decided sample says so in words in ru, kk and en, with no release word, who or when" do
    words = %{
      ru: "Решение не принято",
      kk: "Шешім қабылданған жоқ",
      en: "No decision has been made"
    }

    for {lang, word} <- words do
      cert =
        certificate(
          [sample(1, %{"status" => "open", "decided_by" => nil, "decided_at" => nil})],
          nil
        )

      data = FormCertificate.data(cert, @names, lang)
      assert data["release_quality_status"] == word and data["quality_status"] == word
      model = resolve(cert, lang)
      assert printed(model) =~ word
      refute printed(model) =~ "Выпущено"
      refute printed(model) =~ "Released"
      refute Enum.any?(model, &match?({:field, "Решение принял", _}, &1))
    end
  end

  test "P1 the batch and sample numbers print only with more than one batch or sample" do
    keys = fn cert ->
      [_, {:table, results}] = Enum.filter(resolve(cert, :en), &match?({:table, _}, &1))
      Enum.map(results.columns, & &1.key)
    end

    assert keys.(certificate()) == ~w(parameter value limits result_unit in_limits)

    two = ~w(batch_no sample_no parameter value limits result_unit in_limits)
    assert keys.(certificate([sample(1), sample(2)])) == two
    assert keys.(certificate([sample(1)], :default, 2)) == two
  end

  test "P1 the product table numbers its batches only with more than one batch" do
    for {lang, label} <- [ru: "Номер партии", kk: "Партия нөмірі", en: "Batch No."] do
      product = fn cert ->
        [{:table, product} | _] = Enum.filter(resolve(cert, lang), &match?({:table, _}, &1))
        product
      end

      two = product.(certificate([sample(1)], :default, 2))
      assert [%{key: "batch_no", label: ^label}, %{key: "item"} | _] = two.columns
      assert Enum.map(two.rows, & &1["batch_no"]) == ["1", "2"]

      # one batch stays without the number, also when two samples put it in the results
      for cert <- [certificate(), certificate([sample(1), sample(2)])] do
        assert Enum.map(product.(cert).columns, & &1.key) ==
                 ~w(item lot_code quantity_unit produced_at)
      end
    end
  end

  test "P1 a table without rows is not printed, nor is its heading" do
    model = resolve(certificate([], nil, 0), :ru)
    refute Enum.any?(model, &match?({:table, _}, &1))
    refute printed(model) =~ "Продукция"
    refute printed(model) =~ "Результаты контроля качества"
  end

  test "P1 one limit is said in words, in ru, kk and en" do
    for {lang, low, high} <- [
          {:ru, "не менее 6,5", "не более 7,5"},
          {:kk, "кемінде 6,5", "көп дегенде 7,5"},
          {:en, "at least 6.5", "at most 7.5"}
        ] do
      one = fn min, max ->
        r = %{"parameter" => "pH", "limit_min" => min, "limit_max" => max}

        [row] =
          FormCertificate.data(certificate([sample(1, %{"results" => [r]})]), @names, lang)[
            "qc_results"
          ]

        row["limits"]
      end

      assert one.("6.5", nil) == low
      assert one.(nil, "7.5") == high
      assert one.(nil, nil) == ""
    end
  end

  test "P1 an id without a name prints the words of its kind, never the id; no company leaves the lines empty" do
    data = FormCertificate.data(certificate(), %{}, :en)
    assert data["item_id"] == "unknown item"
    assert data["release_decided_by"] == "unknown employee"
    assert [%{"unit" => "unknown unit"}] = data["batches"]
    assert data["org_name"] == "" and data["org_bin"] == ""
  end

  test "P1 the dropped fields stay in the data and in the names of a company template" do
    {:ok, keys} = Keys.for_form(FormCertificate.form())
    data = FormCertificate.data(certificate(), @names, :en)

    for name <- ~w(lot_code item_id quality_status release_decision_note release_decided_by
                   release_decided_at release_quality_status org_name org_bin) do
      assert name in keys.data, name
      assert Map.has_key?(data, name), name
    end

    for name <- ~w(batches.batch_no batches.work_order_number batches.quantity batches.unit
                   qc_samples.decision_note qc_results.limit_min qc_results.line_no
                   deviations.description signatures.meaning) do
      assert name in keys.data, name
      [rows, key] = String.split(name, ".")
      assert [row | _] = data[rows]
      assert Map.has_key?(row, key), name
    end

    {:ok, layout} = FormPrint.layout(FormCertificate.form())
    assert FormPrint.validate_layout(layout, FormPrint.catalog()) == :ok

    filled = FormPrint.template_data(layout, data, "en", FormPrint.catalog())
    assert filled.fields["lot_code"] == "L1"
    assert filled.fields["release_decision_note"] == ""
    assert length(filled.tables) == length(keys.tables)

    assert Enum.any?(filled.tables, fn t ->
             Enum.any?(t.rows, &(&1["description"] == "mixer stopped"))
           end)
  end

  test "P1 every label of the shipped form is a text in ru, kk and en" do
    {:ok, layout} = Letflow.Documents.FormPrint.layout(FormCertificate.form())
    cat = Letflow.Documents.FormPrint.catalog()

    keys =
      for b <- Letflow.Documents.FormPrint.all_blocks(layout),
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
