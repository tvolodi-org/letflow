defmodule Letflow.Modules.Assets.Documents.Kinds do
  @moduledoc """
  GH #3891 / REQ-751 (assets C10): the closed table of asset document kinds. Pure: no database, no
  clock. Mirrors `Letflow.Modules.Stock.Documents.Kinds` (module `assets` cannot call `stock`, boundary
  Rule 4, so the structure is copied for one kind and C11 adds rows). Each entry says which header
  record type, line record type, process definition, ledger cause, number prefix and offline
  `device_id` a kind uses, and which header keys it accepts.

  `sides/2` is the ONE place that maps the header of a kind to the `{from, to}` sides of its lines
  (`%{org_unit, location, material_responsible, actual_user}` or `nil`); the master checks, the posting
  command and the binding check all call it, so they cannot disagree. The commission has a `to` side
  only, the write off a `from` side only, the change and the hand over both (GH #3889 / REQ-753, C11).
  The fifth kind `kind_change` (GH #3902 / REQ-759, C15; posts since REQ-760) posts TWO entries (stock
  `kind_change_out`, assets `kind_change_in`) from `Letflow.Modules.Assets.Documents.KindChangePosting`, so
  it has NO `sides/2` or `side_fields/2` clause (they are never called for it). The sixth kind `opening`
  (GH #4037 / G5 part 1, decision 0083) has no `event_time` in its header, posts through
  `OpeningPosting` (G5 part 2: process `assets_opening`, submit then approve) and has per-line placement, so it has no
  `sides/2` or `side_fields/2` clause either. `line_keys` and `line_required` say which body
  keys a line accepts and needs, so `Shape` and `Documents` serve every kind from this table.

  REQ-777 / GH #3996: the write off carries the commission of the act of write-off (form DA-3):
  `commission_order_number`, `commission_order_date`, `commission_chair_id` and
  `commission_member_ids`. The first three are fields of the `assets_writeoff` header; the member
  list is a body key only (`member_keys/1`): its members are rows of the child type
  `assets_writeoff_commission_member`, one row per member, scoped by `org_unit_id` like the header.
  The commission is optional as a whole; when one of the four keys is given, the order number, the
  order date and the chair are all required.
  """

  # The body keys of a change of kind line (REQ-759). `asset_card_id` is a stored, server-set field
  # (derived on read from the asset entry until REQ-760 part B stores it): it is rendered but never accepted.
  @kind_change_line_keys ~w(catalog_item_id catalog_uom_id catalog_lot_id quantity stock_location_id stock_responsible_id target_kind asset_org_unit_id asset_location_id material_responsible_id actual_user_id inventory_number asset_name)

  # REQ-777 / GH #3996: the commission of the act of write-off (form DA-3) on the write-off
  # document: the order of the head that appointed the commission (its number and its date), the
  # chair and the members (all employees). The commission is optional as a whole; when one of
  # these keys is given, the order number, the order date and the chair are all required.
  #
  # Three of the four keys are fields of the header record. The member list is NOT: its members
  # are rows of the child type `assets_writeoff_commission_member`, so the list is a body key of
  # the shape only (like a flag: it is kept in the versioned content of the document and is
  # dropped from the record).
  @commission_keys ~w(commission_order_number commission_order_date commission_chair_id commission_member_ids)
  @commission_header_keys ~w(commission_order_number commission_order_date commission_chair_id)
  @commission_member_key "commission_member_ids"

  @table [
    %{
      kind: "commission",
      type_key: "assets_commission",
      line_type: "assets_commission_line",
      definition: "assets_commission",
      cause: "commission",
      prefix: "ACM",
      device_id: "assets-commission",
      header_keys:
        ~w(org_unit_id location_id material_responsible_id actual_user_id event_time note),
      required: ~w(org_unit_id material_responsible_id event_time),
      id_keys: ~w(org_unit_id location_id material_responsible_id actual_user_id),
      completion_node: "post",
      posts?: true,
      # T-2849: the FLAG `acquisition` is a routing switch of the issue, not a fact of the card: a
      # flagged commission starts the composite `assets_acquire` instead of the posting instance.
      flags: ~w(acquisition),
      line_keys: ~w(asset_id quantity),
      line_required: ~w(asset_id quantity)
    },
    %{
      kind: "change",
      type_key: "assets_change",
      line_type: "assets_change_line",
      definition: "assets_change",
      cause: "change",
      prefix: "ACH",
      device_id: "assets-change",
      header_keys:
        ~w(org_unit_id location_id from_material_responsible_id from_actual_user_id to_material_responsible_id to_actual_user_id event_time note),
      required:
        ~w(org_unit_id event_time from_material_responsible_id to_material_responsible_id),
      id_keys:
        ~w(org_unit_id location_id from_material_responsible_id from_actual_user_id to_material_responsible_id to_actual_user_id),
      completion_node: "post",
      posts?: true,
      line_keys: ~w(asset_id quantity),
      line_required: ~w(asset_id quantity)
    },
    %{
      kind: "handover",
      type_key: "assets_handover",
      line_type: "assets_handover_line",
      definition: "assets_handover",
      cause: "handover",
      prefix: "AHO",
      device_id: "assets-handover",
      header_keys:
        ~w(org_unit_id from_location_id from_material_responsible_id from_actual_user_id to_org_unit_id to_location_id to_material_responsible_id to_actual_user_id event_time note),
      required:
        ~w(org_unit_id event_time from_material_responsible_id to_org_unit_id to_material_responsible_id),
      id_keys:
        ~w(org_unit_id from_location_id from_material_responsible_id from_actual_user_id to_org_unit_id to_location_id to_material_responsible_id to_actual_user_id),
      completion_node: "post",
      posts?: true,
      line_keys: ~w(asset_id quantity),
      line_required: ~w(asset_id quantity)
    },
    %{
      kind: "writeoff",
      type_key: "assets_writeoff",
      line_type: "assets_writeoff_line",
      definition: "assets_writeoff",
      cause: "writeoff",
      prefix: "AWO",
      device_id: "assets-writeoff",
      # REQ-777: the commission of the act of write-off (form DA-3). The member list is the last
      # key on purpose: the chair is parsed before the list, so the shape can refuse a list that
      # holds the chair.
      header_keys:
        ~w(org_unit_id location_id material_responsible_id actual_user_id reason_code reason_text event_time note) ++
          @commission_keys,
      required: ~w(org_unit_id event_time material_responsible_id reason_code),
      id_keys: ~w(org_unit_id location_id material_responsible_id actual_user_id),
      member_type: "assets_writeoff_commission_member",
      completion_node: "post",
      posts?: true,
      line_keys: ~w(asset_id quantity),
      line_required: ~w(asset_id quantity)
    },
    %{
      kind: "kind_change",
      type_key: "assets_kind_change",
      line_type: "assets_kind_change_line",
      definition: "assets_kind_change",
      cause: "kind_change_in",
      prefix: "AKC",
      device_id: "assets-kind-change",
      header_keys: ~w(org_unit_id event_time reason_text note),
      required: ~w(org_unit_id event_time),
      id_keys: ~w(org_unit_id),
      completion_node: "post",
      posts?: true,
      line_keys: @kind_change_line_keys,
      line_required: @kind_change_line_keys -- ~w(catalog_lot_id actual_user_id asset_org_unit_id)
    },
    %{
      kind: "opening",
      type_key: "assets_opening",
      line_type: "assets_opening_line",
      definition: "assets_opening",
      cause: "opening",
      prefix: "AOP",
      device_id: nil,
      header_keys: ~w(org_unit_id note external_ref_system external_ref_id),
      required: ~w(org_unit_id),
      id_keys: ~w(org_unit_id),
      completion_node: "approve",
      posts?: true,
      line_keys:
        ~w(asset_id location_id material_responsible_id actual_user_id quantity external_ref_system external_ref_id),
      line_required: ~w(asset_id material_responsible_id quantity)
    }
  ]

  @type spec :: %{
          kind: String.t(),
          type_key: String.t(),
          line_type: String.t(),
          definition: String.t() | nil,
          cause: String.t() | nil,
          prefix: String.t(),
          device_id: String.t() | nil,
          header_keys: [String.t()],
          required: [String.t()],
          id_keys: [String.t()],
          member_type: String.t() | nil,
          completion_node: String.t() | nil,
          posts?: boolean(),
          line_keys: [String.t()],
          line_required: [String.t()]
        }

  @doc "Every spec, in the order of the closed kind set."
  @spec all() :: [spec()]
  def all, do: @table

  @doc "The closed set of kind names."
  @spec kinds() :: [String.t()]
  def kinds, do: Enum.map(@table, & &1.kind)

  @doc "The header record type keys (also the document type keys) of all kinds."
  @spec type_keys() :: [String.t()]
  def type_keys, do: Enum.map(@table, & &1.type_key)

  @doc "The process definition names of all kinds that post (a kind without one has none)."
  @spec definition_names() :: [String.t()]
  def definition_names, do: @table |> Enum.map(& &1.definition) |> Enum.reject(&is_nil/1)

  @doc """
  The flags a kind accepts beside its header keys (T-2849). A flag is a routing switch of the issue:
  it is kept in the issued content and never written to the header record.
  """
  @spec flags(term()) :: [String.t()]
  def flags(kind) do
    case get(kind) do
      nil -> []
      spec -> Map.get(spec, :flags, [])
    end
  end

  @doc """
  REQ-777: the keys of the commission of a write-off (the order number, the order date, the chair
  and the member list). `[]` for every kind but the write-off.
  """
  @spec commission_keys(term()) :: [String.t()]
  def commission_keys("writeoff"), do: @commission_keys
  def commission_keys(_kind), do: []

  @doc """
  REQ-777: the keys of the commission that are fields of the header record. The member list is not
  one of them (its members are rows of a child type), so it is a body key only: `[]` for every kind
  but the write-off.
  """
  @spec commission_header_keys(term()) :: [String.t()]
  def commission_header_keys("writeoff"), do: @commission_header_keys
  def commission_header_keys(_kind), do: []

  @doc """
  REQ-777: the keys of a kind that are body keys only: their rows are a child record type, so they
  are kept in the versioned content of the document and are dropped from the header record. `[]` for
  every kind but the write-off.
  """
  @spec member_keys(term()) :: [String.t()]
  def member_keys("writeoff"), do: [@commission_member_key]
  def member_keys(_kind), do: []

  @doc "The spec of `kind`, or `nil`."
  @spec get(term()) :: spec() | nil
  def get(kind), do: Enum.find(@table, &(&1.kind == kind))

  @doc "The spec whose header record type / document type is `type_key`, or `nil`."
  @spec by_type_key(term()) :: spec() | nil
  def by_type_key(type_key), do: Enum.find(@table, &(&1.type_key == type_key))

  # The atoms come from this closed table at compile time, never from input.
  @atoms @table
         |> Enum.flat_map(& &1.header_keys)
         |> Enum.uniq()
         |> Map.new(&{&1, String.to_atom(&1)})

  @line_atoms @table
              |> Enum.flat_map(& &1.line_keys)
              |> Kernel.++(["asset_card_id"])
              |> Enum.uniq()
              |> Map.new(&{&1, String.to_atom(&1)})

  @doc "The atom of a line key of the closed table (`spec.line_keys` or `asset_card_id`)."
  @spec line_atom(String.t()) :: atom()
  def line_atom(key), do: Map.fetch!(@line_atoms, key)

  @doc """
  REQ-777: the atom keys of the commission of a kind, as the view of
  `Letflow.Modules.Assets.Documents` names them (the view of a write-off without a commission
  carries none of them). `[]` for every kind but the write-off.
  """
  @spec commission_atoms(term()) :: [atom()]
  def commission_atoms("writeoff"), do: Enum.map(@commission_keys, &Map.fetch!(@atoms, &1))
  def commission_atoms(_kind), do: []

  @doc "The view (atom-key) map of a header field map `fv` (string keys), keys of `spec.header_keys`."
  @spec view_fields(spec(), map()) :: map()
  def view_fields(spec, fv) do
    Map.new(spec.header_keys, fn key -> {Map.fetch!(@atoms, key), Map.get(fv, key)} end)
  end

  @doc "The string-key header map of a document view (inverse of `view_fields/2`)."
  @spec header_of(spec(), map()) :: map()
  def header_of(spec, view) do
    Map.new(spec.header_keys, fn key -> {key, Map.get(view, Map.fetch!(@atoms, key))} end)
  end

  @type side :: %{
          org_unit: term(),
          location: term(),
          material_responsible: term(),
          actual_user: term()
        }

  @doc """
  The `{from, to}` sides of every line of a document of `spec`, from the header field map `header`
  (string keys). A side a kind does not have is `nil`; a missing optional field is `nil`.
  """
  @spec sides(spec(), map()) :: {side() | nil, side() | nil}
  def sides(%{kind: "commission"}, header) do
    {nil, side(header, "org_unit_id", "location_id", "material_responsible_id", "actual_user_id")}
  end

  def sides(%{kind: "change"}, header) do
    {side(
       header,
       "org_unit_id",
       "location_id",
       "from_material_responsible_id",
       "from_actual_user_id"
     ),
     side(header, "org_unit_id", "location_id", "to_material_responsible_id", "to_actual_user_id")}
  end

  def sides(%{kind: "handover"}, header) do
    {side(
       header,
       "org_unit_id",
       "from_location_id",
       "from_material_responsible_id",
       "from_actual_user_id"
     ),
     side(
       header,
       "to_org_unit_id",
       "to_location_id",
       "to_material_responsible_id",
       "to_actual_user_id"
     )}
  end

  def sides(%{kind: "writeoff"}, header) do
    {side(header, "org_unit_id", "location_id", "material_responsible_id", "actual_user_id"), nil}
  end

  @doc """
  The header key behind each slot of the `:from` / `:to` side of `spec` (for the `"field"` extra of a
  refusal): `%{org_unit: key, location: key, material_responsible: key, actual_user: key}`.
  """
  @spec side_fields(spec(), :from | :to) :: %{atom() => String.t()}
  def side_fields(%{kind: "change"}, :from),
    do:
      fields("org_unit_id", "location_id", "from_material_responsible_id", "from_actual_user_id")

  def side_fields(%{kind: "change"}, :to),
    do: fields("org_unit_id", "location_id", "to_material_responsible_id", "to_actual_user_id")

  def side_fields(%{kind: "handover"}, :from),
    do:
      fields(
        "org_unit_id",
        "from_location_id",
        "from_material_responsible_id",
        "from_actual_user_id"
      )

  def side_fields(%{kind: "handover"}, :to),
    do:
      fields(
        "to_org_unit_id",
        "to_location_id",
        "to_material_responsible_id",
        "to_actual_user_id"
      )

  def side_fields(%{kind: "writeoff"}, :from),
    do: fields("org_unit_id", "location_id", "material_responsible_id", "actual_user_id")

  def side_fields(%{kind: "commission"}, :to),
    do: fields("org_unit_id", "location_id", "material_responsible_id", "actual_user_id")

  defp side(header, unit, location, responsible, user) do
    %{
      org_unit: Map.get(header, unit),
      location: Map.get(header, location),
      material_responsible: Map.get(header, responsible),
      actual_user: Map.get(header, user)
    }
  end

  defp fields(unit, location, responsible, user),
    do: %{
      org_unit: unit,
      location: location,
      material_responsible: responsible,
      actual_user: user
    }
end
