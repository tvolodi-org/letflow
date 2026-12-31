defmodule Letflow.Documents.FormPrintHrContractTest do
  @moduledoc """
  T-5358: the standard labour contract is the shipped Word file
  `priv/print_templates/hr_contract.docx` (two columns, Kazakh | Russian), filled by the same
  engine as a company's own template. No JSON layout and no drawing code of it remain.

  Pure (no database). Every value here is invented. IDs S1..S8.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.{FormPrint, FormTemplate, ShippedTemplate}
  alias Letflow.Documents.FormTemplate.{Keys, Sample}
  alias Letflow.Modules.Hr.{CardPrint, ContractClauses}

  @form "hr_contract"
  @clean [scanner: ShippedTemplate]

  # The values of one contract, all invented.
  @facts %{
    "org_name" => "Invented Company",
    "org_bin" => "000000000000",
    "number" => "T-1",
    "contract_date" => "1 March 2026",
    "place" => "Invented City",
    "position" => "Storekeeper",
    "unit" => "Warehouse",
    "employee" => "Invented Person",
    "iin" => "000000000000",
    "start_date" => "15 March 2026",
    "end_date" => "14 March 2027",
    "salary" => "150000",
    "salary_words" => "one hundred and fifty thousand",
    "probation_months" => "3",
    "probation_months_words" => "three",
    "term_length" => "one year",
    "renewal_range" => "range one",
    "prolongation_range" => "range two",
    "work_place" => "Invented City",
    "annual_leave_days" => 28
  }

  defp bytes, do: elem(ShippedTemplate.bytes(@form), 1)

  # Every name the file takes has a value: what the print builder of the contract offers, filled
  # with invented text.
  defp data(shape) do
    {:ok, keys} = Keys.for_form(@form)

    base =
      keys.data
      |> Enum.reject(&String.starts_with?(&1, "sig."))
      |> Map.new(&{&1, "value of " <> &1})
      |> Map.merge(@facts)
      |> Map.merge(%{
        "employee" => "Invented Person",
        "employer" => "Invented Signer",
        "employer_position" => "Director"
      })

    localized =
      Map.new(["ru", "kk"], fn code ->
        # the city of the contract in the language of the column (T-5528): the plain name keeps
        # the single value, the per-language names carry the value of their language
        {code,
         code
         |> ContractClauses.sentences(base, shape)
         |> Map.put("place", "Invented City " <> code)}
      end)

    base
    |> Map.merge(Map.take(localized["ru"], ["notice_clause_number"]))
    |> Map.put("localized", localized)
  end

  defp fill(data, lang \\ "ru") do
    assert {:ok, bin} = FormTemplate.fill(@form, bytes(), data, lang, @clean)
    bin
  end

  defp part(bin, name) do
    {:ok, files} = :zip.unzip(bin, [:memory])

    case List.keyfind(files, String.to_charlist(name), 0) do
      {_, xml} -> xml
      nil -> nil
    end
  end

  defp text_of(xml) do
    ~r/<w:t(?: [^>]*)?>([^<]*)<\/w:t>/
    |> Regex.scan(xml, capture: :all_but_first)
    |> Enum.map_join(&hd/1)
  end

  defp paragraphs(xml) do
    ~r/<w:p(?: [^>]*)?\/>|<w:p(?: [^>]*)?>.*?<\/w:p>/s |> Regex.scan(xml) |> Enum.map(&hd/1)
  end

  # The automatic number Word draws in front of each paragraph of the list `num_id`:
  # `[{"5.1", text}]`, in document order.
  defp numbered(xml, num_id) do
    {rows, _} =
      xml
      |> paragraphs()
      |> Enum.flat_map_reduce([0, 0, 0], fn p, counters ->
        case Regex.run(~r/<w:ilvl w:val="(\d)"\/>\s*<w:numId w:val="#{num_id}"\/>/, p) do
          [_, level] ->
            level = String.to_integer(level)

            counters =
              counters
              |> Enum.with_index()
              |> Enum.map(fn
                {n, i} when i < level -> n
                {n, ^level} -> n + 1
                _ -> 0
              end)

            number = counters |> Enum.take(level + 1) |> Enum.join(".")
            {[{number, text_of(p)}], counters}

          nil ->
            {[], counters}
        end
      end)

    rows
  end

  # The two columns: {list id, words of the salary clause, words of the agreement notice clause,
  # words that carry the reference to the salary clause, words that carry the notice reference}.
  @columns %{
    "kk" => %{
      list: 4,
      salary: "еңбекақысы гросс",
      notice: "келісімі бойынша бұзуға ниет білдірген",
      refers_salary: ~r/Шарттың (\d[\d.]*?)\. ?т\. көрсетілген/u,
      refers_notice: ~r/осы Шарттың (\d[\d.]*?)\. ?тармағының талаптарын сақтамастан/u
    },
    "ru" => %{
      list: 5,
      salary: "заработная плата Работника составляет",
      notice: "изъявившая желание расторгнуть Договор по соглашению сторон",
      refers_salary: ~r/указанной в п\. (\d[\d.]*?)\. ?Договора/u,
      refers_notice: ~r/пункт\p{L}* (\d+\.\d+\.\d+)/u
    }
  }

  defp number_of(rows, words) do
    assert [number] = for({n, t} <- rows, t =~ words, do: n)
    number
  end

  test "S1 the file is the standard form: every name is known, in both languages" do
    assert ShippedTemplate.form?(@form)
    assert @form in FormPrint.forms()
    assert FormPrint.layout(@form) == :error
    assert {:ok, result} = FormTemplate.check(@form, bytes(), @clean)
    assert result.summary.warnings == []
    assert {:ok, starter} = FormTemplate.starter(@form)
    assert starter == bytes()
  end

  test "S2 filled with invented data no placeholder is left, and both columns stay" do
    for lang <- ["ru", "kk"] do
      bin = fill(data(%{fixed_term?: true, probation?: true}), lang)

      {:ok, files} = :zip.unzip(bin, [:memory])

      for {name, xml} <- files, List.to_string(name) =~ ~r/\.xml$/ do
        refute xml =~ "{{", "placeholder left in #{name} (#{lang})"
      end

      xml = part(bin, "word/document.xml")
      assert text_of(xml) =~ "ПРЕДМЕТ ДОГОВОРА"
      assert text_of(xml) =~ "ШАРТ МӘНІ"
      assert text_of(xml) =~ "Invented Person"
      assert text_of(xml) =~ "Invented Signer"

      assert Regex.scan(~r/<w:gridCol /, xml) ==
               Regex.scan(~r/<w:gridCol /, part(bytes(), "word/document.xml"))
    end

    assert {:ok, sample} = Sample.data(@form)
    refute part(fill(sample), "word/document.xml") =~ "{{"
  end

  test "S3 the sections are numbered 1 to 11 in both columns by two list definitions" do
    xml = part(bytes(), "word/document.xml")
    numbering = part(bytes(), "word/numbering.xml")

    ids =
      for %{list: list} <- Map.values(@columns) do
        heads = for {n, _} <- numbered(xml, list), not String.contains?(n, "."), do: n
        assert heads == Enum.map(1..11, &Integer.to_string/1)

        [_, abstract] =
          Regex.run(
            ~r/<w:num w:numId="#{list}"[^>]*><w:abstractNumId w:val="(\d+)"/,
            numbering
          )

        [_, nsid] =
          Regex.run(
            ~r/<w:abstractNum w:abstractNumId="#{abstract}"[^>]*><w:nsid w:val="(\w+)"/,
            numbering
          )

        nsid
      end

    assert length(Enum.uniq(ids)) == 2
  end

  # T-5471: the converter (LibreOffice) drew the Kazakh headings 1, 3, 5 ... 19, 20. A row that
  # starts after a spacer grid column (`w:gridBefore`) gets an empty cell there, which takes the
  # numbering of the cell beside it and counts once more. The list itself (S3) was always right.
  test "S9 no row of the file starts or ends beside an empty grid column" do
    xml = part(bytes(), "word/document.xml")

    refute xml =~ "gridBefore"
    refute xml =~ "gridAfter"
  end

  test "S10 the last heading stays with its table: a header row, kept with the next one" do
    xml = part(bytes(), "word/document.xml")
    table = Enum.find(tables(xml), &(text_of(&1) =~ "РЕКВИЗИТЫ"))
    [heading, parties] = rows(table)

    assert heading =~ "<w:tblHeader/>"
    assert Enum.all?(paragraphs(heading), &(&1 =~ "<w:keepNext/>"))
    assert text_of(parties) =~ "Работодатель"
    assert parties =~ "<w:cantSplit/>"
  end

  test "S11 each column's signature lines print the name of its language, else the name held" do
    held = data(%{fixed_term?: true, probation?: true})
    ru = Map.merge(held, %{"employee" => "Ru Person", "employer" => "Ru Signer"})
    kk = Map.merge(held, %{"employee" => "Kk Person", "employer" => "Kk Signer"})
    own = %{"ru" => ru, "kk" => kk}

    assert {:ok, bin} =
             FormTemplate.fill(@form, bytes(), ru, "ru", @clean ++ [localize: &own[&1]])

    assert signature_names(bin) == %{
             kk: ["Kk Signer", "Kk Person"],
             ru: ["Ru Signer", "Ru Person"]
           }

    for lang <- ["ru", "kk"] do
      assert signature_names(fill(ru, lang)) == %{
               kk: ["Ru Signer", "Ru Person"],
               ru: ["Ru Signer", "Ru Person"]
             },
             lang
    end
  end

  # T-5476: the header of the contract. The place and the date stood on one line, separated by
  # about 45 typed spaces, so a date in words fell apart under the place name (the proof of the
  # fault: state/tasks/T-5471/proof/hr_contract-01.png). They stand in their own cells of a
  # second row of the title table now, in both language columns.
  test "S12 the header: the place and the date stand in their own cells of a second row" do
    xml = part(bytes(), "word/document.xml")
    table = Enum.find(tables(xml), &(text_of(&1) =~ "ЕҢБЕК ШАРТЫ"))

    assert [titles, header] = rows(table)

    # Row 1: the two titles, as before.
    assert [kk_title, ru_title] = cells(titles)
    assert text_of(kk_title) =~ "ЕҢБЕК ШАРТЫ"
    assert text_of(ru_title) =~ "ТРУДОВОЙ ДОГОВОР"

    # Row 2: in each language column two cells, the place and then the date.
    assert [kk_place, kk_date, ru_place, ru_date] = cells(header)
    assert text_of(kk_place) == "{{place.kk}}"
    assert text_of(kk_date) == "{{contract_date.kk}}"
    assert text_of(ru_place) == "{{place.ru}}"
    assert text_of(ru_date) == "{{contract_date.ru}}"

    # The place is on the left of its cell, the date on the right of its own.
    for {place, date} <- [{kk_place, kk_date}, {ru_place, ru_date}] do
      assert place =~ ~s(<w:jc w:val="left"/>)
      assert date =~ ~s(<w:jc w:val="right"/>)
    end

    # No line between the title and this row and none between the place and the date: the table
    # draws no inner line, and the only cell border is the line between the two languages.
    refute table =~ "<w:insideH"
    refute table =~ "<w:insideV"
    assert language_line(kk_title)
    assert language_line(kk_date)
    refute kk_place =~ "<w:tcBorders"
    refute ru_place =~ "<w:tcBorders"
    refute ru_date =~ "<w:tcBorders"
    refute ru_title =~ "<w:tcBorders"

    # No typed spaces stand between the place and the date.
    for cell <- cells(table) do
      refute text_of(cell) =~ ~r/ {3}/, "typed spaces in the header: #{text_of(cell)}"
    end
  end

  test "S13 the filled contract prints the place and the date in their own cells" do
    bin = fill(data(%{fixed_term?: true, probation?: true}), "kk")
    table = Enum.find(tables(part(bin, "word/document.xml")), &(text_of(&1) =~ "ЕҢБЕК ШАРТЫ"))

    assert [_titles, header] = rows(table)
    assert [kk_place, kk_date, ru_place, ru_date] = cells(header)

    assert text_of(kk_place) == "Invented City kk"
    assert text_of(kk_date) == "1 March 2026"
    assert text_of(ru_place) == "Invented City ru"
    assert text_of(ru_date) == "1 March 2026"
  end

  # T-5528: the two names of the city (`place.kk` and `place.ru`) are known to the check of a
  # template, so the file of the platform carries them without a warning.
  test "S14 the two names of the city are known to the check" do
    {:ok, keys} = Keys.for_form(@form)
    known = Keys.known(keys)

    assert MapSet.member?(known, "place")
    assert MapSet.member?(known, "place.kk")
    assert MapSet.member?(known, "place.ru")

    assert {:ok, result} = FormTemplate.check(@form, bytes(), @clean)
    assert result.summary.warnings == []
  end

  # T-5528: the five misspelled Kazakh words of the file are corrected, and the two places the
  # design names as "a person must decide" keep their wording.
  test "S15 the five misspelled Kazakh words are corrected" do
    text = text_of(part(bytes(), "word/document.xml"))

    # the corrected words stand in the file
    for word <- [
          "Еңбекақы айына екі рет төленеді",
          "еңбек қауіпсіздігі мен еңбек қорғау бойынша ішкі бақылау жүргізу",
          "Жұмыскердің дербес деректерін жинау",
          "мезеттен бастап 5 (бес) жұмыс күні ішінде"
        ] do
      assert text =~ word, "the corrected word is not in the file: #{word}"
    end

    # and the misspellings are gone
    for word <- [
          "Ебекақы",
          "еқі рет",
          "ебек қауіпсіздігі",
          "Жұмыскедің",
          "мезттен"
        ] do
      refute text =~ word, "the misspelling is still in the file: #{word}"
    end

    # the two places a person must decide keep their wording (the design of 31 Dec 2026):
    # the first paragraph of the file, and clause 10.4, which names an English text the file
    # does not have.
    assert text =~ "Қазақстан Республикасында арқылы әрекет ететін"

    xml = part(bytes(), "word/document.xml")

    assert {"10.4", kk} = Enum.find(numbered(xml, "4"), &(elem(&1, 0) == "10.4"))
    assert kk =~ "ағылшын"

    assert {"10.4", ru} = Enum.find(numbered(xml, "5"), &(elem(&1, 0) == "10.4"))
    assert ru =~ "английским"
  end

  # T-5528 (page 1): the number brings its own "№", so no "N" stands before it; empty company
  # details print the line to fill in, not ", , ,".
  test "S16 the titles carry no N, and empty company details print a line to fill in" do
    titles =
      for p <-
            paragraphs(
              part(
                fill(Map.put(data(%{fixed_term?: true, probation?: true}), "number", "№ 01")),
                "word/document.xml"
              )
            ),
          text = String.trim(text_of(p)),
          text =~ ~r/ЕҢБЕК ШАРТЫ$|^ТРУДОВОЙ ДОГОВОР/u and text =~ "01",
          do: String.replace(text, ~r/\s+/u, " ")

    assert titles == ["№ 01 ЕҢБЕК ШАРТЫ", "ТРУДОВОЙ ДОГОВОР № 01"]

    empty = ~w(company_country company_post_code company_legal_address signer_preamble)
    blank = %{fixed_term?: true, probation?: true} |> data() |> Map.drop(empty)

    blank =
      Map.update!(blank, "localized", fn localized ->
        Map.new(localized, fn {code, values} -> {code, Map.drop(values, empty)} end)
      end)

    line = "____________"

    for data <- [blank, elem(CardPrint.empty_data(@form), 2)], lang <- ["ru", "kk"] do
      text = text_of(part(fill(data, lang), "word/document.xml"))

      assert text =~ "заңды тұлғаның мекен-жайы #{line}, #{line}, #{line}, #{line} бір тараптан"
      assert text =~ "адрес юридического лица: #{line}, #{line}, #{line}, в лице #{line}, с одной"
      assert text =~ "Заңды мекен-жайы: #{line}, #{line}, #{line}"
      assert text =~ "Юридический  адрес: #{line}, #{line}, #{line}"
    end
  end

  defp tables(xml), do: ~r/<w:tbl>.*?<\/w:tbl>/s |> Regex.scan(xml) |> Enum.map(&hd/1)
  defp rows(table), do: ~r/<w:tr[ >].*?<\/w:tr>/s |> Regex.scan(table) |> Enum.map(&hd/1)
  defp cells(row), do: ~r/<w:tc>.*?<\/w:tc>/s |> Regex.scan(row) |> Enum.map(&hd/1)

  # The right border of a cell: the line between the two language columns.
  defp language_line(cell), do: cell =~ ~s(<w:tcBorders><w:right w:val="single")

  # The names on the lines `________________ /name/` of the employer and then of the employee,
  # by column (the Kazakh cell is the first of a row).
  defp signature_names(bin) do
    cells =
      for table <- tables(part(bin, "word/document.xml")),
          row <- rows(table),
          {cell, column} <-
            ~r/<w:tc>.*?<\/w:tc>/s
            |> Regex.scan(row)
            |> Enum.map(&hd/1)
            |> Enum.zip([:kk, :ru]),
          paragraph <- paragraphs(cell),
          [_, name] <- [Regex.run(~r/_{12,}\s*\/\s*([^\/]*?)\s*\//u, text_of(paragraph))],
          do: {column, name}

    Enum.group_by(cells, &elem(&1, 0), &elem(&1, 1))
  end

  test "S4 the references point to their clauses in all four cases" do
    for fixed? <- [true, false], probation? <- [true, false], {lang, column} <- @columns do
      bin = fill(data(%{fixed_term?: fixed?, probation?: probation?}), lang)
      rows = numbered(part(bin, "word/document.xml"), column.list)
      case_name = "#{lang} fixed=#{fixed?} probation=#{probation?}"

      assert Enum.all?(rows, fn {_, t} -> String.trim(t) != "" end), "empty clause: #{case_name}"

      salary = number_of(rows, column.salary)
      notice = number_of(rows, column.notice)

      assert [salary] == referenced(rows, column.refers_salary), case_name
      assert [notice] == referenced(rows, column.refers_notice), case_name
      assert notice == if(fixed?, do: "6.6.1", else: "6.4.1"), case_name
    end
  end

  defp referenced(rows, pattern) do
    rows
    |> Enum.flat_map(fn {_, t} -> Regex.scan(pattern, t, capture: :all_but_first) end)
    |> Enum.map(&hd/1)
    |> Enum.uniq()
  end

  test "S5 the layout of the page: rows that do not split, one footer, Times New Roman" do
    xml = part(bytes(), "word/document.xml")

    for words <- ["РЕКВИЗИТЫ", "Жеке бас куәлігінің №"] do
      table =
        ~r/<w:tbl>.*?<\/w:tbl>/s
        |> Regex.scan(xml)
        |> Enum.map(&hd/1)
        |> Enum.find(&(text_of(&1) =~ words))

      rows = ~r/<w:tr[ >].*?<\/w:tr>/s |> Regex.scan(table) |> Enum.map(&hd/1)
      assert Enum.all?(rows, &(&1 =~ "<w:cantSplit/>")), words
    end

    first = text_of(part(bytes(), "word/footer1.xml"))
    assert String.trim(first) != ""
    assert text_of(part(bytes(), "word/footer2.xml")) == first
    refute xml =~ "Helv"
    refute xml =~ ~s(<w:w w:val="128"/>)
  end

  test "S6 an absent sentence is left out; a write-in line, a cell and a text paragraph stay" do
    p = fn text -> "<w:p><w:r><w:t>#{text}</w:t></w:r></w:p>" end
    cell = fn inner -> "<w:tc><w:tcPr/>#{inner}</w:tc>" end

    body =
      p.("{{probation_clause}}") <>
        p.("{{material_liability.ru}}") <>
        p.("{{place}}") <>
        p.("Place: {{place}}") <>
        p.("{{number}}") <>
        "<w:tbl><w:tblPr/><w:tblGrid><w:gridCol/><w:gridCol/></w:tblGrid><w:tr>" <>
        cell.(p.("{{probation_clause}}") <> p.("{{probation_clause}}")) <>
        cell.(p.("kept")) <> "</w:tr></w:tbl>" <> p.("end")

    {:ok, files} = :zip.unzip(bytes(), [:memory])

    files =
      Enum.map(files, fn
        {~c"word/document.xml" = name, xml} ->
          {name, String.replace(xml, ~r/<w:body>.*<\/w:body>/s, "<w:body>#{body}</w:body>")}

        other ->
          other
      end)

    {:ok, {_, template}} = :zip.zip(~c"t.docx", files, [:memory])

    assert {:ok, bin} =
             FormTemplate.fill(@form, template, %{"number" => "7", "place" => ""}, "ru", @clean)

    xml = part(bin, "word/document.xml")

    assert Enum.map(paragraphs(xml), &text_of/1) ==
             ["____________", "Place: ____________", "7", "", "kept", "end"]
  end

  test "S7 the contract prints as Word only, with and without a tenant" do
    assert FormPrint.build(@form, %{}, "ru", :pdf) == {:error, :pdf_own_template}

    assert {:ok, bin} =
             FormPrint.build(@form, data(%{fixed_term?: true, probation?: true}), "kk", :docx)

    refute part(bin, "word/document.xml") =~ "{{"
    assert FormPrint.build(@form, %{}, "en", :docx) == {:error, :lang_not_supported}
  end

  test "S8 the empty print keeps the lines to write on: city and date, company and employee name" do
    assert {:ok, @form, empty} = CardPrint.empty_data(@form)

    for lang <- ["ru", "kk"] do
      assert {:ok, bin} = FormPrint.build(@form, empty, lang, :docx)

      lines =
        for p <- paragraphs(part(bin, "word/document.xml")),
            text = String.trim(text_of(p)),
            text =~ ~r/^_{12}(\s+_{12})*$/u,
            do: length(Regex.scan(~r/_{12}/, text))

      # In file order: the place and the date of each language column stand in their own cells
      # (T-5476), so each is a line of its own; then the requisites of the two columns: the
      # company (with the signer's position), and the employee.
      assert lines == [1, 1, 1, 1, 1, 2, 1, 2, 1, 1], "#{lang}: #{inspect(lines)}"
    end
  end
end
