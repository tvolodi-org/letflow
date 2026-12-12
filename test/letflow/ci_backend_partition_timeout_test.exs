defmodule Letflow.CiBackendPartitionTimeoutTest do
  @moduledoc """
  T-4501: the extended (scheduled / workflow_dispatch) backend shard run gives its
  per-partition wall-clock bound room, so a partition that is still running tests is
  not killed at the line.

  What happened on 2026-12-11: the extended run's backend shards hit
  `TEST_PARALLEL_PARTITION_TIMEOUT_S=1800s` (the runner's default). The runner TERMs
  the partition's process group, the BEAM shuts down, the shutdown takes the `:ex_unit`
  application's `ExUnit.Server` ETS table with it, and the in-flight test's teardown
  raises "** (ArgumentError) errors were found at the given arguments: the table
  identifier does not refer to an existing ETS table" -- a VM-level crash that reads
  like a product bug (run 48865840672 shard 4/8, run 48824549126 shard 7/8).

  The killed partitions were NOT about to finish: the bound fires on the extended run's
  partitions while they are still working. Three of the four partitions of shard 7 (run
  48824549126) hit it -- two of them killed with 750 and 959 tests already run -- and
  two of the four of shard 4 (run 48865840672) hit it, killed with 530 and 625 tests
  run. The partitions that FINISHED inside the bound took 1407-1782 s (the extended run
  puts four partitions on four cores, so each of them runs slower than it would alone),
  so the 1800 s bound sits at the top of what that workload needs. (The "Finished in
  1787.6 seconds" line in that log is the INTERRUPTED run's elapsed time -- ExUnit's
  formatter prints it while the suite is being torn down -- not a sign that the
  partition was nearly done; the "Result: N passed" line that would follow it never
  appears, because the summary itself reads the ETS table that is already gone.) The
  test counts of a killed partition are read from the runner's dump of that partition's
  log: it prints one ExUnit TRACE line per finished test ("  * test <name> (<ms>ms)
  [L#n]"), and the ExUnit "slowest" blocks carry a different shape (the module and the
  file), so the two never mix.

  The bound is sized against that workload: the extended run plays the FULL suite (four
  of the 32 partitions per shard), and the SLOWEST partition of the two runs -- partition
  13 of run 48865840672, with 530 of its ~790 tests done when the bound fired -- needed
  ~2700 s for the whole partition at that rate. 3000 s (50 min) covers that with ~11%
  headroom for the suite's growth. Its job budget is 60 minutes and the shard's setup
  (checkout, deps, Postgres, create+migrate of the four partition databases) takes about
  two of them; the failed-test retry re-runs only the failed tests, so the job still ends
  at ~54 minutes. The push, PR-check and merge-queue runs keep the runner's default:
  their plan is bounded and finishes far inside it.

  The two other things those failing logs show are NOT the cause, and this change
  does not touch them:

    * `Letflow.Oidc.TokenVerifier.Oidcc crashed verifying a bearer token
      kind=error classification=Elixir.ArgumentError` -- 20:15:34 in run 48865840672,
      26 minutes BEFORE the kill, with the BEAM still up. That is the module's own
      handled crash boundary: `JOSE.JWT.peek_payload/1` raises `:badarg` for a token
      that is not JWT-shaped, the module's `rescue` catches it, logs this line and
      answers `{:error, {:verifier_crashed, ...}}` -- a failed verification, not a
      failed test.
    * the `Metadata load failed for issuer http://127.0.0.1:<port>/realms/...:
      configuration_load_failed` lines -- the oidcc provider worker of a realm whose
      per-test mock server has already been stopped, retrying the dead port with a
      1-30 s backoff (`Letflow.Oidc.ProviderRegistry.stop/1`'s own moduledoc: the
      worker "only retries with random 1-30 s backoff forever, never stopping"). The
      killed partitions' slow tests are the assets/stock posting tests and the UAT
      tooling test, not these.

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
    |> Enum.flat_map(&[env_of(&1)])
    |> Enum.find_value(&Map.get(&1, "TEST_PARALLEL_PARTITION_TIMEOUT_S"))
  end

  # The workflow expression has the shape
  #   ${{ (github.event_name == 'schedule' || github.event_name == 'workflow_dispatch') && '3000' || '' }}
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

    assert extended == "3000",
           "the extended run's bound must be 3000 s (50 min), got #{extended}"

    assert push == "",
           "the push / PR run must keep the runner's default, got #{inspect(push)}"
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
