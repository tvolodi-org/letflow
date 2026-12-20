defmodule Letflow.Entities.OpeningLineImport do
  @moduledoc """
  The shared part of the opening-line import of two modules (the stock and the assets module).

  Both modules write the lines of a DRAFT opening document from an xlsx file, and both do it the
  same way: find the header by the field pair of its external-ref system, resolve the reference
  cells of the row, refuse a header that is not a draft opening of this tenant, refuse a row whose
  org unit is not the header's, and write the line under the document lock. The owner read the two
  copies as one import written twice (T-4819) and asked for one implementation.

  This module holds that part and nothing else. What stays with the module: the reference cells and
  how each of them is read (the owning module's `lookup_by_external_ref/4`), the shape of the line
  (the module's own rules) and the write (the module's own documents context). The module names no
  module: a file outside `lib/letflow/modules/` may not reference a module subdir (decision 0039 D3),
  so the caller passes those parts in.

  ## The call

      row(prefix, entry, ctx, spec)

  `entry` is the row the core import route reads (`entity_type`, `external_ref`, `field_values`),
  `ctx` carries the actor and the dry-run flag. `spec` is the module's part:

    * `:header_entity_type` - the entity type of the header ("stock_opening", "assets_opening");
    * `:refs` - the reference cells of the row, in the order their refusals are named: a list of
      `{cell, resolver, required}`, where the resolver reads the target of the cell
      (`(prefix, system, cell) -> {:ok, %{"record_id" => id, "active" => bool}} | {:error, :not_found}`);
    * `:fetch_document` - `(prefix, document_id) -> {:ok, document}` of the owning module;
    * `:upsert_line` - `(prefix, document_id, line, actor_id) -> {:ok, {line_id, outcome}}`;
    * `:build_line` - `(prefix, cells, resolved, document, ref) -> {:ok, line} | {:error, reason}`,
      the module's own shape rules.

  ## The refusals (the first one wins, and nothing is written before it)

    * `{:reference_not_found, field}` - the header, or a reference cell, names nothing in this tenant
      (a record id, another tenant's record and a non-text cell all answer the same);
    * `{:reference_inactive, field}` - the target exists but is retired;
    * `:document_not_draft` - the header's document is issued;
    * `:org_unit_mismatch` - the row's org unit is not the header's.

  `ctx.dry_run` is accepted and unused: the core owns the rollback.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.ExternalRef
  alias Letflow.Entities.Record.Latest
  alias Letflow.Repo

  @typedoc "Reads the target of a reference cell of the row."
  @type resolver :: (String.t(), String.t(), String.t() -> {:ok, map()} | {:error, :not_found})

  @typedoc "The module's own parts of the import."
  @type spec :: %{
          required(:header_entity_type) => String.t(),
          required(:refs) => [{String.t(), resolver(), boolean()}],
          required(:fetch_document) => (String.t(), String.t() -> {:ok, map()} | term()),
          required(:upsert_line) => (String.t(), String.t(), map(), String.t() ->
                                       {:ok, {Ecto.UUID.t(), atom()}}),
          required(:build_line) => (String.t(), map(), map(), map(), ExternalRef.t() ->
                                      {:ok, map()} | {:error, term()})
        }

  @spec row(String.t(), map(), map(), spec()) ::
          {:ok, %{record_id: Ecto.UUID.t(), outcome: atom()}} | {:error, term()}
  def row(prefix, %{external_ref: %ExternalRef{} = ref} = entry, ctx, spec)
      when is_binary(prefix) do
    cells = entry.field_values

    with {:ok, header} <- find_header(prefix, cells, ref.system, spec.header_entity_type),
         {:ok, resolved} <- resolve(prefix, cells, ref.system, spec.refs),
         {:ok, document} <- fetch_document(prefix, header, spec),
         :ok <- draft(document),
         :ok <- same_unit(document, Map.get(resolved, "org_unit_id")),
         {:ok, line} <- spec.build_line.(prefix, cells, resolved, document, ref),
         {:ok, {line_id, outcome}} <-
           spec.upsert_line.(prefix, header["document_id"], line, ctx.actor_id) do
      {:ok, %{record_id: line_id, outcome: outcome}}
    end
  end

  # -- the header -------------------------------------------------------------------------------

  defp find_header(prefix, cells, system, entity_type) do
    case cells["header_id"] do
      cell when is_binary(cell) ->
        query =
          from(r in Latest,
            where:
              r.entity_type == ^entity_type and not r.deleted and
                fragment("?->>'external_ref_system' = ?", r.field_values, ^system) and
                fragment("?->>'external_ref_id' = ?", r.field_values, ^cell),
            order_by: [asc: r.record_id],
            select: r.field_values,
            limit: 1
          )

        case Repo.one(query, prefix: prefix) do
          %{"document_id" => id} = fv when is_binary(id) -> {:ok, fv}
          _none -> {:error, {:reference_not_found, "header_id"}}
        end

      _absent_or_not_text ->
        {:error, {:reference_not_found, "header_id"}}
    end
  end

  # -- the references ----------------------------------------------------------------------------

  defp resolve(prefix, cells, system, refs) do
    Enum.reduce_while(refs, {:ok, %{}}, fn {field, resolver, required}, {:ok, acc} ->
      case {Map.get(cells, field), required} do
        {nil, false} ->
          {:cont, {:ok, acc}}

        {cell, _} when is_binary(cell) ->
          case resolver.(prefix, system, cell) do
            {:ok, %{"active" => false}} -> {:halt, {:error, {:reference_inactive, field}}}
            {:ok, %{"record_id" => id}} -> {:cont, {:ok, Map.put(acc, field, id)}}
            {:error, :not_found} -> {:halt, {:error, {:reference_not_found, field}}}
          end

        _absent_or_not_text ->
          {:halt, {:error, {:reference_not_found, field}}}
      end
    end)
  end

  # -- the document ------------------------------------------------------------------------------

  defp fetch_document(prefix, header, spec) do
    case spec.fetch_document.(prefix, header["document_id"]) do
      {:ok, %{kind: "opening"} = document} -> {:ok, document}
      _other -> {:error, {:reference_not_found, "header_id"}}
    end
  end

  defp draft(%{state: "draft"}), do: :ok
  defp draft(_document), do: {:error, :document_not_draft}

  # The row's org unit, when the row gives one, must be the document's; a row that gives none
  # (the org unit is optional there) is the document's business.
  defp same_unit(_document, nil), do: :ok
  defp same_unit(%{org_unit_id: unit}, unit), do: :ok
  defp same_unit(_document, _unit), do: {:error, :org_unit_mismatch}
end
