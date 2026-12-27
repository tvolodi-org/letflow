defmodule Letflow.Modules.Stock.Documents.Checks do
  @moduledoc """
  REQ-712 / GH #3749: the checks of the issue step of a stock document, all reads, no lock, no write.

  `event_time/2` is pure: the header time must not be more than `max_event_lateness_hours` (96, read
  from the `stock` ledger registration, not a second literal) before the clock nor more than 5 minutes
  after it; the boundaries are accepted, one second beyond is refused (`event_time_too_old`,
  `event_time_in_future`). `masters/2` runs the master checks of decision 0073 D-P (`declare/2` reads no
  master data; the master checks at posting are in the stock handlers, REQ-832), in the order of the entry, and stops at
  the first failure: the org unit and the location are linked (`not_linked`), the responsible employee is
  active (`employee_not_active`), a given counterparty is a live active `catalog_counterparty`
  (`counterparty_not_active`), then per line in `line_no` order the unit is valid for the item
  (`unit_not_valid`) and a given lot belongs to the item (`lot_not_valid`). A failure carries the
  reason and, for a line check, its `line_no`; for a two-sided kind (REQ-721) the from side is checked
  before the to side and a side failure carries `"side"` (`"from"` or `"to"`). A master retired between this check and the posting is caught
  at posting by the stock handlers (REQ-832, runbook).

  REQ-714 / GH #3747: `received_on/2` refuses a real receipt date after the event day (local date in the
  constant zone `Asia/Almaty`, read from PostgreSQL because the project has no Elixir tz database;
  assumption, owner may change at GATE B): `received_on_after_event`. Per line, after the unit check and
  before the lot-belongs-to check, the lot is checked against the item's tracking policy: `lot_required`,
  `lot_not_allowed`, `lot_expiry_missing`, `tracking_policy_not_supported` (serial), and `tracking_invalid`
  as the INV-8 fallback. `received_on` never feeds `event_time`.

  REQ-776 / GH #3997: the commission of a write-off (the chair and the members, appointed by an
  order of the head) is checked after the sides and before the lines: every employee of the
  commission must be active, and the refusal names the key (`commission_chair_id` or
  `commission_member_ids`). A document without a commission is unchanged.
  """

  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Locations
  alias Letflow.Modules.Org
  alias Letflow.Modules.Stock
  alias Letflow.Modules.Stock.Documents.Kinds
  alias Letflow.Modules.Stock.Documents.QuickCountShape
  alias Letflow.Repo

  @future_seconds 300
  @receipt_timezone Letflow.Identity.TenantTimezone.default()

  @type refusal :: {:error, {String.t(), map()}}

  @doc "The 96-hour window of the `stock` ledger registration, in seconds."
  @spec lateness_seconds() :: pos_integer()
  def lateness_seconds do
    Stock.manifest().ledger["stock"].max_event_lateness_hours * 3600
  end

  @doc "Checks the event time (UTC ISO text) against `now`."
  @spec event_time(String.t(), DateTime.t()) :: :ok | refusal()
  def event_time(text, %DateTime{} = now) do
    {:ok, at, _offset} = DateTime.from_iso8601(text)
    delta = DateTime.diff(at, now, :second)

    cond do
      delta > @future_seconds -> {:error, {"event_time_in_future", %{}}}
      delta < -lateness_seconds() -> {:error, {"event_time_too_old", %{}}}
      true -> :ok
    end
  end

  @doc """
  The real receipt date may not be after the event day in the module zone. `nil` is always fine.
  A failed zone query is `{:error, :internal}` (nothing is issued).
  """
  @spec received_on(String.t() | nil, String.t()) :: :ok | refusal() | {:error, :internal}
  def received_on(nil, _event_time), do: :ok

  def received_on(received_on, event_time) when is_binary(received_on) do
    with {:ok, wanted} <- Date.from_iso8601(received_on),
         {:ok, day} <- event_day(event_time) do
      if Date.compare(wanted, day) == :gt,
        do: {:error, {"received_on_after_event", %{}}},
        else: :ok
    else
      _failed -> {:error, :internal}
    end
  end

  @doc """
  The local date (module zone, the one constant of this module) of the UTC ISO text `event_time`,
  read from PostgreSQL. The opening document (REQ-725) calls it with the clock's now.
  """
  @spec event_day(String.t()) :: {:ok, Date.t()} | {:error, :internal}
  def event_day(event_time) when is_binary(event_time) do
    with {:ok, at, _offset} <- DateTime.from_iso8601(event_time),
         {:ok, %{rows: [[%Date{} = day]]}} <-
           Repo.query("SELECT (($1::timestamptz) AT TIME ZONE $2)::date", [
             at,
             @receipt_timezone
           ]) do
      {:ok, day}
    else
      _failed -> {:error, :internal}
    end
  end

  def event_day(_other), do: {:error, :internal}

  @doc "Runs the master checks of `view` (the document map of `Letflow.Modules.Stock.Documents`)."
  @spec masters(String.t(), map()) :: :ok | refusal()
  def masters(prefix, %{kind: "receipt"} = view) do
    with :ok <- check(Locations.linked?(prefix, view.org_unit_id, view.location_id), "not_linked"),
         :ok <- check(Org.active_employee?(prefix, view.responsible_id), "employee_not_active"),
         :ok <- counterparty(prefix, view.counterparty_id) do
      lines(prefix, view)
    end
  end

  # REQ-721: a two-sided document checks the from side, then the to side (each: location linked to
  # the side's org unit, responsible employee active; a failure names the side), then the lines. The
  # sides come from `Kinds.sides/2`, the same function the posting command uses. No counterparty.
  def masters(prefix, view) do
    spec = Kinds.get(view.kind)
    {from, to} = Kinds.sides(spec, Kinds.header_of(spec, view))

    with :ok <- side(prefix, from, "from"),
         :ok <- side(prefix, to, "to"),
         :ok <- commission(prefix, view) do
      lines(prefix, view)
    end
  end

  # REQ-776: the commission of the write-off is appointed by an order of the head, so its chair and
  # its members are employees and must be active at issue. A failure names the key of the
  # commission it is about. A document without a commission passes.
  defp commission(prefix, view) do
    with :ok <-
           commission_employee(prefix, Map.get(view, :commission_chair_id), "commission_chair_id") do
      commission_members(prefix, Map.get(view, :commission_member_ids))
    end
  end

  defp commission_employee(_prefix, nil, _field), do: :ok

  defp commission_employee(prefix, id, field),
    do: field_check(Org.active_employee?(prefix, id), "employee_not_active", field)

  defp commission_members(_prefix, nil), do: :ok

  defp commission_members(prefix, ids) when is_list(ids) do
    if Enum.all?(ids, &Org.active_employee?(prefix, &1)),
      do: :ok,
      else: {:error, {"employee_not_active", %{"field" => "commission_member_ids"}}}
  end

  @doc """
  REQ-854: the master checks of the one line of a quick count, before anything is stored. `header` and
  `line` are the parsed maps of `QuickCountShape` (string keys). In order: the location is linked to the
  org unit (`not_linked`), a given responsible employee is active (`employee_not_active`), the unit is
  valid for the item (`unit_not_valid`), the tracking policy (`lot_required`, `lot_not_allowed`,
  `lot_expiry_missing`, `tracking_policy_not_supported`, `tracking_invalid`), a given lot belongs to the
  item (`lot_not_valid`). Another tenant's ids are not found, so they fail the first check that reads them.
  """
  @spec quick_count(String.t(), map(), map()) :: :ok | refusal()
  def quick_count(prefix, header, line) do
    unit = Map.get(header, "org_unit_id")

    with :ok <- check(Locations.linked?(prefix, unit, Map.get(line, "location_id")), "not_linked"),
         :ok <- optional_employee(prefix, Map.get(line, "responsible_id")) do
      view_line = %{
        line_no: 1,
        catalog_item_id: Map.get(line, "catalog_item_id"),
        catalog_uom_id: Map.get(line, "catalog_uom_id"),
        catalog_lot_id: Map.get(line, "catalog_lot_id")
      }

      case line(prefix, view_line, :ok) do
        {:cont, :ok} -> :ok
        {:halt, error} -> error
      end
    end
  end

  @doc """
  T-3453: the lines of an inspection against the issued receipt it names. `received` are the lines of
  the receipt's issued content, `given` the parsed lines of `InspectionShape` (string keys). Every given
  line names a receipt line (`line_not_in_receipt`), every receipt line has its number, 0 included
  (`lines_incomplete`), and no damaged quantity is above the received one (`damaged_exceeds_received`);
  each refusal carries the `line_no`. Pure. `{:ok, lines}` are the lines to store, in receipt order,
  with the item, unit, lot and received quantity copied from the receipt.
  """
  @spec inspection([map()], [map()]) :: {:ok, [map()]} | refusal()
  def inspection(received, given) do
    damaged = Map.new(given, &{&1["line_no"], &1["damaged_quantity"]})
    numbers = MapSet.new(received, & &1["line_no"])

    case Enum.find(given, &(not MapSet.member?(numbers, &1["line_no"]))) do
      nil ->
        received
        |> Enum.sort_by(& &1["line_no"])
        |> Enum.reduce_while({:ok, []}, &inspected_line(&1, damaged, &2))
        |> case do
          {:ok, lines} -> {:ok, Enum.reverse(lines)}
          error -> error
        end

      %{"line_no" => no} ->
        {:error, {"line_not_in_receipt", %{"line_no" => no}}}
    end
  end

  defp inspected_line(%{"line_no" => no} = received, damaged, {:ok, acc}) do
    quantity = Decimal.new(received["quantity"])

    case Map.fetch(damaged, no) do
      :error ->
        {:halt, {:error, {"lines_incomplete", %{"line_no" => no}}}}

      {:ok, text} ->
        if Decimal.compare(Decimal.new(text), quantity) == :gt do
          {:halt, {:error, {"damaged_exceeds_received", %{"line_no" => no}}}}
        else
          line =
            received
            |> Map.take(~w(line_no catalog_item_id catalog_uom_id catalog_lot_id))
            |> Map.put("received_quantity", QuickCountShape.decimal_text(quantity))
            |> Map.put("damaged_quantity", text)

          {:cont, {:ok, [line | acc]}}
        end
    end
  end

  defp optional_employee(_prefix, nil), do: :ok

  defp optional_employee(prefix, id),
    do: check(Org.active_employee?(prefix, id), "employee_not_active")

  defp side(_prefix, nil, _name), do: :ok

  defp side(prefix, side, name) do
    with :ok <-
           check(Locations.linked?(prefix, side.org_unit, side.location), "not_linked", name),
         do: check(Org.active_employee?(prefix, side.responsible), "employee_not_active", name)
  end

  defp lines(prefix, view) do
    view.lines |> Enum.sort_by(& &1.line_no) |> Enum.reduce_while(:ok, &line(prefix, &1, &2))
  end

  defp counterparty(_prefix, nil), do: :ok

  defp counterparty(prefix, id) do
    ok? =
      match?(
        {:ok, %{"entity_type" => "catalog_counterparty", "active" => true}},
        CatalogItems.lookup(prefix, id)
      )

    check(ok?, "counterparty_not_active")
  end

  defp line(prefix, line, :ok) do
    cond do
      not CatalogItems.item_uom_valid?(prefix, line.catalog_item_id, line.catalog_uom_id) ->
        {:halt, {:error, {"unit_not_valid", %{"line_no" => line.line_no}}}}

      true ->
        tracking_then_lot(prefix, line)
    end
  end

  defp tracking_then_lot(prefix, line) do
    with :ok <- tracking(prefix, line),
         true <-
           not is_binary(line.catalog_lot_id) or
             CatalogItems.item_lot_valid?(prefix, line.catalog_item_id, line.catalog_lot_id) do
      {:cont, :ok}
    else
      false -> {:halt, {:error, {"lot_not_valid", %{"line_no" => line.line_no}}}}
      {:error, _} = error -> {:halt, error}
    end
  end

  defp tracking(prefix, line) do
    case tracking_result(prefix, line.catalog_item_id, line.catalog_lot_id) do
      :ok -> :ok
      {:error, reason} -> {:error, {reason, %{"line_no" => line.line_no}}}
    end
  end

  @doc """
  The tracking-policy check of one line as a reason text: `:ok` or `{:error, reason}`. The receipt
  (`masters/2`) and the opening document (REQ-725) both use it, so the mapping has one definition.
  """
  @spec tracking_result(String.t(), String.t(), String.t() | nil) :: :ok | {:error, String.t()}
  def tracking_result(prefix, item_id, lot_id) do
    policy =
      case CatalogItems.lookup(prefix, item_id) do
        {:ok, %{"tracking_policy" => policy}} when is_binary(policy) -> policy
        _none -> "none"
      end

    if policy == "serial" do
      {:error, "tracking_policy_not_supported"}
    else
      case CatalogItems.validate_capture(prefix, item_id, capture(prefix, policy, lot_id)) do
        :ok -> :ok
        other -> {:error, tracking_reason(other)}
      end
    end
  end

  defp capture(prefix, "expiry", lot_id) when is_binary(lot_id) do
    expiry =
      case CatalogItems.lookup(prefix, lot_id) do
        {:ok, %{"entity_type" => "catalog_lot"} = lot} -> lot["expiry_date"]
        _other -> nil
      end

    %{"lot" => lot_id, "expiry" => expiry}
  end

  defp capture(_prefix, _policy, lot_id), do: %{"lot" => lot_id}

  @doc false
  @spec tracking_reason(term()) :: String.t()
  def tracking_reason({:error, {:capture_required, "lot"}}), do: "lot_required"
  def tracking_reason({:error, {:capture_not_allowed, "lot"}}), do: "lot_not_allowed"
  def tracking_reason({:error, {:capture_required, "expiry"}}), do: "lot_expiry_missing"
  def tracking_reason({:error, {:capture_invalid, "expiry"}}), do: "lot_expiry_missing"
  def tracking_reason(_other), do: "tracking_invalid"

  defp check(true, _reason), do: :ok
  defp check(false, reason), do: {:error, {reason, %{}}}

  defp check(true, _reason, _side), do: :ok
  defp check(false, reason, side), do: {:error, {reason, %{"side" => side}}}

  # REQ-776: a master check of the commission names the key it is about, not the side.
  defp field_check(true, _reason, _field), do: :ok
  defp field_check(false, reason, field), do: {:error, {reason, %{"field" => field}}}
end
