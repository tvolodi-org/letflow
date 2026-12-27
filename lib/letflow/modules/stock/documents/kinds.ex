defmodule Letflow.Modules.Stock.Documents.Kinds do
  @moduledoc """
  REQ-721 / GH #3770 (assets phase B, P37): the closed table of stock document kinds. Pure: no
  database, no clock. Each entry says which header record type, line record type, process
  definition, ledger cause, number prefix and offline `device_id` a kind uses, and which header
  keys it accepts. `Documents`, `Posting`, `Checks` and `Shape` read this table instead of
  hard-coding the receipt.

  `sides/2` is the ONE place that maps the header fields of a kind to the `from` and `to` side of
  its lines (a side is `%{org_unit, location, responsible}`). The sides-equal check, the master
  checks, the posting command and the binding check all call it, so they cannot disagree:

  * `receipt`: no `from` side; `to` = `org_unit_id`, `location_id`, `responsible_id`.
  * `transfer`, `hand_over`: `from` = `org_unit_id`, `from_location_id`, `from_responsible_id`;
    `to` = `to_org_unit_id`, `to_location_id`, `to_responsible_id`.
  * `issue`, `write_off` (REQ-715): no `to` side; `from` = `org_unit_id`, `location_id`,
    `responsible_id` (the legs are negative; `reason_code` and `reason_text` are header fields).
  * `return`: `from` = `from_org_unit_id`, `from_location_id`, `from_responsible_id`;
    `to` = `org_unit_id`, `to_location_id`, `to_responsible_id` (the unit the stock goes back to
    files the document).

  Each kind has its own `device_id`: the offline idempotency triple `(device_id, client_seq)` must not
  collide across kinds, because each document type numbers on its own.
  Assumptions, owner may change at GATE B: prefixes `TRF`, `HOV`, `RET`, `ISS`, `WOF`.

  REQ-854: `quick_count` (header `stock_quick_count`, line `stock_quick_count_line`, prefix `QCT`, cause
  `count_set`) has ONE line and no event time when created by `POST /quick-counts`
  (`Letflow.Modules.Stock.Documents.quick_count/4`, `Letflow.Modules.Stock.Documents.QuickCountShape`):
  `parse/2` answers `unknown_kind` for it, so `POST /documents` and `PUT /documents/:id` cannot reach it.
  Its header keys are `org_unit_id`, `reason_code` and `reason_text`; the line carries the place, the item and
  the counted, book and difference quantities. `sides/2` is `{nil, nil}` (the leg side follows the sign of the
  difference, `Letflow.Modules.Stock.Documents.QuickCountPosting`).

  REQ-885: when created by `POST /stock-workbook/apply` (`Letflow.Modules.Stock.Documents.workbook_apply/6`)
  the `quick_count` document may have MORE THAN ONE line. The header schema is unchanged (`org_unit_id`,
  `reason_code`, `reason_text`); the workbook-load keys `source`, `file_name`, `sheet`, `rows_read`,
  `remarks_count` and the per-line reason are stored in the version content under `workbook_ext`
  (`Letflow.Modules.Stock.Documents.workbook_apply/6`).

  T-3453 (owner D-222 option B): `inspection` (header `stock_inspection`, line `stock_inspection_line`,
  prefix `INS`) records the damaged quantity of one issued receipt, one number per receipt line. It posts
  NOTHING: `cause` is `nil` (`causes/1` is `[]`, so the posting handler refuses it). T-3096 wires it to the
  composite: `definition` is `stock_receive_inspect`, the process the inspection's own issue starts (the
  composite posts the receipt and, when there is damage, the write-off); `completion_node` stays `nil`
  (the inspection has no task of its own). Like
  the quick count it has its own shape (`Letflow.Modules.Stock.Documents.InspectionShape`) and route
  (`POST /inspections`, `Letflow.Modules.Stock.Documents.inspection/3`); `parse/3` answers `unknown_kind`.

  T-3096: a receipt may carry the FLAG `inspection` (a boolean), declared per kind in `flags` and
  not among the header keys. A receipt flagged that way starts NO posting instance of its own at issue:
  the composite `stock_receive_inspect` posts it with its own `receipt` child, after the inspection of
  the goods. The flag is on the receipt, so the decision is made once, at issue, and the document says
  why it is not posted.

  REQ-776 / GH #3997: the write-off carries the commission of the act of write-off (form Z-6):
  `commission_order_number`, `commission_order_date`, `commission_chair_id` and
  `commission_member_ids`. The first three are fields of the `stock_writeoff` header; the member
  list is a body key only (`member_keys/1`): its members are rows of the child type
  `stock_writeoff_commission_member`, one row per member, scoped by `org_unit_id` like the header.
  The commission is optional as a whole; when one of the four keys is given, the order number, the
  order date and the chair are all required.
  """

  alias Letflow.Modules.Stock.Documents.OpeningShape
  alias Letflow.Modules.Stock.Documents.Shape

  @receipt_keys ~w(org_unit_id location_id responsible_id event_time counterparty_id note supplier_document_ref received_on)
  # T-3096: the flags of the receipt. A flag is a ROUTING SWITCH of the issue, not a fact of the
  # stock: it is not one of the header keys (the data fields the SPA's form mirrors one for one,
  # T-1514) and not a field of the receipt record (the entity definitions enforce
  # `additionalProperties: false`). It travels in the body, it is kept in the versioned content
  # and it is dropped from the record.
  @receipt_flags ~w(inspection)
  @issue_keys ~w(org_unit_id location_id responsible_id event_time note reason_text)

  # REQ-776 / GH #3997: the commission of the act of write-off (form Z-6) on the write-off
  # document: the order of the head that appointed the commission (its number and its date), the
  # chair and the members (all employees). The commission is optional as a whole; when one of
  # these keys is given, the order number, the order date and the chair are all required.
  #
  # Three of the four keys are fields of the header record. The member list is NOT: its members
  # are rows of the child type `stock_writeoff_commission_member`, so the list is a body key of
  # the shape only (like a flag: it is kept in the versioned content of the document and is
  # dropped from the record).
  @commission_keys ~w(commission_order_number commission_order_date commission_chair_id commission_member_ids)
  @commission_header_keys ~w(commission_order_number commission_order_date commission_chair_id)
  @commission_member_key "commission_member_ids"

  @write_off_keys @issue_keys ++ ["reason_code"] ++ @commission_keys
  @two_side_common ~w(org_unit_id event_time note from_location_id from_responsible_id)
  @transfer_keys @two_side_common ++ ~w(to_org_unit_id to_location_id to_responsible_id)
  @return_keys @two_side_common ++ ~w(from_org_unit_id to_location_id to_responsible_id)

  @opening_keys ~w(org_unit_id note external_ref_system external_ref_id)
  @quick_count_keys ~w(org_unit_id reason_code reason_text)
  @inspection_keys ~w(org_unit_id receipt_document_id receipt_version_no note)

  @table [
    %{
      kind: "receipt",
      type_key: "stock_receipt",
      line_type: "stock_receipt_line",
      definition: "stock_receipt",
      cause: "receipt",
      prefix: "RCP",
      device_id: "stock-receipt",
      header_keys: @receipt_keys,
      flags: @receipt_flags,
      required: ~w(org_unit_id location_id responsible_id event_time),
      id_keys: ~w(org_unit_id location_id responsible_id counterparty_id),
      two_sided?: false,
      completion_node: "post"
    },
    %{
      kind: "issue",
      type_key: "stock_issue",
      line_type: "stock_issue_line",
      definition: "stock_issue",
      cause: "issue",
      prefix: "ISS",
      device_id: "stock-issue",
      header_keys: @issue_keys,
      required: ~w(org_unit_id location_id responsible_id event_time),
      id_keys: ~w(org_unit_id location_id responsible_id),
      two_sided?: false,
      completion_node: "post"
    },
    %{
      kind: "write_off",
      type_key: "stock_writeoff",
      line_type: "stock_writeoff_line",
      definition: "stock_writeoff",
      cause: "write_off",
      prefix: "WOF",
      device_id: "stock-writeoff",
      header_keys: @write_off_keys,
      member_type: "stock_writeoff_commission_member",
      required: ~w(org_unit_id location_id responsible_id event_time reason_code),
      id_keys: ~w(org_unit_id location_id responsible_id),
      two_sided?: false,
      completion_node: "post"
    },
    %{
      kind: "transfer",
      type_key: "stock_transfer",
      line_type: "stock_transfer_line",
      definition: "stock_transfer",
      cause: "transfer",
      prefix: "TRF",
      device_id: "stock-transfer",
      header_keys: @transfer_keys,
      required: List.delete(@transfer_keys, "note"),
      id_keys: List.delete(List.delete(@transfer_keys, "note"), "event_time"),
      two_sided?: true,
      completion_node: "post"
    },
    %{
      kind: "hand_over",
      type_key: "stock_handover",
      line_type: "stock_handover_line",
      definition: "stock_handover",
      cause: "hand_over",
      prefix: "HOV",
      device_id: "stock-handover",
      header_keys: @transfer_keys,
      required: List.delete(@transfer_keys, "note"),
      id_keys: List.delete(List.delete(@transfer_keys, "note"), "event_time"),
      two_sided?: true,
      completion_node: "post"
    },
    %{
      kind: "return",
      type_key: "stock_return",
      line_type: "stock_return_line",
      definition: "stock_return",
      cause: "return",
      prefix: "RET",
      device_id: "stock-return",
      header_keys: @return_keys,
      required: List.delete(@return_keys, "note"),
      id_keys: List.delete(List.delete(@return_keys, "note"), "event_time"),
      two_sided?: true,
      completion_node: "post"
    },
    %{
      kind: "opening",
      type_key: "stock_opening",
      line_type: "stock_opening_line",
      definition: "stock_opening",
      cause: "opening",
      prefix: "OPN",
      device_id: nil,
      header_keys: @opening_keys,
      required: ~w(org_unit_id),
      id_keys: ~w(org_unit_id),
      two_sided?: false,
      completion_node: "approve"
    },
    %{
      kind: "quick_count",
      type_key: "stock_quick_count",
      line_type: "stock_quick_count_line",
      definition: "stock_quick_count",
      cause: "count_set",
      prefix: "QCT",
      device_id: nil,
      header_keys: @quick_count_keys,
      required: ~w(org_unit_id reason_code),
      id_keys: ~w(org_unit_id),
      two_sided?: false,
      completion_node: "approve"
    },
    %{
      kind: "inspection",
      type_key: "stock_inspection",
      line_type: "stock_inspection_line",
      definition: "stock_receive_inspect",
      cause: nil,
      prefix: "INS",
      device_id: nil,
      header_keys: @inspection_keys,
      required: ~w(org_unit_id receipt_document_id receipt_version_no),
      id_keys: ~w(org_unit_id receipt_document_id),
      two_sided?: false,
      completion_node: nil
    }
  ]

  @type spec :: %{
          kind: String.t(),
          type_key: String.t(),
          line_type: String.t(),
          definition: String.t() | nil,
          cause: String.t() | nil,
          prefix: String.t(),
          device_id: String.t(),
          header_keys: [String.t()],
          required: [String.t()],
          id_keys: [String.t()],
          two_sided?: boolean(),
          completion_node: String.t() | nil
        }
  @type side :: %{org_unit: term(), location: term(), responsible: term()}

  @doc "Every spec, in the order of the closed kind set."
  @spec all() :: [spec()]
  def all, do: @table

  @doc "The closed set of kind names."
  @spec kinds() :: [String.t()]
  def kinds, do: Enum.map(@table, & &1.kind)

  @doc "The header record type keys (also the document type keys) of all kinds."
  @spec type_keys() :: [String.t()]
  def type_keys, do: Enum.map(@table, & &1.type_key)

  @doc "The process definition names of the kinds that have one."
  @spec definition_names() :: [String.t()]
  def definition_names, do: for(%{definition: name} <- @table, name != nil, do: name)

  @withdrawable ~w(issue write_off transfer hand_over return quick_count)

  @doc """
  True for the kinds whose posting the ledger can refuse for stock (negative or zero-sum legs): an
  issued, unposted document of such a kind may be cancelled while its `post` task is pending (T-1375).
  """
  @spec withdrawable?(term()) :: boolean()
  def withdrawable?(kind), do: kind in @withdrawable

  @doc "The spec of `kind`, or `nil`."
  @spec get(term()) :: spec() | nil
  def get(kind), do: Enum.find(@table, &(&1.kind == kind))

  @doc """
  The flags a kind accepts beside its header keys. A flag is a ROUTING SWITCH of the issue, not a
  fact of the stock (T-3096): it travels in the body, it is kept in the versioned content of the
  document and it is dropped from the record. `[]` for a kind that declares none.
  """
  @spec flags(term()) :: [String.t()]
  def flags(kind) do
    case get(kind) do
      nil -> []
      spec -> Map.get(spec, :flags, [])
    end
  end

  @doc """
  REQ-776: the keys of the commission of a write-off (the order number, the order date, the chair
  and the member list). `[]` for every kind but the write-off.
  """
  @spec commission_keys(term()) :: [String.t()]
  def commission_keys("write_off"), do: @commission_keys
  def commission_keys(_kind), do: []

  @doc """
  REQ-776: the keys of a kind that are fields of its header record. The member list of the
  commission is not one of them (its members are rows of a child type), so it is a body key only:
  `[]` for every kind but the write-off.
  """
  @spec commission_header_keys(term()) :: [String.t()]
  def commission_header_keys("write_off"), do: @commission_header_keys
  def commission_header_keys(_kind), do: []

  @doc """
  REQ-776: the keys of a kind that are body keys only: their rows are a child record type, so
  they are kept in the versioned content of the document and are dropped from the header record.
  `[]` for every kind but the write-off.
  """
  @spec member_keys(term()) :: [String.t()]
  def member_keys("write_off"), do: [@commission_member_key]
  def member_keys(_kind), do: []

  # The kinds that are created by a route of their own only.
  @own_route_kinds ~w(quick_count inspection)

  @doc """
  Parses a save or replace body; `mode` is `:create` or `{:replace, kind}`. `opening` goes to
  `Letflow.Modules.Stock.Documents.OpeningShape` (REQ-725), every other kind to
  `Letflow.Modules.Stock.Documents.Shape` (which answers `unknown_kind` for a kind it does not know).
  `quick_count` (REQ-854) and `inspection` (T-3453) are refused `unknown_kind` in both modes.
  """
  @spec parse(term(), :create | {:replace, String.t()}, boolean()) ::
          {:ok, map()} | {:error, {String.t(), map()}}
  def parse(body, mode, allow_negative? \\ false)

  def parse(%{"kind" => kind}, :create, _allow_negative?) when kind in @own_route_kinds,
    do: {:error, {"unknown_kind", %{}}}

  def parse(_body, {:replace, kind}, _allow_negative?) when kind in @own_route_kinds,
    do: {:error, {"unknown_kind", %{}}}

  def parse(%{"kind" => "opening"} = body, :create, allow_negative?),
    do: OpeningShape.parse(body, :create, allow_negative?)

  def parse(body, {:replace, "opening"}, allow_negative?),
    do: OpeningShape.parse(body, {:replace, "opening"}, allow_negative?)

  def parse(body, mode, _allow_negative?), do: Shape.parse(body, mode)

  @doc """
  The ledger causes a document of `spec` can be posted under (REQ-836): an opening is `opening` or,
  when all its lines are negative, `opening_negative`; a kind that posts nothing (`cause: nil`, the
  inspection) has none; every other kind has its one cause.
  """
  @spec causes(spec()) :: [String.t()]
  def causes(%{kind: "opening"}), do: ["opening", "opening_negative"]
  def causes(%{cause: nil}), do: []
  def causes(%{cause: cause}), do: [cause]

  @doc "The spec whose header record type / document type is `type_key`, or `nil`."
  @spec by_type_key(term()) :: spec() | nil
  def by_type_key(type_key), do: Enum.find(@table, &(&1.type_key == type_key))

  @atoms @table
         |> Enum.flat_map(& &1.header_keys)
         |> Enum.uniq()
         |> Map.new(&{&1, String.to_atom(&1)})

  @doc """
  REQ-776: the atom keys of the commission of a kind, as the view of
  `Letflow.Modules.Stock.Documents` names them (the view of a write-off without a commission
  carries none of them). `[]` for every kind but the write-off.
  """
  @spec commission_atoms(term()) :: [atom()]
  def commission_atoms("write_off"), do: Enum.map(@commission_keys, &Map.fetch!(@atoms, &1))
  def commission_atoms(_kind), do: []

  @doc """
  The view (atom-key) map of a header field map `fv` (string keys): the keys of `spec.header_keys`
  that are not part of the common view keys, in the view of `Letflow.Modules.Stock.Documents`.
  The atoms come from the closed table above, never from input.
  """
  @spec view_fields(spec(), map()) :: map()
  def view_fields(spec, fv) do
    Map.new(spec.header_keys, fn key -> {Map.fetch!(@atoms, key), Map.get(fv, key)} end)
  end

  @doc """
  The string-key header map of a document view (inverse of `view_fields/2`), for `sides/2`.
  """
  @spec header_of(spec(), map()) :: map()
  def header_of(spec, view) do
    Map.new(spec.header_keys, fn key -> {key, Map.get(view, Map.fetch!(@atoms, key))} end)
  end

  @doc """
  `{from, to}` for the header field map `header` (string keys) of `spec`. `from` is `nil` for the
  receipt, `to` is `nil` for an issue and a write-off. A missing field is `nil` in the side.
  """
  @spec sides(spec(), map()) :: {side() | nil, side() | nil}
  def sides(%{kind: kind}, _header) when kind in ["opening", "quick_count", "inspection"],
    do: {nil, nil}

  def sides(%{kind: "receipt"}, header) do
    {nil, side(header, "org_unit_id", "location_id", "responsible_id")}
  end

  def sides(%{kind: kind}, header) when kind in ["issue", "write_off"] do
    {side(header, "org_unit_id", "location_id", "responsible_id"), nil}
  end

  def sides(%{kind: kind}, header) when kind in ["transfer", "hand_over"] do
    {side(header, "org_unit_id", "from_location_id", "from_responsible_id"),
     side(header, "to_org_unit_id", "to_location_id", "to_responsible_id")}
  end

  def sides(%{kind: "return"}, header) do
    {side(header, "from_org_unit_id", "from_location_id", "from_responsible_id"),
     side(header, "org_unit_id", "to_location_id", "to_responsible_id")}
  end

  defp side(header, unit, location, responsible) do
    %{
      org_unit: Map.get(header, unit),
      location: Map.get(header, location),
      responsible: Map.get(header, responsible)
    }
  end
end
