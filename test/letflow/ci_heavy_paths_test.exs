defmodule Letflow.CiHeavyPathsTest do
  @moduledoc """
  T-1139: exam and `:slow` tests run in a pull request only when the change touches exam code
  or a path they depend on (`scripts/ci_heavy_paths.sh`); the nightly and on-demand runs of
  `ci.yml` run everything, and `scripts/test_parallel.sh` drops the heavy files only when
  `TEST_PARALLEL_SKIP_HEAVY=1`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @root Path.expand("../..", __DIR__)
  @script Path.join(@root, "scripts/ci_heavy_paths.sh")
  @ci_yml Path.join(@root, ".github/workflows/ci.yml")
  @runner Path.join(@root, "scripts/test_parallel.sh")

  defp run_rule(list) do
    path = Path.join(System.tmp_dir!(), "heavy_paths_#{System.unique_integer([:positive])}.txt")
    File.write!(path, list)

    try do
      {out, 0} =
        System.cmd("bash", ["-c", "bash #{@script} < #{path}"],
          cd: @root,
          env: Letflow.Test.TestParallelEnv.cmd_env()
        )

      String.trim(out)
    after
      File.rm(path)
    end
  end

  test "script parses" do
    assert {_, 0} = System.cmd("bash", ["-n", @script])
  end

  test "H1: unrelated backend, docs and web changes do not need the heavy tests" do
    for list <- [
          "",
          "README.md\n",
          "lib/letflow/engine.ex\n",
          "test/letflow/engine_test.exs\n",
          "web/src/a.tsx\n"
        ] do
      assert run_rule(list) == "heavy=false", inspect(list)
    end
  end

  test "H2: exam code, exam tests, dependencies and heavy test files themselves need them" do
    for list <- [
          "lib/letflow/modules/exam/session.ex\n",
          "test/letflow/modules/exam/session_test.exs\n",
          "test/support/exam_fixtures.ex\n",
          "priv/repo/migrations/20261101000000_x.exs\n",
          "config/test.exs\n",
          "mix.lock\n",
          "scripts/test_parallel.sh\n",
          ".github/workflows/ci.yml\n",
          "test/letflow/routers/tasks_test.exs\n",
          "README.md\nlib/letflow/engine.ex\ntest/letflow/sandbox_pool_test.exs\n"
        ] do
      assert run_rule(list) == "heavy=true", inspect(list)
    end
  end

  test "H3: the heavy file list holds the exam tests and every :slow-tagged file" do
    {out, 0} =
      System.cmd("bash", [@script, "files"],
        cd: @root,
        env: Letflow.Test.TestParallelEnv.cmd_env()
      )

    files = String.split(out, "\n", trim: true)
    assert "test/letflow/modules/exam/session_test.exs" in files
    assert "test/letflow/routers/tasks_test.exs" in files
    refute "test/letflow/engine_test.exs" in files
  end

  test "H4: ci.yml runs the full suite nightly and on demand, and keeps the required names" do
    ci = @ci_yml |> File.read!() |> String.replace("\r\n", "\n")
    assert ci =~ ~r/^  schedule:\n    - cron: /m
    assert ci =~ ~r/^  workflow_dispatch:/m

    assert ci =~
             "TEST_PARALLEL_SKIP_HEAVY: ${{ needs.changes.outputs.heavy == 'false' && '1' || '' }}"

    # T-4159: the flake retry is EXTENDED-run only (never push CI / PR checks / merge queue).
    assert ci =~
             "TEST_PARALLEL_RETRY_FAILED: ${{ (github.event_name == 'schedule' || github.event_name == 'workflow_dispatch') && '1' || '' }}"

    # T-4518: the crash-only retry is EXTENDED-run only too (never push CI / PR checks /
    # merge queue), and the shard job has a step that puts the runner's one-line
    # summary of the retry into the run summary.
    assert ci =~
             "TEST_PARALLEL_RETRY_CRASHED: ${{ (github.event_name == 'schedule' || github.event_name == 'workflow_dispatch') && '1' || '' }}"

    assert ci =~
             "TEST_PARALLEL_CRASH_RETRY_LOG: ${{ runner.temp }}/crash-retry-shard-${{ matrix.shard }}.txt"

    assert ci =~ "name: Crash retry summary"

    # ...and that step must WRITE the runner's one-line summary into the run
    # summary: a step whose body does nothing would pass the assertions above.
    assert ci =~ ~s|cat "$log" >> "$GITHUB_STEP_SUMMARY"|

    assert ci =~ "name: Backend gate (mix letflow.check)"
    assert ci =~ "name: Frontend gate (npm run check)"
  end

  test "H5: test_parallel.sh skips heavy files only on TEST_PARALLEL_SKIP_HEAVY=1" do
    src = @runner |> File.read!() |> String.replace("\r\n", "\n")
    assert src =~ ~s|"${TEST_PARALLEL_SKIP_HEAVY:-}" = "1"|
    assert src =~ "skipped by path"
  end

  defp uat_rule(path) do
    {out, 0} =
      System.cmd("bash", ["-c", "echo #{path} | bash #{@script} uat"],
        cd: @root,
        env: Letflow.Test.TestParallelEnv.cmd_env()
      )

    String.trim(out)
  end

  test "U1 (T-3710): the UAT-tooling job runs only for UAT paths and the gate reads skipped as fine" do
    ci = @ci_yml |> File.read!() |> String.replace("\r\n", "\n")
    assert ci =~ "bash scripts/ci_heavy_paths.sh uat"

    for path <- [
          "test/uat/chains/a.json",
          "test/fixtures/uat/scenarios/x.json",
          "scripts/uat/runner.py"
        ] do
      assert uat_rule(path) == "uat_tooling=true", path
    end

    for path <- ["lib/letflow/a.ex", "web/src/a.ts", "test/letflow/a_test.exs"] do
      assert uat_rule(path) == "uat_tooling=false", path
    end

    assert ci =~
             "if: ${{ !cancelled() && needs.changes.outputs.uat_tooling == 'true' && needs.merge-group-reuse.outputs.uat != 'true' }}"

    assert ci =~
             "needs: [changes, backend_static, backend_shard, uat_tooling, product_citations, merge-group-reuse]"

    assert ci =~ ~s|require 'uat_tooling' "$UAT" skipped|
    assert ci =~ ~s|require 'uat_tooling' "$UAT" success|
    assert ci =~ "python3 -I -B -m unittest discover -s scripts/uat/tests"
  end
end
