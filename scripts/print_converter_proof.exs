# Proof of the Word-to-PDF converter (T-5384, decision 0096) on two forms, INVENTED data only:
# the labour contract (a .docx given by path) and the Ministry form Z-2 (the system's own starter).
#
#   PROOF_OUT=/abs/dir [PROOF_CONTRACT=/abs/contract.docx] [PDF_CONVERTER_URL=http://host:3000] \
#     MIX_ENV=test mix run --no-start scripts/print_converter_proof.exs
#
# It always writes the filled .docx files. With PDF_CONVERTER_URL it also converts them, writes the
# PDFs and one PNG per page (needs poppler-utils) and reports the measurements in report.txt.
alias Letflow.Documents.{FormTemplate, PdfConverter}
alias Letflow.Modules.Hr.PrintValues

{:ok, _} = Application.ensure_all_started(:inets)

out = System.fetch_env!("PROOF_OUT")
# Default: the shipped standard contract (T-5358).
contract_path = System.get_env("PROOF_CONTRACT") || "priv/print_templates/hr_contract.docx"
url = System.get_env("PDF_CONVERTER_URL")
File.mkdir_p!(out)

kazakh = String.graphemes("ӘәҒғҚқҢңӨөҰұҮүҺһІі")
# An invented line that carries every Kazakh letter, so that each one is in every document.
letters = "Ә ә Ғ ғ Қ қ Ң ң Ө ө Ұ ұ Ү ү Һ һ І і"
ids = %{"iin" => "000000000000", "org_bin" => "000000000000"}

contract_data = fn lang ->
  kk = lang == "kk"
  t = fn ru_text, kk_text -> if kk, do: kk_text, else: ru_text end

  Map.merge(ids, %{
    "number" => "T-001",
    # The header of the contract (T-5476): the place and the date stand in their own cells of a
    # second row, so the proof needs the longest usual place name and a September date, in both
    # languages. The place is one value: the header prints it in both language columns.
    "contract_date" => PrintValues.date_words("2026-09-15", lang),
    # The city of the contract in the language of the column (T-5528): the file names it per
    # language (`{{place.kk}}` and `{{place.ru}}`), so the proof carries the two cities of the
    # invented company -- the Kazakh one in the Kazakh column, the Russian one in the Russian one.
    "place" => "г. Усть-Каменогорск",
    "localized" => %{
      "kk" => %{"place" => "Үлгіқала"},
      "ru" => %{"place" => "г. Усть-Каменогорск"}
    },
    "org_name" => t.("ТОО «Пример-Образец»", "«Үлгі-Өнім» ЖШС"),
    "employee" => t.("Образцов Тест Примерович", "Үлгібаев Өтеген Әсетұлы"),
    "position" => t.("кладовщик", "қоймашы"),
    "unit" => t.("склад", "қойма"),
    "start_date" => PrintValues.date_words("2026-02-01", lang),
    "end_date" => PrintValues.date_words("2027-01-31", lang),
    "salary" => "250000",
    "salary_words" => t.("двести пятьдесят тысяч", "екі жүз елу мың"),
    "probation" => t.("3 месяца", "3 ай"),
    "annual_leave_days" => "24",
    "term_words" => t.("один год", "бір жыл"),
    "material_liability" =>
      t.("Работник несет материальную ответственность.", "Қызметкер материалдық жауапты болады."),
    "id_doc_number" => "000000000",
    "id_doc_issuer" => t.("МВД РК (пример)", "ҚР ІІМ (үлгі)"),
    "id_doc_issue_date" => PrintValues.date_words("2020-01-01", lang),
    "registration_address" =>
      t.("г. Примерск, ул. Тестовая, 1 (#{letters})", "Үлгіқала қ., Сынақ көш., 1 (#{letters})"),
    "employee_residence_address" =>
      t.("г. Примерск, ул. Тестовая, 2", "Үлгіқала қ., Ғылым көш., Һ-2"),
    "company_legal_address" =>
      t.("г. Примерск, пр. Условный, 10", "Үлгіқала қ., Шартты даңғ., 10"),
    "company_country" => t.("Казахстан", "Қазақстан"),
    "company_post_code" => "000000",
    "company_bank_name" => "Пример Банк / Үлгі Банкі",
    "company_bank_bik" => "XXXXKZKX",
    "company_bank_account" => "KZ00000000000000000000",
    "company_email" => "org@example.invalid",
    "employee_personal_email" => "person@example.invalid",
    "employee_bank_name" => "Пример Банк / Үлгі Банкі",
    "employee_bank_bik" => "XXXXKZKX",
    "employee_bank_account" => "KZ00000000000000000001",
    "renewal_start_date" => PrintValues.date_words("2027-02-01", lang),
    "renewal_end_date" => PrintValues.date_words("2028-01-31", lang),
    "renewal2_start_date" => PrintValues.date_words("2028-02-01", lang),
    "renewal2_end_date" => PrintValues.date_words("2029-01-31", lang),
    "employer" => t.("Примеров П. П.", "Мысалов М. М."),
    "employer_position" => t.("директор", "директор"),
    "employee_position" => t.("кладовщик", "қоймашы"),
    "signer_preamble" =>
      t.(
        "директора Примерова П. П., действующего на основании Устава",
        "Жарғы негізінде әрекет ететін директор Мысалов М. М."
      ),
    "work_place" => t.("г. Примерск, пр. Условный, 10", "Үлгіқала қ., Шартты даңғ., 10")
  })
