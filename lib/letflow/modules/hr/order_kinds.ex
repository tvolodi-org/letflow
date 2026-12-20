defmodule Letflow.Modules.Hr.OrderKinds do
  @moduledoc """
  T-4424 (HR slice H2, build task B1; design `docs/bp/hr/h2-order-engine.md` 4.3): the closed
  registry of HR order kinds and the three HR series.

  A kind says which series its approved orders are numbered in (`:ls` = Л/С, `:k` = К, `:p` = П) and
  how many employees an order of the kind may name. Later slices add their kind here (hiring and
  dismissal H3/H4, leave H5/H6, business trip H6); H2 ships `cancellation` and `bonus`; H3 B2 (T-4435) adds `hiring` (Л/С, one candidate card);
  H4-1 (T-4451) adds `dismissal` (Л/С, one working card, `Letflow.Modules.Hr.Dismissal`), H4-2
  (T-4452) its posting and reversal (`Letflow.Modules.Hr.DismissalEffects`) and H4-3 (T-4453) gives it one print template per
  dismissal type (`hr_order_dismissal_agreement`, `hr_order_dismissal_probation`); H5-2 (T-4457)
  adds `leave` (К, one working card) and H5-4 (T-4459) gives it its print template
  `hr_order_leave`.
  T-4591 adds `weekend_work`, `overtime` (series К) and `business_trip` (series П), plain documents
  whose approval posts the time rows (T-4697) (`Letflow.Modules.Hr.TimeOrders`).

  T-4775 (HR slice H8, build task H8-1; design `docs/bp/hr/h8-order-transfer.md`) adds
  `transfer` (series К, one working card): the transfer order of the entity slice. It posts
  nothing and reverses nothing (the effects on the assignment register and on the org record are
  the workflow slice p3), but its approval re-runs the data checks of the placement.
  T-4835 (the gap analysis P-10, BP-HR-81) gives the transfer its start in the web: a `draft` of
  the register, like the bonus and the three kinds of the working time.

  `cancellation` has no fixed series: it is numbered in the series of the order it cancels
  (design decision 2), so `series/2` takes that order's series for it.

  A kind also names the print form of its order (design 4.3): `bonus` prints the form
  `hr_order_bonus`, `cancellation` the form `hr_order_cancel` (T-4428, build task B5; the
  layouts are `priv/print_forms/hr_order_bonus.json` and `hr_order_cancel.json`, the wording is
  `priv/print_forms/messages.json`), `hiring` the form `hr_order_hire` (T-4437, H3 B6) and `leave`
  the form `hr_order_leave` (T-4459, H5-4). The three T-4591 kinds print `hr_order_weekend_work`,
  `hr_order_overtime` and `hr_order_business_trip`; the transfer prints `hr_order_transfer`
  (T-4775).
  """

  @series ~w(ls k p)
  @time_kinds ~w(weekend_work overtime business_trip)

  # T-4750: the START of every kind -- how the web opens the order of that kind. The registry owns
  # it, so the "New order" menu of the register is built from the kinds the module knows and cannot
  # drift from them.
  #
  # | Start | What the web does |
  # |---|---|
  # | `:draft` | the draft form of the kind opens in the register (the kinds the officer writes by hand) |
  # | `:hiring` | the hiring process opens: the hiring order is written by the process, not by hand |
  # | `:employee_tab` | the officer chooses the employee, then that tab of the card opens (`tab` names it) |
  # | `:cancel_order` | the officer chooses the order to cancel, then the cancelling section of that order opens |
  #
  # A kind with no start in the web yet is in `@not_available` with the reason the web shows beside
  # its disabled entry. A kind that is in NEITHER map is a defect: `starts_cover_kinds?/0` answers
  # false and the test of the registry fails.
  @starts %{
    "bonus" => %{start: :draft},
    "weekend_work" => %{start: :draft},
    "overtime" => %{start: :draft},
    "business_trip" => %{start: :draft},
    "hiring" => %{start: :hiring},
    "leave" => %{start: :employee_tab, tab: "leave"},
    "dismissal" => %{start: :employee_tab, tab: "dismissal"},
    "cancellation" => %{start: :cancel_order},
    # T-4835 (the gap analysis P-10, BP-HR-81): the transfer order is written by hand like the bonus
    # and the three kinds of the working time, so it opens as a draft in the register.
    "transfer" => %{start: :draft}
  }

  # The kinds with no start in the web yet, with the reason the web shows (T-4750). Empty while every
  # registered kind has a start; a kind added without one lands here with its reason.
  @not_available %{}

  # The permission that guards the creation of a kind (T-4750): the module's access, so every kind
  # of the register is created by the officer who holds it. A kind that gets its own atom names it
  # here, and the menu of the register follows the server without a change in the web.
  @create_permission :HrAccess

  @kinds %{
    "cancellation" => %{series: nil, employees: :inherited, form: "hr_order_cancel"},
    "bonus" => %{series: "k", employees: {1, 200}, form: "hr_order_bonus"},
    "hiring" => %{series: "ls", employees: {1, 1}, form: "hr_order_hire"},
    "dismissal" => %{
      series: "ls",
      employees: {1, 1},
      forms: %{
        "agreement" => "hr_order_dismissal_agreement",
        "probation_failed" => "hr_order_dismissal_probation"
      }
    },
    "leave" => %{series: "k", employees: {1, 1}, form: "hr_order_leave"},
    "transfer" => %{series: "k", employees: {1, 1}, form: "hr_order_transfer"},
    "weekend_work" => %{series: "k", employees: {1, 200}, form: "hr_order_weekend_work"},
    "overtime" => %{series: "k", employees: {1, 1}, form: "hr_order_overtime"},
    "business_trip" => %{series: "p", employees: {1, 1}, form: "hr_order_business_trip"}
  }

  @doc "The three series keys."
  @spec series() :: [String.t()]
  def series, do: @series

  @doc "The register entity type of a series, or `:error`."
  @spec register_type(String.t()) :: {:ok, String.t()} | :error
  def register_type(series) when series in @series, do: {:ok, "hr_order_reg_" <> series}
  def register_type(_), do: :error

  @doc "The number sequence definition key of a series (`hr.order.<series>`)."
  @spec definition_key(String.t()) :: String.t()
  def definition_key(series) when series in @series, do: "hr.order." <> series

  @doc "The kinds the module knows, sorted."
  @spec kinds() :: [String.t()]
  def kinds, do: @kinds |> Map.keys() |> Enum.sort()

  @doc "Whether `kind` is a known kind."
  @spec known?(term()) :: boolean()
  def known?(kind), do: is_binary(kind) and Map.has_key?(@kinds, kind)

  @doc "The spec of a kind (`%{series:, employees:, form:}`) or `:error`."
  @spec fetch(term()) :: {:ok, map()} | :error
  def fetch(kind) when is_binary(kind), do: Map.fetch(@kinds, kind)
  def fetch(_), do: :error

  @doc "The kinds that have a print form, sorted."
  @spec printable_kinds() :: [String.t()]
  def printable_kinds,
    do:
      Enum.filter(kinds(), &(Map.has_key?(@kinds[&1], :form) or Map.has_key?(@kinds[&1], :forms)))

  @doc """
  The start of every kind that has one, keyed by the kind (`%{start:, tab:}`).
  """
  @spec starts() :: %{String.t() => map()}
  def starts, do: @starts

  @doc """
  The kinds with no start in the web yet, with the reason the web shows beside the disabled entry.
  """
  @spec not_available() :: %{String.t() => String.t()}
  def not_available, do: @not_available

  @doc """
  Every registered kind has a start or a documented reason (the guard of the "New order" menu: a
  kind that is in neither map has no entry and no reason, and the menu would hide it silently).
  """
  @spec starts_cover_kinds?() :: boolean()
  def starts_cover_kinds? do
    Enum.all?(kinds(), &(Map.has_key?(@starts, &1) or Map.has_key?(@not_available, &1)))
  end

  @doc """
  The kinds the caller may create, with the start of each one: the entries of the "New order" menu
  of the register (T-4750). `permits?` answers whether the caller holds a permission (the same
  check the request edge made); a kind the caller may not create is not in the list at all.

  An entry is `%{"kind" =>, "start" =>, "permission" =>, "available" => true, "types" => [...]}`;
  a kind with no start in the web yet is `%{"kind" =>, "available" => false, "reason" => ...}`.
  A kind with one print form per type (`dismissal`) names its types, and the web offers one entry
  per type.
  """
  @spec creatable_kinds((atom() -> boolean())) :: [map()]
  def creatable_kinds(permits?) when is_function(permits?, 1) do
    Enum.flat_map(kinds(), &entry(&1, permits?))
  end

  # The entry of a kind, as a list of zero or one entry (the flat map of the list of the kinds).
  defp entry(kind, permits?) do
    cond do
      Map.has_key?(@not_available, kind) ->
        if permits?.(@create_permission), do: [unavailable(kind)], else: []

      Map.has_key?(@starts, kind) ->
        if permits?.(@create_permission) do
          start = @starts[kind]

          [
            %{
              "kind" => kind,
              "available" => true,
              "start" => Atom.to_string(start.start),
              "permission" => Atom.to_string(@create_permission),
              "types" => types_of(kind)
            }
            |> maybe_tab(Map.get(start, :tab))
          ]
        else
          []
        end

      true ->
        []
    end
  end

  defp unavailable(kind) do
    %{
      "kind" => kind,
      "available" => false,
      "reason" => @not_available[kind],
      "permission" => Atom.to_string(@create_permission)
    }
  end

  defp maybe_tab(entry, nil), do: entry
  defp maybe_tab(entry, tab), do: Map.put(entry, "tab", tab)

  # The types of a kind that has one print form per type (the dismissal): the web offers one entry
  # per type ("by agreement", "the probation was not passed").
  defp types_of(kind) do
    case Map.get(@kinds[kind], :forms) do
      nil -> []
      forms -> forms |> Map.keys() |> Enum.sort()
    end
  end

  @doc """
  The print form of a kind (the KZ default template of its order, design 4.3: a kind names its
  print template id). A kind with one template per type (`dismissal`) needs the `type` of the
  order. `{:ok, form}` or `{:error, :unknown_order_kind}`.
  """
  @spec print_form(term(), term()) :: {:ok, String.t()} | {:error, :unknown_order_kind}
  def print_form(kind, type \\ nil) do
    case fetch(kind) do
      {:ok, %{forms: %{^type => form}}} -> {:ok, form}
      {:ok, %{form: form}} -> {:ok, form}
      _ -> {:error, :unknown_order_kind}
    end
  end

  @doc """
  The series an order of `kind` is numbered in. A kind with a fixed series answers it;
  `cancellation` answers the series of the cancelled order (`cancelled_series`, one of the three
  keys) and refuses anything else.
  """
  @spec series(term(), term()) :: {:ok, String.t()} | {:error, :unknown_kind | :series_required}
  def series(kind, cancelled_series \\ nil) do
    case fetch(kind) do
      :error -> {:error, :unknown_kind}
      {:ok, %{series: s}} when is_binary(s) -> {:ok, s}
      {:ok, %{series: nil}} when cancelled_series in @series -> {:ok, cancelled_series}
      {:ok, %{series: nil}} -> {:error, :series_required}
    end
  end

  @doc """
  The posting of a kind at approval, run inside the approve transaction (design 4.3). `bonus`
  posts nothing (its register line is its only record); `cancellation` cancels the cited order
  (`Orders.apply_cancellation/2`, T-4427); a kind with no posting yet is refused so nothing is
  approved by accident. Later slices add their clause; `{:error, reason}` refuses the approval
  and rolls back its number. The three time kinds write their `hr_time_record` rows (T-4697).
  """
  @spec post(term(), map(), map()) :: :ok | {:error, term()}
  def post("bonus", _order, _ctx), do: :ok

  def post("hiring", order, ctx), do: Letflow.Modules.Hr.Hiring.post(order, ctx)

  def post("leave", order, ctx), do: Letflow.Modules.Hr.Leave.post(order, ctx)

  def post("dismissal", order, ctx), do: Letflow.Modules.Hr.DismissalEffects.post(order, ctx)

  def post("cancellation", order, ctx),
    do: Letflow.Modules.Hr.Orders.apply_cancellation(order, ctx)

  # T-4775 (HR slice H8, build task H8-1; design `docs/bp/hr/h8-order-transfer.md` 3.3, D8): the
  # transfer posts NOTHING (the effects on the assignment register and on the org record are the
  # workflow slice p3), but it re-runs the data checks of the placement at the approval, so a
  # draft written before a retirement is refused and uses no number. The refusal rolls the whole
  # approval back.
  def post("transfer", order, ctx), do: Letflow.Modules.Hr.Orders.check_transfer(order, ctx)

  def post(kind, order, ctx) when kind in @time_kinds,
    do: Letflow.Modules.Hr.TimeOrders.post(order, ctx)

  def post(_kind, _order, _ctx), do: {:error, :kind_not_postable}

  @doc """
  The reversal of a kind's postings, run when an order of that kind is cancelled (design 4.3).
  `bonus` posted nothing, so it reverses nothing; the three time kinds remove their rows; a kind with no reversal yet refuses, so an order
  is never cancelled without undoing its effect. `cancellation` is not cancellable.
  """
  @spec reverse(term(), map(), map()) :: :ok | {:error, term()}
  def reverse("bonus", _order, _ctx), do: :ok

  def reverse("hiring", order, ctx), do: Letflow.Modules.Hr.Hiring.reverse(order, ctx)
  # T-4458 (H5-3): a cancelled leave order writes the `returned` movement of the days its
  # `taken` movement took; the register only grows (the taken row stays).
  def reverse("leave", order, ctx),
    do: Letflow.Modules.Hr.LeaveMovements.record_returned(ctx.prefix, order, ctx)

  def reverse("dismissal", order, ctx),
    do: Letflow.Modules.Hr.DismissalEffects.reverse(order, ctx)

  # T-4775 (H8-1, design 3.5 and D4): the transfer posted nothing, so its cancellation reverses
  # nothing. The clause must exist: without it the order cannot be cancelled at all
  # (`order_not_cancellable`).
  def reverse("transfer", _order, _ctx), do: :ok

  def reverse(kind, order, ctx) when kind in @time_kinds,
    do: Letflow.Modules.Hr.TimeOrders.reverse(order, ctx)

  def reverse(_kind, _order, _ctx), do: {:error, :order_not_cancellable}
end
