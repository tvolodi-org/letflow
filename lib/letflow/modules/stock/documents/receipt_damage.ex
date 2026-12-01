defmodule Letflow.Modules.Stock.Documents.ReceiptDamage do
  @moduledoc """
  T-3095 (owner decisions D-205 / D-222 / D-228): what the write-off of a damaged receipt holds.
  Pure: no database, no clock. `plan/3` takes the SAVED versions of the receipt and of its
  inspection, as `Letflow.Entities.HandlerWrites.read_document_version/3` answers them, and the
  event time of the write-off.

  Both versions must be the issued, current version of a document of their kind, and the inspection
  must name exactly this receipt version and file under the same org unit. Each damaged inspection
  line (`damaged_quantity` above zero) must be a receipt line (same line number, item, unit and
  lot) named once, with no more damaged than received. The item, unit and lot come from the
  receipt; the quantity is the inspection's. Any mismatch is `:error`.

  `{:ok, :nothing}` when no line is damaged. Else `{:ok, %{header, lines}}`: the string-keyed header
  (the receipt's destination org unit, location and responsible, the fixed reason
  `Letflow.Modules.Stock.Documents.Shape.damaged_on_receipt/0`) and the lines, numbered 1..n in
  receipt order, in the shape of a saved `write_off` document.
  """

  alias Letflow.Modules.Stock.Documents.Shape

  # One handler call has 49 writes: the document, its header and one record per damaged line.
  @max_damaged_lines 47
  # byte bound before the decimal parse (INV-8)
  @quantity_max_bytes 25
  @identity ~w(catalog_item_id catalog_uom_id catalog_lot_id)

  @doc """
  The most damaged lines one write-off can hold: what is left of the platform's 49 writes per
  handler call after the document and its header. `InspectionShape` refuses an inspection with more.
  """
  @spec max_damaged_lines() :: pos_integer()
  def max_damaged_lines, do: @max_damaged_lines

  @spec plan(map(), map(), String.t()) ::
          {:ok, :nothing | %{header: map(), lines: [map()]}} | :error
  def plan(receipt, inspection, event_time) do
    with {:ok, received} <- issued_content(receipt, "stock_receipt"),
         {:ok, inspected} <- issued_content(inspection, "stock_inspection"),
         :ok <- of_this_receipt(receipt, inspection, inspected.header),
         {:ok, damaged} <- damaged_lines(received.lines, inspected.lines) do
      case damaged do
        [] -> {:ok, :nothing}
        lines -> write_off(receipt, received.header, lines, event_time)
      end
    end
  end

  defp issued_content(
         %{
           "type_key" => type_key,
           "status" => "issued",
           "current" => true,
           "content" => %{"header" => %{} = header, "lines" => lines}
         },
         type_key
       )
       when is_list(lines),
       do: {:ok, %{header: header, lines: lines}}

  defp issued_content(_version, _type_key), do: :error

  defp of_this_receipt(receipt, inspection, header) do
    if header["receipt_document_id"] == receipt["document_id"] and
         header["receipt_version_no"] == receipt["version_no"] and
         inspection["issuing_org_unit_id"] == receipt["issuing_org_unit_id"],
       do: :ok,
       else: :error
  end

  defp damaged_lines(received, inspected) do
    by_no = Map.new(received, &{&1["line_no"], &1})
    numbers = Enum.map(inspected, &line_no/1)

    if Enum.uniq(numbers) == numbers do
      inspected
      |> Enum.reduce_while({:ok, []}, fn line, {:ok, acc} ->
        case damaged_line(line, Map.get(by_no, line_no(line))) do
          :undamaged -> {:cont, {:ok, acc}}
          {:ok, damaged} -> {:cont, {:ok, [damaged | acc]}}
          :error -> {:halt, :error}
        end
      end)
      |> case do
        {:ok, acc} -> {:ok, Enum.sort_by(acc, & &1["line_no"])}
        :error -> :error
      end
    else
      :error
    end
  end

  defp line_no(%{"line_no" => no}), do: no
  defp line_no(_line), do: nil

  defp damaged_line(%{} = line, received) do
    with {:ok, damaged} <- quantity(line["damaged_quantity"]) do
      cond do
        Decimal.eq?(damaged, 0) -> :undamaged
        same_line?(line, received, damaged) -> {:ok, taken(received, line["damaged_quantity"])}
        true -> :error
      end
    end
  end

  defp damaged_line(_line, _received), do: :error

  defp same_line?(line, %{} = received, damaged) do
    Enum.all?(@identity, &(line[&1] == received[&1])) and
      match?({:ok, _}, quantity(received["quantity"])) and
      Decimal.compare(damaged, Decimal.new(received["quantity"])) != :gt
  end

  defp same_line?(_line, _received, _damaged), do: false

  defp taken(received, damaged_text) do
    received
    |> Map.take(["line_no" | @identity])
    |> Map.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.put("quantity", damaged_text)
  end

  defp quantity(text) when is_binary(text) and byte_size(text) <= @quantity_max_bytes do
    case Shape.price_text(text) do
      {:ok, canonical} -> {:ok, Decimal.new(canonical)}
      :error -> :error
    end
  end

  defp quantity(_other), do: :error

  defp write_off(receipt, header, lines, event_time) do
    unit = receipt["issuing_org_unit_id"]
    %{"location_id" => location, "responsible_id" => responsible} = Map.merge(blank(), header)

    if is_binary(unit) and header["org_unit_id"] == unit and is_binary(location) and
         is_binary(responsible) do
      {:ok,
       %{
         header: %{
           "org_unit_id" => unit,
           "location_id" => location,
           "responsible_id" => responsible,
           "event_time" => event_time,
           "reason_code" => Shape.damaged_on_receipt()
         },
         lines: lines |> Enum.with_index(1) |> Enum.map(fn {l, n} -> %{l | "line_no" => n} end)
       }}
    else
      :error
    end
  end

  defp blank, do: %{"location_id" => nil, "responsible_id" => nil}
end
