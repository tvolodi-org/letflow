defmodule Letflow.Modules.Hr.OrderKinds do
  @moduledoc """
  T-4424 (HR slice H2, build task B1; design `docs/bp/hr/h2-order-engine.md` 4.3): the closed
  registry of HR order kinds and the three HR series.

  A kind says which series its approved orders are numbered in (`:ls` = Л/С, `:k` = К, `:p` = П) and
  how many employees an order of the kind may name. Later slices add their kind here (hiring and
  dismissal H3/H4, leave H5/H6, business trip H6); H2 ships `cancellation` and `bonus`; H3 B2 (T-4435) adds `hiring` (Л/С, one candidate card).

  `cancellation` has no fixed series: it is numbered in the series of the order it cancels
  (design decision 2), so `series/2` takes that order's series for it.
  """

  @series ~w(ls k p)

  @kinds %{
    "cancellation" => %{series: nil, employees: :inherited},
    "bonus" => %{series: "k", employees: {1, 200}},
    "hiring" => %{series: "ls", employees: {1, 1}}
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

  @doc "The spec of a kind (`%{series:, employees:}`) or `:error`."
  @spec fetch(term()) :: {:ok, map()} | :error
  def fetch(kind) when is_binary(kind), do: Map.fetch(@kinds, kind)
  def fetch(_), do: :error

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
  and rolls back its number.
  """
  @spec post(term(), map(), map()) :: :ok | {:error, term()}
  def post("bonus", _order, _ctx), do: :ok

  def post("hiring", order, ctx), do: Letflow.Modules.Hr.Hiring.post(order, ctx)

  def post("cancellation", order, ctx),
    do: Letflow.Modules.Hr.Orders.apply_cancellation(order, ctx)

  def post(_kind, _order, _ctx), do: {:error, :kind_not_postable}

  @doc """
  The reversal of a kind's postings, run when an order of that kind is cancelled (design 4.3).
  `bonus` posted nothing, so it reverses nothing; a kind with no reversal yet refuses, so an order
  is never cancelled without undoing its effect. `cancellation` is not cancellable.
  """
  @spec reverse(term(), map(), map()) :: :ok | {:error, term()}
  def reverse("bonus", _order, _ctx), do: :ok

  def reverse("hiring", order, ctx), do: Letflow.Modules.Hr.Hiring.reverse(order, ctx)
  def reverse(_kind, _order, _ctx), do: {:error, :order_not_cancellable}
end
