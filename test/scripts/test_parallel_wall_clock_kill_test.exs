defmodule Letflow.Scripts.TestParallelWallClockKillTest do
  @moduledoc """
  T-4501: a partition killed by the runner's WALL-CLOCK bound must be NAMED as such in
  the end-of-run summary.

  What happened in the extended (scheduled) CI runs of 2026-12-11: the per-partition
  wall-clock bound (`TEST_PARALLEL_PARTITION_TIMEOUT_S`, default 1800 s) fired on
  partitions that were still running tests. The runner TERMs the partition's process
  group, the BEAM shuts down, and the shutdown takes the `:ex_unit` application's
  `ExUnit.Server` ETS table and `Letflow.Repo` with it. The in-flight test's `on_exit`
  teardown then raises

      ** (ArgumentError) errors were found at the given arguments:
        * 1st argument: the table identifier does not refer to an existing ETS table
          (stdlib) :ets.take(ExUnit.Server, #PID<...>)

  and ExUnit records it as a test failure, so the shard goes red with a VM-level crash
  that reads like a product bug (run 48865840672, Backend shard 4/8, and run
  48824549126, Backend shard 7/8).

  (The "Finished in 1787.6 seconds" line in those logs is the INTERRUPTED run's elapsed
  time -- ExUnit's formatter prints it while the suite is being torn down -- and not a
  sign that the partition was nearly done. The "Result: N passed" line that would
  follow it never appears, because the summary itself reads the ETS table that is
  already gone.)

  The runner already names the kill for its OTHER two watchdogs (the per-file stall
  limit and the output-silence limit) through the `killed-<i>.txt` marker; the
  wall-clock watchdog did not write that marker, so the summary said only "no Result:
  line (compile/config/crash abort)" and printed the shutdown noise. This test drives
  the REAL `scripts/test_parallel.sh` with a stub `mix` and a 2 s wall-clock bound and
  asserts that the summary names the wall-clock kill.

  T-4517: the summary now names the kill in ONE line that says who killed the
  partition AND how long it ran (the exit code does not: the BEAM's clean
  shutdown on TERM exits 0), and a partition the runner killed is retried once
  (the same partition, the same files, watched by the same watchdogs). A
  partition that is killed again keeps the run red.

  `TEST_PARALLEL_SCRIPT` overrides the script under test, so the same case can be run
  against an older revision of it (the red proof of the fix).
  """

  use ExUnit.Case, async: false
  @moduletag :unit
  @moduletag :tmp_dir
  # The script is driven for real: a couple of seconds of process work, plus slack.
  @moduletag timeout: 180_000

  alias Letflow.Test.TestParallelEnv

  defp bash,
    do:
      System.get_env("TEST_PARALLEL_BASH") || System.get_env("UAT_PF_BASH") ||
        System.find_executable("bash")

  defp script,
    do:
      System.get_env("TEST_PARALLEL_SCRIPT") ||
        Path.expand("../../scripts/test_parallel.sh", __DIR__)

  # Stub `mix`: `mix test` sleeps like a partition that never finishes. It publishes NO
  # marker file, so the per-file stall watchdog (which needs the suite's marker) cannot
  # fire and only the wall-clock watchdog can.
  defp write_stubs(tmp) do
    bin = Path.join(tmp, "stubbin")
    File.mkdir_p!(bin)
    mix = Path.join(bin, "mix")

    File.write!(mix, """
    #!/usr/bin/env bash
    case "$1" in
      test)
        # T-4501: a partition that REPORTS and is then killed: the Result line
        # is in the log, so the end-of-run summary takes the "exit code /
        # parsed count mismatch" branch -- the branch that has to name the kill.
        if [ -n "${STUB_RESULT_FIRST:-}" ]; then echo "Result: 1 passed"; fi
        sleep 600 ;;
      *) exit 0 ;;
    esac
    """)

    File.write!(Path.join(bin, "psql"), "#!/usr/bin/env bash\nexit 1\n")
    File.chmod!(mix, 0o755)
    File.chmod!(Path.join(bin, "psql"), 0o755)
    bin
  end

  defp run_script(tmp, extra_env, limit_ms) do
    bin = write_stubs(tmp)
    work = Path.join(tmp, "work")
    File.mkdir_p!(Path.join(work, "_build/test"))
    File.write!(Path.join(work, "_build/test/marker"), "x")
    tmpdir = Path.join(tmp, "tp_tmp")
    File.mkdir_p!(tmpdir)

    launcher =
      ~S{d=$(cygpath -u "$1" 2>/dev/null || printf '%s' "$1"); PATH="$d:$PATH"; export PATH; shift; set -o pipefail; bash "$@" 2>&1 | cat}

    env =
      [
        {"TEST_PARALLEL_N", "1"},
        {"TEST_POOL_SIZE", "6"},
        # the bound under test: two seconds
        {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "2"},
        {"TEST_PARALLEL_PARTITION_KILL_GRACE_S", "1"},
        # the OTHER two bounds stay out of the way: this case is about the wall clock
        {"TEST_PARALLEL_FILE_TIMEOUT_S", "600"},
        {"TEST_PARALLEL_OUTPUT_TIMEOUT_S", "600"},
        {"TEST_PARALLEL_MAX_CONCURRENT_TEMPLATE_BUILDS", "4"},
        {"TEST_PARALLEL_MAX_CONCURRENT_CREATES", "4"},
        {"TMPDIR", tmpdir},
        {"LETFLOW_DB_PORT", "1"}
      ] ++ extra_env

    port =
      Port.open({:spawn_executable, bash()}, [
        :binary,
        :exit_status,
        :stderr_to_stdout,
        {:cd, work},
        {:env, TestParallelEnv.port_env(env)},
        {:args, ["-c", launcher, "launcher", bin, script()]}
      ])

    started = System.monotonic_time(:millisecond)
    result = collect(port, [], started, limit_ms)

    case result do
      {:ok, status, out} ->
        {status, out}

      {:timeout, out} ->
        try do
          Port.close(port)
        rescue
          ArgumentError -> :ok
        end

        {:timeout, out}
    end
  end

  defp collect(port, acc, started, limit_ms) do
    remaining = limit_ms - (System.monotonic_time(:millisecond) - started)

    receive do
      {^port, {:data, chunk}} -> collect(port, [acc, chunk], started, limit_ms)
      {^port, {:exit_status, status}} -> {:ok, status, IO.iodata_to_binary(acc)}
    after
      max(remaining, 0) -> {:timeout, IO.iodata_to_binary(acc)}
    end
  end

  test "a partition killed by the wall-clock bound is named in the summary", %{tmp_dir: tmp} do
    {status, out} = run_script(tmp, [], 120_000)

    assert status != :timeout, "the script did not return:\n#{out}"
    assert status != 0, "a partition that hit the wall-clock bound must fail the run:\n#{out}"

    # T-4517: the summary names the kill in ONE line that says who killed the
    # partition AND how long it ran (the exit code does not: the BEAM's clean
    # shutdown on TERM exits 0). The line is the summary's own -- the kill-time
    # report says "ERROR partition 1: <reason>", and the retry line says
    # "retry: partition 1 ...".
    assert out =~
             ~r/ERROR partition 1 was killed by this script's watchdog after \d+s/,
           "the end of the log must say who killed the partition and when:\n#{out}"

    assert out =~ "wall-clock bound reached",
           "the summary must name the wall-clock bound as the reason:\n#{out}"

    assert out =~ "TEST_PARALLEL_PARTITION_TIMEOUT_S=2s",
           "the summary must name the bound that fired:\n#{out}"
  end

  # T-4501: the same kill, but the partition had ALREADY printed its Result
  # line (the BEAM's shutdown prints the summary of what ran). Then the
  # end-of-run summary does not take the "no Result: line" branch: it takes
  # the "exit code / parsed count mismatch" branch, which used to say nothing
  # about the kill. Extended CI run 48992374096: shard 1/8 partition 1 ("382
  # tests, 0 properties, 0 failures, exit 1") and shard 7/8 partition 25
  # ("919 tests, 0 properties, 0 failures, exit 1") were both kills of this
  # shape, and the shard log named no reason at all.
  test "a partition killed by the wall-clock bound AFTER it reported is named in the summary", %{
    tmp_dir: tmp
  } do
    {status, out} = run_script(tmp, [{"STUB_RESULT_FIRST", "1"}], 120_000)

    assert status != :timeout, "the script did not return:\n#{out}"
    assert status != 0, "a partition that hit the wall-clock bound must fail the run:\n#{out}"

    assert out =~ "exit code / parsed count mismatch",
           "the summary must report the partition as not counted:\n#{out}"

    assert out =~
             ~r/ERROR partition 1 was killed by this script's watchdog after \d+s/,
           "the summary must say who killed the partition and when:\n#{out}"

    assert out =~ "wall-clock bound reached",
           "the summary must name the wall-clock bound as the reason:\n#{out}"
  end
end