end

z2_data = fn lang ->
  kk = lang == "kk"

  lines =
    for n <- 1..40 do
      %{
        "no" => "#{n}",
        "name" =>
          if(kk,
            do: "Үлгі тауар №#{n}: өңделген ағаш, ұзын білік, һәм құбыр",
            else: "Образец товара №#{n}: брус строганый"
          ),
        "nom" => "N-#{1000 + n}",
        "unit" => if(kk, do: "дана", else: "шт."),
        "qty_plan" => "#{n}.000",
        "qty_issued" => "#{n}.000",
        "price" => "100.00",
        "sum_vat" => "#{n * 112}.00",
        "vat" => "#{n * 12}.00"
      }
    end

  %{
    "org_name" => if(kk, do: "«Үлгі-Өнім» ЖШС", else: "ТОО «Пример-Образец»"),
    "org_bin" => "000000000000",
    "number" => "Z2-001",
    "date" => "2026-01-15",
    "sender" => if(kk, do: "Негізгі қойма", else: "Основной склад"),
    "receiver" => if(kk, do: "Қосалқы қойма (Әуежай көшесі)", else: "Дополнительный склад"),
    "responsible" => "Үлгібаев Ө. Ә.",
    "transport" => "-",
    "ttn" => if(kk, do: letters, else: "-"),
    "words_qty" => if(kk, do: "сегіз жүз жиырма", else: "восемьсот двадцать"),
    "words_sum" =>
      if(kk, do: "тоқсан бір мың сегіз жүз теңге", else: "девяносто одна тысяча восемьсот тенге"),
    "lines" => lines
  }
end

# The whole-sentence names of the shipped contract: a fixed term with a probation.
with_clauses = fn lang ->
  data = contract_data.(lang)
  shape = %{fixed_term?: true, probation?: true}
  Map.merge(data, Letflow.Modules.Hr.ContractClauses.sentences(lang, data, shape))
end

# The contract file as handed over holds `customXml` parts (Word's document properties), which the
# upload check refuses as a forbidden part. The proof removes exactly those parts, their
# relationship and content types, and changes no other byte of any part.
strip_custom_xml = fn bytes ->
  {:ok, entries} = :zip.unzip(bytes, [:memory])

  kept =
    for {name, body} <- entries,
        n = to_string(name),
        not String.starts_with?(n, "customXml"),
        not String.ends_with?(n, "/") do
      body =
        case n do
          "word/_rels/document.xml.rels" ->
            String.replace(body, ~r/<Relationship [^>]*customXml[^>]*\/>/, "")

          "[Content_Types].xml" ->
            String.replace(body, ~r/<Override [^>]*customXml[^>]*\/>/, "")

          _ ->
            body
        end

      {name, body}
    end

  {:ok, {_, zip}} = :zip.create(~c"contract.docx", kept, [:memory])
  zip
end

contract = strip_custom_xml.(File.read!(contract_path))
{:ok, z2} = FormTemplate.starter("z2")

