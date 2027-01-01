defmodule Letflow.Documents.FormPrint do
  @moduledoc """
  T-1416 (phase E, E5b): the print engine for official forms, ru and kk, `.docx` and `.pdf`.

  A form is DATA: a layout file under `priv/print_forms/<form>.json` (closed schema "form layout
  v1": block types `text`, `title`, `field`, `table`, `grid`, `signature`, `proxy`,
  `boxed_pairs`, `annex_line`, `signature_table`, `page_break`) and the message
  catalog `priv/print_forms/messages.json` (`key -> {ru, kk, kk_status}`). The layout holds no
  wording, only catalog keys; it reproduces the arrangement of an official form as our own data,
  the MinFin files themselves are never copied. Both files are read at compile time
  (`@external_resource`), so a release has no runtime path dependency.

  `build/5` fills the layout from a data map (string keys, supplied by a pure form mapper such as
  `Letflow.Modules.Stock.FormZ2`) and renders it:

      layout + catalog + data  ->  resolve/4 (one document model)  ->  Pdf.render/1 | Docx.render/1

  Rules, both formats:

    * A form prints in the languages its OWN catalog texts exist in (`languages/3`): the state
      forms (З-1..З-7, Инв-8/10/18, ДА-1..4) carry the legal wording, which exists in `ru`
      and `kk` only, and keep exactly that; a working form carries the application's own
      neutral labels and may carry `en` as well. A language the form has no text for is
      refused (`{:error, :lang_not_supported}`), never printed half. A text the catalog
      holds in no language prints blank; the lookup never raises.
    * A label comes from the catalog only, never from data; data never reaches a label.
    * A catalog text of a TEXT block may carry the PLACEHOLDER of a fact inside it
      (`{{position}}`, REQ-960 slice 1: the wording of a clause names the facts of the one
      contract it is printed for). The print puts the value of the fact in the place the
      wording names it; a name the data map does not carry prints blank, and the name of a
      placeholder is never printed.
    * A block with `hide_if` is left out when the data holds `true` under that key: a clause
      that states a fact of ONE contract of the form (a term, a probation) is printed only for
      a contract that carries that fact.
    * An empty or missing field value prints as a blank line for the signer; signature parts and
      table cells that Letflow does not hold stay blank. Nothing is invented. The only computed
      value is the sum of the columns the layout names (`totals.sum`), as a `Decimal` of the
      stored texts; one invalid text makes the total blank.
    * A kk label whose catalog status is `machine_draft` adds the catalog's `draft_notice` as the
      last line of a kk output; official texts (all of Z-2) carry no notice.
    * Every data text is cleaned once (`clean/1`): characters illegal in XML 1.0 are dropped,
      line breaks become spaces, length is capped at #{500} characters, so a hostile value gives
      escaped text, not a crash (INV-8).

  A column may carry `"no"`, its official column number, when the table does not start at 1 (the
  back side of Inv-18 is columns 15 to 26); default is the position.

  A column may set `groups` to one or two catalog keys (ancestor first), instead of the legacy
  `group` key. Both formats merge adjacent matching ancestors, and vertically merge leaf cells
  over unused header levels. Inv-18 uses three header levels, including Пересортица on the back;
  its 14-column front stays in one table in both formats. Legacy wide tables still use PDF
  chunks (see `Pdf`). A signature reads its position from `<key>_position`; totals may set
  `skip_blank` so missing cells add nothing, and `sum_or_mark` (columns summed over their
  non-blank cells, `x` when there is none). `page_break` starts the reverse side in both formats.

  Title blocks: `boxed_pairs` has 2–8 label/value cells in a bordered table; `annex_line` is
  right-aligned. `signature_table` prints a ruled signing line above each caption and the optional
  stamp after the table. Inv-10 and Inv-18 use the boxed organisation/BIN and number/date pairs.

  Page (T-1971): an optional layout key `"page"` (`orientation`, `margins_mm` as top/right/bottom/left,
  `font_pt`, `table_font_pt`; default A4 portrait with the template margins, see `page/1`) is honoured
  by the `.docx` in full and by the PDF for orientation and, as one margin, the widest of the four;
  the PDF font is bundled DejaVu Sans (body 10 pt, merged tables at `table_font_pt`; no serif
  face is shipped).  A table column may omit `"label"` (a blank header cell, as in the template's precious-materials table) and may carry `"width"` (a relative weight, taken from the
  reference template's column grid; used by `.docx` and PDF only when every column of the table has
  one) and `"decimals"`; quantities lose the stored trailing
  zeros (`number/2`), so no output holds nine decimals.

  The PDF side uses `Letflow.Documents.PrintLayout`: `groups` headers become validated merged
  rectangles (up to 15 columns and four header rows including official numbers); legacy `group`
  headers remain flattened. The `.docx` uses `w:gridSpan` / `w:vMerge`. No dependency is added:
  the `.docx` is a zip of XML written with OTP `:zip`.

  Company templates (0089 S3, T-1985): `build/5` with `tenant: prefix` prints a `.docx` from the
  company's active template (language row before `default`), filled by `FormTemplate.fill/5`; a
  template that fails the check falls back to the standard layout (REQ-943), and `build_marked/5`
  says so in its marks. A template that cannot be checked (scan unavailable) is an error.

  PDF of a form printed from a Word template (T-5472: a shipped Word template, or a usable company
  copy): with the converter off it is refused (`:pdf_own_template`); with it on, the PDF is made by
  `Letflow.Documents.PdfConverter.convert_filled/5` from the very template and data the Word print
  fills, for the tenant of `:tenant`. A failed conversion is one of `t:pdf_failure/0`. Every other
  PDF is the platform layout.
  """

  alias Letflow.Documents.FormPrint.{Docx, Pdf}
  alias Letflow.Documents.OfficialFormTemplates
  alias Letflow.Documents.PdfConverter
  alias Letflow.Documents.ShippedTemplate

  @max_text 500
  # The product's three languages. A FORM supports the ones its own catalog texts exist in
  # (`languages/3`); this list is the universe the engine knows, not the answer for a form.
  @langs ["ru", "kk", "en"]
  @block_keys %{
    "text" => ["type", "label", "hide_if"],
    "title" => ["type", "label"],
    "field" => ["type", "label", "key", "hide_if"],
    "table" => ["type", "rows", "totals", "columns", "hide_if"],
    "signature" => ["type", "label", "key", "parts", "stamp"],
    "signature_table" => ["type", "label", "key", "parts", "stamp"],
    "boxed_pairs" => ["type", "cells"],
    "annex_line" => ["type", "label"],
    "page_break" => ["type"],
    "proxy" => ["type", "label"],
    "grid" => ["type", "grid_rows", "grid_columns", "grid_days", "grid_totals"]
  }
  @parts ["position", "signature", "name"]
  @layout_keys ["form_layout_version", "form", "annex", "page", "blocks", "template_only"]
  @page_keys ["orientation", "margins_mm", "font_pt", "table_font_pt"]
  # The page a layout without a "page" key gets: the Ministry templates are A4 portrait.
  @default_page %{
    orientation: "portrait",
    margins_mm: [20, 15, 20, 22.5],
    font_pt: 12,
    table_font_pt: 10
  }
  @max_columns 15

  @catalog_path Path.join([__DIR__, "..", "..", "..", "priv", "print_forms", "messages.json"])
                |> Path.expand()
  @external_resource @catalog_path
  @catalog @catalog_path |> File.read!() |> Jason.decode!()

  @form_files Path.wildcard(Path.join(Path.dirname(@catalog_path), "*.json"))
              |> Enum.reject(&(Path.basename(&1) == "messages.json"))
  for f <- @form_files, do: @external_resource(f)

  @forms Map.new(@form_files, fn f ->
           {Path.basename(f, ".json"), f |> File.read!() |> Jason.decode!()}
         end)

  @type lang :: :ru | :kk | :en
  @type format :: :pdf | :docx

  @doc "The message catalog: `key => %{\"ru\", \"kk\", \"kk_status\"}` (an `en` text is optional)."
  @spec catalog() :: map()
  def catalog, do: @catalog

  @doc "The shipped form ids."
  @spec forms() :: [String.t()]
  def forms, do: Enum.sort(Map.keys(@forms) ++ ShippedTemplate.forms())

  @doc "The decoded layout of a shipped form, or `:error` (a shipped Word template has none)."
  @spec layout(String.t()) :: {:ok, map()} | :error
  def layout(form) when is_binary(form), do: Map.fetch(@forms, form)
  def layout(_), do: :error

  @doc """
  The languages a form can be printed in: the languages its own catalog texts exist in.

  A form's texts are the labels its layout prints (the blocks, the columns, the groups, the
  totals, the signature captions and stamps) and the footer words of the platform. A language
  is in the set when EVERY one of those texts has a non-empty text in it, so the state forms
  (their legal wording exists in Russian and Kazakh only) answer `["ru", "kk"]`, and a working
  form whose catalog carries `en` texts answers `["ru", "kk", "en"]`.

  The GRID block names its columns in the data, so its captions are read per print; they are the
  module's own labels and belong to the set of the form too. A caption the catalog holds in no
  language prints blank, as it always did.
  """
  @spec languages(map(), map(), map()) :: [String.t()]
  def languages(layout, catalog, data) do
    keys = catalog_keys(layout, catalog, data)

    Enum.filter(@langs, fn lang ->
      Enum.all?(keys, &(catalog_text(catalog, &1, lang) != "")) and
        (not draft?(layout, catalog, lang) or catalog_text(catalog, "draft_notice", lang) != "")
    end)
  end

  @doc """
  The text of a catalog key in one language; an empty text when the catalog holds none for it
  (never a raise: a form is printed by data a tenant controls, and a missing translation must
  not crash the print).
  """
  @spec catalog_text(map(), String.t(), String.t()) :: String.t()
  def catalog_text(catalog, key, lang)
      when is_map(catalog) and is_binary(key) and is_binary(lang) do
    case Map.get(catalog, key) do
      %{^lang => text} when is_binary(text) -> text
      _ -> ""
    end
  end

  def catalog_text(_catalog, _key, _lang), do: ""

  @doc """
  Validates a decoded layout against the closed schema and a catalog: version, known block types,
  only allowed keys per type, at most #{@max_columns} columns, every label present in the catalog for
  `ru` and `kk`. `{:error, reason}` carries an atom and a path, never a data value.
  """
  @spec validate_layout(term(), map()) :: :ok | {:error, {atom(), term()}}
  def validate_layout(%{} = layout, catalog) do
    with :ok <- known_keys(layout, @layout_keys, []),
         :ok <- check(layout["form_layout_version"] == 1, :bad_version, []),
         :ok <- check(is_binary(layout["form"]), :bad_form, []),
         :ok <- check(is_list(layout["blocks"]) and layout["blocks"] != [], :bad_blocks, []),
         :ok <- page_rules(layout["page"]),
         :ok <- blocks_rules(layout["blocks"], catalog, "blocks"),
         :ok <- check(is_list(Map.get(layout, "template_only", [])), :bad_blocks, []) do
      blocks_rules(Map.get(layout, "template_only", []), catalog, "template_only")
    end
  end

  def validate_layout(_, _), do: {:error, {:bad_layout, []}}

  defp blocks_rules(blocks, catalog, root) do
    blocks
    |> Enum.with_index()
    |> Enum.reduce_while(:ok, fn {b, i}, :ok ->
      case block(b, catalog, [root, i]) do
        :ok -> {:cont, :ok}
        err -> {:halt, err}
      end
    end)
  end

  @doc """
  Every block of a layout: the printed ones (`blocks`) and then the `template_only` ones, which the
  standard print leaves out and a company's own template may still use (their names stay published,
  T-5536). The printed blocks come first, so their positions are those of `blocks`.
  """
  @spec all_blocks(map()) :: [map()]
  def all_blocks(layout), do: layout["blocks"] ++ Map.get(layout, "template_only", [])

  defp page_rules(nil), do: :ok

  defp page_rules(%{} = p) do
    num? = fn v, lo, hi -> is_number(v) and v >= lo and v <= hi end

    with :ok <- known_keys(p, @page_keys, ["page"]),
         :ok <-
           check(p["orientation"] in [nil, "portrait", "landscape"], :bad_orientation, ["page"]),
         :ok <-
           check(
             is_nil(p["margins_mm"]) or
               (is_list(p["margins_mm"]) and length(p["margins_mm"]) == 4 and
                  Enum.all?(p["margins_mm"], &num?.(&1, 0, 50))),
             :bad_margins,
             ["page"]
           ),
         :ok <- check(is_nil(p["font_pt"]) or num?.(p["font_pt"], 6, 24), :bad_font_pt, ["page"]) do
      check(is_nil(p["table_font_pt"]) or num?.(p["table_font_pt"], 5, 24), :bad_font_pt, ["page"])
    end
  end

  defp page_rules(_), do: {:error, {:bad_page, ["page"]}}

  @doc """
  The page of a layout: `%{orientation, margins_mm: [top, right, bottom, left], font_pt,
  table_font_pt}`, missing keys filled from the default (A4 portrait, the template margins).
  """
  @spec page(map()) :: map()
  def page(layout) do
    given = layout["page"] || %{}

    Map.new(@default_page, fn {k, default} -> {k, Map.get(given, Atom.to_string(k), default)} end)
  end

  defp block(%{"type" => type} = b, catalog, path) when is_map_key(@block_keys, type) do
    with :ok <- known_keys(b, Map.fetch!(@block_keys, type), path),
         :ok <- labels(b, catalog, path) do
      block_rules(type, b, catalog, path)
    end
  end

  defp block(_, _, path), do: {:error, {:unknown_block_type, path}}

  defp block_rules("field", b, _c, path) do
    with :ok <- check(is_binary(b["key"]), :bad_key, path),
         do: check(is_nil(b["hide_if"]) or is_binary(b["hide_if"]), :bad_hide_if, path)
  end

  # A TEXT block may be left out of the print as well (REQ-960 slice 1): a clause of a form that
  # states a fact of ONE contract of that form (a term, a probation) is printed only for a
  # contract that carries that fact, and the `hide_if` of the block names the flag of the data
  # map that decides it.
  defp block_rules("text", b, _c, path) do
    check(is_nil(b["hide_if"]) or is_binary(b["hide_if"]), :bad_hide_if, path)
  end

  defp block_rules(type, b, c, path) when type in ["signature", "signature_table"] do
    with :ok <- check(is_binary(b["key"]), :bad_key, path),
         :ok <-
           check(
             is_list(b["parts"]) and b["parts"] != [] and Enum.all?(b["parts"], &(&1 in @parts)),
             :bad_parts,
             path
           ) do
      if b["stamp"], do: label_present(b["stamp"], c, path ++ ["stamp"]), else: :ok
    end
  end

  defp block_rules("boxed_pairs", b, c, path) do
    with :ok <- check(is_list(b["cells"]) and length(b["cells"]) in 2..8, :bad_cells, path) do
      b["cells"]
      |> Enum.with_index()
      |> Enum.reduce_while(:ok, fn {cell, i}, :ok ->
        p = path ++ ["cells", i]

        with :ok <- known_keys(cell, ["key", "label"], p),
             :ok <- check(is_binary(cell["key"]), :bad_key, p),
             :ok <- label_present(cell["label"], c, p) do
          {:cont, :ok}
        else
          err -> {:halt, err}
        end
      end)
    end
  end

  defp block_rules("table", b, c, path) do
    cols = b["columns"]

    with :ok <-
           check(
             is_list(cols) and cols != [] and length(cols) <= @max_columns,
             :bad_columns,
             path
           ),
         :ok <- check(is_binary(b["rows"]), :bad_rows, path),
         :ok <- check(is_nil(b["hide_if"]) or is_binary(b["hide_if"]), :bad_hide_if, path),
         :ok <- column_rules(cols, c, path) do
      totals_rules(b["totals"], c, path)
    end
  end

  # The GRID block (T-4415, HR slice H6 build task H6-5): the timesheet grid of the KZ default
  # template. Its columns are DATA, not layout: the day columns of a month are 28 to 31 and the
  # kinds counted in the totals are the tenant's, so the layout names the four data keys and the
  # data carries the columns. The block is a core change of the print module (the layout schema of
  # a table is static and holds at most #{@max_columns} columns, so the sheet could not be rendered
  # without it).
  #
  # The four keys carry the `grid_` prefix on purpose: the names of a block are the vocabulary of
  # the layout schema ("columns" of a table are its column specs, "rows" its row data key), and a
  # grid must not be read as a table by the scans that walk the blocks of a layout.
  defp block_rules("grid", b, _c, path) do
    with :ok <- check(is_binary(b["grid_rows"]), :bad_rows, path),
         :ok <- check(is_binary(b["grid_columns"]), :bad_columns, path),
         :ok <- check(is_binary(b["grid_days"]), :bad_days, path),
         :ok <- check(is_binary(b["grid_totals"]), :bad_columns, path) do
      :ok
    end
  end

  defp block_rules(_, _, _, _), do: :ok

  defp column_rules(cols, catalog, path) do
    cols
    |> Enum.with_index()
    |> Enum.reduce_while(:ok, fn {col, i}, :ok ->
      p = path ++ ["columns", i]

      with :ok <-
             known_keys(
               col,
               ["key", "label", "group", "groups", "no", "decimals", "width", "span", "hide_if"],
               p
             ),
           :ok <- groups_rule(col, catalog, p),
           :ok <- check(is_binary(col["key"]), :bad_key, p),
           :ok <- check(is_nil(col["hide_if"]) or is_binary(col["hide_if"]), :bad_hide_if, p),
           :ok <-
             check(
               is_nil(col["width"]) or (is_number(col["width"]) and col["width"] > 0),
               :bad_width,
               p
             ),
           :ok <- check(is_nil(col["no"]) or is_integer(col["no"]), :bad_column_no, p),
           :ok <-
             check(
               is_nil(col["decimals"]) or
                 (is_integer(col["decimals"]) and col["decimals"] in 0..6),
               :bad_decimals,
               p
             ),
           :ok <- if(is_nil(col["label"]), do: :ok, else: label_present(col["label"], catalog, p)),
           :ok <- if(col["group"], do: label_present(col["group"], catalog, p), else: :ok) do
        {:cont, :ok}
      else
        err -> {:halt, err}
      end
    end)
  end

  defp groups_rule(%{"groups" => groups} = col, catalog, path) do
    with :ok <-
           check(
             is_list(groups) and length(groups) in 1..2 and not Map.has_key?(col, "group"),
             :bad_groups,
             path
           ) do
      Enum.reduce_while(groups, :ok, fn key, :ok ->
        case label_present(key, catalog, path ++ ["groups"]) do
          :ok -> {:cont, :ok}
          err -> {:halt, err}
        end
      end)
    end
  end

  defp groups_rule(_, _, _), do: :ok

  defp totals_rules(nil, _c, _p), do: :ok

  defp totals_rules(%{} = t, c, p) do
    with :ok <-
           known_keys(t, ["label", "sum", "mark", "skip_blank", "sum_or_mark"], p ++ ["totals"]),
         :ok <- label_present(t["label"], c, p ++ ["totals"]) do
      check(
        Enum.all?(["sum", "mark", "sum_or_mark"], fn key ->
          Enum.all?(t[key] || [], &is_binary/1)
        end),
        :bad_totals,
        p ++ ["totals"]
      )
    end
  end

  defp totals_rules(_, _, p), do: {:error, {:bad_totals, p}}

  defp labels(%{"type" => "table"}, _catalog, _path), do: :ok
  defp labels(%{"type" => "grid"}, _catalog, _path), do: :ok
  defp labels(%{"type" => "page_break"}, _catalog, _path), do: :ok
  defp labels(%{"type" => "boxed_pairs"}, _catalog, _path), do: :ok
  defp labels(%{"label" => _} = b, catalog, path), do: label_present(b["label"], catalog, path)
  defp labels(_, _, path), do: {:error, {:missing_label, path}}

  defp label_present(key, catalog, path) do
    case catalog do
      %{^key => %{"ru" => ru, "kk" => kk}}
      when is_binary(ru) and ru != "" and is_binary(kk) and kk != "" ->
        :ok

      _ ->
        {:error, {:missing_catalog_key, path}}
    end
  end

  defp known_keys(%{} = m, allowed, path) do
    case Map.keys(m) -- allowed do
      [] -> :ok
      _ -> {:error, {:unknown_key, path}}
    end
  end

  defp known_keys(_, _, path), do: {:error, {:bad_layout, path}}

  defp check(true, _reason, _path), do: :ok
  defp check(_, reason, path), do: {:error, {reason, path}}

  # -- the language set of a form ---------------------------------------------------------------

  # The catalog texts a print of this layout reads. A key the catalog holds in no language at all
  # is not a translation of anything and stays out of the set (it printed blank before and does
  # so now); a key the catalog DOES hold must have a text in every language the form supports,
  # or the form does not support that language.
  defp catalog_keys(layout, catalog, data) do
    keys = Enum.flat_map(layout["blocks"] || [], &block_keys(&1, data))

    (keys ++ ["page.word", "page.of"])
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.filter(&catalog_holds?(catalog, &1))
  end

  defp catalog_holds?(catalog, key) do
    case Map.get(catalog, key) do
      entry when is_map(entry) -> true
      _ -> false
    end
  end

  defp block_keys(%{"type" => "table"} = b, _data) do
    Enum.flat_map(b["columns"] || [], fn col ->
      [col["label"], col["group"]] ++ (col["groups"] || [])
    end) ++ [get_in(b, ["totals", "label"])]
  end

  defp block_keys(%{"type" => "boxed_pairs", "cells" => cells}, _data),
    do: Enum.map(cells || [], & &1["label"])

  defp block_keys(%{"type" => type} = b, _data) when type in ["signature", "signature_table"] do
    [b["label"], b["stamp"]] ++ Enum.map(b["parts"] || [], &("cap." <> &1))
  end

  defp block_keys(%{"type" => type} = b, _data)
       when type in ["text", "title", "field", "proxy", "annex_line"],
       do: [b["label"]]

  # The GRID block names its columns in the DATA: the captions are the module's own labels, so
  # they are read per print and they belong to the set of the form too.
  defp block_keys(%{"type" => "grid"} = b, data) do
    [b["grid_columns"], b["grid_days"], b["grid_totals"]]
    |> Enum.flat_map(fn key ->
      data
      |> Map.get(key)
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> Enum.flat_map(&[&1["label"], &1["weekday"]])
    end)
  end

  defp block_keys(_b, _data), do: []

  # -- resolve ----------------------------------------------------------------------------------

  @doc """
  The document model both renderers read: a list of `{:text, s}`, `{:title, s}`, `{:field, label,
  value}` (value `""` = blank line), `{:signature, label, value_parts, captions}`, `{:proxy, s}`,
  `{:table, %{columns, rows, total}}`, `{:grid, %{columns, rows}}` and, last, `{:notice, s}` when a
  kk draft label was used.
  Title blocks resolve to `{:boxed_pairs, [{label, value}]}`, `{:annex_line, text}` and
  `{:signature_table, label, values, captions, stamp}` (the legacy signature also has `stamp`).
  """
  @spec resolve(map(), map(), String.t(), map()) :: [tuple()]
  def resolve(layout, data, lang, catalog) when lang in @langs do
    items = Enum.map(visible(layout, data), &item(&1, data, lang, catalog))

    # The machine-draft notice follows the STATUS of the texts of the print language: the
    # catalog carries `kk_status` for the Kazakh wording, so a kk print of a draft label ends
    # with the notice and a ru print never did. A language whose texts carry no status prints
    # no notice.
    if draft?(layout, catalog, lang) do
      notice = text(catalog, "draft_notice", lang)
      if notice != "", do: items ++ [{:notice, notice}], else: items
    else
      items
    end
  end

  # A block with `hide_if` is left out, label and all, when the data holds `true` under that key
  # (a clause that applies to some documents of the form only: a field block of the leave forms,
  # a clause of the labour contract that states a term or a probation, REQ-960 slice 1).
  # A table without rows and its heading carry the key too (T-5536), and so may a COLUMN of a table.
  # Missing data keeps it, so the empty print shows the whole form.
  defp visible(layout, data), do: Enum.reject(layout["blocks"], &hidden?(&1, data))

  defp hidden?(spec, data), do: is_binary(spec["hide_if"]) and data[spec["hide_if"]] == true

  @doc "Clean field values, repeated rows, totals and draft notice shared with company templates."
  @spec template_data(map(), map(), String.t(), map()) :: map()
  def template_data(layout, data, lang, catalog) when lang in @langs do
    all = all_blocks(layout)
    shown = Enum.reject(all, &hidden?(&1, data))

    # A company's own template places what it wants, so a table keeps every column, and every table
    # block of the layout is kept, in order, whatever the standard print leaves out.
    model = Enum.map(shown, &item(all_columns(&1), data, lang, catalog))

    tables =
      for %{"type" => "table"} = b <- all do
        {:table, table} = item(all_columns(b), data, lang, catalog)
        table
      end

    # a hidden field still fills its placeholder of a company template, with a blank; a hidden
    # block that owns no key (a clause of a form) fills no placeholder of the copy
    hidden =
      all
      |> Enum.reject(&(&1 in shown))
      |> Enum.filter(&is_binary(&1["key"]))
      |> Map.new(&{&1["key"], ""})

    fields =
      Enum.zip(shown, model)
      |> Enum.flat_map(fn
        {%{"type" => "field", "key" => k}, {:field, _, v}} ->
          [{k, v}]

        {%{"type" => "boxed_pairs", "cells" => cells}, {:boxed_pairs, pairs}} ->
          Enum.zip_with(cells, pairs, fn c, {_, v} -> {c["key"], v} end)

        {%{"type" => type, "key" => k, "parts" => parts}, {_, _, values, _, _}}
        when type in ["signature", "signature_table"] ->
          Enum.zip_with(parts, values, fn part, v -> {"sig.#{k}.#{part}", v} end)

        _ ->
          []
      end)
      |> Map.new()
      |> Map.merge(hidden)

    %{
      fields: fields,
      tables: tables,
      notice:
        Enum.find_value(resolve(layout, data, lang, catalog), fn
          {:notice, s} -> s
          _ -> nil
        end)
    }
  end

  defp all_columns(%{"type" => "table"} = b),
    do: %{b | "columns" => Enum.map(b["columns"], &Map.delete(&1, "hide_if"))}

  defp all_columns(b), do: b

  defp item(%{"type" => "text"} = b, d, lang, c), do: {:text, fill(text(c, b["label"], lang), d)}
  defp item(%{"type" => "page_break"}, _d, _lang, _c), do: {:page_break}
  defp item(%{"type" => "title"} = b, _d, lang, c), do: {:title, text(c, b["label"], lang)}
  defp item(%{"type" => "proxy"} = b, _d, lang, c), do: {:proxy, text(c, b["label"], lang)}

  defp item(%{"type" => "annex_line"} = b, _d, lang, c),
    do: {:annex_line, text(c, b["label"], lang)}

  defp item(%{"type" => "boxed_pairs", "cells" => cells}, d, lang, c),
    do: {:boxed_pairs, Enum.map(cells, &{text(c, &1["label"], lang), value(d, &1["key"])})}

  defp item(%{"type" => "field"} = b, d, lang, c),
    do: {:field, text(c, b["label"], lang), value(d, b["key"])}

  defp item(%{"type" => type} = b, d, lang, c) when type in ["signature", "signature_table"] do
    parts = b["parts"]
    name = value(d, b["key"])
    position = value(d, b["key"] <> "_position")

    values =
      Enum.map(parts, fn
        "name" -> name
        "position" -> position
        _ -> ""
      end)

    captions = Enum.map(parts, &text(c, "cap." <> &1, lang))
    stamp = if b["stamp"], do: text(c, b["stamp"], lang)
    tag = if type == "signature_table", do: :signature_table, else: :signature
    {tag, text(c, b["label"], lang), values, captions, stamp}
  end

  defp item(%{"type" => "table"} = b, d, lang, c) do
    shown = Enum.reject(b["columns"], &hidden?(&1, d))

    rows =
      case d[b["rows"]] do
        l when is_list(l) -> l |> Enum.filter(&is_map/1) |> Enum.map(&clean_row(&1, shown))
        _ -> []
      end

    columns =
      shown
      |> Enum.with_index(1)
      |> Enum.map(fn {col, i} ->
        %{
          key: col["key"],
          no: col["no"] || i,
          label: if(col["label"], do: text(c, col["label"], lang), else: ""),
          group: col["group"] && text(c, col["group"], lang),
          groups: Enum.map(col["groups"] || [], &text(c, &1, lang)),
          span: col["span"] == true,
          width: col["width"]
        }
      end)

    {:table, %{columns: columns, rows: rows, total: total(b["totals"], shown, rows, lang, c)}}
  end

  # The GRID block (T-4415): the columns of the grid are data. `columns` holds the leading columns
  # (the row number, the name, the position), `days` the day columns of the month (the day number
  # and the weekday) and `totals_columns` the trailing ones (the days and the hours of the row, one
  # column per kind counted in the totals). Every column carries a CATALOG key for its wording;
  # the day number is data (the day of the month), the weekday is a label.
  #
  # The header of a grid has two levels: the first line carries the caption of the column (or the
  # number of the day), the second the weekday of a day column. The columns that span both lines
  # carry an empty second line, so every column of the grid has a header of the same depth.
  defp item(%{"type" => "grid"} = b, d, lang, c) do
    columns = grid_columns(d, b, lang, c)

    rows =
      d[b["grid_rows"]]
      |> List.wrap()
      |> Enum.filter(&is_map/1)
      |> Enum.map(&clean_grid_row(&1, columns))

    {:grid, %{columns: columns, rows: rows}}
  end

  defp grid_columns(d, b, lang, c) do
    leading = grid_specs(d[b["grid_columns"]])
    days = grid_specs(d[b["grid_days"]])
    trailing = grid_specs(d[b["grid_totals"]])

    columns =
      Enum.map(leading, &grid_column(&1, :plain, lang, c)) ++
        Enum.map(days, &grid_column(&1, :day, lang, c)) ++
        Enum.map(trailing, &grid_column(&1, :plain, lang, c))

    Enum.with_index(columns, 1) |> Enum.map(fn {col, i} -> %{col | no: i} end)
  end

  defp grid_specs(list) when is_list(list), do: Enum.filter(list, &is_map/1)
  defp grid_specs(_other), do: []

  # The day column: the number of the day over the weekday. The plain column: its caption over an
  # empty line (the caption spans both lines of the header).
  defp grid_column(spec, :day, lang, c) do
    %{
      key: spec["key"],
      no: 0,
      label: grid_text(c, spec["weekday"], lang),
      group: nil,
      groups: [clean(spec["no"])],
      span: false,
      width: spec["width"]
    }
  end

  defp grid_column(spec, _kind, lang, c) do
    %{
      key: spec["key"],
      no: 0,
      label: "",
      group: nil,
      groups: [grid_text(c, spec["label"], lang)],
      span: false,
      width: spec["width"]
    }
  end

  # The wording of a column comes from the catalog; a key the catalog does not hold prints blank
  # (INV-8: no raise on a tenant's data).
  defp grid_text(c, key, lang), do: catalog_text(c, key, lang)

  defp clean_grid_row(row, columns) do
    Map.new(columns, fn col -> {col.key, clean(row[col.key])} end)
  end

  @doc """
  Prints a plain decimal text the way a form shows it: the stored texts carry nine decimals
  (`5.000000000`), so trailing zeros go (`5`, `1.5`; a text with fewer than three fraction digits is left alone); with `decimals` the value is rounded to and
  padded with exactly that many places (`12.50`). Anything that is not a plain decimal is returned
  unchanged.
  """
  @spec number(String.t(), non_neg_integer() | nil) :: String.t()
  def number(text, decimals \\ nil)

  def number(text, decimals) when is_binary(text) do
    # without `decimals` only a text with three or more fraction digits is touched, so an
    # identifier such as "0012" or a version "1.50" prints as stored
    with true <-
           Regex.match?(
             if(is_integer(decimals), do: ~r/^-?\d+(\.\d+)?$/, else: ~r/^-?\d+\.\d{3,}$/),
             text
           ),
         {%Decimal{} = d, ""} <- Decimal.parse(text) do
      if is_integer(decimals),
        do: d |> Decimal.round(decimals) |> Decimal.to_string(:normal),
        else: d |> Decimal.normalize() |> Decimal.to_string(:normal)
    else
      _ -> text
    end
  end

  def number(other, _), do: other

  defp total(nil, _cols, _rows, _lang, _c), do: nil

  defp total(t, columns, rows, lang, c) do
    sums = t["sum"] || []
    marks = t["mark"] || []
    skip_blank = t["skip_blank"] == true
    optional = t["sum_or_mark"] || []

    cells =
      Map.new(columns, fn col ->
        k = col["key"]

        v =
          cond do
            k in sums -> sum(rows, k, skip_blank)
            k in optional -> sum_or_mark(rows, k)
            k in marks -> "x"
            true -> ""
          end

        dec = col["decimals"]
        {k, if(k in sums or k in optional, do: number(v, dec), else: v)}
      end)

    label_col = (Enum.at(columns, 1) || hd(columns))["key"]
    Map.put(cells, label_col, text(c, t["label"], lang))
  end

  # `sum_or_mark` (REQ-778): the sum of the non-blank cells; with none, the mark.
  defp sum_or_mark(rows, key) do
    case Enum.reject(rows, &((&1[key] || "") == "")) do
      [] -> "x"
      filled -> sum_rows(filled, key)
    end
  end

  # `skip_blank`: a blank cell adds nothing (a line holds a surplus or a shortage, not both); a
  # non-blank invalid text still blanks the total; no non-blank cell at all gives a blank total.
  defp sum(rows, key, skip_blank) do
    rows = if skip_blank, do: Enum.reject(rows, &((&1[key] || "") == "")), else: rows

    case rows do
      [] -> ""
      _ -> sum_rows(rows, key)
    end
  end

  defp sum_rows(rows, key) do
    Enum.reduce_while(rows, Decimal.new(0), fn row, acc ->
      case Decimal.parse(row[key] || "") do
        {%Decimal{} = d, ""} -> {:cont, Decimal.add(acc, d)}
        _ -> {:halt, :invalid}
      end
    end)
    |> case do
      %Decimal{} = d -> Decimal.to_string(d, :normal)
      _ -> ""
    end
  end

  # The status of a label in one language: the catalog carries `<lang>_status` beside the texts
  # of that language (`kk_status` for the Kazakh wording). A language whose texts carry no status
  # is no draft, so a print in it carries no notice.
  defp draft?(layout, catalog, lang),
    do: Enum.any?(layout["blocks"] || [], &block_draft?(&1, catalog, lang))

  defp block_draft?(%{"cells" => cells}, c, lang),
    do: Enum.any?(cells, &draft_key?(&1["label"], c, lang))

  defp block_draft?(%{"label" => l} = b, c, lang),
    do: draft_key?(l, c, lang) or draft_key?(b["stamp"], c, lang) or columns_draft?(b, c, lang)

  defp block_draft?(b, c, lang), do: columns_draft?(b, c, lang)

  defp columns_draft?(%{"columns" => cols} = b, c, lang) when is_list(cols) do
    Enum.any?(
      cols,
      &(draft_key?(&1["label"], c, lang) or draft_key?(&1["group"], c, lang) or
          Enum.any?(&1["groups"] || [], fn k -> draft_key?(k, c, lang) end))
    ) or
      draft_key?(get_in(b, ["totals", "label"]), c, lang)
  end

  defp columns_draft?(_, _, _), do: false

  @doc false
  # Header rectangles shared by Word and PDF. A short path's leaf spans the remaining
  # rows; groups merge only adjacent columns with the same complete ancestor path.
  def header_cells(columns) do
    paths =
      Enum.map(columns, fn c ->
        (Map.get(c, :groups, []) ++ List.wrap(c.group)) ++ [c.label]
      end)

    depth = paths |> Enum.map(&length/1) |> Enum.max()
    indexed = columns |> Enum.zip(paths) |> Enum.with_index()

    for level <- 0..(depth - 1),
        chunk <-
          Enum.chunk_by(indexed, fn {{col, path}, i} ->
            cond do
              level < length(path) - 1 -> Enum.take(path, level + 1)
              Map.get(col, :span) == true -> {:leaf_span, path}
              true -> {:leaf, i}
            end
          end),
        {{_col, path}, start} = hd(chunk),
        level < length(path) do
      %{
        text: Enum.at(path, level),
        start: start,
        span: length(chunk),
        row: level,
        rowspan: if(level == length(path) - 1, do: depth - level, else: 1)
      }
    end
  end

  defp draft_key?(nil, _c, _lang), do: false

  defp draft_key?(key, c, lang),
    do: get_in(c, [key, lang <> "_status"]) == "machine_draft"

  # A label comes from the catalog only. A text the catalog holds in no language prints blank
  # (never a raise: the print runs on data a tenant controls).
  defp text(catalog, key, lang), do: catalog_text(catalog, key, lang)

  # The placeholder of a fact INSIDE a catalog text (REQ-960 slice 1): the wording of a clause
  # of a form names the facts of the one contract it is printed for (`{{position}}`), and the
  # print puts the value of the fact in the place the wording names it. A name the data map
  # does not carry prints BLANK: nothing is invented, and the name of the placeholder is never
  # printed.
  @placeholder ~r/\{\{([a-z0-9_.]{1,64})\}\}/

  @doc """
  The value of a fact in the place a wording names it (REQ-960 slice 1): the wording of a clause
  of a form names the facts of the one contract it is printed for (`{{position}}`), and the print
  puts the value of the fact in the place the wording names it. A name the data map does not carry
  prints BLANK: nothing is invented, and the name of the placeholder is never printed.

  The company's own copy of a form is filled by `Letflow.Documents.FormTemplate.Filler`, which
  fills the wording of the catalog with this same function, so a copy and the platform's print
  state the same facts in the same places.
  """
  @spec fill_placeholders(String.t(), map()) :: String.t()
  def fill_placeholders(text, data) when is_binary(text) and is_map(data) do
    Regex.replace(@placeholder, text, fn _, name -> value(data, name) end)
  end

  defp fill(text, data), do: fill_placeholders(text, data)

  defp value(data, key), do: field_value(data, key)

  @doc "The printed text of one field of the data: cleaned, a quantity without trailing zeros."
  @spec field_value(map(), String.t()) :: String.t()
  def field_value(data, key), do: data[key] |> clean() |> number()

  @doc """
  The one cleaning of a data value: text only, XML-illegal characters dropped, line breaks and
  tabs as spaces, at most #{@max_text} characters.
  """
  @spec clean(term()) :: String.t()
  def clean(nil), do: ""

  def clean(v) when is_binary(v) do
    if String.valid?(v) do
      v
      |> String.replace(~r/[\r\n\t]+/u, " ")
      |> String.to_charlist()
      |> Enum.filter(&xml_char?/1)
      |> List.to_string()
      |> String.slice(0, @max_text)
    else
      ""
    end
  end

  def clean(v) when is_integer(v), do: Integer.to_string(v)
  def clean(_), do: ""

  defp xml_char?(c),
    do: c in [0x9, 0xA, 0xD] or c in 0x20..0xD7FF or c in 0xE000..0xFFFD or c in 0x10000..0x10FFFF

  @typedoc """
  What a print answer carries (`layout`: `"own"`, `"standard"`, `"standard-fallback"`) and the state
  of the company's own copy (`own`: `"none"`, `"usable"`, `"outdated"`, `"unknown"`). Words only.
  """
  @type marks :: %{layout: String.t(), own: String.t()}

  @typedoc """
  Why the converter gave no PDF, as the print routes answer it: try again (`:pdf_busy`,
  `:pdf_unavailable`), never for this document (`:pdf_not_possible`), or a fault of the program.
  """
  @type pdf_failure ::
          :pdf_busy | :pdf_unavailable | :pdf_not_possible | :pdf_converter_fault

  @type build_error ::
          pdf_failure()
          | :unknown_form
          | :lang_not_supported
          | :unsupported_glyph
          | :form_template_unavailable
          | {:render_failed, [atom()]}

  @doc """
  Builds the output of `form` for `data`. `format` is `:pdf` or `:docx`, `lang` is a language the
  form supports (`languages/3`: the languages its own catalog texts exist in). Options (test seam):
  `:layout` and `:catalog` replace the shipped ones.

  A language the form has no text for is refused with `{:error, :lang_not_supported}` and no
  bytes: a form is never printed half in a language.

  `:tenant` (the tenant schema name, T-1985, 0089 S3): a `:docx` print then uses the company's active
  template for `form` and `lang` (`OfficialFormTemplates.print_docx/5`), and the standard layout
  when that copy no longer passes the check (REQ-943; `:actor_id` in `opts` is the actor of the
  audit row). Such a print ignores a custom `:layout`. `:localize` (`lang -> data`) rebuilds
  `data` in another language from the same source; a company template that asks for `name.kk`
  or `name.ru` is filled from it (without it, `data` serves every language). While the copy of that
  language is usable, the PDF is either converted from the filled copy (converter on) or refused
  with `{:error, :pdf_own_template}` (converter off).
  `build_marked/5` also says which of these happened.
  """
  @spec build(String.t(), map(), String.t(), format(), keyword()) ::
          {:ok, binary()} | {:error, build_error()}
  def build(form, data, lang, format, opts \\ []) when format in [:pdf, :docx] do
    case build_marked(form, data, lang, format, opts) do
      {:ok, bytes, _marks} -> {:ok, bytes}
      {:error, _} = error -> error
    end
  end

  @doc "As `build/5`, plus the `t:marks/0` of the answer (REQ-943)."
  @spec build_marked(String.t(), map(), String.t(), format(), keyword()) ::
          {:ok, binary(), marks()} | {:error, build_error()}
  def build_marked(form, data, lang, format, opts \\ []) when format in [:pdf, :docx] do
    if ShippedTemplate.form?(form) and not Keyword.has_key?(opts, :layout),
      do: build_shipped(form, data, lang, format, opts),
      else: build_layout(form, data, lang, format, opts)
  end

  # A shipped Word template (T-5358): a PDF is the filled Word file through the converter
  # (T-5472), refused with the same code as for a company's own template while the converter is
  # off; the standard print fills the shipped file.
  defp build_shipped(form, data, lang, format, opts) do
    cond do
      lang not in ShippedTemplate.languages() ->
        {:error, :lang_not_supported}

      format == :pdf and not converter?(opts) ->
        {:error, :pdf_own_template}

      true ->
        case Keyword.fetch(opts, :tenant) do
          {:ok, prefix} ->
            opts = fill_opts_for(format, prefix, opts)

            case OfficialFormTemplates.print_docx(prefix, form, data, lang, opts) do
              :standard ->
                shipped_docx(prefix, form, data, lang, opts, "standard", :none)

              {:ok, bytes} ->
                marked(bytes, "own", :usable)

              {:fallback, _} ->
                shipped_docx(prefix, form, data, lang, opts, "standard-fallback", :outdated)

              {:error, _} = error ->
                error
            end

          :error ->
            shipped_docx(nil, form, data, lang, opts, "standard", :none)
        end
    end
  end

  # The converter counts and serves per tenant, so a print that names none has no PDF.
  defp converter?(opts), do: Keyword.has_key?(opts, :tenant) and PdfConverter.enabled?()

  # A PDF takes the same template, data and fill options as the Word print: only the step that
  # fills them differs. The tenant is the schema of the authenticated caller.
  defp fill_opts_for(:docx, _prefix, opts), do: opts

  defp fill_opts_for(:pdf, prefix, opts) do
    Keyword.put(opts, :fill_with, fn form, bytes, data, lang, fill_opts ->
      case PdfConverter.convert_filled(form, bytes, data, lang, tenant: prefix, fill: fill_opts) do
        {:ok, %{pdf: pdf}} -> {:ok, pdf}
        {:error, reason} -> {:error, pdf_failure(reason)}
      end
    end)
  end

  defp pdf_failure(:busy), do: :pdf_busy

  defp pdf_failure(reason) when reason in [:unavailable, :timeout, :bad_url],
    do: :pdf_unavailable

  defp pdf_failure({:converter_status, _}), do: :pdf_unavailable

  defp pdf_failure(reason) when reason in [:input_too_large, :output_too_large, :not_pdf],
    do: :pdf_not_possible

  defp pdf_failure(reason) when reason in [:tenant_required, :converter_disabled],
    do: :pdf_converter_fault

  # What the fill engine itself answers (its refusals, `:lang_not_supported`).
  defp pdf_failure(fill_error), do: fill_error

  defp shipped_docx(prefix, form, data, lang, opts, mark, own) do
    with {:ok, bytes} <- OfficialFormTemplates.print_shipped(prefix, form, data, lang, opts),
         do: marked(bytes, mark, own)
  end

  defp build_layout(form, data, lang, format, opts) do
    catalog = Keyword.get(opts, :catalog, @catalog)

    with {:lang, true} <- {:lang, lang in @langs},
         {:ok, layout} <- fetch_layout(form, opts),
         {:lang, true} <- {:lang, lang in languages(layout, catalog, data)} do
      case format do
        :pdf -> build_pdf(form, layout, data, lang, catalog, opts)
        :docx -> build_docx(form, layout, data, lang, catalog, opts)
      end
    else
      {:lang, false} -> {:error, :lang_not_supported}
      :error -> {:error, :unknown_form}
    end
  end

  # The PDF is the platform layout (0089 D6), unless the Word print of the same form and language
  # would use the company's own copy: the two files would carry different text. Then the PDF is the
  # filled copy through the converter (T-5472), or refused while the converter is off.
  defp build_pdf(form, layout, data, lang, catalog, opts) do
    own =
      case Keyword.fetch(opts, :tenant) do
        {:ok, prefix} -> OfficialFormTemplates.own_state(prefix, form, lang, opts)
        :error -> :none
      end

    case own do
      :usable ->
        if converter?(opts),
          do: converted_copy(form, layout, data, lang, catalog, opts),
          else: {:error, :pdf_own_template}

      # With the converter on the PDF says what the Word print says: the standard form was printed.
      :outdated ->
        mark = if converter?(opts), do: "standard-fallback", else: "standard"
        standard_pdf(layout, data, lang, catalog, mark, own)

      _ ->
        standard_pdf(layout, data, lang, catalog, "standard", own)
    end
  end

  defp converted_copy(form, layout, data, lang, catalog, opts) do
    prefix = Keyword.fetch!(opts, :tenant)
    opts = fill_opts_for(:pdf, prefix, opts)

    case OfficialFormTemplates.print_docx(prefix, form, data, lang, opts) do
      {:ok, bytes} -> marked(bytes, "own", :usable)
      # The copy was retired or became outdated since the look above.
      :standard -> standard_pdf(layout, data, lang, catalog, "standard", :none)
      {:fallback, _} -> standard_pdf(layout, data, lang, catalog, "standard-fallback", :outdated)
      {:error, _} = error -> error
    end
  end

  defp standard_pdf(layout, data, lang, catalog, mark, own) do
    with {:ok, bytes} <- render(Pdf, layout, data, lang, catalog), do: marked(bytes, mark, own)
  end

  defp render(mod, layout, data, lang, catalog),
    do: mod.render(resolve(layout, data, lang, catalog), footer(catalog, lang), page(layout))

  # Company template (0089 S3): only with `tenant:`; no active template means the platform docx.
  defp build_docx(form, layout, data, lang, catalog, opts) do
    case Keyword.fetch(opts, :tenant) do
      {:ok, prefix} ->
        case OfficialFormTemplates.print_docx(prefix, form, data, lang, opts) do
          :standard ->
            standard_docx(layout, data, lang, catalog, "standard", :none)

          {:ok, bytes} ->
            marked(bytes, "own", :usable)

          {:fallback, _} ->
            standard_docx(layout, data, lang, catalog, "standard-fallback", :outdated)

          {:error, _} = error ->
            error
        end

      :error ->
        standard_docx(layout, data, lang, catalog, "standard", :none)
    end
  end

  defp standard_docx(layout, data, lang, catalog, mark, own) do
    with {:ok, bytes} <- render(Docx, layout, data, lang, catalog), do: marked(bytes, mark, own)
  end

  defp marked(bytes, layout, own),
    do: {:ok, bytes, %{layout: layout, own: Atom.to_string(own)}}

  # "Page N of M" words from the catalog; a catalog without them prints no footer.
  defp footer(catalog, lang) do
    with %{^lang => word} <- catalog["page.word"],
         %{^lang => of} <- catalog["page.of"] do
      %{word: word, of: of}
    else
      _ -> nil
    end
  end

  defp fetch_layout(form, opts) do
    case Keyword.fetch(opts, :layout) do
      {:ok, layout} -> {:ok, layout}
      :error -> layout(form)
    end
  end

  defp clean_row(row, columns),
    do:
      Map.new(columns, fn col -> {col["key"], number(clean(row[col["key"]]), col["decimals"])} end)
end
