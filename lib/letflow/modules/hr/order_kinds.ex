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