jobs = [
  {"hr_contract", "hr_contract", contract, "ru", with_clauses},
  {"z2-ru", "z2", z2, "ru", z2_data},
  {"z2-kk", "z2", z2, "kk", z2_data}
]

report =
  for {name, form, template, lang, data} <- jobs do
    opts = [localize: data]
    {:ok, docx} = FormTemplate.fill(form, template, data.(lang), lang, opts)
    File.write!(Path.join(out, "#{name}.docx"), docx)
    {:ok, entries} = :zip.unzip(docx, [:memory])
    xml = :proplists.get_value(~c"word/document.xml", entries)
    left = Regex.scan(~r/\{\{[a-z0-9_.]+\}\}/, xml) |> Enum.map(&hd/1) |> Enum.uniq()
    text = xml |> String.replace(~r/<[^>]*>/, "")
    used = Enum.filter(kazakh, &String.contains?(text, &1))

    base = [
      "== #{name} (#{lang})",
      "docx: #{byte_size(docx)} bytes; unfilled names: #{inspect(left)}",
      "Kazakh letters in the filled docx text: #{length(used)}/#{length(kazakh)}"
    ]

    pdf_lines =
      cond do
        url in [nil, ""] ->
          ["PDF: NOT CONVERTED (no PDF_CONVERTER_URL); the real conversion is open"]

        true ->
          config = [enabled: true, url: url]

          case PdfConverter.convert_filled(form, template, data.(lang), lang,
                 fill: opts,
                 config: config,
                 tenant: "proof"
               ) do
            {:ok, %{pdf: pdf}} ->
              path = Path.join(out, "#{name}.pdf")
              File.write!(path, pdf)
              {info, 0} = System.cmd("pdfinfo", [path])
              [_, pages] = Regex.run(~r/Pages:\s+(\d+)/, info)
              {_, 0} = System.cmd("pdftoppm", ["-png", "-r", "80", path, Path.join(out, name)])
              {extracted, 0} = System.cmd("pdftotext", ["-layout", path, "-"])
              {fonts, 0} = System.cmd("pdffonts", [path])
              missing = Enum.reject(used, &String.contains?(extracted, &1))

              starts =
                extracted
                |> String.split("\f")
                |> Enum.with_index(1)
                |> Enum.take(String.to_integer(pages))
                |> Enum.map(fn {page, i} ->
                  first =
                    page
                    |> String.split("\n")
                    |> Enum.map(&String.trim/1)
                    |> Enum.find(&(&1 != ""))

                  "  page #{i} starts: #{String.slice(first || "", 0, 90)}"
                end)

              [
                "PDF pages: #{pages}",
                "Kazakh letters absent from the text extracted from the PDF: #{inspect(missing)}",
                "(extraction shows the character mapping, not that the glyph is drawn: look at the PNGs)",
                "fonts in the PDF:\n#{String.trim_trailing(fonts)}"
              ] ++ starts

            {:error, reason} ->
              ["PDF: conversion FAILED: #{inspect(reason)}"]
          end
      end

    Enum.join(base ++ pdf_lines, "\n")
  end

# What Word itself recorded in the file when it last saved it (the unfilled template): the only
# reference for page breaks without Word.
{:ok, src} = :zip.unzip(File.read!(contract_path), [:memory])
app = :proplists.get_value(~c"docProps/app.xml", src, "")
doc = :proplists.get_value(~c"word/document.xml", src)

word_pages =
  case Regex.run(~r/<Pages>(\d+)<\/Pages>/, app),
    do: (
      [_, p] -> p
      _ -> "?"
    )

marks = length(String.split(doc, "<w:lastRenderedPageBreak/>")) - 1

word_note = """
== Word's own layout of the contract file (unfilled, as Word last saved it)
Pages recorded by Word: #{word_pages}; lastRenderedPageBreak marks: #{marks}
NOT measured: the position of each page break against Word. There is no Word here, the filled text is
not the text Word laid out, and the recorded marks belong to the unfilled file.
"""

header =
  if url in [nil, ""],
    do: "THE REAL CONVERSION DID NOT RUN: filled .docx files only, no PDF and no page images.",
    else: "Converter used: #{url}"

File.write!(Path.join(out, "report.txt"), Enum.join([header] ++ report ++ [word_note], "\n\n"))
IO.puts(File.read!(Path.join(out, "report.txt")))
