defmodule Letflow.CountryPack.WorkingCalendarCheckTest do
  @moduledoc """
  T-5635: `scripts/check_working_calendar.sh` and the scheduled workflow that runs it. Every run
  here passes its date and its pack directory, so no result depends on today.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @root Path.expand("../../..", __DIR__)
  @script Path.join(@root, "scripts/check_working_calendar.sh")
  @workflow Path.join(@root, ".github/workflows/working-calendar-check.yml")

  setup do
    dir = Path.join(System.tmp_dir!(), "wcal-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(dir, "KZ"))
    File.write!(Path.join(dir, "KZ/pack.json"), "{}")
    File.write!(Path.join(dir, "KZ/working_calendar_2030.json"), "{}")
    on_exit(fn -> File.rm_rf!(dir) end)
    {:ok, dir: dir}
  end

  defp run(args), do: System.cmd("bash", [@script | args], stderr_to_stdout: true)

  test "before 1 December the current year is enough", %{dir: dir} do
    assert {out, 0} = run(["2030-11-30", dir])
    assert out =~ "present for 2030"
  end

  test "from 1 December a missing next year is reported", %{dir: dir} do
    assert {out, 1} = run(["2030-12-01", dir])
    assert out =~ "KZ has no working calendar for 2031"

    File.write!(Path.join(dir, "KZ/working_calendar_2031.json"), "{}")
    assert {_, 0} = run(["2030-12-01", dir])
  end

  test "a missed year is still reported after the year has begun", %{dir: dir} do
    assert {out, 1} = run(["2031-01-01", dir])
    assert out =~ "for 2031"
  end

  test "an empty pack directory and a bad date are not a pass", %{dir: dir} do
    assert {_, 1} = run(["2030-06-01", Path.join(dir, "KZ")])
    assert {_, 2} = run(["soon", dir])
  end

  test "the workflow is scheduled only, and runs the script" do
    text = File.read!(@workflow)

    assert text =~ ~r/schedule:\s*\n\s*- cron:/
    assert text =~ "run: bash scripts/check_working_calendar.sh"
    refute text =~ "pull_request"
    refute text =~ "merge_group"
    refute text =~ ~r/^\s*push:/m
  end
end
