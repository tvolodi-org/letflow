defmodule Letflow.Scripts.TestParallelCrashRetryTest do
  @moduledoc """
  T-4518: `scripts/test_parallel.sh` re-runs a shard ONCE when it failed WITHOUT a test
  failing -- a partition that ended with no `Result:` line, or with one but 0 parsed
  failures and a nonzero exit (the runner's watchdog killed it). The retry runs only when
  `TEST_PARALLEL_RETRY_CRASHED=1` (set by ci.yml for the scheduled and workflow_dispatch
  runs only) and only for the crashed partitions; a real test failure is NEVER retried.

  A stub `mix` stands in for the real one: partition 1 fails with a real ExUnit failure
  block, partition 2 CRASHES on its first run (no `Result:` line, or one with exit 1 and
  0 failures) and passes on the retry, the other partitions pass.

  `async: false`: spawns process trees.
  """
  use ExUnit.Case, async: false
  @moduletag :unit
  @moduletag :tmp_dir
  @moduletag timeout: 300_000

  alias Letflow.Test.TestParallelEnv

  defp bash, do: System.get_env("TEST_PARALLEL_BASH") || System.find_executable("bash")
  defp script, do: Path.expand("../../scripts/test_parallel.sh", __DIR__)

  defp write_stubs(tmp) do
    bin = Path.join(tmp, "stubbin")
    File.mkdir_p!(bin)
    mix = Path.join(bin, "mix")
    state = Path.join(tmp, "state")
    File.mkdir_p!(state)

    File.write!(mix, ~S"""
    #!/usr/bin/env bash
    part="${MIX_TEST_PARTITION:-}"
    case "$1" in
      test)
        if [ -n "${TEST_PARALLEL_TEMPLATE_READY_DIR:-}" ]; then
          : > "$TEST_PARALLEL_TEMPLATE_READY_DIR/partition-${MIX_TEST_PARTITION}.ready"
        fi
        # Partition 1: a REAL ExUnit failure (a "Failed:" line) when told to.
        if [ "$part" = "1" ]; then
          if [ "${STUB_PARTITION1_FAIL:-}" = "1" ]; then
            printf '  1) test real one (Stub.RealTest)\n     test/stub_test.exs:7\n     boom\n\nResult: 4/5 passed\nFailed: 1 tests\n'
            exit 2
          fi
          echo "Result: 5 passed"
          exit 0
        fi
        # Partition 2: CRASHES on its first run, passes on the retry. The count file
        # tells the two runs apart (the retry runs the same command as the first).
        if [ "$part" = "2" ]; then
          count_file="$STUB_STATE/partition-$part.count"
          n=$(cat "$count_file" 2>/dev/null || echo 0)
          n=$((n + 1))
          echo "$n" > "$count_file"
          if [ "$n" -eq 1 ]; then
            if [ "${STUB_CRASH_SHAPE:-}" = "exit1" ]; then
              # A summary, but a nonzero exit and 0 failures: the runner's watchdog
              # killed the partition after the summary was printed.
              echo "Result: 5 passed"
              exit 1
            fi
            # No summary at all: the leg died before it could report one.
            echo "the leg died before it could report a summary"
            exit 0
          fi
          if [ "${STUB_RETRY_CRASHES:-}" = "1" ]; then
            echo "the leg died again"
            exit 0
          fi
          echo "Result: 5 passed"
          exit 0
        fi
        echo "Result: 5 passed"
        exit 0
        ;;
      *) exit 0 ;;
    esac
    """)

    File.write!(Path.join(bin, "psql"), "#!/usr/bin/env bash\nexit 1\n")
    File.chmod!(mix, 0o755)
    File.chmod!(Path.join(bin, "psql"), 0o755)
    {bin, state}
  end

  defp run_script(tmp, extra_env) do
    {bin, state} = write_stubs(tmp)
    work = Path.join(tmp, "work")
    File.mkdir_p!(Path.join(work, "_build/test"))
    File.write!(Path.join(work, "_build/test/marker"), "x")
    tmpdir = Path.join(tmp, "tp_tmp")
    File.mkdir_p!(tmpdir)
    crash_log = Path.join(tmp, "crash-retry.txt")

    env =
      TestParallelEnv.scrubbed() ++
        [
          {"PATH", bin <> ":" <> System.get_env("PATH", "")},
          {"TEST_PARALLEL_N", "4"},
          {"TEST_POOL_SIZE", "4"},
          {"TEST_PARALLEL_SHARD", "1/3"},
          {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "240"},
          {"TEST_PARALLEL_PARTITION_KILL_GRACE_S", "1"},
          {"TEST_PARALLEL_MAX_CONCURRENT_TEMPLATE_BUILDS", "4"},
          {"TMPDIR", tmpdir},
          {"LETFLOW_DB_PORT", "1"},
          {"STUB_STATE", state},
          {"TEST_PARALLEL_CRASH_RETRY_LOG", crash_log},
          # The job deadline the script bounds the retry by (T-4518): pinned here so
          # the test does not read the ambient value of the machine it runs on.
          {"CI_JOB_DEADLINE_S", to_string(System.os_time(:second) + 3600)}
        ] ++ extra_env

    {out, status} =
      System.cmd(bash(), [script()], cd: work, env: env, stderr_to_stdout: true)

    {status, out, crash_log}
  end

  test "extended run: a partition that crashed with no Result: line is re-run once and the shard is green",
       %{tmp_dir: tmp} do
    {status, out, crash_log} =
      run_script(tmp, [{"TEST_PARALLEL_RETRY_CRASHED", "1"}])

    assert status == 0, out
    assert out =~ "crash retry: partition 2 crashed (exit 0, no test failed); re-running it once"
    assert out =~ "crash retry: partition 2 passed on the retry"
    assert out =~ "-- 4/4 partitions reported"

    assert [line] = crash_log |> File.read!() |> String.split("\n", trim: true)

    assert line =~
             "crash retry: shard 1/3 re-ran partition(s) 2 (runner crash only: no test failed)"

    assert line =~ "1 passed on the retry, 0 crashed again"
  end

  test "extended run: a partition that exited nonzero with 0 failures is re-run once and the shard is green",
       %{tmp_dir: tmp} do
    {status, out, _crash_log} =
      run_script(tmp, [{"TEST_PARALLEL_RETRY_CRASHED", "1"}, {"STUB_CRASH_SHAPE", "exit1"}])

    assert status == 0, out
    assert out =~ "crash retry: partition 2 crashed (exit 1, no test failed); re-running it once"
    assert out =~ "crash retry: partition 2 passed on the retry"
  end

  test "extended run: a real test failure is never retried and the shard stays red", %{
    tmp_dir: tmp
  } do
    {status, out, crash_log} =
      run_script(tmp, [{"TEST_PARALLEL_RETRY_CRASHED", "1"}, {"STUB_PARTITION1_FAIL", "1"}])

    assert status == 1, out
    assert out =~ "crash retry: not applied -- this shard has 1 parsed test failure(s)"
    refute out =~ "crash retry: partition 2 crashed"
    refute File.exists?(crash_log)
  end

  test "extended run: a retry that crashes again leaves the shard red", %{tmp_dir: tmp} do
    {status, out, crash_log} =
      run_script(tmp, [{"TEST_PARALLEL_RETRY_CRASHED", "1"}, {"STUB_RETRY_CRASHES", "1"}])

    assert status == 1, out
    assert out =~ "crash retry: partition 2 crashed again"
    assert out =~ "ERROR only 3/4 partitions reported a Result: line"

    assert [line] = crash_log |> File.read!() |> String.split("\n", trim: true)
    assert line =~ "0 passed on the retry, 1 crashed again"
  end

  test "push CI / PR checks (knob unset): a crashed partition is not retried", %{tmp_dir: tmp} do
    {status, out, crash_log} = run_script(tmp, [])

    assert status == 1, out
    refute out =~ "crash retry: partition 2 crashed"
    refute File.exists?(crash_log)
  end

  test "extended run: no retry is started when the job has no budget left", %{tmp_dir: tmp} do
    {status, out, _crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"CI_JOB_DEADLINE_S", to_string(System.os_time(:second) + 30)}
      ])

    assert status == 1, out
    assert out =~ "crash retry: not started -- less than a minute of the job's budget is left"
    refute out =~ "re-running it once"
  end
end
