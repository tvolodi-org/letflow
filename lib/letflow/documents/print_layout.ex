defmodule Letflow.Documents.PrintLayout do
  @moduledoc """
  Closed, declarative print layout and its validator (REQ-571 / GH #3250, decision 0068 D8 S1,
  part 1: layout-level limits only).

  A layout is decoded JSON (string keys):

      %{"layout_schema_version" => 1,
        "blocks" => [%{"type" => "page", ...}, %{"type" => "text" | "field" | "table" | "spacer", ...}]}

  The page block comes exactly once, first. There is no image block and no key that carries a
  link, script or expression: any key outside the allow-list of its map is `:unknown_key`.
  The layout is data and is never evaluated; no atom is created from it.

  Text optionally sets `align` to `left` (default) or `right`. Tables optionally set
  `header_position` to `top` (default, repeated on page breaks) or `bottom` (captions below
  the values, for official signature cells; no repeated header). Both keep the same projection
  restrictions and full cell grid.

  T-1977 adds `page_break` for an official reverse side, and optional `header_cells` on a table:
  rectangles with `text`, zero-based `row`/`start`, positive `rowspan`/`span`. They must tile the
  header exactly (no gaps or overlap), within four rows and 15 columns, at most 60 cells and
  500 characters per literal. Such tables preserve the declared widths and repeat the full merged
  header on page breaks; bottom captions cannot be combined with merged headers. Ordinary tables
  retain the 12-column limit. Optional table `font_pt` (5–24, default 10) controls wrapping and
  text size. This bounded extension lets Inv-18 retain its Ministry column grid.

  `validate/3` is the projection boundary: a field or column must be declared in
  `declared_fields` (`%{entity_type => [field_name]}`), must not be in `opts.restricted`, and
  every pair of `opts.locked` must be referenced by a field block (table columns do not count).

  A violation is `%{rule: atom, path: [String.t() | non_neg_integer]}` and never carries a
  value, literal text or field name. The only layout text in a path is the name of an unknown
  key (at most 64 bytes). Row limits belong to the renderer, not to this module.

  ## Renderer (part 2)

  `render/4` is a pure function of `(layout, projection, declared_fields, opts)`: it runs
  `validate/3` first and returns `{:error, violations}` unchanged on failure, else
  `{:ok, pdf_binary}`. It reads no database, clock, environment or network, and reads from the
  projection only the declared, unrestricted pairs the layout names. A table has at most 1000
  rows (`:too_many_rows`). A character the font has no glyph for gives `:unsupported_glyph`; it
  is never replaced by `?` or drawn as an empty box. A violation carries a rule and a path,
  never a value.

  This module is the first renderer with a Unicode font path. The PDF is written by hand
  (`Font`, `Flow`, `Pdf` under `print_layout/`): Type0, CIDFontType2, Identity-H, a CIDToGIDMap
  stream, a W array and a ToUnicode CMap, with the whole of `priv/fonts/DejaVuSans.ttf`
  embedded (licence: `priv/fonts/DejaVuSans.LICENSE`). Decision 0068 D2 (closed schema, text and
  vector shapes only) and 0068 D5 (no restricted or undeclared field in the output) bound it;
  0068 Q2 (how much flexibility the tenant gets) and Q5 (core-locked blocks) are the owner's
  open questions and are not decided here. Decision 0033, whose ISS-0679 addendum was
  re-opened by an amendment for this font path, keeps `certificate_document.ex` on the `pdf`
  library and its Latin-1 path; that file is unchanged.

  `opts[:marks]` (code only, no layout key) is a list of `{:rect, x, y, w, h}` (integers >= 0, 1/100 pt)
  drawn black on every page, before the footer; the count worksheet draws its barcode and QR so.
  At most 20 000 entries; anything else is `:invalid_marks` at `[]`. Without it the bytes are unchanged.

  The output has no `/Info`, no date, no producer and no action, annotation, form or embedded
  file object. Equal inputs give equal bytes (compressed bytes are stable per OTP/zlib build).
  """

  alias Letflow.Documents.PrintLayout.{Flow, Pdf}

  @type violation :: %{rule: atom, path: [String.t() | non_neg_integer]}

  @max_rows 1000
  @max_marks 20_000
  # The labour contract of the owner's reference contract (REQ-960 slice 1) is 190 clauses in
  # eleven sections: its layout holds 220 blocks, and its longest clause is 1171 characters. The
  # limits are raised for it and stay far below the memory of a renderer.
  @max_blocks 400
  @max_literal 2000
  @max_columns 12
  # The GRID (T-4415): a table that opts into the grid may hold the columns of a timesheet (the
  # day columns of a month and the totals columns). The opt-in is explicit, so the plain tables
  # keep their own limits.
  @max_grid_columns 64
  @max_grid_cells 200
  @version 1
  @font "dejavu-sans"
  @sizes ["A4", "A4-landscape", "Letter"]
  @types ["page", "text", "field", "table", "spacer", "page_break"]

  @layout_keys ["layout_schema_version", "blocks"]
  @allowed %{
    "page_break" => ["type"],
    "page" => ["type", "size", "margin_mm", "font"],
    "text" => ["type", "text", "align"],
    "field" => ["type", "entity_type", "field_name", "label", "show_if_nonempty"],
    "table" => [
      "type",
      "entity_type",
      "columns",
      "header_position",
      "header_cells",
      "font_pt",
      "grid"
    ],
    "spacer" => ["type", "height_mm"]
  }
  @required %{
    "page_break" => [],
    "page" => ["size", "margin_mm", "font"],
    "text" => ["text"],
    "field" => ["entity_type", "field_name"],
    "table" => ["entity_type", "columns"],
    "spacer" => ["height_mm"]
  }
  @column_keys ["field_name", "header", "width"]

  @doc """
  Validates `layout` against the closed schema and the projection. Returns `:ok` or
  `{:error, violations}`; never raises on a malformed input.
  """
  @spec validate(term, term, keyword | map) :: :ok | {:error, [violation]}
  def validate(layout, declared_fields, opts \\ [])

  def validate(layout, declared_fields, opts) when is_map(layout) do
    ctx = %{
      declared: declared_pairs(declared_fields),
      restricted: MapSet.new(pairs(opt(opts, :restricted))),
      locked: pairs(opt(opts, :locked)),
      # Code-only: only the platform's own form renderer passes it, a tenant layout cannot.
      grid?: opt(opts, :grid) == true
    }

    violations =
      check_keys(layout, @layout_keys, []) ++ check_version(layout) ++ check_blocks(layout, ctx)

    if violations == [], do: :ok, else: {:error, violations}
  end

  def validate(_layout, _declared_fields, _opts), do: {:error, [v(:invalid_layout, [])]}

  @doc """
  Renders `layout` over `projection` (`%{entity_type => %{field => value}}` for field blocks,
  `%{entity_type => [row]}` for tables) into PDF bytes. Validates first (same violations, same
  order); a projection that is not a map is `:invalid_projection` at `[]`; more than 1000 rows
  in a table is `:too_many_rows` at the table block. Never raises on runtime input.
  """
  @spec render(term, term, term, keyword | map) :: {:ok, binary} | {:error, [violation]}
  def render(layout, projection, declared_fields, opts \\ []) do
    with :ok <- validate(layout, declared_fields, opts),
         :ok <- check_projection(layout, projection),
         {:ok, marks} <- check_marks(opt(opts, :marks)),
         {:ok, doc} <- Flow.run(layout, projection) do
      {:ok, Pdf.build(doc, footer: opt_footer(opts), marks: marks)}
    end
  end

  # `marks:` is a code-only option (never a layout key): filled rectangles `{:rect, x, y, w, h}`
  # in 1/100 pt, drawn on every page (barcode and QR of the count worksheet).
  defp check_marks([]), do: {:ok, []}

  defp check_marks(marks) when is_list(marks) and length(marks) <= @max_marks do
    if Enum.all?(marks, &valid_mark?/1),
      do: {:ok, marks},
      else: {:error, [v(:invalid_marks, [])]}
  end

  defp check_marks(_), do: {:error, [v(:invalid_marks, [])]}

  defp valid_mark?({:rect, x, y, w, h}),
    do: Enum.all?([x, y, w, h], &(is_integer(&1) and &1 >= 0))

  defp valid_mark?(_), do: false

  defp check_projection(_layout, projection) when not is_map(projection),
    do: {:error, [v(:invalid_projection, [])]}

  defp check_projection(%{"blocks" => blocks}, projection) do
    vs =
      for {%{"type" => "table", "entity_type" => et}, i} <- Enum.with_index(blocks),
          is_list(projection[et]),
          length(projection[et]) > @max_rows,
          do: v(:too_many_rows, ["blocks", i])

    if vs == [], do: :ok, else: {:error, vs}
  end

  # -- layout level ----------------------------------------------------------------------------

  defp check_version(%{"layout_schema_version" => @version}), do: []
  defp check_version(_), do: [v(:unsupported_version, ["layout_schema_version"])]

  defp check_blocks(%{"blocks" => blocks}, ctx) when is_list(blocks) do
    if length(blocks) > @max_blocks do
      [v(:too_many_blocks, ["blocks"])]
    else
      indexed = Enum.with_index(blocks)

      Enum.flat_map(indexed, fn {block, i} -> check_block(block, ["blocks", i], ctx) end) ++
        check_pages(indexed) ++ check_locked(blocks, ctx)
    end
  end

  defp check_blocks(_layout, _ctx), do: [v(:invalid_blocks, ["blocks"])]

  defp check_pages(indexed) do
    pages = for {%{"type" => "page"}, i} <- indexed, do: i

    case pages do
      [] ->
        [v(:missing_page, ["blocks"])]

      [first | rest] ->
        first_v = if first > 0, do: [v(:page_not_first, ["blocks", first])], else: []
        first_v ++ Enum.map(rest, &v(:repeated_page, ["blocks", &1]))
    end
  end

  defp check_locked(blocks, ctx) do
    referenced =
      for %{"type" => "field", "entity_type" => et, "field_name" => fname} <- blocks,
          is_binary(et),
          is_binary(fname),
          into: MapSet.new(),
          do: {et, fname}

    for pair <- ctx.locked,
        not MapSet.member?(referenced, pair),
        do: v(:locked_field_missing, ["blocks"])
  end

  # -- blocks ----------------------------------------------------------------------------------

  defp check_block(block, path, ctx) when is_map(block) do
    case Map.get(block, "type") do
      type when type in @types ->
        check_keys(block, Map.fetch!(@allowed, type), path) ++
          check_required(block, Map.fetch!(@required, type), path) ++
          check_type(type, block, path, ctx)

      _ ->
        [v(:unknown_block_type, path ++ ["type"])]
    end
  end

  defp check_block(_block, path, _ctx), do: [v(:invalid_block, path)]

  defp check_type("page_break", _block, _path, _ctx), do: []

  defp check_type("page", block, path, _ctx) do
    size = field_check(block, "size", path, &(&1 in @sizes))
    margin = field_check(block, "margin_mm", path, &in_range?(&1, 0, 50, true))
    font = font_check(block, path)
    size ++ margin ++ font
  end

  defp check_type("text", block, path, _ctx),
    do: literal(block, "text", path) ++ optional_choice(block, "align", ["left", "right"], path)

  defp check_type("spacer", block, path, _ctx) do
    field_check(block, "height_mm", path, &in_range?(&1, 0, 200, false))
  end

  defp check_type("field", block, path, ctx) do
    et = text(block, "entity_type", path)
    fname = text(block, "field_name", path)
    label = if Map.has_key?(block, "label"), do: literal(block, "label", path), else: []

    flag =
      if Map.has_key?(block, "show_if_nonempty"),
        do: field_check(block, "show_if_nonempty", path, &(&1 == true)),
        else: []

    et ++
      fname ++
      label ++
      flag ++ projection(block["entity_type"], block["field_name"], path ++ ["field_name"], ctx)
  end

  defp check_type("table", block, path, ctx) do
    et = text(block, "entity_type", path)

    cols =
      case Map.fetch(block, "columns") do
        :error ->
          []

        {:ok, [_ | _] = columns} ->
          # Official forms may opt into a rectangular merged header (up to 15 columns); a table
          # that opts into the GRID holds the columns of a timesheet.
          limit =
            cond do
              block["grid"] == true -> @max_grid_columns
              Map.has_key?(block, "header_cells") -> 15
              true -> @max_columns
            end

          if length(columns) > limit,
            do: [v(:too_many_columns, path ++ ["columns"])],
            else: check_columns(columns, block["entity_type"], path ++ ["columns"], ctx)

        {:ok, _} ->
          [v(:invalid_value, path ++ ["columns"])]
      end

    et ++
      cols ++
      optional_choice(block, "header_position", ["top", "bottom"], path) ++
      check_header_cells(block, path) ++
      if(Map.has_key?(block, "font_pt"),
        do: field_check(block, "font_pt", path, &in_range?(&1, 5, 24, true)),
        else: []
      ) ++
      if(Map.has_key?(block, "grid"),
        do: field_check(block, "grid", path, &(&1 == true and ctx.grid?)),
        else: []
      )
  end

  defp check_header_cells(%{"header_cells" => cells, "columns" => cols} = b, path)
       when is_list(cells) and is_list(cols) do
    grid? = b["grid"] == true
    max_cells = if grid?, do: @max_grid_cells, else: 60
    max_cols = if grid?, do: @max_grid_columns, else: 15

    valid =
      cells != [] and length(cells) <= max_cells and length(cols) in 1..max_cols and
        b["header_position"] != "bottom" and
        Enum.all?(cells, fn c ->
          is_map(c) and Enum.sort(Map.keys(c)) == ~w(row rowspan span start text) and
            valid_string?(c["text"]) and String.length(c["text"]) <= 500 and
            Enum.all?(~w(row rowspan span start), &is_integer(c[&1])) and
            c["row"] in 0..3 and c["rowspan"] in 1..4 and c["row"] + c["rowspan"] <= 4 and
            c["start"] >= 0 and c["span"] >= 1 and c["start"] + c["span"] <= length(cols)
        end)

    if valid do
      slots =
        for c <- cells,
            r <- c["row"]..(c["row"] + c["rowspan"] - 1),
            i <- c["start"]..(c["start"] + c["span"] - 1),
            do: {r, i}

      depth = cells |> Enum.map(&(&1["row"] + &1["rowspan"])) |> Enum.max()

      if length(slots) == depth * length(cols) and length(Enum.uniq(slots)) == length(slots),
        do: [],
        else: [v(:invalid_value, path ++ ["header_cells"])]
    else
      [v(:invalid_value, path ++ ["header_cells"])]
    end
  end

  defp check_header_cells(%{"header_cells" => _}, path),
    do: [v(:invalid_value, path ++ ["header_cells"])]

  defp check_header_cells(_, _), do: []

  defp check_columns(columns, et, path, ctx) do
    columns
    |> Enum.with_index()
    |> Enum.flat_map(fn {col, j} -> check_column(col, et, path ++ [j], ctx) end)
  end

  defp check_column(col, et, path, ctx) when is_map(col) do
    header = if Map.has_key?(col, "header"), do: literal(col, "header", path), else: []

    check_keys(col, @column_keys, path) ++
      check_required(col, @column_keys, path) ++
      text(col, "field_name", path) ++
      header ++
      field_check(col, "width", path, &in_range?(&1, 0, 1000, false)) ++
      projection(et, col["field_name"], path ++ ["field_name"], ctx)
  end

  defp check_column(_col, _et, path, _ctx), do: [v(:invalid_block, path)]

  # -- projection ------------------------------------------------------------------------------

  defp projection(et, fname, path, ctx) when is_binary(et) and is_binary(fname) do
    pair = {et, fname}

    cond do
      MapSet.member?(ctx.restricted, pair) -> [v(:field_restricted, path)]
      not MapSet.member?(ctx.declared, pair) -> [v(:field_not_projected, path)]
      true -> []
    end
  end

  defp projection(_et, _fname, _path, _ctx), do: []

  # -- helpers ---------------------------------------------------------------------------------

  defp optional_choice(block, key, choices, path) do
    if Map.has_key?(block, key),
      do: field_check(block, key, path, &(&1 in choices)),
      else: []
  end

  # Unknown keys: the key name goes into the path only when it is a short binary.
  defp check_keys(map, allowed, path) do
    for key <- Map.keys(map), key not in allowed do
      v(:unknown_key, if(is_binary(key) and byte_size(key) <= 64, do: path ++ [key], else: path))
    end
  end

  defp check_required(map, required, path) do
    for key <- required, not Map.has_key?(map, key), do: v(:missing_key, path ++ [key])
  end

  # Present key must satisfy the predicate, otherwise :invalid_value (absent is :missing_key).
  defp field_check(map, key, path, pred) do
    case Map.fetch(map, key) do
      {:ok, value} -> if pred.(value), do: [], else: [v(:invalid_value, path ++ [key])]
      :error -> []
    end
  end

  defp text(map, key, path), do: field_check(map, key, path, &valid_string?/1)

  defp literal(map, key, path) do
    case Map.fetch(map, key) do
      :error ->
        []

      {:ok, value} ->
        cond do
          not valid_string?(value) -> [v(:invalid_value, path ++ [key])]
          String.length(value) > @max_literal -> [v(:literal_too_long, path ++ [key])]
          true -> []
        end
    end
  end

  defp font_check(block, path) do
    case Map.fetch(block, "font") do
      {:ok, @font} ->
        []

      {:ok, f} when is_binary(f) ->
        if String.valid?(f),
          do: [v(:unsupported_font, path ++ ["font"])],
          else: [v(:invalid_value, path ++ ["font"])]

      {:ok, _} ->
        [v(:invalid_value, path ++ ["font"])]

      :error ->
        []
    end
  end

  defp valid_string?(value), do: is_binary(value) and String.valid?(value)

  defp in_range?(n, lo, hi, lo_inclusive) when is_number(n) do
    n <= hi and (n > lo or (lo_inclusive and n == lo))
  end

  defp in_range?(_, _, _, _), do: false

  defp v(rule, path), do: %{rule: rule, path: path}

  defp opt_footer(opts) do
    case opt(opts, :footer) do
      %{word: w, of: o} when is_binary(w) and is_binary(o) -> %{word: w, of: o}
      _ -> nil
    end
  end

  defp opt(opts, key) when is_list(opts) do
    if Keyword.keyword?(opts), do: Keyword.get(opts, key, []), else: []
  end

  defp opt(opts, key) when is_map(opts), do: Map.get(opts, key, [])
  defp opt(_opts, _key), do: []

  defp pairs(list) when is_list(list),
    do: for({a, b} <- list, is_binary(a), is_binary(b), do: {a, b})

  defp pairs(_), do: []

  defp declared_pairs(declared) when is_map(declared) do
    for {et, fields} <- declared,
        is_binary(et),
        is_list(fields),
        f <- fields,
        is_binary(f),
        into: MapSet.new() do
      {et, f}
    end
  end

  defp declared_pairs(_), do: MapSet.new()
end
