defmodule Letflow.Scripts.TestParallelCrashRetryTest do
  @moduledoc """
  T-4518: `scripts/test_parallel.sh` re-runs a shard ONCE when it failed WITHOUT a test
  failing -- a partition that ended with no `Result:` line, or with one but 0 parsed
  failures and a nonzero exit (the runner's watchdog killed it). The retry runs only when
  `TEST_PARALLEL_RETRY_CRASHED=1` (set by ci.yml for the scheduled and workflow_dispatch
  runs only) and only for the crashed partitions; a real test failure is NEVER retried.

  A stub `mix` stands in for the real one. The partitions named in `STUB_CRASH_PARTITIONS`
  crash on their first run; the shape of the crash is chosen with `STUB_CRASH_SHAPE`:

    * (default)      -- no `Result:` line at all (the leg died before it could report one)
    * `exit1`        -- a `Result:` line, but exit 1 and 0 parsed failures
    * `hang_first`   -- the first run HANGS, so one of the runner's own watchdogs kills it
                        (it leaves its reason in `killed-<i>.txt`). That is T-4517's class:
                        its Step 3.4 re-runs the partition, and the crash retry does NOT run
                        it a second time.

  `STUB_RETRY_EXIT` gives the RETRY its own exit code (the runner's `timeout` bound
  produces 124), and `STUB_RETRY_UNTIL_EPOCH` makes the retry of `STUB_RETRY_PARTITION`
  wait until an absolute epoch, so it can burn the job's remaining budget.

  Two further knobs place the runner's own timeline, which the crash retry's job-budget
  arithmetic depends on: `STUB_ALIGN_EPOCH` (every partition waits until that epoch, so
  the budget is computed at a known moment) and `STUB_RETRY_UNTIL_EPOCH` (the retry of
  `STUB_RETRY_PARTITION` waits until that epoch, so it can burn the job's remaining
  budget).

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
        # Optional alignment: every partition waits until STUB_ALIGN_EPOCH before it
        # does anything. The crash retry's job budget is computed AFTER the partitions
        # finish, so the test has to place the runner's own timeline.
        if [ -n "${STUB_ALIGN_EPOCH:-}" ]; then
          while [ "$(date +%s)" -lt "$STUB_ALIGN_EPOCH" ]; do sleep 1; done
        fi
        # How many times this partition has run (the retry runs the same command).
        count_file="$STUB_STATE/partition-$part.count"
        n=$(cat "$count_file" 2>/dev/null || echo 0)
        n=$((n + 1))
        echo "$n" > "$count_file"
        # Partition 1: a REAL ExUnit failure (a "Failed:" line) when told to.
        if [ "$part" = "1" ] && [ "${STUB_PARTITION1_FAIL:-}" = "1" ]; then
          printf '  1) test real one (Stub.RealTest)\n     test/stub_test.exs:7\n     boom\n\nResult: 4/5 passed\nFailed: 1 tests\n'
          exit 2
        fi
        # Partition 1: a REAL failure of the shape the runner's failure-count
        # parse does not count ("Failed: 1 doctest"). It is a failure all the
        # same -- the crash retry must never treat the shard as failure-free.
        if [ "$part" = "1" ] && [ "${STUB_PARTITION1_DOCTEST_FAIL:-}" = "1" ]; then
          printf '  1) doctest Stub.Mod.f/1 (1) (Stub.Mod)\n     lib/stub.ex:7\n     doctest boom\n\nResult: 4/5 passed\nFailed: 1 doctest\n'
          exit 2
        fi
        # A crashed partition: the FIRST run of every partition named in
        # STUB_CRASH_PARTITIONS crashes; its retry (run 2 and later) passes, unless
        # STUB_RETRY_EXIT gives the retry an exit code of its own.
        for cp in ${STUB_CRASH_PARTITIONS:-}; do
          if [ "$part" = "$cp" ]; then
            case "${STUB_CRASH_SHAPE:-}" in
              hang_first)
                # HANGS on the first run only: one of the runner's own watchdogs
                # kills it and leaves its reason in killed-<i>.txt. The retry passes.
                if [ "$n" -eq 1 ]; then
                  while true; do sleep 3600; done
                fi
                ;;
              hang_twice)
                # HANGS on the first TWO runs: the runner's watchdog kills the
                # first run, the T-4517 retry is killed again, and only a THIRD
                # run would pass. A partition is retried ONCE -- the crash retry
                # must not hand it a third attempt.
                if [ "$n" -le 2 ]; then
                  while true; do sleep 3600; done
                fi
                ;;
              exit1)
                # A summary, but a nonzero exit and 0 failures: the runner's watchdog
                # killed the partition after the summary was printed.
                if [ "$n" -eq 1 ]; then
                  echo "Result: 5 passed"
                  exit 1
                fi
                ;;
              *)
                # No summary at all: the leg died before it could report one.
                if [ "$n" -eq 1 ]; then
                  echo "the leg died before it could report a summary"
                  exit 0
                fi
                ;;
            esac
          fi
        done
        # The retry of one partition may wait until an absolute epoch (the budget test:
        # the first retry has to burn the job's remaining budget).
        if [ -n "${STUB_RETRY_UNTIL_EPOCH:-}" ] && [ "$part" = "${STUB_RETRY_PARTITION:-}" ] && [ "$n" -ge 2 ]; then
          while [ "$(date +%s)" -lt "$STUB_RETRY_UNTIL_EPOCH" ]; do sleep 1; done
        fi
        if [ -n "${STUB_RETRY_EXIT:-}" ] && [ "$n" -ge 2 ]; then
          echo "the retry was killed by its own time bound"
          exit "$STUB_RETRY_EXIT"
        fi
        # The retry leaves a long-lived CHILD behind it, in the retry's own
        # process group (the stand-in for the BEAM that can outlive the
        # `timeout` that bounded the retry). Its pid is written down, so the
        # test can ask whether it is still alive after the run.
        if [ -n "${STUB_RETRY_SPAWNS_SLEEP:-}" ] && [ "$n" -ge 2 ]; then
          sleep 300 &
          echo "$!" > "$STUB_STATE/sleeper.pid"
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
      run_script(tmp, [{"TEST_PARALLEL_RETRY_CRASHED", "1"}, {"STUB_CRASH_PARTITIONS", "2"}])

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
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"STUB_CRASH_SHAPE", "exit1"}
      ])

    assert status == 0, out
    assert out =~ "crash retry: partition 2 crashed (exit 1, no test failed); re-running it once"
    assert out =~ "crash retry: partition 2 passed on the retry"
  end

  test "extended run: a real test failure is never retried and the shard stays red", %{
    tmp_dir: tmp
  } do
    {status, out, crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"STUB_PARTITION1_FAIL", "1"}
      ])

    assert status == 1, out
    assert out =~ "crash retry: not applied -- this shard reports 1 test failure(s)"
    refute out =~ "crash retry: partition 2 crashed"
    refute File.exists?(crash_log)
  end

  test "extended run: a retry that crashes again leaves the shard red", %{tmp_dir: tmp} do
    {status, out, crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"STUB_RETRY_EXIT", "0"}
      ])

    assert status == 1, out
    assert out =~ "crash retry: partition 2 crashed again"
    assert out =~ "ERROR only 3/4 partitions reported a Result: line"

    # The retried partition's own log is printed too: the aggregate reads the
    # crashed log, which says nothing about the retry.
    assert out =~ "---- last 25 lines of the retried partition-2.log ----"

    assert [line] = crash_log |> File.read!() |> String.split("\n", trim: true)
    assert line =~ "0 passed on the retry, 1 crashed again"
  end

  test "push CI / PR checks (knob unset): a crashed partition is not retried", %{tmp_dir: tmp} do
    {status, out, crash_log} = run_script(tmp, [{"STUB_CRASH_PARTITIONS", "2"}])

    assert status == 1, out
    refute out =~ "crash retry: partition 2 crashed"
    refute File.exists?(crash_log)
  end

  test "extended run: no retry is started when the job has no budget left", %{tmp_dir: tmp} do
    {status, out, crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"CI_JOB_DEADLINE_S", to_string(System.os_time(:second) + 30)}
      ])

    assert status == 1, out
    assert out =~ "crash retry: not started -- less than a minute of the job's budget is left"
    refute out =~ "re-running it once"

    # The summary names the partition that was NOT retried -- a retry that did
    # not happen is named, not hidden behind an empty list.
    assert out =~
             "re-ran NO partition (the job's budget was exhausted); partition(s) 2 not retried (no job budget left)"

    assert [line] = crash_log |> File.read!() |> String.split("\n", trim: true)
    assert line =~ "partition(s) 2 not retried (no job budget left)"
  end

  test "extended run: the crash's own diagnosis is printed when the retry succeeds", %{
    tmp_dir: tmp
  } do
    # The partition died without reporting (no `Result:` line, no kill marker --
    # this is the class the crash retry owns: the BEAM died, the runner's own
    # watchdog did not kill it). The retry passes, so the crashed log is
    # REPLACED -- its tail (the only thing that says WHY it died) would be lost
    # if the retry did not print it.
    {status, out, _crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"}
      ])

    assert status == 0, out
    assert out =~ "crash retry: partition 2 passed on the retry"

    # The tail of the log the partition died with. (The aggregate prints the
    # same tail for a partition that stays red; this one is the retry's own
    # line -- the aggregate read the REPLACED log.)
    assert out =~ "---- last 25 lines of the crashed partition-2.log ----"
    assert out =~ "the leg died before it could report a summary"
    assert out =~ "---- end partition-2.log tail ----"
  end

  test "extended run: a partition killed by the runner's watchdog is retried by the T-4517 step, not by the crash retry",
       %{tmp_dir: tmp} do
    # T-4517 (merged, #5710) owns the class of a partition this script's OWN
    # watchdog killed (the wall-clock bound, the per-file stall limit, the
    # output-silence limit): its Step 3.4 re-runs that partition once and the
    # marker file says why it died. The crash retry (T-4518) is the net UNDER
    # that step, not a second copy of it: a partition that carries a kill marker
    # is NOT re-run again, so a partition is retried ONCE, never twice, and the
    # job's budget is not spent on the same partition twice.
    #
    # The stub HANGS on its first run, so the runner's output watchdog kills it
    # (it leaves its reason in killed-<i>.txt) and the retry passes.
    {status, out, crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"STUB_CRASH_SHAPE", "hang_first"},
        {"TEST_PARALLEL_OUTPUT_TIMEOUT_S", "5"}
      ])

    # The T-4517 retry re-ran the partition, and it reported on the rerun.
    assert out =~ "test_parallel: retry: partition 2 was killed by this script's watchdog"
    assert out =~ "reported on the rerun"
    assert out =~ "retried once after a watchdog kill"

    # The crash retry did NOT run it a second time, and says whose class it is.
    refute out =~ "crash retry: partition 2 crashed"

    assert out =~
             "crash retry: not needed -- the crashed partition(s) 2 were killed by this script's watchdog and retried by the T-4517 retry (Step 3.4)"

    assert status == 0, out

    # Nothing of the crash retry's own: it retried no partition, so it wrote no
    # summary line.
    refute File.exists?(crash_log)
  end

  test "extended run: a partition whose T-4517 retry was killed again is not retried a third time -- the shard stays red",
       %{tmp_dir: tmp} do
    # The watchdog kills the partition, the T-4517 retry is killed again, and a
    # THIRD run would have passed. A partition is retried ONCE: the crash retry
    # is the net UNDER the T-4517 step, not a third attempt at a partition that
    # already had its one. The shard stays red, and the reason is named.
    {status, out, crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"STUB_CRASH_SHAPE", "hang_twice"},
        {"TEST_PARALLEL_OUTPUT_TIMEOUT_S", "5"}
      ])

    # The T-4517 retry re-ran the partition and was killed again.
    assert out =~ "test_parallel: retry: partition 2 was killed by this script's watchdog"
    assert out =~ "the rerun was killed by this script's watchdog again"

    # The crash retry did NOT run it a third time, and says whose class it is.
    refute out =~ "crash retry: partition 2 crashed"

    assert out =~
             "crash retry: not applied to the crashed partition(s) 2 -- they were killed by this script's watchdog"

    # The shard stays red: the partition's one retry is spent.
    assert status == 1, out
    assert out =~ "ERROR only 3/4 partitions reported a Result: line"
    refute File.exists?(crash_log)
  end

  test "extended run: a retry that hits its own time bound says so", %{tmp_dir: tmp} do
    # The retry ends with 124 -- the code the runner's `timeout` bound produces.
    # That is the job's budget running out, NOT a second crash of the partition,
    # and the summary has to say which of the two it was.
    {status, out, crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"STUB_RETRY_EXIT", "124"}
      ])

    assert status == 1, out
    assert out =~ "crash retry: partition 2 hit the retry's time bound (exit 124"
    refute out =~ "crash retry: partition 2 crashed again"

    assert [line] = crash_log |> File.read!() |> String.split("\n", trim: true)
    assert line =~ "0 passed on the retry, 0 crashed again; 1 hit the retry's time bound"
  end

  test "extended run: two crashed partitions and a budget for one retry -- the second is not retried and the shard still ends with a verdict",
       %{tmp_dir: tmp} do
    # The shape of extended CI run 49018001703 (13 Dec 2026, shard 6/8): "partitions
    # 22 23 have no Result: line" -- TWO partitions of one shard crashed.
    #
    # The budget fits ONE retry only: the deadline is 195 s after the moment the
    # runner computes its budget (the runner keeps a 120 s reserve and needs 60 s
    # for a retry), and the first retry burns the rest of it. The second retry
    # must NOT start -- it would run past CI_JOB_DEADLINE_S, the deadline wrapper
    # would kill the whole shard command, and the shard would end with no verdict
    # at all.
    #
    # The two moments are pinned by the runner's own arithmetic
    # (scripts/test_parallel.sh, compute_retry_budget): a retry starts when
    # `deadline - now - 120 >= 60`, i.e. when `now <= deadline - 180`.
    #   * the FIRST retry must start: the runner computes the budget right after
    #     the partitions finish (at `align`), so the deadline has to leave 180 s
    #     plus a margin for the runner's own latency -- hence `align + 195`.
    #   * the SECOND retry must NOT start: the first retry ends at `align + 20`
    #     (the stub waits for that epoch), so the deadline has to be BELOW
    #     `align + 20 + 180` -- 195 < 200. The margin is 5 s there, and the
    #     epoch the stub waits for makes that side exact.
    now = System.os_time(:second)
    align = now + 20
    deadline = align + 195
    retry_until = align + 20

    {status, out, crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2 3"},
        {"STUB_ALIGN_EPOCH", to_string(align)},
        {"STUB_RETRY_PARTITION", "2"},
        {"STUB_RETRY_UNTIL_EPOCH", to_string(retry_until)},
        {"CI_JOB_DEADLINE_S", to_string(deadline)}
      ])

    # The first crashed partition was retried and passed.
    assert out =~ "crash retry: partition 2 crashed (exit 0, no test failed); re-running it once"
    assert out =~ "crash retry: partition 2 passed on the retry"

    # The second one was NOT retried: the budget was gone, and the reason is named.
    assert out =~
             "crash retry: not started for partition 3 -- less than a minute of the job's budget is left"

    refute out =~ "crash retry: partition 3 crashed (exit"
    refute out =~ "re-ran partition(s) 2 3"

    # The shard ended with a verdict -- the script ran to its end (the aggregate
    # reported the partition that stayed red) instead of being killed at the
    # deadline.
    assert status == 1, out
    assert out =~ "combined:"
    assert out =~ "ERROR only 3/4 partitions reported a Result: line"

    assert [line] = crash_log |> File.read!() |> String.split("\n", trim: true)
    assert line =~ "re-ran partition(s) 2 (runner crash only: no test failed)"
    assert line =~ "1 passed on the retry, 0 crashed again; 1 not retried (no job budget left)"
  end

  test "extended run: a real test failure the failure-count parse misses (a doctest) is never retried and the shard stays red",
       %{tmp_dir: tmp} do
    # The runner's failure-count parse knows the "tests" and "properties"
    # shapes of the "Failed: " line; a DOCTEST failure ("Failed: 1 doctest")
    # is a real failure all the same. A shard that carries one must never be
    # treated as failure-free: the crash retry would then cover the crashed
    # partition and the run would end GREEN over a failing test.
    {status, out, crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"STUB_PARTITION1_DOCTEST_FAIL", "1"}
      ])

    assert status == 1, out
    assert out =~ "crash retry: not applied -- this shard reports 1 test failure(s)"
    refute out =~ "crash retry: partition 2 crashed"
    refute File.exists?(crash_log)

    # The shard stays red: the crashed partition was NOT covered by a retry.
    assert out =~ "ERROR only 3/4 partitions reported a Result: line"
  end

  test "extended run: the aggregate's per-partition line says the partition was retried", %{
    tmp_dir: tmp
  } do
    # The counts on that line are the RETRY's counts, so the line has to say
    # that the partition ran twice -- a partition that ran once and one that
    # ran twice must not read the same.
    {status, out, _crash_log} =
      run_script(tmp, [{"TEST_PARALLEL_RETRY_CRASHED", "1"}, {"STUB_CRASH_PARTITIONS", "2"}])

    assert status == 0, out
    assert out =~ "partition 2: 5 tests, 0 properties, 0 failures, exit 0"

    assert out =~
             "partition 2: 5 tests, 0 properties, 0 failures, exit 0 (retried once after a runner crash: no test failed)"
  end

  test "extended run: the crash retry's own logs stay out of the partition-log directory", %{
    tmp_dir: tmp
  } do
    # mix letflow.check.test scans the partition-log directory with the glob
    # "partition-*.log" and reports EVERY file it finds as a partition log (an
    # index it cannot parse reads as partition 0). A crashed or a retry log
    # left THERE would be scanned for the ISS-0699 substring and printed as a
    # second crashed partition, so the crash retry keeps its own logs in a
    # directory of its own.
    {status, out, _crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"TEST_PARALLEL_KEEP_LOGS", "1"}
      ])

    assert status == 0, out

    [_all, dir] = Regex.run(~r/^test_parallel: partition logs in (.+)$/m, out)

    # Every file the mix task's glob can reach is a REAL partition log.
    for path <- Path.wildcard(Path.join(dir, "partition-*.log")) do
      assert Path.basename(path) =~ ~r/^partition-\d+\.log$/
    end

    # The crash retry's own logs are there, out of that glob's reach.
    crash_dir = Path.join(dir, "crash-retry")
    assert File.dir?(crash_dir)
    assert File.exists?(Path.join(crash_dir, "partition-2.crash.log"))
    assert File.exists?(Path.join(crash_dir, "partition-2.log"))
  end

  test "extended run: the crash retry's process group is swept -- nothing of the retry outlives it",
       %{tmp_dir: tmp} do
    # The BEAM of a retry can outlive the `timeout` that bounded it (the
    # script's own header names the gap: `timeout` signals only its immediate
    # child). The retry runs in its OWN process group and that group is swept
    # when the retry is done, so the orphan dies with it.
    {status, out, _crash_log} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_CRASHED", "1"},
        {"STUB_CRASH_PARTITIONS", "2"},
        {"STUB_RETRY_SPAWNS_SLEEP", "1"}
      ])

    assert status == 0, out
    assert out =~ "crash retry: partition 2 passed on the retry"

    sleeper = Path.join(tmp, "state/sleeper.pid")
    pid = File.read!(sleeper) |> String.trim()

    # The sweep happens before the runner reports the retry, so by the time
    # the run is over the orphan is gone.
    assert {_, 1} = System.cmd("bash", ["-c", "kill -0 #{pid} 2>/dev/null"])
  end
end
