defmodule Letflow.CiBackendPartitionTimeoutTest do
  @moduledoc """
  T-4501: the extended (scheduled / workflow_dispatch) backend shard run gives its
  per-partition wall-clock bound room, so a partition that is finishing is not killed
  at the line.

  What happened on 2026-12-11: the extended run's backend shards 2, 3 and 4 hit
  `TEST_PARALLEL_PARTITION_TIMEOUT_S=1800s` (the runner's default). Shards 2 and 3
  happened to lose the race and passed; shard 4 lost it by ~0.2 s -- the BEAM was
  printing its own summary when the TERM arrived, so the shutdown took the `:ex_unit`
  application's `ExUnit.Server` ETS table and the in-flight test's teardown raised
  "** (ArgumentError) errors were found at the given arguments: the table identifier
  does not refer to an existing ETS table" (run 48865840672 shard 4/8, run 48824549126
  shard 7/8).

  The extended run's job budget is 60 minutes and the shard's setup (checkout, deps,
  Postgres, create+migrate of the four partition databases) takes about two of them,
  so the bound can sit at 40 minutes without ever reaching the job limit. The push,
  PR-check and merge-queue runs keep the runner's default: their plan is bounded and
  finishes far inside it.

  This test reads the workflow and pins both halves of that statement.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @root Path.expand("../..", __DIR__)
  @ci_yml Path.join(@root, ".github/workflows/ci.yml")

  # The extended run's job budget (the workflow's `timeout-minutes` for the
  # schedule/workflow_dispatch case) and the reserve the job deadline keeps.
  @extended_job_limit_s 60 * 60
  @job_deadline_reserve_s 45
  # The setup the shard does before the first partition starts (measured: the shard's
  # partitions started 81-114 s after the job started).
  @setup_reserve_s 5 * 60

  defp workflow do
    YamlElixir.read_from_file!(@ci_yml)
  end

  defp shard_steps do
    workflow()
    |> Map.fetch!("jobs")
    |> Map.fetch!("backend_shard")
    |> Map.fetch!("steps")
    |> Enum.filter(&(is_binary(&1["run"]) or is_binary(&1["uses"])))
  end

  defp env_of(step), do: step["env"] || %{}

  defp partition_timeout_expression do
    shard_steps()
    |> Enum.flat_map(&Map.values(env_of(&1)))
    |> Enum.find_value(fn
      %{"TEST_PARALLEL_PARTITION_TIMEOUT_S" => value} -> value
      _ -> nil
    end)
  end

  # The workflow expression has the shape
  #   ${{ (github.event_name == 'schedule' || github.event_name == 'workflow_dispatch') && '2400' || '' }}
  # so the extended run's value and the push run's value are read out of it.
  defp extended_and_push(expression) do
    case Regex.run(~r/'([0-9]+)'\s*\|\|\s*'([^']*)'/, expression) do
      [_all, extended, push] ->
        [extended, push]

      _ ->
        flunk(
          "TEST_PARALLEL_PARTITION_TIMEOUT_S is not a per-event value: #{inspect(expression)}"
        )
    end
  end

  test "the extended run raises the per-partition wall-clock bound, the push run does not" do
    expression = partition_timeout_expression()

    assert is_binary(expression),
           "the backend_shard job must set TEST_PARALLEL_PARTITION_TIMEOUT_S"

    assert expression =~ "github.event_name == 'schedule'"
    assert expression =~ "github.event_name == 'workflow_dispatch'"

    [extended, push] = extended_and_push(expression)

    assert extended == "2400",
           "the extended run's bound must be 2400 s (40 min), got #{extended}"

    assert push == "",
           "the push / PR run must keep the runner's default, got #{push.inspect}"
  end

  test "the extended run's bound still fits inside the job budget" do
    [extended, _push] = extended_and_push(partition_timeout_expression())

    bound = String.to_integer(extended)

    assert bound + @setup_reserve_s + @job_deadline_reserve_s < @extended_job_limit_s,
           "the bound (#{bound}s) plus the setup reserve (#{@setup_reserve_s}s) plus the " <>
             "deadline reserve (#{@job_deadline_reserve_s}s) must stay inside the extended " <>
             "run's job budget (#{@extended_job_limit_s}s)"
  end

  test "the extended run's job budget is the one the bound is sized against" do
    timeout =
      workflow()
      |> Map.fetch!("jobs")
      |> Map.fetch!("backend_shard")
      |> Map.fetch!("timeout-minutes")

    assert timeout =~ "github.event_name == 'schedule'"
    assert timeout =~ "&& 60 ||"
  end
end
