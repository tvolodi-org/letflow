defmodule Letflow.Test.DbGone do
  @moduledoc """
  The one place that answers "is this failure the database being gone?" (T-3333).

  A CI partition that overruns `TEST_PARALLEL_PARTITION_TIMEOUT_S` (1800 s,
  `scripts/test_parallel.sh`) is TERMed; the BEAM then stops the Repo while the
  test that was running still has its `on_exit` teardown to run. That teardown
  fails against a closing database

      ** (DBConnection.ConnectionError) tcp recv: closed

  or against a Repo that was already stopped

      ** (RuntimeError) could not lookup Ecto repo Letflow.Repo because it was not started

  and the kill turns into a red test that says nothing about the test's own
  assertion: the red lands on whichever test happened to be running when the
  TERM arrived. The extended runs of 2026-11-29 showed exactly that, three times
  over and on three different tests (the tenant teardown of
  `test/letflow/definitions/promotion_plan_classifier_test.exs`, the exam
  teardown of `test/letflow/modules/exam/notifications_test.exs`, the tenant
  teardown of `test/letflow/routers/gh2718_attachment_instance_check_test.exs`).

  A cleanup that cannot run because the database is gone is NOT a test failure:
  the schema and the rows are already unreachable, so there is nothing left to
  assert. `run/1` therefore swallows exactly that class and logs it; every
  other failure is re-raised unchanged, because that one IS a real cleanup gap
  (a foreign-key violation a test left behind, say) and the suites that count
  tenants must still see it.

  The two shapes that mean "gone":

    * `DBConnection.ConnectionError` -- the connection was closed or could not
      be established (the TERM case, and a real outage);
    * `RuntimeError` whose message names a repo that "could not lookup Ecto
      repo" -- the Repo was stopped before the callback ran (the TERM case, a
      later phase of the run).

  Anything else -- a `Postgrex.Error` (a constraint violation), a bug in the
  teardown itself -- is re-raised.
  """

  require Logger

  @doc """
  Runs `fun` as a cleanup step.

  A failure that means "the database is gone" is logged as a warning and
  swallowed (the call returns `:ok`); every other failure is re-raised with its
  original stacktrace.
  """
  @spec run((-> result)) :: result | :ok when result: var
  def run(fun) when is_function(fun, 0) do
    fun.()
  rescue
    exception ->
      if gone?(exception) do
        Logger.warning(
          "Letflow.Test.DbGone: the database is gone, the cleanup step was skipped: " <>
            Exception.message(exception)
        )

        :ok
      else
        reraise exception, __STACKTRACE__
      end
  end

  @doc """
  True when `exception` means "the database is no longer there".
  """
  @spec gone?(Exception.t()) :: boolean()
  def gone?(%DBConnection.ConnectionError{}), do: true

  def gone?(%RuntimeError{message: message}) do
    String.contains?(message, "could not lookup Ecto repo")
  end

  def gone?(_exception), do: false
end
