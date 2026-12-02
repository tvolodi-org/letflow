defmodule Letflow.Modules.Stock.Documents.InspectionShape do
  @moduledoc """
  T-3453 (owner D-222 option B): the pure shape check of the body of `POST /inspections`. No database,
  no clock. Same refusal style as `Letflow.Modules.Stock.Documents.Shape`: `{:error, {reason, extras}}`,
  a supplied value never echoed.

  Required keys: `receipt_document_id` and `lines`; optional: `note` (at most 500 bytes). Each line has
  exactly `line_no` (the line number of the receipt) and `damaged_quantity`, a decimal string, 0 or
  more, at most 9 decimals, returned with exactly 9 decimals. Everything the server takes from the
  receipt (org unit, version, item, unit, lot, received quantity) is `field_not_allowed`. Whether the
  lines fit the receipt is `Letflow.Modules.Stock.Documents.Checks.inspection/2`.

  At most `Letflow.Modules.Stock.Documents.ReceiptDamage.max_damaged_lines/0` (47) lines may have a
  damaged quantity above zero (T-3095): the write-off of an inspection is written by one bounded
  handler call, so an inspection it could not hold is refused when it is saved, not later at the
  step. The refusal is `field_invalid` on `damaged_quantity`, with the `line_no` of the first line
  over the limit.

  Order of refusals: `field_not_allowed`, `field_required`, `field_invalid` (receipt id, note),
  `lines_count`, then per line `field_invalid` / `field_not_allowed` / `quantity_invalid`, then
  `line_duplicate`, then the damaged-lines limit.
  """

  alias Letflow.Modules.Stock.Documents.QuickCountShape
  alias Letflow.Modules.Stock.Documents.ReceiptDamage
  alias Letflow.Modules.Stock.Documents.Shape

  @required ~w(receipt_document_id lines)
  @keys @required ++ ["note"]
  @line_keys ~w(line_no damaged_quantity)
  # byte bounds first (INV-8): checked before any per-character or parser work
  @note_max_bytes 500
  @quantity_max_bytes 25
  @quantity ~r/\A(0|[1-9][0-9]{0,14})(\.[0-9]{1,9})?\z/

  @type parsed :: %{receipt_document_id: String.t(), note: String.t() | nil, lines: [map()]}

  @doc "Parses `body`; see the moduledoc."
  @spec parse(term()) :: {:ok, parsed()} | {:error, {String.t(), map()}}
  def parse(body) when is_map(body) and not is_struct(body) do
    with :ok <- allowed(body, @keys, %{}),
         :ok <- required(body),
         {:ok, receipt_id} <- receipt_id(body["receipt_document_id"]),
         {:ok, note} <- note(Map.fetch(body, "note")),
         {:ok, lines} <- lines(body["lines"]),
         :ok <- damaged_limit(lines) do
      {:ok, %{receipt_document_id: receipt_id, note: note, lines: lines}}
    end
  end

  def parse(_body), do: refuse("field_invalid", %{"field" => "body"})

  defp allowed(map, keys, extras) do
    if Enum.all?(Map.keys(map), &(&1 in keys)),
      do: :ok,
      else: refuse("field_not_allowed", extras)
  end

  defp required(body) do
    case Enum.find(@required, &(not Map.has_key?(body, &1))) do
      nil -> :ok
      key -> refuse("field_required", %{"field" => key})
    end
  end

  defp receipt_id(value) do
    case Shape.uuid(value) do
      {:ok, id} -> {:ok, id}
      :error -> refuse("field_invalid", %{"field" => "receipt_document_id"})
    end
  end

  defp note(:error), do: {:ok, nil}

  defp note({:ok, value}) when is_binary(value) and byte_size(value) <= @note_max_bytes do
    case String.valid?(value) && :unicode.characters_to_nfc_binary(value) do
      text when is_binary(text) -> {:ok, text}
      _invalid -> refuse("field_invalid", %{"field" => "note"})
    end
  end

  defp note(_other), do: refuse("field_invalid", %{"field" => "note"})

  defp lines(raw) when is_list(raw) and raw != [] do
    if length(raw) > Shape.max_lines(),
      do: refuse("lines_count"),
      else: parse_lines(raw)
  end

  defp lines(_other), do: refuse("lines_count")

  defp parse_lines(raw) do
    raw
    |> Enum.reduce_while({:ok, [], MapSet.new()}, fn item, {:ok, acc, seen} ->
      case line(item) do
        {:ok, %{"line_no" => no} = line} ->
          if MapSet.member?(seen, no),
            do: {:halt, refuse("line_duplicate", %{"line_no" => no})},
            else: {:cont, {:ok, [line | acc], MapSet.put(seen, no)}}

        error ->
          {:halt, error}
      end
    end)
    |> case do
      {:ok, acc, _seen} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp damaged_limit(lines) do
    lines
    |> Enum.reject(&Decimal.eq?(Decimal.new(&1["damaged_quantity"]), 0))
    |> Enum.at(ReceiptDamage.max_damaged_lines())
    |> case do
      nil -> :ok
      %{"line_no" => no} -> quantity_over_limit(no)
    end
  end

  defp quantity_over_limit(no),
    do: refuse("field_invalid", %{"field" => "damaged_quantity", "line_no" => no})

  defp line(%{"line_no" => no} = line) when is_integer(no) and no > 0 do
    with :ok <- allowed(line, @line_keys, %{"line_no" => no}),
         {:ok, damaged} <- quantity(line["damaged_quantity"], no) do
      {:ok, %{"line_no" => no, "damaged_quantity" => damaged}}
    end
  end

  defp line(_other), do: refuse("field_invalid", %{"field" => "lines"})

  defp quantity(text, no) when is_binary(text) and byte_size(text) <= @quantity_max_bytes do
    if Regex.match?(@quantity, text),
      do: {:ok, text |> Decimal.new() |> QuickCountShape.decimal_text()},
      else: quantity(nil, no)
  end

  defp quantity(_other, no),
    do: refuse("quantity_invalid", %{"field" => "damaged_quantity", "line_no" => no})

  defp refuse(reason, extras \\ %{}), do: {:error, {reason, extras}}
end
