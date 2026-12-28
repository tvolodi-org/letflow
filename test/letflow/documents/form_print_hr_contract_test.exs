defmodule Letflow.Documents.FormPrintHrContractTest do
  @moduledoc """
  REQ-960 slice 1: the CATALOGUE of the labour contract carries the eleven sections and every
  clause of the owner's reference contract, in Russian and in Kazakh, and the layout holds them
  in the order of the file.

  The wording is the file's own text, taken verbatim; the facts of ONE contract (the position,
  the place of work, the salary, the dates of the work) are the PLACEHOLDERS of the wording, and
  the print puts the value of the fact in the place the wording names it.

  Pure (no database): the layout, the catalog and the print engine. IDs C1..C7.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate

  @clauses 190
  @headings 11

  # The facts the clauses of the file name, and the values the print of a contract carries for
  # them. A slot the data carries no value for (here the length of the term and the two renewal
  # ranges) carries an empty text: nothing is invented.
  #
  # The values are INVENTED (D-261): the position and the city of the reference contract are
  # facts of that person and of that employer and are in no file of this repository.
  @facts %{
    "org_name" => "Invented Company",
    "position" => "Storekeeper",
    "work_place" => "Astana",
    "probation_months" => "3",
    "probation_months_words" => "три",
    "start_date" => "15 марта 2026 года",
    "salary" => "150000",
    "salary_words" => "сто пятьдесят тысяч",
    "term_length" => "",
    "end_date" => "14 марта 2027 года",
    "renewal_range" => "",
    "prolongation_range" => ""
  }

  defp catalog, do: FormPrint.catalog()

  defp layout, do: elem(FormPrint.layout("hr_contract"), 1)

  defp texts(layout, data, lang) do
    layout
    |> FormPrint.resolve(data, lang, catalog())
    |> Enum.flat_map(fn
      {:text, t} -> [t]
      _ -> []
    end)
  end

  # The text of a printed `.docx`: the runs of `word/document.xml` as one string.
  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)
    String.replace(xml, ~r/<[^>]*>/, " ")
  end

  test "C1 the catalogue carries the 190 clause texts and the 11 section headings of the file" do
    cat = catalog()
    keys = Map.keys(cat)

    clauses = Enum.filter(keys, &String.starts_with?(&1, "hr_contract.clause_"))
    headings = Enum.filter(keys, &String.starts_with?(&1, "hr_contract.section_"))

    assert length(clauses) == @clauses
    assert length(headings) == @headings

    # the keys of the form grow from 34 to at least 225
    form_keys = Enum.filter(keys, &String.starts_with?(&1, "hr_contract."))
    assert length(form_keys) >= 225

    # the clause keys are the clauses of the file, by their number
    assert "hr_contract.clause_1_1" in clauses
    assert "hr_contract.clause_1_5" in clauses
    assert "hr_contract.clause_6_9_21" in clauses
    assert "hr_contract.clause_10_6" in clauses
  end

  test "C2 every key of the form has a Russian and a Kazakh text and is official" do
    cat = catalog()

    for key <- Map.keys(cat), String.starts_with?(key, "hr_contract.") do
      assert %{"ru" => ru, "kk" => kk, "kk_status" => "official"} = cat[key], key
      assert ru != "", key
      assert kk != "", key
    end

    # a Kazakh print of the form carries no draft notice of the catalog: the wording of the file
    # is not a machine draft. The refute reads the notice of the catalog ITSELF, so it can fail
    # (C2b is the proof).
    layout = layout()

    assert {:ok, bytes} = FormPrint.build("hr_contract", @facts, "kk", :docx)
    assert FormPrint.languages(layout, catalog(), @facts) == ["ru", "kk"]

    notice = FormPrint.catalog_text(catalog(), "draft_notice", "kk")
    assert notice != ""
    refute docx_text(bytes) =~ notice
  end

  test "C2b a Kazakh print carries the draft notice when a text of the form is a machine draft" do
    # the proof that the refute of C2 CAN fail: one key of the form set back to a machine draft
    cat = catalog()
    draft = put_in(cat["hr_contract.clause_1_1"]["kk_status"], "machine_draft")

    assert {:ok, bytes} = FormPrint.build("hr_contract", @facts, "kk", :docx, catalog: draft)

    notice = FormPrint.catalog_text(catalog(), "draft_notice", "kk")
    assert docx_text(bytes) =~ notice
  end

  test "C3 the layout holds the eleven sections of the file in the order of the file" do
    layout = layout()

    titles =
      layout["blocks"]
      |> Enum.filter(&(&1["type"] == "title"))
      |> Enum.map(& &1["label"])

    assert Enum.filter(titles, &String.starts_with?(&1, "hr_contract.section_")) ==
             Enum.map(1..11, &"hr_contract.section_#{&1}_title")

    # the clauses of a section follow its heading, and the sections follow each other
    blocks = layout["blocks"]

    order =
      Enum.map(blocks, fn b ->
        case b["label"] do
          "hr_contract.section_" <> rest -> rest
          _ -> nil
        end
      end)

    assert order |> Enum.reject(&is_nil/1) == Enum.map(1..11, &"#{&1}_title")

    # the clause texts of the print of today are gone: the file's clauses are here
    labels = Enum.map(blocks, & &1["label"])

    for old <- ~w(section1_subject section2_employee section3_employer section4_time section5_pay
                   section6_probation section7_term section8_other) do
      refute "hr_contract.#{old}" in labels
    end

    # the field label of the probation stays: the probation is still a field of the register row
    assert "hr_contract.probation" in labels
  end

  test "C4 the print puts the value of a fact in the place the wording names it" do
    layout = layout()
    printed = texts(layout, @facts, "ru")

    # the position, in the sentence of the file that names it
    clause_12 = Enum.find(printed, &String.starts_with?(&1, "1.2."))
    assert clause_12 =~ "на должность Storekeeper."

    # the place of work, in the sentence of the file that names it
    clause_13 = Enum.find(printed, &String.starts_with?(&1, "1.3."))
    assert clause_13 =~ "Место работы: Astana"

    # the salary, in figures and in words
    clause_51 = Enum.find(printed, &String.starts_with?(&1, "5.1."))
    assert clause_51 =~ "составляет 150000 (сто пятьдесят тысяч) тенге"

    # the start date of the work
    clause_16 = Enum.find(printed, &String.starts_with?(&1, "1.6."))
    assert clause_16 =~ "является 15 марта 2026 года."

    # the length of the probation, in figures and in words
    clause_15 = Enum.find(printed, &String.starts_with?(&1, "1.5."))
    assert clause_15 =~ "испытательным сроком – 3 (три) месяца"

    # the name of a placeholder is never printed
    for text <- printed do
      refute text =~ "{{"
    end
  end

  test "C4b the first renewal period prints in clause 6.3.1 alone" do
    layout = layout()
    range = "с 15 марта 2027 года по 14 марта 2028 года"
    printed = texts(layout, Map.put(@facts, "renewal_range", range), "ru")

    assert Enum.find(printed, &String.starts_with?(&1, "6.3.1.")) =~ range
    refute Enum.find(printed, &String.starts_with?(&1, "6.3.2.")) =~ range
    refute Enum.find(printed, &String.starts_with?(&1, "6.3.3.")) =~ range
  end

  test "C5 a fact the source holds no value for prints blank and not a word" do
    layout = layout()

    # the data carries no length of the term and no renewal range
    printed = texts(layout, @facts, "ru")

    clause_61 = Enum.find(printed, &String.starts_with?(&1, "6.1."))
    assert clause_61 =~ "заключается сроком на  год"
    refute clause_61 =~ "term_length"

    clause_631 = Enum.find(printed, &String.starts_with?(&1, "6.3.1."))
    assert clause_631 =~ "на срок с ."
    refute clause_631 =~ "renewal_range"

    # a data map that carries no value at all prints the blanks and no name
    printed = texts(layout, %{}, "ru")

    for text <- printed do
      refute text =~ "{{"
    end

    clause_51 = Enum.find(printed, &String.starts_with?(&1, "5.1."))
    assert clause_51 =~ "составляет  () тенге"
  end

  test "C6 the clauses that depend on the contract are left out of the print of the other kind" do
    layout = layout()

    labels =
      layout["blocks"]
      |> Enum.filter(&(&1["type"] == "text"))
      |> Map.new(&{&1["label"], &1["hide_if"]})

    # the clauses that state a TERM: printed only for a fixed-term row
    for clause <- ~w(clause_6_1 clause_6_2 clause_6_3 clause_6_3_1 clause_6_3_2 clause_6_3_3
                     clause_6_5_2) do
      assert labels["hr_contract.#{clause}"] == "hide_term_clauses", clause
    end

    # the clauses that state a PROBATION: printed only for a row that carries a probation
    for clause <- ~w(clause_1_5 clause_6_9_5) do
      assert labels["hr_contract.#{clause}"] == "hide_probation_clauses", clause
    end

    # every other clause of the file prints always: the clauses that depend on the contract are
    # EXACTLY the nine above, so a clause that is given a condition by mistake is caught here
    conditional =
      for {label, hide} <- labels, hide != nil, do: {label, hide}

    assert Enum.sort(conditional) ==
             Enum.sort(
               Enum.map(
                 ~w(clause_6_1 clause_6_2 clause_6_3 clause_6_3_1 clause_6_3_2 clause_6_3_3
                    clause_6_5_2),
                 &{"hr_contract.#{&1}", "hide_term_clauses"}
               ) ++
                 Enum.map(
                   ~w(clause_1_5 clause_6_9_5),
                   &{"hr_contract.#{&1}", "hide_probation_clauses"}
                 )
             )

    # the print of a contract that carries the facts keeps them
    printed = texts(layout, Map.put(@facts, "hide_term_clauses", true), "ru")
    refute Enum.any?(printed, &String.starts_with?(&1, "6.1."))

    printed = texts(layout, Map.put(@facts, "hide_probation_clauses", true), "ru")
    refute Enum.any?(printed, &String.starts_with?(&1, "1.5."))
  end

  test "C8 the amendments rule stays in an open-ended print and clause 1.1 starts with its number" do
    layout = layout()

    for lang <- ~w(ru kk) do
      printed = texts(layout, Map.put(@facts, "hide_term_clauses", true), lang)
      refute Enum.any?(printed, &String.starts_with?(&1, "6.3.3.")), lang

      amendments = FormPrint.catalog_text(FormPrint.catalog(), "hr_contract.amendments", lang)
      assert amendments in printed, lang

      assert Enum.any?(printed, &String.starts_with?(&1, "1.1.")), lang

      lead = FormPrint.catalog_text(FormPrint.catalog(), "hr_contract.lead_1_1", lang)
      assert lead in printed, lang
      refute Enum.any?(printed, &(&1 =~ ~r/\S 1\.1\. /)), lang
    end
  end

  test "C7 the company's own copy of the form states the same facts and leaves the hidden clauses out" do
    # The company's own copy of the form (0089 S3): the starter of the form, filled with the
    # facts of ONE contract. The wording of a clause names the facts of that contract, so the
    # copy states them in the same places as the platform's print, and a clause the contract
    # does not carry is left out of it (REQ-960 slice 1).
    assert {:ok, starter} = FormTemplate.starter("hr_contract")

    data =
      @facts
      |> Map.put("hide_term_clauses", true)
      |> Map.put("hide_probation_clauses", true)

    assert {:ok, bytes} = FormTemplate.fill("hr_contract", starter, data, "ru")
    text = docx_text(bytes)

    # the value of a fact is in the place the wording of the file names it
    assert text =~ "на должность Storekeeper."
    assert text =~ "Место работы: Astana"

    # the name of a placeholder is never printed
    refute text =~ "{{"

    # the clauses the contract does not carry are left out of the copy
    refute text =~ "сроком на"
    refute text =~ "испытательным сроком"
  end
end
