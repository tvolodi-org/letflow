defmodule Letflow.Modules.Assets.Documents.OpeningImport do
  @moduledoc """
  G6 (decision 0083 D7): the import function of `assets_opening_line` (manifest `:import_functions`),
  called by the core through `Letflow.Modules.Catalog.call_import_function/5` as `row(prefix, entry,
  ctx)` for one row of an xlsx file. The shared part of the import (the header, the reference cells,
  the draft and org-unit checks and the write) lives in `Letflow.Entities.OpeningLineImport`, which
  the stock module's opening import uses as well: the two wrote the same import twice (T-4819). This
  file holds the assets' own parts: the reference cells, the shape of the line and the write. It
  writes DRAFT lines only: it never posts and does not run the D4 checks of the opening (duplicate
  asset, location rules, card linked, card already in the register); the check route
  (`POST /documents/:id/check`) shows those, so a file can be corrected on the screen. That is
  deliberate.

  The file columns are the entity field names (the core reader maps header cells to fields): the
  proposal columns `document` and `asset` of decision 0083 D7 are `header_id` and `asset_id`.

  Per row, the first refusal wins and a refusal before the write writes nothing:

    1. each reference cell holds the external id of its target under the SAME external-ref system as
       the row (`header_id`, `asset_id`, `location_id`, `material_responsible_id`, `actual_user_id`,
       and an optional `org_unit_id`). The target is read through the owning module; none, a record
       id, another tenant's record or a non-text cell is `{:reference_not_found, field}`, an inactive
       target `{:reference_inactive, field}`. `field` is a constant of this module, never cell text;
    2. the header's document must be an opening (else `reference_not_found`), a draft
       (`:document_not_draft`), and a given row org unit must be the header's (`:org_unit_mismatch`);
    3. the line is validated by `Shape` (one definition of the quantity grammar): a quantity the grammar
       refuses is `:quantity_invalid`, other refusals `{:line_invalid, field}` (a line key, or nil).
       Import-only rule: the quantity must be above zero (`:quantity_invalid`); a non-number never gets
       here (the core reader refuses it as `csv_invalid_decimal`), and hand-typed drafts still accept
       zero (the check reports it);
    4. `Documents.upsert_opening_line/4` writes it under the document lock (`:lines_count` when a new
       line would be the 101st). The row's external ref pair is the line's pair.

  The header is found by the field pair of `assets_opening` in this tenant (the first by record id when
  two held the same pair); the line is found within the document only. `ctx.dry_run` is accepted and
  unused: the core owns the rollback. This file names no `Records` call and holds no Owner.
  """

  alias Letflow.Entities.ExternalRef
  alias Letflow.Entities.OpeningLineImport
  alias Letflow.Modules.Assets.Documents
  alias Letflow.Modules.Assets.Documents.Shape
  alias Letflow.Modules.Locations
  alias Letflow.Modules.Org
  alias Letflow.Modules.ReadApi

  # {cell, resolver, required}. The row's org unit is optional and comes last: the refusals are
  # named in the order the row is read.
  @refs [
    {"asset_id", :card, true},
    {"location_id", {Locations, "location_node"}, false},
    {"material_responsible_id", {Org, "org_employee"}, true},
    {"actual_user_id", {Org, "org_employee"}, false},
    {"org_unit_id", {Org, "org_unit"}, false}
  ]
  @line_keys ~w(asset_id location_id material_responsible_id actual_user_id quantity external_ref_system external_ref_id)

  @spec row(prefix :: String.t(), entry :: map(), ctx :: map()) ::
          {:ok, %{record_id: Ecto.UUID.t(), outcome: :created | :updated | :unchanged}}
          | {:error, term()}
  def row(
        prefix,
        %{entity_type: "assets_opening_line", external_ref: %ExternalRef{}} = entry,
        ctx
      )
      when is_binary(prefix) do
    OpeningLineImport.row(prefix, entry, ctx, spec())
  end

  defp spec do
    %{
      header_entity_type: "assets_opening",
      refs: Enum.map(@refs, &ref_spec/1),
      fetch_document: &Documents.fetch/2,
      upsert_line: &Documents.upsert_opening_line/4,
      build_line: &build_line/5
    }
  end

  defp ref_spec({field, source, required}) do
    {field, fn prefix, system, cell -> lookup(source, prefix, system, cell) end, required}
  end

  defp lookup(:card, prefix, system, cell),
    do: ReadApi.lookup_by_external_ref(prefix, "assets_card", system, cell, ["assets_card"])

  defp lookup({mod, type}, prefix, system, cell),
    do: mod.lookup_by_external_ref(prefix, type, system, cell)

  # -- the line -----------------------------------------------------------------------------------

  # The cells that reach the shape check: the plain quantity cell, the resolved ids and the row's own
  # ref pair (it wins over any cell). The stored line always gets the document's org unit.
  defp build_line(_prefix, cells, resolved, document, %ExternalRef{system: system, id: id}) do
    raw =
      cells
      |> Map.take(["quantity"])
      |> Map.merge(Map.delete(resolved, "org_unit_id"))
      |> Map.merge(%{"external_ref_system" => system, "external_ref_id" => id})

    body = %{"kind" => "opening", "org_unit_id" => document.org_unit_id, "lines" => [raw]}

    case Shape.parse(body, :create) do
      {:ok, %{lines: [line]}} ->
        positive(line)

      {:error, {_reason, %{"field" => "quantity"}}} ->
        {:error, :quantity_invalid}

      {:error, {_reason, %{"field" => field}}} when field in @line_keys ->
        {:error, {:line_invalid, field}}

      {:error, _other} ->
        {:error, {:line_invalid, nil}}
    end
  end

  defp positive(%{"quantity" => quantity} = line) do
    if Decimal.compare(Decimal.new(quantity), 0) == :gt,
      do: {:ok, line},
      else: {:error, :quantity_invalid}
  end
end
