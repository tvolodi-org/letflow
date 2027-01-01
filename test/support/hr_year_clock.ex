defmodule Letflow.HrYearClock do
  @moduledoc """
  Pins the clock the HR number series are stamped with (`:number_sequences_clock`), so the HR tests
  do not depend on the year they run in (T-5570).

  A year series takes an order only when the order date is in the year of the approval instant in
  the tenant zone (`Letflow.Modules.Hr.Orders`). The tests write fixed dates of 2026, so the
  instant is pinned in the middle of that year: the dates, the expected numbers (`HR-2026-01`) and
  the seeded working calendar stay in step, and a date "N days before today" cannot fall into the
  previous year. A test that writes "today" into a numbered document takes it from `today/0`.

  Use with `setup {Letflow.HrYearClock, :pin}` in an `async: false` module (the clock is VM-global).
  """

  @instant ~U[2026-06-15 06:00:00Z]

  @doc "The pinned date."
  @spec today() :: Date.t()
  def today, do: DateTime.to_date(@instant)

  @doc "ExUnit setup callback: pins the clock for one test."
  def pin(_context) do
    Application.put_env(:letflow, :number_sequences_clock, fn -> @instant end)
    ExUnit.Callbacks.on_exit(fn -> Application.delete_env(:letflow, :number_sequences_clock) end)
    :ok
  end
end
