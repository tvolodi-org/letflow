defmodule Letflow.PlatformFunctions.Impl.ProblemReportRequireClosed do
  @moduledoc """
  The body of `problem_report.require_closed` (T-3022, BP-PLATFORM-12 G1; the design
  record `docs/design-bp-platform-12.md` sections 2, 4, 5 and 10).

  The closing CHECK of the "handle a problem report" process: it reads the report the
  owner handled and passes only when the report is CLOSED. A report that is still
  `received` or `in_work` is refused with `platform_call_report_not_closed`, and the
  step is retryable by design: the owner decides the report through the inbox route
  and the failed step is retried (`Letflow.Instances.StepRetry`).

  ## The closed statuses

  A report is closed when its status is `answered`, `fixed` or `not_done` -- the three
  states of `Letflow.ProblemReports.Inbox`'s own transition table, which is the
  product's rule (a closed report cannot be reopened). The inbox keeps that list
  private, so it is written out here; a change of the inbox's closed set is a change of
  this list too, and the two are read side by side in the test of this module.

  ## The refusals

  The same codes the read entry answers, because both read the SAME report through the
  same read (`Letflow.PlatformFunctions.Impl.ProblemReportRead.fetch_report/1`):

    * `:platform_call_report_not_found` -- an unknown, malformed or purged id (INV-5);
    * `:platform_call_report_class_invalid` -- an item of the owner's own list is not a
      report a company sent;
    * `:platform_call_report_read_failed` -- the read of the platform schema failed
      (INV-8);
    * `:platform_call_report_not_closed` -- the report is still open.

  It writes nothing and it never raises (INV-8).
  """

  alias Letflow.PlatformFunctions.Impl.ProblemReportRead

  # The closed statuses of a report (see the moduledoc): the inbox's own closed set.
  @closed ~w(answered fixed not_done)

  @typedoc "The stable code of a refused check."
  @type refusal ::
          :platform_call_arg_invalid
          | :platform_call_report_class_invalid
          | :platform_call_report_not_closed
          | :platform_call_report_not_found
          | :platform_call_report_read_failed

  @doc """
  Runs the step over the resolved arguments and passes when the report is closed.
  """
  @spec run(map()) :: {:ok, map()} | {:error, refusal()}
  def run(%{inputs: inputs}) when is_map(inputs) do
    case ProblemReportRead.fetch_report(Map.get(inputs, "report_id")) do
      {:ok, report} -> check(report)
      {:error, reason} -> {:error, reason}
    end
  rescue
    _error -> {:error, :platform_call_report_read_failed}
  catch
    _kind, _reason -> {:error, :platform_call_report_read_failed}
  end

  def run(_other), do: {:error, :platform_call_arg_invalid}

  # Only a report a company sent can be closed: an item of the owner's own list is a
  # different thing, and the read entry refuses it the same way.
  defp check(%{"class" => "problem", "status" => status}) do
    if status in @closed do
      {:ok, %{}}
    else
      {:error, :platform_call_report_not_closed}
    end
  end

  defp check(_review_or_unknown), do: {:error, :platform_call_report_class_invalid}
end
