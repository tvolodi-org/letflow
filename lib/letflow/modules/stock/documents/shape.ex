defmodule Letflow.Modules.Stock.Documents.Shape do
  @moduledoc """
  REQ-712 / GH #3749: the pure shape check of a stock document request body (save and replace).
  No database, no clock. `parse/2` returns the normalised document or the first refusal, in the order
  of the entry: `unknown_kind`, `field_not_allowed`, `field_required`, `field_invalid`,
  `reason_invalid` (write-off), `event_time_invalid`, `lines_count`, `quantity_invalid`, `price_invalid` (receipt lines), and for a two-sided kind (transfer, hand over,
  return; REQ-721) last `sides_equal`. The header keys of each kind come from
  `Letflow.Modules.Stock.Documents.Kinds`; a key of another kind is `field_not_allowed`.

  A refusal is `{:error, {reason, extras}}` with `reason` one of the strings above and `extras` a
  map of fixed keys (`"field"`, `"line_no"`); a supplied value is never echoed. `field_invalid` and
  `event_time_invalid` are additions to the entry's closed list (an unparseable value has to be refused
  with some reason; assumption, owner may change at GATE B).

  REQ-715 / GH #3746: a line of a write-off has no `unit_price` and a line of an issue or a write-off
  has no `line_value` (`field_not_allowed`).

  REQ-778 / GH #3995: a line of an issue may carry `unit_price` (the price per unit WITHOUT VAT, the
  same text rule as a receipt price, `price_invalid`) and `vat_rate` (`16`, `10`, `5`, `0` or `none`;
  article 503 of the Tax Code; else `field_invalid`), both or neither (`field_required` naming the
  missing one). Both are refused on every other kind except the receipt's own `unit_price`. The
  amounts of form Z-2 are computed from them (`Letflow.Modules.Stock.FormZ2`); nothing is posted to
  the ledger.

  A write-off needs `reason_code` (`lost`, `damaged`, `used_up`, `other`) and may
  carry `reason_text` (1..500 characters, not blank); `other` needs the text; a wrong value is
  `reason_invalid` (so is the system's own reason, `damaged_on_receipt/0`). An issue may carry `reason_text`; a wrong value there is `field_invalid`.
  Assumption, owner may change at GATE B.

  Server-set keys (`document_id`, `header_id`, `line_no`, `number`, `state`, anything else) are
  `field_not_allowed`. Ids are canonical lowercase uuid text. `event_time` is ISO 8601 with an offset
  and is returned as UTC text without fraction (`2026-11-04T10:00:00Z`), year 2000..2100. Strings of the
  header are NFC-normalised once here so the saved record and the versioned content are the same bytes.
  A quantity is a decimal string (no float, no number) that is greater than zero and has at most 9
  decimals; it is stored and rendered with exactly 9 decimals (`10.5` becomes `10.500000000`, the form of a
  strict decimal field) so the record and the versioned content are the same text.

  REQ-714 / GH #3747: for `receipt` the header may carry `supplier_document_ref` (1..200 characters, NFC)
  and `received_on` (`YYYY-MM-DD`, year 2000..2100), a line may carry `unit_price` and `line_value`
  (non-negative decimal strings, at most 9 decimals, zero accepted, else `price_invalid` with `"field"` and
  `"line_no"`). An absent key is the only "not given": `null` is refused. The comparison of `received_on`
  with the event day is not here (it needs a time zone: `Checks.received_on/2`).

  REQ-776 / GH #3997: the write-off may carry the commission of the act of write-off (form Z-6):
  `commission_order_number` (1..100 characters, NFC), `commission_order_date` (`YYYY-MM-DD`, year
  2000..2100), `commission_chair_id` (an employee) and `commission_member_ids` (distinct employees, at
  most 500, the chair not among them). The commission is optional as a whole, but when one of the
  four keys is given the order number, the order date and the chair are all required
  (`field_required`); a bad value of one of them is `field_invalid` with that key as the `field`,
  and the same four keys on another kind are `field_not_allowed`. The member list is canonical
  lowercase text and is SORTED, and a commission given without a list carries an empty one, so the
  versioned content of the document holds the commission keys exactly as the view shows them.
  """

  alias Letflow.Modules.Stock.Documents.Kinds

  @max_lines 1000
  @note_max 500
  @line_required ~w(catalog_item_id catalog_uom_id quantity)
  @line_keys @line_required ++ ["catalog_lot_id"]
  @line_extra %{"receipt" => ~w(unit_price line_value), "issue" => ~w(unit_price vat_rate)}
  # REQ-778: the VAT rates of article 503 of the Tax Code of 18 July 2025 No. 214-VIII, and "none"
  # (no VAT on the line). The user chooses; Letflow does not decide the tax treatment.
  @vat_rates ~w(16 10 5 0 none)
  @ref_max 200
  @write_off_reasons ~w(lost damaged used_up other)
  # T-3095 (PM Q4): the FIXED reason of the write-off the system prepares from an inspection. Not
  # one of `@write_off_reasons`, so a request body that names it is `reason_invalid`.
  @damaged_on_receipt "damaged_on_receipt"
  @reason_text_max 500
  @received_on ~r/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/
  @quantity ~r/\A(0|[1-9][0-9]{0,14})(\.[0-9]{1,9})?\z/
  # REQ-776: the commission of the act of write-off. The order number is 1..100 characters, so at
  # most 400 bytes in UTF-8 (four bytes per code point); the byte bound comes before the character
  # count. The member list holds at most 500 employees (as the count order's list).
  @commission_order_number_max 100
  @commission_order_number_max_bytes 400
  @commission_max_members 500

  @type refusal :: {:error, {String.t(), map()}}

  @doc "The closed set of document kinds."
  @spec kinds() :: [String.t()]
  def kinds, do: Kinds.kinds()

  @doc """
  The write-off reason only the system writes (`Letflow.Modules.Stock.Handlers.prepare_writeoff/3`).
  No request body can carry it. Such a write-off posts online: its posting has no device id, client
  sequence or client event time (its number is not known when the posting command is built, and the
  approval may come days later).
  """
  @spec damaged_on_receipt() :: String.t()
  def damaged_on_receipt, do: @damaged_on_receipt

  @doc "The line cap."
  @spec max_lines() :: pos_integer()
  def max_lines, do: @max_lines

  @doc """
  Parses `body`. `mode` is `:create` (kind required) or `{:replace, kind}` (kind optional, but it must
  equal the document's). Returns `{:ok, %{kind: kind, header: map, lines: [map]}}`; lines carry their
  `line_no` (position, 1..n).
  """
  @spec parse(term(), :create | {:replace, String.t()}) :: {:ok, map()} | refusal()
  def parse(body, mode) when is_map(body) and not is_struct(body) do
    with {:ok, kind} <- kind(body, mode),
         spec = Kinds.get(kind),
         :ok <- allowed(body, spec),
         :ok <- required(body, spec),
         :ok <- commission_required(body, spec),
         {:ok, header} <- header(body, spec),
         header = commission_header(header, spec),
         :ok <- reason_other(header, spec),
         {:ok, event_time} <- event_time(body["event_time"]),
         {:ok, raw_lines} <- raw_lines(body["lines"]),
         {:ok, lines} <- lines(raw_lines, kind),
         header = Map.put(header, "event_time", event_time),
         :ok <- sides_differ(spec, header) do
      {:ok, %{kind: kind, header: header, lines: lines}}
    end
  end

  def parse(_body, _mode), do: refuse("field_invalid", %{"field" => "body"})

  # -- kind ---------------------------------------------------------------------------------------

  defp kind(body, :create) do
    case Map.fetch(body, "kind") do
      {:ok, kind} when is_binary(kind) -> known_kind(kind)
      {:ok, _other} -> refuse("unknown_kind")
      :error -> refuse("field_required", %{"field" => "kind"})
    end
  end

  defp kind(body, {:replace, current}) do
    case Map.fetch(body, "kind") do
      :error -> {:ok, current}
      {:ok, ^current} -> {:ok, current}
      {:ok, _other} -> refuse("unknown_kind")
    end
  end

  defp known_kind(kind) do
    if Kinds.get(kind), do: {:ok, kind}, else: refuse("unknown_kind")
  end

  defp allowed(body, spec) do
    case body
         |> Map.keys()
         |> Enum.reject(&(&1 in ["kind", "lines" | spec.header_keys ++ Kinds.flags(spec.kind)]))
         |> Enum.sort() do
      [] -> :ok
      [key | _] -> refuse("field_not_allowed", %{"field" => printable(key)})
    end
  end

  defp required(body, spec) do
    case Enum.find(spec.required ++ ["lines"], &(not Map.has_key?(body, &1))) do
      nil -> :ok
      key -> refuse("field_required", %{"field" => key})
    end
  end

  # REQ-776: the commission of the write-off is optional as a whole; when one of its four keys is
  # given, the order number, the order date and the chair are all required (the order that
  # appointed the commission names all three).
  defp commission_required(body, %{kind: "write_off"}) do
    if Enum.any?(Kinds.commission_keys("write_off"), &Map.has_key?(body, &1)) do
      case Enum.find(Kinds.commission_header_keys("write_off"), &(not Map.has_key?(body, &1))) do
        nil -> :ok
        key -> refuse("field_required", %{"field" => key})
      end
    else
      :ok
    end
  end

  defp commission_required(_body, _spec), do: :ok

  # REQ-776: a commission that is given without a member list carries an EMPTY list, so the
  # versioned content of the document holds the commission keys exactly as the view shows them
  # (the view reads the list from the rows of the child type, and a commission without members
  # has none).
  defp commission_header(header, %{kind: "write_off"}) do
    if Map.has_key?(header, "commission_chair_id") and
         not Map.has_key?(header, "commission_member_ids") do
      Map.put(header, "commission_member_ids", [])
    else
      header
    end
  end

  defp commission_header(header, _spec), do: header

  # -- header -------------------------------------------------------------------------------------

  defp header(body, spec) do
    Enum.reduce_while(
      (spec.header_keys ++ Kinds.flags(spec.kind)) -- ["event_time"],
      {:ok, %{}},
      fn key, {:ok, acc} ->
        case Map.fetch(body, key) do
          :error -> {:cont, {:ok, acc}}
          {:ok, value} -> header_value(key, value, acc, spec)
        end
      end
    )
  end

  # A write-off reason `other` needs a reason text (REQ-715).
  defp reason_other(%{"reason_code" => "other"} = header, %{kind: "write_off"}) do
    if Map.has_key?(header, "reason_text"), do: :ok, else: refuse("reason_invalid")
  end

  defp reason_other(_header, _spec), do: :ok

  # Last check of a two-sided kind (REQ-721): the from and the to side must differ in at least one
  # of org unit, location and responsible. Ids are canonical lowercase uuid text, so text equality
  # is exact.
  defp sides_differ(spec, header) do
    case Kinds.sides(spec, header) do
      {nil, _to} -> :ok
      {same, same} -> refuse("sides_equal")
      {_from, _to} -> :ok
    end
  end

  # T-3096: the receipt's flag "inspection" (a boolean): the receipt waits for the inspection of the
  # goods, so it starts no posting instance of its own at issue (the composite posts it).
  defp header_value("inspection", value, acc, _spec) when is_boolean(value),
    do: {:cont, {:ok, Map.put(acc, "inspection", value)}}

  defp header_value("inspection", _value, _acc, _spec),
    do: {:halt, refuse("field_invalid", %{"field" => "inspection"})}

  defp header_value("reason_code", value, acc, _spec) do
    if value in @write_off_reasons,
      do: {:cont, {:ok, Map.put(acc, "reason_code", value)}},
      else: {:halt, refuse("reason_invalid")}
  end

  defp header_value("reason_text", value, acc, spec) do
    case reason_text(value) do
      {:ok, text} -> {:cont, {:ok, Map.put(acc, "reason_text", text)}}
      :error when spec.kind == "write_off" -> {:halt, refuse("reason_invalid")}
      :error -> {:halt, refuse("field_invalid", %{"field" => "reason_text"})}
    end
  end

  # REQ-776: the number of the order of the head that appointed the commission: 1..100
  # characters, NFC. The byte bound comes before the character count.
  defp header_value("commission_order_number", value, acc, _spec) when is_binary(value) do
    text = String.valid?(value) && :unicode.characters_to_nfc_binary(value)

    if is_binary(text) and byte_size(text) <= @commission_order_number_max_bytes and
         String.length(text) in 1..@commission_order_number_max,
       do: {:cont, {:ok, Map.put(acc, "commission_order_number", text)}},
       else: {:halt, refuse("field_invalid", %{"field" => "commission_order_number"})}
  end

  # REQ-776: the date of that order, `YYYY-MM-DD`, year 2000..2100 (the same real-date rule the
  # receipt date uses).
  defp header_value("commission_order_date", value, acc, _spec) do
    case received_on_text(value) do
      {:ok, text} -> {:cont, {:ok, Map.put(acc, "commission_order_date", text)}}
      :error -> {:halt, refuse("field_invalid", %{"field" => "commission_order_date"})}
    end
  end

  # REQ-776: the chair of the commission, an employee.
  defp header_value("commission_chair_id", value, acc, _spec) do
    case uuid(value) do
      {:ok, id} -> {:cont, {:ok, Map.put(acc, "commission_chair_id", id)}}
      :error -> {:halt, refuse("field_invalid", %{"field" => "commission_chair_id"})}
    end
  end

  # REQ-776: the members of the commission: distinct employees, at most 500, and the chair is not
  # one of them (the chair is parsed before the list, so it is already in the accumulator).
  defp header_value("commission_member_ids", value, acc, _spec) do
    case member_ids(value) do
      {:ok, ids} ->
        if Map.get(acc, "commission_chair_id") in ids,
          do: {:halt, refuse("field_invalid", %{"field" => "commission_member_ids"})},
          else: {:cont, {:ok, Map.put(acc, "commission_member_ids", ids)}}

      :error ->
        {:halt, refuse("field_invalid", %{"field" => "commission_member_ids"})}
    end
  end

  defp header_value(key, value, acc, spec)
       when key not in ["note", "supplier_document_ref", "received_on"] do
    if key in spec.id_keys do
      case uuid(value) do
        {:ok, id} -> {:cont, {:ok, Map.put(acc, key, id)}}
        :error -> {:halt, refuse("field_invalid", %{"field" => key})}
      end
    else
      {:halt, refuse("field_invalid", %{"field" => key})}
    end
  end

  defp header_value("supplier_document_ref", value, acc, _spec) when is_binary(value) do
    ref = String.valid?(value) && :unicode.characters_to_nfc_binary(value)

    if is_binary(ref) and String.length(ref) in 1..@ref_max,
      do: {:cont, {:ok, Map.put(acc, "supplier_document_ref", ref)}},
      else: {:halt, refuse("field_invalid", %{"field" => "supplier_document_ref"})}
  end

  defp header_value("received_on", value, acc, _spec) do
    case received_on_text(value) do
      {:ok, text} -> {:cont, {:ok, Map.put(acc, "received_on", text)}}
      :error -> {:halt, refuse("field_invalid", %{"field" => "received_on"})}
    end
  end

  defp header_value("note", value, acc, _spec) when is_binary(value) do
    note = :unicode.characters_to_nfc_binary(value)

    if String.valid?(value) and is_binary(note) and byte_size(note) <= @note_max,
      do: {:cont, {:ok, Map.put(acc, "note", note)}},
      else: {:halt, refuse("field_invalid", %{"field" => "note"})}
  end

  defp header_value(key, _value, _acc, _spec),
    do: {:halt, refuse("field_invalid", %{"field" => key})}

  @doc """
  A real receipt date: `YYYY-MM-DD`, a valid date, year 2000..2100 (REQ-714). Shared with the opening
  document (REQ-725) so there is one definition.
  """
  @spec received_on_text(term()) :: {:ok, String.t()} | :error
  def received_on_text(value) when is_binary(value) do
    with true <- Regex.match?(@received_on, value),
         {:ok, date} <- Date.from_iso8601(value),
         true <- date.year in 2000..2100 do
      {:ok, value}
    else
      _bad -> :error
    end
  end

  def received_on_text(_other), do: :error

  defp reason_text(value) when is_binary(value) do
    text = String.valid?(value) && :unicode.characters_to_nfc_binary(value)

    if is_binary(text) and String.trim(text) != "" and String.length(text) <= @reason_text_max,
      do: {:ok, text},
      else: :error
  end

  defp reason_text(_other), do: :error

  # REQ-776: the member list of the commission: distinct employee ids, at most 500. The ids are
  # CAST FIRST (an id is canonical lowercase text, so the same id in two cases is the same id) and
  # the duplicates are refused on the cast ids, not on the raw text. The list is sorted, so the
  # versioned content of the document holds the members in the order the view shows them.
  defp member_ids(value) when is_list(value) do
    if length(value) <= @commission_max_members do
      value
      |> Enum.reduce_while({:ok, []}, fn item, {:ok, acc} ->
        case uuid(item) do
          {:ok, id} -> {:cont, {:ok, [id | acc]}}
          :error -> {:halt, :error}
        end
      end)
      |> case do
        {:ok, ids} ->
          ids = Enum.reverse(ids)
          if length(Enum.uniq(ids)) == length(ids), do: {:ok, Enum.sort(ids)}, else: :error

        :error ->
          :error
      end
    else
      :error
    end
  end

  defp member_ids(_other), do: :error

  @doc "Canonical lowercase uuid text of a binary, else `:error`."
  @spec uuid(term()) :: {:ok, String.t()} | :error
  def uuid(value) when is_binary(value), do: Ecto.UUID.cast(value)
  def uuid(_other), do: :error

  @doc "UTC text without fraction of an ISO 8601 time with an offset, else `:error`."
  @spec parse_event_time(term()) :: {:ok, DateTime.t()} | :error
  def parse_event_time(text) when is_binary(text) do
    with {:ok, at, _offset} <- DateTime.from_iso8601(text),
         true <- at.year in 2000..2100 do
      {:ok, DateTime.truncate(at, :second)}
    else
      _bad -> :error
    end
  end

  def parse_event_time(_other), do: :error

  defp event_time(text) do
    case parse_event_time(text) do
      {:ok, at} -> {:ok, DateTime.to_iso8601(at)}
      :error -> refuse("event_time_invalid")
    end
  end

  # -- lines --------------------------------------------------------------------------------------

  defp raw_lines(lines) when is_list(lines) do
    if length(lines) in 1..@max_lines,
      do: {:ok, lines},
      else: refuse("lines_count")
  end

  defp raw_lines(_other), do: refuse("field_invalid", %{"field" => "lines"})

  defp lines(raw, kind) do
    raw
    |> Enum.with_index(1)
    |> Enum.reduce_while({:ok, []}, fn {line, no}, {:ok, acc} ->
      case line(line, no, kind) do
        {:ok, parsed} -> {:cont, {:ok, [parsed | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp line(line, no, kind) when is_map(line) and not is_struct(line) do
    with :ok <- line_allowed(line, no, kind),
         :ok <- line_required(line, no),
         {:ok, ids} <- line_ids(line, no),
         {:ok, quantity} <- quantity(line["quantity"], no),
         :ok <- price_with_rate(line, no, kind),
         {:ok, prices} <- prices(line, no),
         {:ok, rate} <- vat_rate(line, no) do
      {:ok,
       ids
       |> Map.merge(prices)
       |> Map.merge(rate)
       |> Map.put("line_no", no)
       |> Map.put("quantity", quantity)}
    end
  end

  defp line(_line, no, _kind), do: refuse("field_invalid", %{"field" => "lines", "line_no" => no})

  defp line_allowed(line, no, kind) do
    allowed = @line_keys ++ Map.get(@line_extra, kind, [])

    case line |> Map.keys() |> Enum.reject(&(&1 in allowed)) |> Enum.sort() do
      [] -> :ok
      [key | _] -> refuse("field_not_allowed", %{"field" => printable(key), "line_no" => no})
    end
  end

  defp line_required(line, no) do
    case Enum.find(@line_required, &(not Map.has_key?(line, &1))) do
      nil -> :ok
      key -> refuse("field_required", %{"field" => key, "line_no" => no})
    end
  end

  # REQ-778: an issue line carries the price and the VAT rate together or not at all.
  defp price_with_rate(line, no, "issue") do
    case {Map.has_key?(line, "unit_price"), Map.has_key?(line, "vat_rate")} do
      {true, false} -> refuse("field_required", %{"field" => "vat_rate", "line_no" => no})
      {false, true} -> refuse("field_required", %{"field" => "unit_price", "line_no" => no})
      _ -> :ok
    end
  end

  defp price_with_rate(_line, _no, _kind), do: :ok

  # `line_allowed/3` has already refused the key on every kind but the issue.
  defp vat_rate(line, no) do
    case Map.fetch(line, "vat_rate") do
      :error ->
        {:ok, %{}}

      {:ok, rate} when rate in @vat_rates ->
        {:ok, %{"vat_rate" => rate}}

      {:ok, _other} ->
        refuse("field_invalid", %{"field" => "vat_rate", "line_no" => no})
    end
  end

  defp line_ids(line, no) do
    Enum.reduce_while(["catalog_item_id", "catalog_uom_id", "catalog_lot_id"], {:ok, %{}}, fn key,
                                                                                              {:ok,
                                                                                               acc} ->
      case Map.fetch(line, key) do
        :error ->
          {:cont, {:ok, acc}}

        {:ok, value} ->
          case uuid(value) do
            {:ok, id} -> {:cont, {:ok, Map.put(acc, key, id)}}
            :error -> {:halt, refuse("field_invalid", %{"field" => key, "line_no" => no})}
          end
      end
    end)
  end

  defp quantity(text, no) do
    case quantity_text(text) do
      {:ok, value} -> {:ok, value}
      :error -> refuse("quantity_invalid", %{"line_no" => no})
    end
  end

  @doc "A quantity text: greater than zero, at most 9 decimals, returned with exactly 9 decimals."
  @spec quantity_text(term()) :: {:ok, String.t()} | :error
  def quantity_text(text) when is_binary(text) do
    if Regex.match?(@quantity, text) and Decimal.gt?(Decimal.new(text), 0),
      do: {:ok, text |> Decimal.new() |> Decimal.round(9) |> Decimal.to_string(:normal)},
      else: :error
  end

  def quantity_text(_other), do: :error

  @signed_quantity ~r/\A-?(0|[1-9][0-9]{0,14})(\.[0-9]{1,9})?\z/

  @doc """
  REQ-836: like `quantity_text/1` but a negative quantity is accepted and zero (also `-0`, `-0.000`) is
  not. Used by the opening balance only, on a tenant that allows negative balances.
  """
  @spec signed_quantity_text(term()) :: {:ok, String.t()} | :error
  def signed_quantity_text(text) when is_binary(text) do
    if Regex.match?(@signed_quantity, text) and not Decimal.eq?(Decimal.new(text), 0),
      do: {:ok, text |> Decimal.new() |> Decimal.round(9) |> Decimal.to_string(:normal)},
      else: :error
  end

  def signed_quantity_text(_other), do: :error

  defp prices(line, no) do
    Enum.reduce_while(~w(unit_price line_value), {:ok, %{}}, fn key, {:ok, acc} ->
      case Map.fetch(line, key) do
        :error ->
          {:cont, {:ok, acc}}

        {:ok, text} ->
          case price_text(text) do
            {:ok, value} -> {:cont, {:ok, Map.put(acc, key, value)}}
            :error -> {:halt, refuse("price_invalid", %{"field" => key, "line_no" => no})}
          end
      end
    end)
  end

  @doc "A unit price or line value text: not negative (zero accepted), at most 9 decimals, 9 decimals back."
  @spec price_text(term()) :: {:ok, String.t()} | :error
  def price_text(text) when is_binary(text) do
    if Regex.match?(@quantity, text),
      do: {:ok, text |> Decimal.new() |> Decimal.round(9) |> Decimal.to_string(:normal)},
      else: :error
  end

  def price_text(_other), do: :error

  defp refuse(reason, extras \\ %{}), do: {:error, {reason, extras}}

  # A key name from the body is echoed only when it is short printable text.
  defp printable(key) when is_binary(key) do
    if String.printable?(key) and byte_size(key) <= 64, do: key, else: "?"
  end

  defp printable(_key), do: "?"
end
