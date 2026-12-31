defmodule Letflow.Modules.Assets.Responsible do
  @moduledoc """
  The single read point for "the material responsible employee of an asset" (GH #3894 family,
  phase C item C12; spec `docs/assets/asset-workflow-documents.md` section 9).

  The asset card holds no responsible person: that lives in the asset register, the documents of
  module assets that put the card in and take it out of it. This function reads those documents
  (their records, not the ledger: the sweep has no request to authorize a ledger read) and
  answers the employee that is material responsible for the card now.

  The documents that name a card, and what each of them means for the register:

  | document | to side | meaning |
  |---|---|---|
  | commission (C10) | `material_responsible_id` | the card enters the register |
  | change (C11) | `to_material_responsible_id` | the responsible person changes |
  | hand over (C11) | `to_material_responsible_id` | the card moves to another unit or location |
  | write off (C11) | none | the card leaves the register |

  Only a POSTED document counts, and only while it is not reversed: a document with an
  `assets_posting_mark` of the mark `posted` and no mark `reversed` is live, a reversed document
  is not (decision 0073: a posted document is corrected only by a reversal).

  The answer is therefore:

  * a card a live write off names is not in the register: `:none`;
  * a card a live commission, change or hand over names: the to side of the LATEST of them (the
    latest posting wins), or `:none` when that side names no employee;
  * a card no live document names (never commissioned, or its commission was reversed): `:none`.

  The tenant comes only from `prefix` (INV-1): every query is prefixed. Never raises (INV-8): a
  tenant that cannot be read answers `:none`.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Assets.Documents.Posting
  alias Letflow.Repo

  # The document families of the register, each with the field that names the material
  # responsible on the TO side; the write off has no to side (it takes the card out).
  @families %{
    "assets_commission" => %{line: "assets_commission_line", side: "material_responsible_id"},
    "assets_change" => %{line: "assets_change_line", side: "to_material_responsible_id"},
    "assets_handover" => %{line: "assets_handover_line", side: "to_material_responsible_id"},
    "assets_writeoff" => %{line: "assets_writeoff_line", side: nil}
  }

  @writeoff "assets_writeoff"

  @doc """
  `{:ok, org_employee_record_id}` or `:none`. The tenant comes only from `prefix` (INV-1).
  """
  @spec employee_id(String.t(), String.t()) :: {:ok, String.t()} | :none
  def employee_id(prefix, card_id) when is_binary(prefix) and is_binary(card_id) do
    case register(prefix, card_id) do
      {:ok, employee_id} -> {:ok, employee_id}
      :none -> :none
    end
  end

  def employee_id(_prefix, _card_id), do: :none

  # The register of the card: the live documents that name it, newest posting first.
  defp register(prefix, card_id) do
    case headers_naming(prefix, card_id) do
      [] ->
        :none

      headers ->
        marks = Posting.marks(prefix, document_ids(headers))

        live =
          for {type, record_id, fields} <- headers,
              doc_marks = Map.get(marks, document_id(fields), %{}),
              is_map(Map.get(doc_marks, "posted")),
              not Map.has_key?(doc_marks, "reversed"),
              do: {Map.get(doc_marks, "posted").at, record_id, type, fields}

        cond do
          live == [] ->
            :none

          Enum.any?(live, fn {_at, _id, type, _fields} -> type == @writeoff end) ->
            # a live write off takes the card out of the register
            :none

          true ->
            latest(live)
        end
    end
  end

  defp document_id(fields), do: Map.get(fields, "document_id")

  # The document ids of the headers (the ones that name no document are left out).
  defp document_ids(headers) do
    headers
    |> Enum.map(fn {_type, _record_id, fields} -> document_id(fields) end)
    |> Enum.reject(&is_nil/1)
  end

  # The newest posting wins; the record id breaks a tie (two postings in the same microsecond).
  # The comparison is on the microseconds, not on the DateTime struct: a struct comparison is not
  # chronological (it reads the microsecond before the second).
  defp latest(live) do
    {_at, _record_id, type, fields} =
      Enum.max_by(live, fn {at, id, _t, _f} -> {DateTime.to_unix(at, :microsecond), id} end)

    case side(type) do
      nil ->
        # the write off: the card is not in the register
        :none

      field ->
        case Map.get(fields, field) do
          id when is_binary(id) and id != "" -> {:ok, id}
          _none -> :none
        end
    end
  end

  defp side(type) do
    case Map.get(@families, type) do
      %{side: side} -> side
      _none -> nil
    end
  end

  # The header records of the documents whose lines name the card: `{type, record_id, fields}`.
  defp headers_naming(prefix, card_id) do
    line_types = @families |> Map.values() |> Enum.map(& &1.line)
    header_types = Map.keys(@families)

    header_ids =
      Repo.all(
        from(l in Latest,
          where:
            l.entity_type in ^line_types and not l.deleted and
              fragment("?->>'asset_id' = ?", l.field_values, ^card_id),
          select: fragment("?->>'header_id'", l.field_values)
        ),
        prefix: prefix
      )

    # a header id that is no uuid names no header (nothing raises on it)
    uuids = for id <- header_ids, {:ok, uuid} <- [Ecto.UUID.cast(id)], do: uuid

    Repo.all(
      from(h in Latest,
        where: h.entity_type in ^header_types and not h.deleted and h.record_id in ^uuids,
        select: {h.entity_type, h.record_id, h.field_values}
      ),
      prefix: prefix
    )
  end
end
