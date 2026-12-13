defmodule Letflow.Scripts.TestParallelFileTimeoutTest do
  @moduledoc """
  T-2652: the CI test runner must fail LOUDLY and NAME the offending file when a test
  file stalls, instead of letting the shard run into the CI job limit.

  Background: push CI run 45010058431 (sha 74867e559, 2026-11-22) failed on Backend
  shard 3/8, which burned its whole 2700 s job budget and was killed by the job
  deadline with no assertion failure and no hint of what was running. The shard's own
  runner had no bound below the job limit, so a stalled step cost 45 minutes of CI and
  told nobody anything.

  Two bounds are covered here, both driven through the REAL `scripts/test_parallel.sh`
  with a stub `mix` on PATH:

    1. the per-test-file stall limit (`TEST_PARALLEL_FILE_TIMEOUT_S`): a file that
       neither starts nor finishes a test for that many seconds is killed, and the
       job log names the file;
    2. the create+migrate phase limit (`TEST_PARALLEL_CREATE_TIMEOUT_S`): a partition
       database that never finishes being created is killed, and the job log says so
       (this is the phase the 45010058431 shard actually hung in). The bound covers
       the phase in full, including the admission wait inside the launch loop: with
       more partitions than the create cap, the loop waits for a create job to
       finish BEFORE it launches the last partition.

  The stub publishes the same marker file the real suite publishes
  (`test/support/file_timeout_marker.ex`), so the script is exercised through the
  contract it really has with the suite.

  T-4517 adds the third bound of the same family: a partition that one of the
  runner's watchdogs killed is RETRIED once, and the runner says plainly that
  it killed the partition and how long it ran. The shape it came from is
  extended CI run 49018001703 (12 Dec 2026, scheduled run of main), Backend
  shard 6/8: partitions 22 and 23 were killed by this file's stall limit and
  the shard went red with "only 2/4 partitions reported a Result: line --
  missing partition(s): 22 23" -- a verdict that reads like a crash and never
  says that the runner killed the partition.

  `TEST_PARALLEL_SCRIPT` overrides the script under test, so the same cases can be
  run against an older revision of it (the red proof of a fix).
  """

  use ExUnit.Case, async: false
  @moduletag :unit
  @moduletag :tmp_dir
  # The script is driven for real: a few seconds of process work, plus slack.
  @moduletag timeout: 180_000

  alias Letflow.Test.TestParallelEnv

  @hanging_file "test/letflow/fixtures/hanging_file_test.exs"

  defp bash,
    do:
      System.get_env("TEST_PARALLEL_BASH") || System.get_env("UAT_PF_BASH") ||
        System.find_executable("bash")

  defp script,
    do:
      System.get_env("TEST_PARALLEL_SCRIPT") ||
        Path.expand("../../scripts/test_parallel.sh", __DIR__)

  # Stub `mix`, env-driven (STUB_MODE):
  #   pass      `mix test` prints a Result line and exits 0
  #   stall     `mix test` publishes the marker file (as the real suite's marker
  #             formatter does) naming the running file, then sleeps forever
  #   create    `mix ecto.create`/`ecto.migrate` sleep forever (the create phase
  #             never finishes)
  #   slow      `mix test` publishes the marker with the running test's own declared
  #             limit (STUB_LIMIT_S, `limit=`), stays silent for a few seconds and
  #             then prints a Result line
  defp write_stubs(tmp) do
    bin = Path.join(tmp, "stubbin")
    File.mkdir_p!(bin)
    mix = Path.join(bin, "mix")

    File.write!(mix, """
    #!/usr/bin/env bash
    case "${STUB_MODE:-pass}" in
      create)
        case "$1" in
          ecto.create|ecto.migrate) sleep 600 ;;
        esac
        exit 0 ;;
    esac
    case "$1" in
      test)
        if [ "${STUB_MODE:-pass}" = "stall" ]; then
          marker="${TEST_PARALLEL_FILE_MARKER_DIR:-}/current-${MIX_TEST_PARTITION:-0}.txt"
          if [ -n "${TEST_PARALLEL_FILE_MARKER_DIR:-}" ]; then
            now=$(date +%s)
            printf 'file=%s\\nmodule=Letflow.Fixtures.HangingFileTest\\nstarted=%s\\nprogress=%s\\ntests=Letflow.Fixtures.HangingFileTest.test sleeps forever\\n' \\
              "${STUB_STALL_FILE}" "$((now - 300))" "$((now - 300))" > "$marker"
          fi
          sleep 600
        fi
        # T-4501: a marker that is REWRITTEN while the runner reads it. The
        # suite rewrites the marker on every ExUnit event, so the runner's
        # reads of `progress`, `file` and `limit` can straddle a rewrite. The
        # two states here are the ones the CI run of 12 Dec 2026 produced: the
        # slow test's own entry (a stale clock AND its declared limit) and the
        # next file's entry (a fresh clock and NO declared limit). A runner
        # that reads the marker ONCE sees one of them and leaves the healthy
        # partition alone; a runner that reads it three times can pair the
        # stale clock of the first with the missing limit of the second and
        # kill a partition that is doing exactly what it was told to do.
        #
        # The flip has to be FAST (the runner's three reads are a few
        # milliseconds apart, so a slow flip is never straddled) and it must
        # not lock into a fixed phase against the runner's one-second poll --
        # with a fixed period the phase can repeat from poll to poll, and then
        # every poll reads the same pair of states and the case passes against
        # the unfixed runner every time. The random pause between the flips
        # breaks that lock; the stale clock is computed ONCE so that the flip
        # itself costs no extra process.
        if [ "${STUB_MODE:-pass}" = "flip" ]; then
          marker="${TEST_PARALLEL_FILE_MARKER_DIR:-}/current-${MIX_TEST_PARTITION:-0}.txt"
          if [ -n "${TEST_PARALLEL_FILE_MARKER_DIR:-}" ]; then
            stale=$(($(date +%s) - 300))
            flip_end=$(($(date +%s) + ${STUB_FLIP_SECS:-25}))
            if sleep 0.001 2>/dev/null; then frac_sleep=1; else frac_sleep=0; fi
            while :; do
              now=$(date +%s)
              [ "$now" -ge "$flip_end" ] && break
              printf 'file=%s\nmodule=Letflow.Fixtures.HangingFileTest\nstarted=%s\nprogress=%s\ntests=Letflow.Fixtures.HangingFileTest.test slow but declared\nlimit=360\n' \\
                "${STUB_STALL_FILE}" "$stale" "$stale" > "$marker.a"
              mv -f "$marker.a" "$marker"
              printf 'file=%s\nmodule=Letflow.Fixtures.HangingFileTest\nstarted=%s\nprogress=%s\ntests=Letflow.Fixtures.HangingFileTest.test the next file\n' \\
                "${STUB_STALL_FILE}" "$now" "$now" > "$marker.b"
              mv -f "$marker.b" "$marker"
              if [ "$frac_sleep" = 1 ]; then sleep "0.00$((RANDOM % 3 + 1))"; fi
            done
          fi
          echo "Result: 1 passed"
          exit 0
        fi
        if [ "${STUB_MODE:-pass}" = "slow" ]; then
          marker="${TEST_PARALLEL_FILE_MARKER_DIR:-}/current-${MIX_TEST_PARTITION:-0}.txt"
          now=$(date +%s)
          printf 'file=%s\\nmodule=Letflow.Fixtures.HangingFileTest\\nstarted=%s\\nprogress=%s\\nlimit=%s\\ntests=Letflow.Fixtures.HangingFileTest.test is long\\n' \\
            "${STUB_STALL_FILE}" "$((now - 300))" "$((now - 300))" "${STUB_LIMIT_S}" > "$marker"
          sleep 5
        fi
        # T-4517: the modes that tell the FIRST run of a partition and the
        # runner's RETRY of a killed partition apart. The counter lives in the
        # marker directory the runner exports (one file per partition), so it
        # survives across the two runs of the same partition:
        #   stall_once     the first run stalls (and is killed), the rerun reports
        #   stall_always   every run stalls (the rerun is killed too)
        #   fail_once      the first run stalls, the rerun reports a FAILURE
        case "${STUB_MODE:-pass}" in
          stall_once|stall_always|fail_once)
            # T-4517: the counter lives under TMPDIR, not under the marker
            # directory: the runner gives the RETRY of a partition a marker
            # directory of its own, and the counter has to survive that.
            _stub_count_file="${TMPDIR:-/tmp}/stub-invocations-${MIX_TEST_PARTITION:-0}"
            _stub_n=$(cat "$_stub_count_file" 2>/dev/null || echo 0)
            _stub_n=$((_stub_n + 1))
            printf '%s\\n' "$_stub_n" > "$_stub_count_file"
            if [ "$_stub_n" -eq 1 ] || [ "${STUB_MODE}" = "stall_always" ]; then
              marker="${TEST_PARALLEL_FILE_MARKER_DIR:-}/current-${MIX_TEST_PARTITION:-0}.txt"
              if [ -n "${TEST_PARALLEL_FILE_MARKER_DIR:-}" ]; then
                now=$(date +%s)
                printf 'file=%s\\nmodule=Letflow.Fixtures.HangingFileTest\\nstarted=%s\\nprogress=%s\\ntests=Letflow.Fixtures.HangingFileTest.test sleeps forever\\n' \\
                  "${STUB_STALL_FILE}" "$((now - 300))" "$((now - 300))" > "$marker"
              fi
              sleep 600
            fi
            if [ "${STUB_MODE}" = "fail_once" ]; then
              echo "Result: 0 passed"
              echo "Failed: 1 test"
              exit 2
            fi
            echo "Result: 1 passed"
            exit 0 ;;
        esac
        echo "Result: 1 passed"
        exit 0 ;;
      *) exit 0 ;;
    esac
    """)

    File.write!(Path.join(bin, "psql"), "#!/usr/bin/env bash\nexit 1\n")
    File.chmod!(mix, 0o755)
    File.chmod!(Path.join(bin, "psql"), 0o755)
    bin
  end

  # Runs the real script and returns {exit_status | :timeout, output}.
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
        # long enough that the PARTITION watchdog never fires: this test is about
        # the per-FILE limit, not the per-partition one
        {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "600"},
        {"TEST_PARALLEL_PARTITION_KILL_GRACE_S", "1"},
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

  test "a stalled test file fails the run loudly, naming the file", %{tmp_dir: tmp} do
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "stall"},
          {"STUB_STALL_FILE", @hanging_file},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "2"},
          # T-4517: the runner retries a partition it killed (the stub stalls
          # again on the rerun), so the rerun needs a bound of its own that
          # keeps the test short.
          {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "15"}
        ],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"
    assert status != 0, "a stalled test file must fail the run:\n#{out}"

    assert out =~ "TEST_PARALLEL_FILE_TIMEOUT_S",
           "the failure must name the limit that fired:\n#{out}"

    assert out =~ @hanging_file,
           "the failure must name the stalled test file:\n#{out}"

    assert out =~ "has not completed a test",
           "the failure must say the file stalled:\n#{out}"
  end

  # T-4501: the marker is read ONCE per poll, so the three fields the
  # per-file stall watchdog uses come from the SAME snapshot. Extended CI run
  # 48992374096 (12 Dec 2026, scheduled run of main), shard 1/8, partition 1:
  # the rehearsal file test/letflow/platform_processes/rehearsal3_scenario_proof_test.exs
  # declares `file_stall_limit_s: 360` and its R3 test took 153.3 s; the
  # partition was killed at "154s" of stall by the 120 s default, because the
  # `limit=360` line was read a moment AFTER the file's entry had been
  # replaced -- the kill's own report, read a millisecond later, already
  # named the NEXT file. With one read per poll that straddle cannot happen.
  test "a marker that is rewritten between the runner's reads does not kill a healthy partition",
       %{
         tmp_dir: tmp
       } do
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "flip"},
          {"STUB_STALL_FILE", @hanging_file},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "3"}
        ],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"

    assert status == 0, "a healthy partition must not be killed:\n#{out}"

    refute out =~ "has not completed a test",
           "the per-file stall watchdog must not kill a partition whose marker is read as one snapshot:\n#{out}"
  end

  test "a partition database that never finishes being created fails the run loudly", %{
    tmp_dir: tmp
  } do
    {status, out} =
      run_script(
        tmp,
        [{"STUB_MODE", "create"}, {"TEST_PARALLEL_CREATE_TIMEOUT_S", "3"}],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"
    assert status != 0, "a hung create/migrate phase must fail the run:\n#{out}"

    assert out =~ "TEST_PARALLEL_CREATE_TIMEOUT_S",
           "the failure must name the limit that fired:\n#{out}"

    assert out =~ "create+migrate phase",
           "the failure must name the phase that hung:\n#{out}"
  end

  test "a create phase that blocks in the launch loop's admission wait still fails loudly", %{
    tmp_dir: tmp
  } do
    # N=2 partitions against a create cap of 1: the launch loop's admission
    # step waits for the FIRST create job to finish before it launches the
    # second partition, so the phase bound has to be armed BEFORE that wait.
    # With the bound armed after the launch loop, this run hangs forever --
    # the exact shape of the 45010058431 shard-3 hang.
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "create"},
          {"TEST_PARALLEL_N", "2"},
          {"TEST_PARALLEL_MAX_CONCURRENT_CREATES", "1"},
          {"TEST_PARALLEL_CREATE_TIMEOUT_S", "3"}
        ],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"
    assert status != 0, "a hung create/migrate phase must fail the run:\n#{out}"

    assert out =~ "TEST_PARALLEL_CREATE_TIMEOUT_S",
           "the failure must name the limit that fired:\n#{out}"

    assert out =~ "create+migrate phase",
           "the failure must name the phase that hung:\n#{out}"
  end

  test "a test that declares a longer stall limit is not killed before it", %{tmp_dir: tmp} do
    # 300 s without a finished test: far past the 2 s default, inside the declared 600 s.
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "slow"},
          {"STUB_STALL_FILE", @hanging_file},
          {"STUB_LIMIT_S", "600"},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "2"}
        ],
        120_000
      )

    assert status == 0, out
    refute out =~ "has not completed a test", out
  end

  test "a declared stall limit that is exceeded still kills, naming that limit", %{tmp_dir: tmp} do
    # T-4517: the declared limit must be LONGER than the runner's default (the
    # runner only ever extends it), and it is also the bound the rerun of the
    # killed partition dies on -- so it is kept small enough to keep the test
    # quick.
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "slow"},
          {"STUB_STALL_FILE", @hanging_file},
          {"STUB_LIMIT_S", "5"},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "2"}
        ],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"
    assert status != 0, out
    assert out =~ "file_stall_limit_s=5s", out
    assert out =~ @hanging_file, out
  end

  test "a declared limit shorter than the default does not tighten it", %{tmp_dir: tmp} do
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "slow"},
          {"STUB_STALL_FILE", @hanging_file},
          {"STUB_LIMIT_S", "1"},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "600"}
        ],
        120_000
      )

    assert status == 0, out
  end

  test "the summary of a killed partition names the watchdog kill, not only a missing Result", %{
    tmp_dir: tmp
  } do
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "stall"},
          {"STUB_STALL_FILE", @hanging_file},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "2"},
          {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "15"}
        ],
        120_000
      )

    assert status != :timeout and status != 0, out

    assert out =~ ~r/ERROR partition 1 was killed by this script's watchdog after \d+s/,
           "the end of the log must say who killed the partition and when:\n#{out}"

    assert out =~ @hanging_file, out
  end

  # T-4517: a partition killed by one of the runner's watchdogs is retried ONCE,
  # and the rerun's Result is the partition's verdict.
  #
  # Extended CI run 49018001703 (12 Dec 2026, scheduled run of main), Backend
  # shard 6/8: partitions 22 and 23 were killed by the per-file stall limit
  # ("test file .../admission_runtime_config_test.exs has not completed a test
  # for 121s (TEST_PARALLEL_FILE_TIMEOUT_S=120s)") and the shard went red with
  # "only 2/4 partitions reported a Result: line -- missing partition(s): 22
  # 23" -- a shape that reads like a crash and never says that the runner
  # killed the partition.
  test "a partition killed by the file limit is retried once and the rerun counts", %{
    tmp_dir: tmp
  } do
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "stall_once"},
          {"STUB_STALL_FILE", @hanging_file},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "2"},
          {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "60"}
        ],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"

    assert status == 0,
           "a partition that reports on the rerun must not fail the run:\n#{out}"

    assert out =~ "was killed by this script's watchdog after",
           "the runner must say that it killed the partition:\n#{out}"

    assert out =~ "re-running it once",
           "the runner must say that it re-runs the partition:\n#{out}"

    assert out =~ "reported on the rerun",
           "the runner must say that the rerun reported:\n#{out}"

    assert out =~ "1/1 partitions reported",
           "the retried partition must count as reported:\n#{out}"

    assert out =~ "(retried once after a watchdog kill:",
           "the partition's own line must say that its counts are the rerun's:\n#{out}"

    refute out =~ "has no Result: line",
           "a partition that reported on the rerun has no missing Result: line:\n#{out}"
  end

  # T-4517: the retry is ONE attempt. A partition that is killed again keeps
  # the run red, and the summary says so plainly -- with the elapsed seconds,
  # which the exit code (0: the BEAM's clean shutdown on TERM) does not carry.
  test "a partition that is killed again stays red and says how long it ran", %{tmp_dir: tmp} do
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "stall_always"},
          {"STUB_STALL_FILE", @hanging_file},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "2"},
          {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "15"}
        ],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"

    assert status != 0, "a partition that is killed twice must fail the run:\n#{out}"

    assert out =~ ~r/ERROR partition 1 was killed by this script's watchdog after \d+s/,
           "the summary must say that the runner killed the partition and when:\n#{out}"

    assert out =~ "the partition stays red",
           "the summary must say that the partition did not recover:\n#{out}"
  end

  # T-4517: the retry does not weaken "a real failure fails the run": a rerun
  # that reports failures keeps them, and the run stays red.
  test "a partition whose rerun reports failures still fails the run", %{tmp_dir: tmp} do
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "fail_once"},
          {"STUB_STALL_FILE", @hanging_file},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "2"},
          {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "60"}
        ],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"

    assert status != 0, "a partition that fails on the rerun must fail the run:\n#{out}"

    assert out =~ "the rerun reported failures",
           "the runner must say that the rerun failed:\n#{out}"

    assert out =~ "1 failures",
           "the rerun's failure must be counted:\n#{out}"
  end

  # T-4517: a partition whose TIME budget is spent is not retried: a rerun
  # that starts when the bound is spent cannot finish inside the shard's job
  # budget either (the extended run's job has 60 minutes and its partition
  # bound is 50), and it would cost the run the summary that names the kill.
  test "a partition killed when the time budget is spent is not retried, and the kill is still named",
       %{tmp_dir: tmp} do
    {status, out} =
      run_script(
        tmp,
        [
          {"STUB_MODE", "stall"},
          {"STUB_STALL_FILE", @hanging_file},
          {"TEST_PARALLEL_FILE_TIMEOUT_S", "600"},
          {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "2"}
        ],
        120_000
      )

    assert status != :timeout, "the script did not return:\n#{out}"
    assert status != 0, "a partition that hit the wall-clock bound must fail the run:\n#{out}"

    assert out =~ "the partition's time budget",
           "the runner must say that the partition is not retried:\n#{out}"

    refute out =~ "re-running it once",
           "a partition whose budget is spent must not be retried:\n#{out}"

    assert out =~ ~r/ERROR partition 1 was killed by this script's watchdog after \d+s/,
           "the summary must still name the kill:\n#{out}"
  end

  test "a healthy run is untouched by the file limit", %{tmp_dir: tmp} do
    {status, out} =
      run_script(
        tmp,
        [{"STUB_MODE", "pass"}, {"TEST_PARALLEL_FILE_TIMEOUT_S", "2"}],
        120_000
      )

    assert status == 0, out
    refute out =~ "TEST_PARALLEL_FILE_TIMEOUT_S", out

    refute out =~ "re-running it once",
           "a partition that was not killed must not be retried:\n#{out}"
  end
end
