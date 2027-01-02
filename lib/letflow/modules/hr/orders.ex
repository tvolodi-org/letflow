defmodule Letflow.Modules.Hr.Orders do
  @moduledoc """
  T-4425 (HR slice H2, build task B2; design `docs/bp/hr/h2-order-engine.md` 4.1, 4.4 and 5.1):
  draft orders. `create/3`, `update/4`, `delete/3`, `get/2` and `list/2` over the managed type
  `hr_order`, called by `Letflow.Modules.Hr.Router` after `:HrAccess` passed at the request edge.

  The module is the Owner of its types, so the writes go through `Letflow.Entities.Records` with
  the module authority. `prefix` comes from the authenticated tenant on the server side only
  (INV-1); no function takes a tenant identifier. A draft has no number and state `draft`;
  `state`, `series`, `kind`, `register_row_id` and the cancel links are never taken from a body.
  `approve/3` (T-4426, B3) is "Execute and approve" in mode one person (design 5.2). `print/3`
  and `close/3` (T-4428, B5) are the two states after the approval (design 5.1): the print of the
  filled order (`printed`, the number is fixed) and the mark after the paper signature (`closed`).
  The kind `cancellation` is created by `cancel/4` (T-4427,
  B4), not by `create/3` (`unknown_order_kind` there); approving it runs `apply_cancellation/2`
  inside the approve transaction: the cited order becomes `cancelled`, the cited kind's
  `reverse/3` runs and `NumberSequences.cancel_number/4` logs its number (a gap, because the
  cancelling order is numbered in the same series just before; design 5.3).

  Refusals write nothing: `:unknown_order_kind`, `:employees_invalid`, `{:field_invalid, key}`,
  `{:field_not_allowed, key}`, the refusals of the time kinds
  (`Letflow.Modules.Hr.TimeOrders`; a blank overtime `basis` is `:consent_required`), the refusals of the
  transfer kind (`:unit_not_found`, `:unit_inactive`, `:position_not_found`, `:position_inactive`,
  `:position_not_in_unit`, `:transfer_no_change`; `check_transfer/2` below), `:order_not_draft`, `:order_not_approved`, `:order_not_printed`,
  `:not_found` (an unknown, deleted, foreign
  or other-type id: INV-5). Byte bounds come first (`basis`, `title`, `legal_basis`, `place` at
  most 500 bytes).

  T-4775 (HR slice H8, build task H8-1; design `docs/bp/hr/h8-order-transfer.md`) adds the kind
  `transfer` (the К series, one working card): the body names the new unit, the new position
  (may be empty) and the date the move begins, and the data checks of the design (3.3) run at the
  create, at the edit and again at the approval. The transfer writes nothing else: the effects on
  the assignment register and on the org record are the workflow slice p3.

  No masking, encryption, reveal action or read log (D-277, postponed). The history of a draft
  is the record history of the versioned record, including the delete event.

  T-4826 (HR slice H2; the gap analysis of the BA page `docs/bp/hr-gap-analysis.md`, proposal
  P-02, BP-HR-23) adds `history/2`: the facts of one order's life, oldest first, read by the
  HR route `GET /orders/:id/history`. The history is the record's own versioned history, so a
  deleted draft keeps its history (the delete event is its last row) even though the draft
  itself is gone from the register and from `get/2` (design
  `docs/bp/hr/h2-order-engine.md` 5.1).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.RecordHistory
  alias Letflow.Entities.Records
  alias Letflow.Instances
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.DocumentSigner
  alias Letflow.Modules.Hr.OrderApproval
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.TimeOrders
  alias Letflow.Modules.Org
  alias Letflow.Modules.ReadApi
  alias Letflow.NumberSequences
  alias Letflow.Repo

  @type_name "hr_order"
  @card "hr_employee_card"
  @employee "org_employee"
  @text_max 500
  @list_cap 500
  @history_limit 200
  @create_keys ~w(kind order_date place title legal_basis basis body employees signer_id)
  @update_keys ~w(order_date place title legal_basis basis body employees signer_id)
  @states ~w(draft executed approved printed closed cancelled)
  # The body of the transfer order (T-4775, H8-1): the new unit, the new position (may be empty)
  # and the date the move begins. Any other key is refused.
  @transfer_keys ~w(new_unit_id new_position_id from_date)

  @doc """
  Creates a draft. `attrs` (string keys): `kind`, `order_date` (ISO date), `basis`, `employees`
  required; `place`, `title`, `legal_basis`, `body` optional. `opts`: `:actor_id` (uuid, required)
  and `:idempotency_key` (text, generated when absent). Returns `{:ok, order_map}`.
  """
  @spec create(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, opts) when is_binary(prefix) and is_map(opts) do
    with :ok <- check_map(attrs),
         :ok <- check_keys(attrs, @create_keys),
         {:ok, series} <- series_of(Map.get(attrs, "kind")),
         fv =
           attrs
           |> Map.take(@create_keys)
           |> Map.merge(%{"series" => series, "state" => "draft"})
           |> Map.merge(author(opts))
           |> without_empty_signer(),
         :ok <- validate(prefix, fv),
         :ok <- DocumentSigner.check(prefix, fv["signer_id"], List.wrap(fv["employees"])) do
      with_employee_lock(prefix, fv, fn ->
        with {:ok, fv} <- expand(prefix, fv, nil), do: write(:create, prefix, nil, fv, opts)
      end)
    end
  end

  @doc "Changes the editable fields of a draft (whole-document replace of the merged values)."
  @spec update(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def update(prefix, id, attrs, opts) when is_binary(prefix) and is_map(opts) do
    with :ok <- check_map(attrs),
         {:ok, order} <- get(prefix, id),
         :ok <- check_keys(attrs, update_keys(order)),
         :ok <- check_draft(order),
         fv =
           order
           |> Map.drop(["record_id", "entity_type"])
           |> unexpand()
           |> Map.merge(attrs)
           |> without_empty_signer()
           |> without_foreign_signer(prefix, attrs),
         :ok <- validate(prefix, fv),
         :ok <- DocumentSigner.check(prefix, attrs["signer_id"], List.wrap(fv["employees"])) do
      id = order["record_id"]

      with_employee_lock(prefix, fv, fn ->
        with {:ok, fv} <- expand(prefix, fv, id), do: write(:update, prefix, id, fv, opts)
      end)
    end
  end

  @doc "Deletes a draft; the delete event stays in the record history."
  @spec delete(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def delete(prefix, id, opts) when is_binary(prefix) and is_map(opts) do
    with {:ok, order} <- get(prefix, id),
         :ok <- check_draft(order),
         {:ok, _} <- write(:delete, prefix, order["record_id"], nil, opts) do
      {:ok, order}
    end
  end

  @doc """
  Execute and approve in mode one person (design 5.2), in ONE transaction: lock the order, check
  it is a draft and (year series) that its date is in the year of the approval instant in the
  tenant zone or in December of the year before it while the approval instant is in January (the
  rule of the year, `order_period/2`),
  create the register row of its series (the records pipeline allocates the number under the
  counter lock, from the sequence of the year of the order's OWN date), write the two history
  facts as two separate record versions
  (`executed`, then `approved`; the actor and the instant of each are the event's own), then run
  the kind's `post/3`. Any refusal rolls everything back, so a failed approval uses no number.
  Returns `{:ok, order}` with the formatted `number` added. Refusals: `:not_found`,
  `:order_not_draft`, `:order_date_outside_period`, and whatever the kind's `post/3` answers.
  """
  @spec approve(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def approve(prefix, id, opts) when is_binary(prefix) and is_map(opts) do
    actor = Map.get(opts, :actor_id)
    if not is_binary(actor), do: raise(ArgumentError, "Hr.Orders: opts need :actor_id")

    # B7: a stored approval route for `hr` is the mode `by process roles` (design 5.4).
    case OrderApproval.mode(prefix) do
      :process_roles -> OrderApproval.step(prefix, id, opts)
      :one_person -> approve_one_person(prefix, id, actor)
    end
  end

  defp approve_one_person(prefix, id, actor) do
    locked_transaction(prefix, id, fn ->
      with {:ok, order} <- get(prefix, id),
           :ok <- lock(prefix, order["record_id"]),
           {:ok, order} <- get(prefix, id),
           :ok <- check_draft(order),
           {:ok, period} <- order_period(prefix, order),
           {:ok, reg_id} <- create_register_row(prefix, order, actor, period),
           {:ok, _} <- set_state(prefix, order, %{"state" => "executed"}, actor),
           approved = approved_values(prefix, order, reg_id),
           {:ok, _} <-
             set_state(prefix, Map.merge(order, %{"state" => "executed"}), approved, actor),
           {:ok, order} <- get(prefix, id),
           :ok <- OrderKinds.post(order["kind"], order, %{prefix: prefix, actor_id: actor}),
           # a kind's posting may store values on the order (leave, D3)
           {:ok, order} <- get(prefix, id) do
        {:ok, type} = OrderKinds.register_type(order["series"])
        Map.put(order, "number", NumberSequences.number_for(type, reg_id, prefix))
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  The approval of an `executed` order after the route stage approved it (mode by process roles,
  design 5.4), in ONE transaction: the same steps as `approve/3` from "create the register row"
  on. `{:error, :order_not_executed}` for any other state, so a repeat is refused and writes nothing.
  """
  @spec complete_approval(String.t(), term(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def complete_approval(prefix, id, actor) do
    locked_transaction(prefix, id, fn ->
      with {:ok, order} <- get(prefix, id),
           :ok <- lock(prefix, order["record_id"]),
           {:ok, order} <- get(prefix, id),
           :ok <- check_executed(order),
           {:ok, period} <- order_period(prefix, order),
           {:ok, reg_id} <- create_register_row(prefix, order, actor, period),
           approved = approved_values(prefix, order, reg_id),
           {:ok, _} <- set_state(prefix, order, approved, actor),
           {:ok, order} <- get(prefix, id),
           :ok <- OrderKinds.post(order["kind"], order, %{prefix: prefix, actor_id: actor}),
           {:ok, order} <- get(prefix, id) do
        {:ok, type} = OrderKinds.register_type(order["series"])
        Map.put(order, "number", NumberSequences.number_for(type, reg_id, prefix))
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # The approval fixes the signer and the printed values on the order (T-5366).
  defp approved_values(prefix, order, register_row_id) do
    cards = List.wrap(order["employees"])
    company = DocumentSigner.company_of(prefix, cards)

    %{
      "state" => "approved",
      "register_row_id" => register_row_id,
      "signer_snapshot" =>
        DocumentSigner.snapshot(prefix, company["record_id"], order["order_date"], order)
    }
  end

  # The person who creates the order: the default signer of the draft when they may sign.
  defp author(%{actor_id: actor}) when is_binary(actor), do: %{"drafted_by" => actor}
  defp author(_opts), do: %{}

  # An empty choice means "follow the list".
  defp without_empty_signer(%{"signer_id" => value} = fv) when value in [nil, ""],
    do: Map.delete(fv, "signer_id")

  defp without_empty_signer(fv), do: fv

  # A STORED signer of another company (the employees changed) is not kept: the draft follows the
  # list of the new company. A `signer_id` sent in this request is checked and refused instead.
  defp without_foreign_signer(fv, _prefix, %{"signer_id" => _sent}), do: fv

  defp without_foreign_signer(fv, prefix, _attrs) do
    case DocumentSigner.check(prefix, fv["signer_id"], List.wrap(fv["employees"])) do
      :ok -> fv
      _ -> Map.delete(fv, "signer_id")
    end
  end

  @doc false
  def check_executed(%{"state" => "executed"}), do: :ok
  def check_executed(_), do: {:error, :order_not_executed}

  @doc false
  def check_draft_state(order), do: check_draft(order)

  @doc false
  def check_period_of(prefix, order) do
    case order_period(prefix, order) do
      {:ok, _period} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Prints the FILLED order (design 5.1): the state becomes `printed` and the number is fixed. A
  reprint of a printed order keeps the state `printed` and writes the fact again, so the history
  of the order shows the reprint as a change of a printed order (a reprint moves no state, and the
  record carries no marker that would tell it apart from any other write that keeps the state).
  The form itself is built by the caller
  (`Letflow.Modules.Hr.OrderPrint`), so a print that fails to render leaves the order as it was.

  Only an `approved` or a `printed` order may be printed (design 4.4): any other state is
  `{:error, :order_not_approved}` and nothing is written. The state change is one record version
  in one transaction, so the actor and the instant of the print are the version's own.
  """
  @spec print(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def print(prefix, id, opts) when is_binary(prefix) and is_map(opts) do
    actor = Map.get(opts, :actor_id)
    if not is_binary(actor), do: raise(ArgumentError, "Hr.Orders: opts need :actor_id")

    Repo.transaction(fn ->
      with {:ok, order} <- get(prefix, id),
           :ok <- lock(prefix, order["record_id"]),
           {:ok, order} <- get(prefix, id),
           :ok <- check_printable(order),
           {:ok, printed} <- set_state(prefix, order, %{"state" => "printed"}, actor) do
        printed
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Marks the printed order `closed` after the paper signature (design 5.1): one record version and
  the history fact "closed by X at T".

  Only a `printed` order may be closed (design 4.4): any other state is
  `{:error, :order_not_printed}` and nothing is written.
  """
  @spec close(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def close(prefix, id, opts) when is_binary(prefix) and is_map(opts) do
    actor = Map.get(opts, :actor_id)
    if not is_binary(actor), do: raise(ArgumentError, "Hr.Orders: opts need :actor_id")

    Repo.transaction(fn ->
      with {:ok, order} <- get(prefix, id),
           :ok <- lock(prefix, order["record_id"]),
           {:ok, order} <- get(prefix, id),
           :ok <- check_printed(order),
           {:ok, closed} <- set_state(prefix, order, %{"state" => "closed"}, actor) do
        closed
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Creates the cancelling draft of an `approved`, `printed` or `closed` order (design 5.3 step 1):
  kind `cancellation`, the series and employees of the cited order, `cancels_order_id`. `attrs`:
  `reason` and `basis` (required text), `order_date` (optional ISO date; by default today in the
  tenant zone, the zone of the year rule of the approval).
  Refusals: `:not_found`, `:order_not_cancellable` (wrong state, itself a cancellation, already
  cancelled, or already cited by an open draft cancellation), `{:field_invalid, key}`.
  """
  @spec cancel(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def cancel(prefix, id, attrs, opts) when is_binary(prefix) and is_map(opts) do
    with :ok <- check_map(attrs),
         :ok <- check_keys(attrs, ~w(reason basis order_date)),
         {:ok, cited} <- get(prefix, id),
         :ok <- cancellable(cited),
         :ok <- not_cited_by_draft(prefix, cited["record_id"]),
         date = Map.get(attrs, "order_date") || tenant_today(prefix, cited["series"]),
         fv = %{
           "kind" => "cancellation",
           "series" => cited["series"],
           "state" => "draft",
           "order_date" => date,
           "basis" => Map.get(attrs, "basis"),
           "body" => %{"reason" => Map.get(attrs, "reason")},
           "employees" => cited["employees"],
           "cancels_order_id" => cited["record_id"]
         },
         fv = Map.merge(fv, author(opts)),
         :ok <- validate(prefix, fv) do
      write(:create, prefix, nil, fv, opts)
    end
  end

  @doc """
  The posting of an approved cancelling order, run by `OrderKinds.post/3` inside the approve
  transaction: lock the cited order, re-check it is cancellable, run the cited kind's `reverse/3`,
  mark it `cancelled` with `cancelled_by_order_id`, then `NumberSequences.cancel_number/4` for its
  register row. Any refusal rolls the whole approval back.
  """
  @spec apply_cancellation(map(), map()) :: :ok | {:error, term()}
  def apply_cancellation(order, %{prefix: prefix, actor_id: actor} = ctx) do
    with cited_id when is_binary(cited_id) <- order["cancels_order_id"],
         :ok <- lock(prefix, cited_id),
         {:ok, cited} <- get(prefix, cited_id),
         :ok <- cancellable(cited),
         :ok <- OrderKinds.reverse(cited["kind"], cited, ctx),
         changes = %{"state" => "cancelled", "cancelled_by_order_id" => order["record_id"]},
         {:ok, _} <- set_state(prefix, cited, changes, actor),
         {:ok, type} <- OrderKinds.register_type(cited["series"]),
         {:ok, _} <- cancel_number(type, cited["register_row_id"], actor, prefix) do
      :ok
    else
      {:error, :not_found} -> {:error, :order_not_cancellable}
      {:error, _} = err -> err
      _ -> {:error, :order_not_cancellable}
    end
  end

  defp cancel_number(type, row_id, actor, prefix) when is_binary(row_id),
    do: NumberSequences.cancel_number(type, row_id, actor, prefix)

  defp cancel_number(_type, _row_id, _actor, _prefix), do: {:error, :order_not_cancellable}

  defp cancellable(%{"kind" => kind, "state" => state} = order)
       when kind != "cancellation" and state in ~w(approved printed closed) do
    if is_nil(order["cancelled_by_order_id"]), do: :ok, else: {:error, :order_not_cancellable}
  end

  defp cancellable(_), do: {:error, :order_not_cancellable}

  defp not_cited_by_draft(prefix, id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == ^@type_name and not r.deleted and
            fragment("?->>'cancels_order_id' = ?", r.field_values, ^id) and
            fragment("?->>'state' = 'draft'", r.field_values)
      )

    if Repo.exists?(q, prefix: prefix), do: {:error, :order_not_cancellable}, else: :ok
  end

  defp lock(prefix, record_id) do
    q =
      from(r in Latest, where: r.record_id == ^record_id, lock: "FOR UPDATE", select: r.record_id)

    if Repo.one(q, prefix: prefix), do: :ok, else: {:error, :not_found}
  end

  # Today on a wall clock of the tenant, not of UTC: around New Year the UTC date is still in the
  # year before, and the order would carry the date of the wrong year.
  defp tenant_today(prefix, series) do
    with {:ok, type} <- OrderKinds.register_type(series),
         {:ok, definition} <- NumberSequences.fetch_binding(type, prefix) do
      Date.to_iso8601(NumberSequences.current_date(definition))
    else
      _ -> Date.to_iso8601(Date.utc_today())
    end
  end

  # A year series needs the order date in the year of the approval instant (tenant zone) or in
  # December of the year before it WHILE the approval instant is in January: an order dated in
  # December can be approved in January (the rule of the year, the owner of 2 Jan 2027). From
  # February on the order of December is refused, like any order older than that.
  #
  # The period of the number is the year of the order's OWN date, so the year of the number and
  # the year of the order never differ; `nil` for a series without a period (the number counts
  # from the first one).
  defp order_period(prefix, %{"series" => series, "order_date" => date}) do
    {:ok, type} = OrderKinds.register_type(series)

    case NumberSequences.fetch_binding(type, prefix) do
      {:ok, %{period: "year"} = definition} ->
        {current, current_month} = approval_period(definition)

        case order_date_parts(date) do
          {year, _month} when year == current ->
            {:ok, Integer.to_string(year)}

          # The exception of the owner (2 Jan 2027): the order of December is approved in JANUARY
          # of the next year. From February on the window is closed.
          {year, 12} when year == current - 1 and current_month == 1 ->
            {:ok, Integer.to_string(year)}

          _other ->
            {:error, :order_date_outside_period}
        end

      _ ->
        {:ok, nil}
    end
  end

  # The year and the month of the approval instant in the zone of the tenant that owns the series
  # (the same clock the number sequence stamps its counter with).
  defp approval_period(definition) do
    date = NumberSequences.current_date(definition)
    {date.year, date.month}
  end

  # The year and the month of the order date, or `:error` when it is not an ISO date (an order
  # whose date is not a date carries no year and is refused). The first ten characters are the
  # date itself, so a value with a time part (an ISO instant) is read as its day.
  defp order_date_parts(date) when is_binary(date) do
    case Date.from_iso8601(String.slice(date, 0, 10)) do
      {:ok, %Date{year: year, month: month}} -> {year, month}
      _error -> :error
    end
  end

  defp order_date_parts(_date), do: :error

  defp create_register_row(prefix, order, actor, period) do
    {:ok, type} = OrderKinds.register_type(order["series"])

    fv = %{
      "order_id" => order["record_id"],
      "kind" => order["kind"],
      "order_date" => order["order_date"],
      "employee_short_names" => short_names(prefix, order["employees"]),
      "approved_by" => actor,
      "approved_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    }

    attrs = %{
      entity_type: type,
      field_values: fv,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    # The number is taken from the sequence of the year of the order's own date (T-5689).
    case Records.create_record(attrs, prefix, owner(), number_period: period) do
      {:ok, %{record: record}} -> {:ok, record.record_id}
      {:error, _} = err -> err
    end
  end

  @doc """
  The short names ("Surname I.O.") of the employee cards of an order, joined by ", " (never an
  IIN). The register row of the series carries the same text (design 4.1) and the printed order
  carries it as the names of its lines (T-4428, `Letflow.Modules.Hr.OrderPrint`).
  """
  @spec short_names(String.t(), term()) :: String.t()
  def short_names(prefix, ids) when is_list(ids) do
    ids
    |> Enum.map(&short_name(prefix, &1))
    |> Enum.join(", ")
  end

  def short_names(_prefix, _ids), do: ""

  @doc """
  The short name ("Surname I.O.") of one employee card, or an empty text when the card is not
  there.
  """
  @spec short_name(String.t(), term()) :: String.t()
  def short_name(prefix, card_id) when is_binary(prefix) do
    case ReadApi.lookup(prefix, card_id, [@card]) do
      {:ok, card} -> card_short_name(card)
      _ -> ""
    end
  end

  defp card_short_name(c) do
    initials =
      [c["name"], c["patronymic"]]
      |> Enum.filter(&(is_binary(&1) and &1 != ""))
      |> Enum.map_join(&(String.first(&1) <> "."))

    String.trim("#{c["surname"]} #{initials}")
  end

  @doc false
  def set_state(prefix, order, changes, actor) do
    fv = order |> Map.drop(["record_id", "entity_type"]) |> Map.merge(changes)
    do_write(:update, prefix, order["record_id"], fv, actor, Ecto.UUID.generate())
  end

  @doc "The live order `id`, or `{:error, :not_found}` for any id that is not one of this tenant."
  @spec get(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def get(prefix, id), do: ReadApi.lookup(prefix, id, [@type_name])

  @doc """
  The history of one order (T-4826, the gap analysis P-02): the facts of the order's life, oldest
  first, one row per record version -- "created", "changed" (a change that did not move the
  state), the state the order reached ("executed", "approved", "printed", "closed", "cancelled")
  and "deleted" (the delete event of a deleted draft). Each row carries the actor of the version,
  the instant of it and the display name of the actor (nil for a system write or for a user that
  no longer exists), so the screen never shows a raw id.

  The history is the record's own versioned history (`Letflow.Entities.RecordHistory`), so it holds
  the delete event of a deleted draft: the draft is gone from the register and from `get/2`, but its
  history is still there (design `docs/bp/hr/h2-order-engine.md` 5.1). At most #{@history_limit}
  rows are read; `truncated` says that more exist.

  An id that is not an order of this tenant (unknown, another type, another tenant) is
  `{:error, :not_found}` (INV-5, INV-10).
  """
  @spec history(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def history(prefix, id) when is_binary(prefix) do
    with {:ok, record_id} <- Ecto.UUID.cast(id),
         {:ok, _row} <- Latest.get(record_id, @type_name, prefix),
         {:ok, events} <-
           RecordHistory.events_page(prefix, @type_name, record_id, nil, @history_limit + 1) do
      {page, rest} = Enum.split(events, @history_limit)
      {:ok, %{"items" => facts(page, prefix), "truncated" => rest != []}}
    else
      _ -> {:error, :not_found}
    end
  end

  # One row per record version: the fact of the version, its actor and its instant.
  defp facts(events, prefix) do
    names = Instances.actor_display_names(events, prefix: prefix)

    events
    |> Enum.with_index()
    |> Enum.map_reduce(nil, fn {event, index}, previous_state ->
      {name, state} = fact_of(event, previous_state, index == 0)

      row = %{
        "event" => name,
        "actor_id" => event.actor_id,
        "actor_display_name" => Map.get(names, event.actor_id),
        "at" => DateTime.to_iso8601(event.created_at)
      }

      {row, state}
    end)
    |> elem(0)
  end

  # The fact of one version of the order.
  #
  # The NAME of the event type is not read here. The platform owns those names
  # (`Letflow.Entities.EventTypes` writes them once) and only the four lib files that interpret the
  # event stream may name them: the append-only pin of `test/letflow/entities/records_test.exs`
  # refuses a new file that names the update or the delete event type, because such a file reads
  # like a new write path. What says which kind of event this is, instead:
  #
  #   * the create event is the FIRST event of the record's stream (the projector of the platform
  #     refuses a stream that does not start with one: `Letflow.Entities.Record.Projector`);
  #   * the delete event carries no `field_values` and no `before`/`after`: its payload holds only
  #     `entity_type`, `entity_def_version` and `record_id` (the same rule the platform's own
  #     history route uses to leave `field_values` out of a row). A module migration event carries
  #     `before`/`after` instead of the document, so it is not the delete event;
  #   * every other event is an update: it carries the whole `field_values` of the new version.
  defp fact_of(event, previous_state, first?) do
    cond do
      first? -> {"created", state_of(event)}
      deleted?(event) -> {"deleted", nil}
      true -> changed_fact(event, previous_state)
    end
  end

  defp changed_fact(event, previous_state) do
    state = state_of(event)

    if is_binary(state) and state != previous_state,
      do: {state, state},
      else: {"changed", state || previous_state}
  end

  # The delete event of a record: its payload carries neither the document nor the keys of a
  # module migration.
  defp deleted?(%{payload: payload}) when is_map(payload),
    do: not Map.has_key?(payload, "field_values") and not Map.has_key?(payload, "before")

  defp deleted?(_event), do: false

  # The state of the order in the payload of the event (the document of that version).
  defp state_of(%{payload: %{"field_values" => %{"state" => state}}}) when is_binary(state),
    do: state

  defp state_of(_event), do: nil

  @doc """
  The number of orders the list of the register reads at most. The screen shows the same number
  when its list is cut, and the printed register names it in its note.
  """
  @spec list_cap() :: pos_integer()
  def list_cap, do: @list_cap

  @doc """
  The orders of the tenant, filtered by `series` (`ls|k|p`), `state` and `year` (of `order_date`),
  newest date first, at most #{@list_cap} (`truncated` says when more exist). A bad filter value
  is `{:error, {:field_invalid, key}}`.
  """
  @spec list(String.t(), map()) ::
          {:ok, %{items: [map()], truncated: boolean()}} | {:error, term()}
  def list(prefix, filters) when is_binary(prefix) and is_map(filters) do
    with :ok <- check_filter(filters, "series", OrderKinds.series()),
         :ok <- check_filter(filters, "state", @states),
         {:ok, year} <- year_filter(filters) do
      rows =
        from(r in Latest, where: r.entity_type == ^@type_name and not r.deleted)
        |> filter_field("series", filters)
        |> filter_field("state", filters)
        |> filter_year(year)
        |> Ecto.Query.order_by([r],
          desc: fragment("?->>'order_date'", r.field_values),
          asc: r.record_id
        )
        |> Ecto.Query.limit(^(@list_cap + 1))
        |> Repo.all(prefix: prefix)

      items =
        rows
        |> Enum.take(@list_cap)
        |> Enum.map(&Map.put(&1.field_values, "record_id", &1.record_id))

      {:ok, %{items: with_numbers(prefix, items), truncated: length(rows) > @list_cap}}
    end
  end

  def list(_prefix, _filters), do: {:error, {:field_invalid, "filters"}}

  @doc """
  The orders of one employee card (H7-1): every live order that names the card as its employee
  (`employees`) or as a line of its body, newest date first, at most #{@list_cap}. An id that is
  not a card of this tenant (unknown, malformed, another tenant's) is `{:error, :not_found}`.
  """
  @spec for_employee(String.t(), term()) ::
          {:ok, %{items: [map()], truncated: boolean()}} | {:error, :not_found}
  def for_employee(prefix, id) when is_binary(prefix) do
    with {:ok, %{"record_id" => card_id}} <- ReadApi.lookup(prefix, id, [@card]) do
      as_employee = [card_id]
      as_line = [%{"employee_id" => card_id}]

      rows =
        from(r in Latest,
          where:
            r.entity_type == ^@type_name and not r.deleted and
              (fragment("?->'employees' @> ?::jsonb", r.field_values, ^as_employee) or
                 fragment("?->'body'->'lines' @> ?::jsonb", r.field_values, ^as_line)),
          order_by: [desc: fragment("?->>'order_date'", r.field_values), asc: r.record_id],
          limit: ^(@list_cap + 1)
        )
        |> Repo.all(prefix: prefix)

      items =
        rows
        |> Enum.take(@list_cap)
        |> Enum.map(&Map.put(&1.field_values, "record_id", &1.record_id))

      {:ok, %{items: with_numbers(prefix, items), truncated: length(rows) > @list_cap}}
    end
  end

  def for_employee(_prefix, _id), do: {:error, :not_found}

  @doc """
  Adds the formatted `number` to every order that holds one (`register_row_id`), for the READS of
  the screens; a draft gets no key. The number lives on the register row and not on the order
  record (design 4.2), so `get/2` does not carry it: never write a map with this key back. One query
  per series of the list.
  """
  @spec with_numbers(String.t(), [map()]) :: [map()]
  def with_numbers(prefix, orders) when is_binary(prefix) and is_list(orders) do
    numbers =
      orders
      |> Enum.filter(&is_binary(&1["register_row_id"]))
      |> Enum.group_by(& &1["series"], & &1["register_row_id"])
      |> Enum.reduce(%{}, fn {series, row_ids}, acc ->
        case OrderKinds.register_type(series) do
          {:ok, type} -> Map.merge(acc, NumberSequences.numbers_for(type, row_ids, prefix))
          _ -> acc
        end
      end)

    Enum.map(orders, fn order ->
      case Map.fetch(numbers, order["register_row_id"]) do
        {:ok, number} -> Map.put(order, "number", number)
        :error -> order
      end
    end)
  end

  # --- filters --------------------------------------------------------------------------------

  defp check_filter(filters, key, allowed) do
    case Map.get(filters, key) do
      nil -> :ok
      v when is_binary(v) -> if v in allowed, do: :ok, else: {:error, {:field_invalid, key}}
      _ -> {:error, {:field_invalid, key}}
    end
  end

  defp year_filter(filters) do
    case Map.get(filters, "year") do
      nil ->
        {:ok, nil}

      v when is_binary(v) and byte_size(v) <= 4 ->
        if v =~ ~r/\A\d{4}\z/, do: {:ok, v}, else: {:error, {:field_invalid, "year"}}

      _ ->
        {:error, {:field_invalid, "year"}}
    end
  end

  defp filter_field(query, key, filters) do
    case Map.get(filters, key) do
      nil -> query
      v -> from(r in query, where: fragment("?->>? = ?", r.field_values, ^key, ^v))
    end
  end

  defp filter_year(query, nil), do: query

  defp filter_year(query, year),
    do: from(r in query, where: fragment("left(?->>'order_date', 4) = ?", r.field_values, ^year))

  # --- validation -----------------------------------------------------------------------------

  defp check_map(attrs), do: if(is_map(attrs), do: :ok, else: {:error, {:field_invalid, "attrs"}})

  defp check_keys(attrs, allowed) do
    case Enum.find(Map.keys(attrs), &(&1 not in allowed)) do
      nil -> :ok
      key -> {:error, {:field_not_allowed, to_string(key)}}
    end
  end

  defp update_keys(%{"kind" => "cancellation"}), do: @update_keys -- ["employees"]
  defp update_keys(_), do: @update_keys

  # One open dismissal per employee (R4): the check and the write run under the card's lock.
  defp with_employee_lock(prefix, %{"kind" => "dismissal", "employees" => [emp]}, fun),
    do: Hr.Cards.with_card_lock(prefix, emp, fun)

  defp with_employee_lock(_prefix, _fv, fun), do: fun.()

  # The hiring kind copies position, unit, start date, salary and probation from its contract; the
  # dismissal kind checks its refusal rules and copies position, unit and contract; the leave kind
  # checks its content and copies the stored count.
  defp expand(prefix, %{"kind" => "hiring"} = fv, _id), do: Hr.Hiring.expand(prefix, fv)
  defp expand(prefix, %{"kind" => "dismissal"} = fv, id), do: Hr.Dismissal.expand(prefix, fv, id)
  defp expand(prefix, %{"kind" => "leave"} = fv, _id), do: Hr.Leave.expand(prefix, fv)
  defp expand(_prefix, fv, _id), do: {:ok, fv}

  # The stored body of a hiring draft is already expanded; an edit starts from `contract_id` only
  # and is expanded again (a body the caller sends replaces it whole and is validated as sent).
  defp unexpand(%{"kind" => "hiring", "body" => %{"contract_id" => cid}} = fv),
    do: Map.put(fv, "body", %{"contract_id" => cid})

  defp unexpand(%{"kind" => "dismissal", "body" => body} = fv),
    do: Map.put(fv, "body", Hr.Dismissal.typed_body(body))

  defp unexpand(fv), do: fv

  defp check_draft(%{"state" => "draft"}), do: :ok
  defp check_draft(_), do: {:error, :order_not_draft}

  @doc """
  Whether the order may be printed: an `approved` order, or a `printed` one (a reprint, design
  4.4). `:ok` or `{:error, :order_not_approved}`. The caller checks this before it builds the
  form, so a refused print says why and writes nothing.
  """
  @spec printable(map()) :: :ok | {:error, :order_not_approved}
  def printable(order) when is_map(order), do: check_printable(order)

  # The print of the filled form: from `approved`, or a reprint from `printed` (design 4.4).
  defp check_printable(%{"state" => state}) when state in ["approved", "printed"], do: :ok
  defp check_printable(_), do: {:error, :order_not_approved}

  # The mark after the paper signature: only from `printed` (design 4.4).
  defp check_printed(%{"state" => "printed"}), do: :ok
  defp check_printed(_), do: {:error, :order_not_printed}

  defp series_of(kind) do
    case OrderKinds.fetch(kind) do
      {:ok, %{series: s}} when is_binary(s) -> {:ok, s}
      _ -> {:error, :unknown_order_kind}
    end
  end

  defp validate(prefix, fv) do
    with :ok <- check_basis(Map.get(fv, "kind"), Map.get(fv, "basis")),
         :ok <- check_optional_texts(fv),
         :ok <- check_date(Map.get(fv, "order_date")),
         {:ok, ids} <- check_employees(prefix, fv),
         :ok <- check_kind_body(prefix, Map.get(fv, "kind"), Map.get(fv, "body"), ids) do
      :ok
    end
  end

  # The basis of an overtime order is the employee's consent (entities.md 1.5).
  defp check_basis("overtime", v) do
    if is_nil(v) or (is_binary(v) and byte_size(v) <= @text_max and String.trim(v) == ""),
      do: {:error, :consent_required},
      else: check_basis(v)
  end

  defp check_basis(_kind, v), do: check_basis(v)

  defp check_basis(v) when is_binary(v) do
    if byte_size(v) <= @text_max and String.trim(v) != "",
      do: :ok,
      else: {:error, {:field_invalid, "basis"}}
  end

  defp check_basis(_), do: {:error, {:field_invalid, "basis"}}

  defp check_optional_texts(fv) do
    Enum.find_value(~w(place title legal_basis), :ok, fn key ->
      case Map.get(fv, key) do
        nil -> nil
        v when is_binary(v) and byte_size(v) <= @text_max -> nil
        _ -> {:error, {:field_invalid, key}}
      end
    end)
  end

  defp check_date(v) when is_binary(v) and byte_size(v) <= 10 do
    case Date.from_iso8601(v) do
      {:ok, _} -> :ok
      _ -> {:error, {:field_invalid, "order_date"}}
    end
  end

  defp check_date(_), do: {:error, {:field_invalid, "order_date"}}

  # A cancelling order keeps the employees of the cited order (read-only).
  defp check_employees(_prefix, %{"kind" => "cancellation", "employees" => ids})
       when is_list(ids),
       do: {:ok, ids}

  # One to 200 distinct ids of cards of this tenant whose status is not `candidate` (bonus).
  defp check_employees(prefix, %{"kind" => kind, "employees" => ids}) when is_list(ids) do
    {:ok, %{employees: {min, max}}} = OrderKinds.fetch(kind)

    if length(ids) >= min and length(ids) <= max and length(Enum.uniq(ids)) == length(ids) and
         Enum.all?(ids, &card_ok?(prefix, kind, &1)),
       do: {:ok, ids},
       else: {:error, :employees_invalid}
  end

  defp check_employees(_prefix, _fv), do: {:error, :employees_invalid}

  defp card_ok?(prefix, kind, id) when is_binary(id) and byte_size(id) <= 36 do
    case ReadApi.lookup(prefix, id, [@card]) do
      # A dismissal refuses a card that is not working by its own rule R1 (`Hr.Dismissal`); a leave
      # refuses a status other than `working` with its own reason (R1, `Hr.Leave`).
      {:ok, %{"status" => s}} ->
        case kind do
          "dismissal" -> true
          "leave" -> true
          "hiring" -> s == "candidate"
          # T-4775 (H8-1): a transfer names a card that works: a candidate and a dismissed card
          # are refused (design 3.3, C1).
          "transfer" -> s == "working"
          _ -> s != "candidate"
        end

      _ ->
        false
    end
  end

  defp card_ok?(_prefix, _kind, _id), do: false

  defp check_kind_body(prefix, kind, body, ids) do
    cond do
      kind == "transfer" ->
        check_transfer(%{"employees" => ids, "body" => body}, %{prefix: prefix})

      TimeOrders.handles?(kind) ->
        TimeOrders.check(prefix, kind, body)

      true ->
        check_body(kind, body, ids)
    end
  end

  @doc """
  The data checks of a TRANSFER order (T-4775, HR slice H8, build task H8-1; design
  `docs/bp/hr/h8-order-transfer.md` 3.1 and 3.3): the employee is a card that works (C1), the new
  unit and the new position are asked of the org module, which holds the org's own rules (C2,
  C3), the date of the move is a date (C4) and the move changes something (C5). The ground (C6)
  is the engine's own check, which every kind has.

  The checks run at the create and at the edit of a draft and again at the approval (the kind's
  `post/3`), so a draft written before a retirement is refused and uses no number (D8).

  `:ok` or `{:error, reason}`: `:employees_invalid` (C1), `:unit_not_found`, `:unit_inactive`,
  `:position_not_found`, `:position_inactive`, `:position_not_in_unit` (C2, C3),
  `{:field_invalid, "from_date"}` (C4), `:transfer_no_change` (C5) and
  `{:field_invalid, "body"}` (a malformed body).
  """
  @spec check_transfer(map(), map()) :: :ok | {:error, term()}
  def check_transfer(%{"employees" => [card_id], "body" => body}, %{prefix: prefix})
      when is_binary(prefix) do
    with :ok <- transfer_body(body),
         {:ok, unit_id} <- transfer_unit_id(body),
         {:ok, position_id} <- transfer_position_id(body),
         :ok <- transfer_from_date(body),
         :ok <- transfer_card(prefix, card_id),
         {:ok, unit, position} <- transfer_placement(prefix, unit_id, position_id),
         :ok <- transfer_changes(prefix, card_id, unit, position) do
      :ok
    end
  end

  def check_transfer(_order, _ctx), do: {:error, {:field_invalid, "body"}}

  # The body of a transfer names three keys and nothing else.
  defp transfer_body(body) when is_map(body) do
    if Enum.all?(Map.keys(body), &(&1 in @transfer_keys)),
      do: :ok,
      else: {:error, {:field_invalid, "body"}}
  end

  defp transfer_body(_body), do: {:error, {:field_invalid, "body"}}

  defp transfer_unit_id(body) do
    case Map.get(body, "new_unit_id") do
      id when is_binary(id) and byte_size(id) > 0 and byte_size(id) <= 36 -> {:ok, id}
      _ -> {:error, {:field_invalid, "body"}}
    end
  end

  # The new position may be empty: the employee takes no position (design 3.1, D2).
  defp transfer_position_id(body) do
    case Map.get(body, "new_position_id") do
      nil -> {:ok, nil}
      "" -> {:ok, nil}
      id when is_binary(id) and byte_size(id) <= 36 -> {:ok, id}
      _ -> {:error, {:field_invalid, "body"}}
    end
  end

  defp transfer_from_date(body) do
    case Map.get(body, "from_date") do
      value when is_binary(value) and byte_size(value) <= 10 ->
        case Date.from_iso8601(value) do
          {:ok, _day} -> :ok
          _ -> {:error, {:field_invalid, "from_date"}}
        end

      _ ->
        {:error, {:field_invalid, "from_date"}}
    end
  end

  # C1: the card of the order works (the same rule the create and the edit use).
  defp transfer_card(prefix, card_id) do
    if card_ok?(prefix, "transfer", card_id), do: :ok, else: {:error, :employees_invalid}
  end

  # C2 and C3: the org's own rules, asked through the org module's public check (design 3.3,
  # option A): the unit is live, the position is live and belongs to that unit.
  defp transfer_placement(prefix, unit_id, position_id) do
    case Org.check_placement(prefix, unit_id, position_id) do
      {:ok, unit, position} -> {:ok, unit, position}
      {:error, reason} -> {:error, reason}
    end
  end

  # C5: the transfer changes something. The employee's current placement is the org employee
  # record behind the card (the card carries its id).
  defp transfer_changes(prefix, card_id, unit_id, position_id) do
    with {:ok, employee} <- org_employee_of(prefix, card_id) do
      if same_id?(employee["org_unit_id"], unit_id) and
           same_id?(employee["position_id"], position_id),
         do: {:error, :transfer_no_change},
         else: :ok
    else
      _ -> {:error, :employees_invalid}
    end
  end

  defp org_employee_of(prefix, card_id) do
    with {:ok, card} <- ReadApi.lookup(prefix, card_id, [@card]),
         {:ok, employee} <- ReadApi.lookup(prefix, card["org_employee_id"], [@employee]) do
      {:ok, employee}
    else
      _ -> {:error, :employees_invalid}
    end
  end

  defp same_id?(stored, canonical) when is_binary(stored),
    do: String.downcase(stored) == canonical

  defp same_id?(nil, nil), do: true
  defp same_id?(_stored, _canonical), do: false

  # Kind `bonus`: `reason` text and `lines` of an employee of the order and an amount > 0 with at
  # most two decimals (a digit-bounded text, so the decimal parser never sees a huge number).
  defp check_body("bonus", body, ids) when is_map(body) do
    with true <- text_ok?(Map.get(body, "reason")),
         lines when is_list(lines) and lines != [] <- Map.get(body, "lines"),
         true <- length(lines) <= 200 and Enum.all?(lines, &line_ok?(&1, ids)) do
      :ok
    else
      _ -> {:error, {:field_invalid, "body"}}
    end
  end

  # Kind `hiring`: `contract_id` only; the rest of the body is copied from the contract.
  defp check_body("hiring", %{"contract_id" => cid} = body, _ids)
       when is_binary(cid) and byte_size(cid) <= 36 and map_size(body) == 1,
       do: :ok

  defp check_body("hiring", _body, _ids), do: {:error, {:field_invalid, "body"}}

  # Kind `dismissal`: the whole body is checked by `Hr.Dismissal.expand/3`.
  defp check_body("dismissal", body, _ids) when is_map(body), do: :ok

  # Kind `leave`: `Leave.expand/2` checks the content.
  defp check_body("leave", body, _ids) when is_map(body), do: :ok

  defp check_body("cancellation", body, _ids) when is_map(body),
    do: if(text_ok?(Map.get(body, "reason")), do: :ok, else: {:error, {:field_invalid, "body"}})

  defp check_body(_kind, _body, _ids), do: {:error, {:field_invalid, "body"}}

  defp text_ok?(v), do: is_binary(v) and byte_size(v) <= @text_max and String.trim(v) != ""

  defp line_ok?(%{"employee_id" => id, "amount" => amount}, ids),
    do: id in ids and amount_ok?(amount)

  defp line_ok?(_, _), do: false

  defp amount_ok?(a) when is_binary(a),
    do: byte_size(a) <= 18 and a =~ ~r/\A[1-9]\d{0,14}(\.\d{1,2})?\z|\A0\.(0[1-9]|[1-9]\d?)\z/

  defp amount_ok?(_), do: false

  # --- writes ---------------------------------------------------------------------------------

  defp write(kind, prefix, id, fv, opts) do
    actor = Map.get(opts, :actor_id)
    idem = Map.get(opts, :idempotency_key) || Ecto.UUID.generate()

    if is_binary(actor) do
      do_write(kind, prefix, id, fv, actor, idem)
    else
      raise ArgumentError, "Hr.Orders: opts need :actor_id"
    end
  end

  defp do_write(:create, prefix, _id, fv, actor, idem) do
    attrs = %{entity_type: @type_name, field_values: fv, actor_id: actor, idempotency_key: idem}

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.create_record(attrs, prefix, owner()) do
      {:ok, %{record: record}} -> get(prefix, record.record_id)
      {:error, _} = err -> err
    end
  end

  defp do_write(:update, prefix, id, fv, actor, idem) do
    attrs = %{
      entity_type: @type_name,
      record_id: id,
      field_values: fv,
      actor_id: actor,
      idempotency_key: idem
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.update_record(attrs, prefix, owner()) do
      {:ok, _} -> get(prefix, id)
      {:error, _} = err -> err
    end
  end

  defp do_write(:delete, prefix, id, _fv, actor, idem) do
    attrs = %{entity_type: @type_name, record_id: id, actor_id: actor, idempotency_key: idem}

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.delete_record(attrs, prefix, owner()) do
      {:ok, _} -> {:ok, id}
      {:error, _} = err -> err
    end
  end

  defp owner, do: ManagedTypes.owner_for!(Hr)

  @doc """
  The short names of many employee cards in one read, by card id (the printed register of the
  orders, `Letflow.Modules.Hr.OrderPrint`, T-4592). A card that is not there has no entry.
  """
  @spec short_names_by_id(String.t(), [term()]) :: %{optional(String.t()) => String.t()}
  def short_names_by_id(prefix, ids) when is_binary(prefix) and is_list(ids) do
    prefix
    |> ReadApi.lookup_many(ids, @card)
    |> Map.new(fn card -> {card["record_id"], card_short_name(card)} end)
  end

  # A dismissal and the order that cancels it change the card and count the employee's open
  # dismissals, so their approval runs under the card's lock like the draft writers (R4).
  @doc false
  def locked_transaction(prefix, id, fun) do
    with {:ok, order} <- get(prefix, id),
         do: with_approval_lock(prefix, order, fn -> Repo.transaction(fun) end)
  end

  defp with_approval_lock(prefix, %{"kind" => "cancellation", "employees" => [emp]}, fun),
    do: Hr.Cards.with_card_lock(prefix, emp, fun)

  defp with_approval_lock(prefix, order, fun), do: with_employee_lock(prefix, order, fun)
end
