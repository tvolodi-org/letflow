defmodule Letflow.ProblemReportsRunbookTest do
  @moduledoc """
  T-1948 RB1: the settings and the export route of the handoff are documented in the runbook, the
  variables are listed in `deploy/.env.example` and read by `config/runtime.exs`, and the pull script
  the runbook cites exists.
  """

  use ExUnit.Case, async: true

  @runbook File.read!(Path.expand("../../docs/runbooks/problem-report-handoff.md", __DIR__))
  @vars ~w(LETFLOW_PROBLEM_REPORT_EXPORT_SHA256 LETFLOW_ERROR_CAPTURE_ENABLED LETFLOW_ERROR_GROWTH_ALERT_PER_HOUR)

  test "RB1 the runbook names the settings, the export route and an existing pull script" do
    for needle <- ["/maintenance/v1/error-groups" | @vars] do
      assert @runbook =~ needle, "runbook lacks #{inspect(needle)}"
    end

    assert @runbook =~ "scripts/problem_reports_pull.sh"
    assert File.exists?(Path.expand("../../scripts/problem_reports_pull.sh", __DIR__))
  end

  test "RB1 the variables are in deploy/.env.example and read by runtime.exs" do
    example = File.read!(Path.expand("../../deploy/.env.example", __DIR__))
    runtime = File.read!(Path.expand("../../config/runtime.exs", __DIR__))

    for var <- @vars do
      assert example =~ var <> "="
      assert runtime =~ ~s|System.get_env("#{var}")|
    end
  end
end
