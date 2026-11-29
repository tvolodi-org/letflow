defmodule Letflow.PlatformFunctions.Impl.ProblemReportRead do
  @moduledoc """
  The body of `problem_report.read` (T-3022, BP-PLATFORM-12 G1; the design record
  `docs/design-bp-platform-12.md` sections 4, 5 and 10).

  The READ-ONLY first step of the "handle a problem report" process: it reads the
  report the platform owner is about to handle and answers its status and its number,
  so the steps after it work on facts and not on the text a company wrote.

  ## What it does

    * it reads the report through the product's OWN inbox read
      (`Letflow.ProblemReports.Inbox.get/1`), which reads the PLATFORM schema only
      (INV-1) and answers the two classes of row the inbox knows: a `problem` report
      (a company sent it) and a `review` item (the owner's own list);
    * a `problem` row answers its status and its number (`SR-<seq>`) and NOTHING else:
      the customer's text never leaves the platform schema (INV-4);
    * a `review` row is refused with `platform_call_report_class_invalid`: the owner's
      list is a different thing from a report a company sent, and the decision route
      refuses it the same way;
    * an unknown, malformed or purged id is refused with
      `platform_call_report_not_found` -- ONE answer for all three (INV-5);
    * a read that fails is refused with `platform_call_report_read_failed` (INV-8).

  It writes nothing and it never raises (INV-8): every failure is an `{:error, code}` of
  the closed vocabulary the dispatch row carries.

  ## The shared read

  `fetch_report/1` is public because the family's second entry
  (`problem_report.require_closed`) reads the SAME report through it: one implementation
  of the read, so the two steps can never disagree about what a report id names.
  """

  alias Letflow.ProblemReports.Inbox

  # The byte bound of a report id: a UUID is 36 characters (the hyphenated form) or 32
  # (the plain one). A longer value names no report, so it is refused BEFORE any
  # per-character work on it (SF-01) and it is refused like every other unknown id.
  @max_report_id_bytes 36

  @typedoc "The stable code of a refused read."
  @type refusal ::
          :platform_call_arg_invalid
          | :platform_call_report_class_invalid
          | :platform_call_report_not_found
          | :platform_call_report_read_failed

  @doc """
  The report the id names, read from the platform schema through the product's own inbox
  read.

  `{:ok, report}` is the inbox's own answer (the summary of a `problem` row or of a
  `review` item); the refusals are the codes of this family's closed vocabulary.
  """
  @spec fetch_report(term()) :: {:ok, map()} | {:error, refusal()}
  def fetch_report(report_id) when is_binary(report_id) do
    if byte_size(report_id) > @max_report_id_bytes do
      {:error, :platform_call_report_not_found}
    else
      case Inbox.get(report_id) do
        {:ok, report} -> {:ok, report}
        {:error, :not_found} -> {:error, :platform_call_report_not_found}
        _failed -> {:error, :platform_call_report_read_failed}
      end
    end
  end

  def fetch_report(_other), do: {:error, :platform_call_report_not_found}

  @doc """
  Runs the step over the resolved arguments and answers the report's status and number.
  """
  @spec run(map()) :: {:ok, map()} | {:error, refusal()}
  def run(%{inputs: inputs}) when is_map(inputs) do
    case fetch_report(Map.get(inputs, "report_id")) do
      {:ok, report} -> answer(report)
      {:error, reason} -> {:error, reason}
    end
  rescue
    _error -> {:error, :platform_call_report_read_failed}
  catch
    _kind, _reason -> {:error, :platform_call_report_read_failed}
  end

  def run(_other), do: {:error, :platform_call_arg_invalid}

  # The two classes of row: a report a company sent, and an item of the owner's own list.
  defp answer(%{"class" => "problem"} = report) do
    {:ok,
     %{
       "report_status" => Map.get(report, "status"),
       "report_number" => Map.get(report, "number")
     }}
  end

  defp answer(_review_or_unknown), do: {:error, :platform_call_report_class_invalid}
end
