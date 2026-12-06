defmodule Letflow.Scripts.TestParallelFlakeRetryTest do
  @moduledoc """
  T-4159: `scripts/test_parallel.sh` re-runs a failed partition ONCE with `mix test --failed`
  only when `TEST_PARALLEL_RETRY_FAILED=1` (set by ci.yml for the scheduled and
  workflow_dispatch runs only), and writes every test that passed on the retry to the
  flake ledger `TEST_PARALLEL_FLAKE_LEDGER`.

  A stub `mix` stands in for the real one: partition 1 fails its first run with one
  ExUnit failure block; `mix test --failed` passes unless `STUB_RETRY_FAILS=1`.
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

    File.write!(mix, ~S"""
    #!/usr/bin/env bash
    part="${MIX_TEST_PARTITION:--}"
    case "$1" in
      test)
        if [ -n "${TEST_PARALLEL_TEMPLATE_READY_DIR:-}" ]; then
          : > "$TEST_PARALLEL_TEMPLATE_READY_DIR/partition-${MIX_TEST_PARTITION}.ready"
        fi
        if [ "$part" = "1" ] && [ "$2" = "--failed" ]; then
          echo "$@" >> "$STUB_RETRY_LOG"
          if [ "${STUB_RETRY_HANGS:-}" = "1" ]; then sleep 30; fi
          if [ "${STUB_RETRY_FAILS:-}" = "1" ]; then
            printf '  1) test flaky one (Stub.FlakyTest)\n     test/stub_test.exs:7\n     boom again\n\nResult: 0/1 passed\nFailed: 1 tests\n'
            exit 2
          fi
          echo "Result: 1 passed"
          exit 0
        fi
        if [ "$part" = "1" ] && [ "${STUB_DOCTEST:-}" = "1" ]; then
          printf '  1) doctest Stub.Mod.f/1 (1) (Stub.Mod)\n     lib/stub.ex:7\n     doctest boom\n\nResult: 4/5 passed\nFailed: 1 doctest\n'
          exit 2
        fi
        if [ "$part" = "1" ]; then
          printf '  1) test flaky one (Stub.FlakyTest)\n     test/stub_test.exs:7\n     Assertion with == failed\n     left: 1\n\nResult: 4/5 passed\nFailed: 1 tests\n'
          exit 2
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
    bin
  end

  defp run_script(tmp, extra_env) do
    bin = write_stubs(tmp)
    work = Path.join(tmp, "work")
    File.mkdir_p!(Path.join(work, "_build/test"))
    File.write!(Path.join(work, "_build/test/marker"), "x")
    tmpdir = Path.join(tmp, "tp_tmp")
    File.mkdir_p!(tmpdir)
    ledger = Path.join(tmp, "ledger.tsv")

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
          {"TEST_PARALLEL_FLAKE_LEDGER", ledger},
          {"STUB_RETRY_LOG", Path.join(tmp, "retry.log")}
        ] ++ extra_env

    {out, status} =
      System.cmd(bash(), [script()], cd: work, env: env, stderr_to_stdout: true)

    {status, out, ledger}
  end

  test "extended run: a test that fails once then passes = green + one ledger line",
       %{tmp_dir: tmp} do
    {status, out, ledger} = run_script(tmp, [{"TEST_PARALLEL_RETRY_FAILED", "1"}])

    assert status == 0, out
    assert out =~ "-- 4/4 partitions reported"
    assert File.read!(tmp <> "/retry.log") =~ "--failed"
    lines = ledger |> File.read!() |> String.split("\n", trim: true)
    assert [line] = lines

    assert [_time, "1/3", "1", "test flaky one (Stub.FlakyTest)", "Assertion with == failed"] =
             String.split(line, "\t")
  end

  test "extended run: a test that fails twice = red, no ledger line", %{tmp_dir: tmp} do
    {status, out, ledger} =
      run_script(tmp, [{"TEST_PARALLEL_RETRY_FAILED", "1"}, {"STUB_RETRY_FAILS", "1"}])

    assert status == 1, out
    assert out =~ "not counted as green, no ledger line"
    refute File.exists?(ledger) and File.read!(ledger) != ""
  end

  test "extended run: a doctest failure that passes on the retry gets a ledger line",
       %{tmp_dir: tmp} do
    {status, out, ledger} =
      run_script(tmp, [{"TEST_PARALLEL_RETRY_FAILED", "1"}, {"STUB_DOCTEST", "1"}])

    assert status == 0, out
    assert ledger |> File.read!() =~ "doctest Stub.Mod.f/1 (1) (Stub.Mod)"
  end

  test "extended run: a rerun that hits the time bound stays red", %{tmp_dir: tmp} do
    {status, out, ledger} =
      run_script(tmp, [
        {"TEST_PARALLEL_RETRY_FAILED", "1"},
        {"STUB_RETRY_HANGS", "1"},
        {"TEST_PARALLEL_PARTITION_TIMEOUT_S", "3"}
      ])

    assert status == 1, out
    assert out =~ "rerun exit 124"
    refute File.exists?(ledger)
  end

  test "push CI / PR checks (knob unset): no retry, a flake still fails", %{tmp_dir: tmp} do
    {status, out, ledger} = run_script(tmp, [])

    assert status == 1, out
    refute File.exists?(tmp <> "/retry.log")
    refute File.exists?(ledger)
  end
end
