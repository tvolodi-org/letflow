defmodule Letflow.CiMergeGroupReuseTest do
  @moduledoc """
  T-4665: a merge_group run skips its heavy legs only when the same git tree already passed the
  pull request's own CI run.

    * D: `scripts/ci_merge_group_reuse.py` run for real, with stub `gh` and `git` executables
      first on PATH serving fixtures; every doubt must answer `reuse=false`;
    * A: the aggregator's own shell from ci.yml, run with bash: skipped legs are green only
      with a reuse answer;
    * W: the wiring in ci.yml and stock-e2e.yml.
  """

  use ExUnit.Case, async: true
  @moduletag :unit
  @moduletag :tmp_dir

  @root Path.expand("../..", __DIR__)
  @script Path.join(@root, "scripts/ci_merge_group_reuse.py")
  @ci_yml Path.join(@root, ".github/workflows/ci.yml")
  @e2e_yml Path.join(@root, ".github/workflows/stock-e2e.yml")

  @sha String.duplicate("a", 40)
  @base String.duplicate("b", 40)
  @head String.duplicate("c", 40)
  @tree String.duplicate("d", 40)
  @other_tree String.duplicate("e", 40)
  @repo "acme-org/widgets"

  @frontend "Frontend gate (npm run check)"
  @mobile "Mobile gate (flutter analyze + test + build)"
  @uat "UAT tooling tests"

  defp job(name, conclusion \\ "success"), do: %{name: name, conclusion: conclusion, steps: []}

  defp ci_jobs do
    [
      job("Warm postgres image cache"),
      job("Merge-group reuse decision", "skipped"),
      job("Detect changed paths"),
      job("Backend static checks + isolated tails"),
      job("Backend gate (mix letflow.check)"),
      job(@frontend),
      job(@mobile, "skipped"),
      job(@uat, "skipped"),
      job("Selective CI markers (main)", "skipped"),
      job("Extended proof dispatch (fix PR)", "skipped"),
      job("Extended proof verdict (fix PR)", "skipped")
    ] ++ for k <- 1..8, do: job("Backend shard #{k}/8")
  end

  defp set_job(jobs, name, conclusion) do
    Enum.map(jobs, fn j -> if j.name == name, do: %{j | conclusion: conclusion}, else: j end)
  end

  defp green_run(overrides \\ %{}) do
    Map.merge(
      %{
        id: 4242,
        event: "pull_request",
        head_sha: @head,
        status: "completed",
        conclusion: "success",
        run_attempt: 1,
        created_at: ago(3600)
      },
      overrides
    )
  end

  defp ago(seconds),
    do:
      DateTime.utc_now()
      |> DateTime.add(-seconds)
      |> DateTime.truncate(:second)
      |> DateTime.to_iso8601()

  defp decide(dir, opts \\ []) do
    jobs = Keyword.get(opts, :jobs, ci_jobs())

    files = %{
      "pull" => %{
        state: "open",
        base: %{ref: "main"},
        head: %{sha: @head, repo: %{full_name: Keyword.get(opts, :head_repo, @repo)}}
      },
      "commit" => %{tree: %{sha: Keyword.get(opts, :pr_tree, @tree)}},
      "compare" => %{status: Keyword.get(opts, :compare, "ahead")},
      "runs" => %{workflow_runs: Keyword.get(opts, :runs, [green_run()])},
      "jobs" => %{total_count: Keyword.get(opts, :total, length(jobs)), jobs: jobs}
    }

    for {name, body} <- files, do: File.write!(Path.join(dir, name), Jason.encode!(body))
    for {name, raw} <- Keyword.get(opts, :raw, []), do: File.write!(Path.join(dir, name), raw)
    File.write!(Path.join(dir, "ls-remote"), Keyword.get(opts, :red, ""))

    stub(dir, "gh", """
    case "$2" in
      */pulls/77) f=pull ;;
      */git/commits/#{@head}) f=commit ;;
      */compare/#{@base}...#{@head}) f=compare ;;
      */runs/4242/jobs*) f=jobs ;;
      */actions/workflows/*/runs*head_sha=#{@head}*) f=runs ;;
      *) echo "unexpected: $*" >&2; exit 2 ;;
    esac
    cat "#{dir}/$f"
    """)

    stub(dir, "git", """
    case "$1" in
      ls-remote) cat "#{dir}/ls-remote" ;;
      rev-parse) echo #{@tree} ;;
      *) exit 2 ;;
    esac
    """)

    output = Path.join(dir, "github_output")
    summary = Path.join(dir, "summary.md")
    File.rm(output)
    File.rm(summary)

    {stdout, 0} =
      System.cmd(
        "python3",
        ["-I", "-B", @script, "--workflow", Keyword.get(opts, :workflow, "ci.yml")],
        cd: dir,
        env: [
          {"PATH", dir <> ":" <> System.get_env("PATH")},
          {"GITHUB_REPOSITORY", @repo},
          {"GITHUB_SHA", @sha},
          {"MG_BASE_SHA", @base},
          {"MG_HEAD_REF",
           Keyword.get(opts, :ref, "refs/heads/gh-readonly-queue/main/pr-77-#{@base}")},
          {"GITHUB_OUTPUT", output},
          {"GITHUB_STEP_SUMMARY", summary}
        ]
      )

    out = output |> File.read!() |> String.split("\n", trim: true)
    assert stdout =~ File.read!(summary)
    %{outputs: out, summary: summary |> File.read!() |> String.trim()}
  end

  defp stub(dir, name, body) do
    path = Path.join(dir, name)
    File.write!(path, "#!/usr/bin/env bash\n" <> body)
    File.chmod!(path, 0o755)
  end

  defp assert_none(result, reason) do
    assert result.outputs == ~w(reuse=false frontend=false mobile=false uat=false)
    assert result.summary =~ "merge_group reuse: none ("
    assert result.summary =~ reason
  end

  describe "D the decision" do
    test "D1 same tree, fully green run: reuse, with the audit line", %{tmp_dir: dir} do
      result = decide(dir)
      assert "reuse=true" in result.outputs
      assert result.summary == "merge_group reuse: tree #{@tree} green run 4242"
    end

    test "D2 a leg is skippable only if its own job passed in the PR run", %{tmp_dir: dir} do
      assert decide(dir).outputs == ~w(reuse=true frontend=true mobile=false uat=false)

      jobs = ci_jobs() |> set_job(@frontend, "skipped") |> set_job(@uat, "success")

      assert decide(dir, jobs: jobs).outputs ==
               ~w(reuse=true frontend=false mobile=false uat=true)
    end

    test "D3 the PR is behind main (trees differ)", %{tmp_dir: dir} do
      assert_none(decide(dir, pr_tree: @other_tree), "trees differ")
    end

    test "D4 the group base is not an ancestor of the PR head", %{tmp_dir: dir} do
      for status <- ["behind", "diverged"],
          do: assert_none(decide(dir, compare: status), "does not contain the group base")
    end

    test "D5 a red or cancelled run", %{tmp_dir: dir} do
      for c <- ["failure", "cancelled", "timed_out"],
          do: assert_none(decide(dir, runs: [green_run(%{conclusion: c})]), "concluded #{c}")
    end

    test "D6 a red or cancelled job inside a run that says success", %{tmp_dir: dir} do
      for c <- ["failure", "cancelled", nil], name <- [@frontend, "Backend shard 3/8"] do
        assert_none(decide(dir, jobs: set_job(ci_jobs(), name, c)), "job '#{name}' was")
      end
    end

    test "D7 a job skipped for a reason other than path filtering", %{tmp_dir: dir} do
      for name <- [
            "Backend shard 5/8",
            "Backend static checks + isolated tails",
            "Detect changed paths"
          ] do
        assert_none(decide(dir, jobs: set_job(ci_jobs(), name, "skipped")), "was skipped")
      end
    end

    test "D8 a missing shard leg or a missing required job", %{tmp_dir: dir} do
      jobs = Enum.reject(ci_jobs(), &(&1.name == "Backend shard 4/8"))
      assert_none(decide(dir, jobs: jobs), "shard legs are incomplete")

      jobs = Enum.reject(ci_jobs(), &(&1.name == "Backend gate (mix letflow.check)"))
      assert_none(decide(dir, jobs: jobs), "did not pass")
    end

    test "D9 an incomplete job listing", %{tmp_dir: dir} do
      assert_none(decide(dir, total: 140), "job list of run 4242 is incomplete")
    end

    test "D10 a rerun run", %{tmp_dir: dir} do
      assert_none(decide(dir, runs: [green_run(%{run_attempt: 2})]), "was rerun")
    end

    test "D11 a run older than 24 h", %{tmp_dir: dir} do
      assert_none(
        decide(dir, runs: [green_run(%{created_at: ago(25 * 3600)})]),
        "older than 24 h"
      )
    end

    test "D12 only the latest run of the head counts", %{tmp_dir: dir} do
      newer = green_run(%{id: 5000, status: "in_progress", conclusion: nil})
      assert_none(decide(dir, runs: [green_run(), newer]), "run 5000 is in_progress")
    end

    test "D13 no pull_request run for the head commit", %{tmp_dir: dir} do
      assert_none(decide(dir, runs: []), "no pull_request run")
      assert_none(decide(dir, runs: [green_run(%{head_sha: @other_tree})]), "no pull_request run")
      assert_none(decide(dir, runs: [green_run(%{event: "push"})]), "no pull_request run")
    end

    test "D14 main is red", %{tmp_dir: dir} do
      assert_none(decide(dir, red: "#{@base}\trefs/tags/ci-main-red\n"), "main is red")
    end

    test "D15 a fork's pull request", %{tmp_dir: dir} do
      assert_none(decide(dir, head_repo: "someone/widgets"), "another repository")
    end

    test "D16 a queue ref that names no PR against main", %{tmp_dir: dir} do
      for ref <- ["", "refs/heads/gh-readonly-queue/release/pr-77-#{@base}", "refs/heads/main"],
          do: assert_none(decide(dir, ref: ref), "does not name a pull request")
    end

    test "D17 an API error or an unreadable answer", %{tmp_dir: dir} do
      assert_none(
        decide(dir, ref: "refs/heads/gh-readonly-queue/main/pr-78-#{@base}"),
        "exited 2"
      )

      assert_none(decide(dir, raw: [{"runs", "<html>502</html>"}]), "unexpected JSONDecodeError")
      assert_none(decide(dir, raw: [{"commit", "{}"}]), "unexpected KeyError")
    end
  end

  describe "D the decision for Stock browser e2e" do
    defp e2e_jobs(click) do
      [
        %{
          name: "Stock browser e2e (playwright)",
          conclusion: "success",
          steps: [%{name: "Click-through of the GATE B flows", conclusion: click}]
        },
        job("Nightly e2e signal", "skipped")
      ]
    end

    test "E1 the click-through ran green in the PR run", %{tmp_dir: dir} do
      result = decide(dir, workflow: "stock-e2e.yml", jobs: e2e_jobs("success"))
      assert "reuse=true" in result.outputs
    end

    test "E2 a green job whose click-through was skipped proves nothing", %{tmp_dir: dir} do
      result = decide(dir, workflow: "stock-e2e.yml", jobs: e2e_jobs("skipped"))
      assert_none(result, "click-through did not run")
    end
  end

  describe "A the aggregate gate" do
    defp aggregate(env) do
      run =
        @ci_yml
        |> YamlElixir.read_from_file!()
        |> get_in(["jobs", "backend", "steps"])
        |> Enum.find(&(&1["name"] == "Aggregate backend legs (fail closed)"))
        |> Map.fetch!("run")

      env =
        Map.merge(
          %{
            "FILTER" => "true",
            "CHANGES" => "success",
            "STATIC" => "skipped",
            "SHARDS" => "skipped",
            "UAT_FILTER" => "false",
            "UAT" => "skipped",
            "CITATIONS" => "success",
            "REUSE" => "true",
            "REUSE_UAT" => "false",
            "GITHUB_STEP_SUMMARY" => "/dev/null"
          },
          env
        )

      {_out, status} = System.cmd("bash", ["-c", run], env: env, stderr_to_stdout: true)
      status
    end

    test "A1 skipped legs are green with a reuse answer" do
      assert aggregate(%{}) == 0
      assert aggregate(%{"UAT_FILTER" => "true", "REUSE_UAT" => "true"}) == 0
    end

    test "A2 skipped legs stay red without a reuse answer" do
      for reuse <- ["false", "", nil], do: assert(aggregate(%{"REUSE" => reuse}) == 1)
    end

    test "A3 a leg that ran although reuse was answered, a failure or a cancel is red" do
      for result <- ["failure", "cancelled", "success", ""] do
        assert aggregate(%{"SHARDS" => result}) == 1
        assert aggregate(%{"STATIC" => result}) == 1
      end
    end

    test "A4 `changes` (which holds the main red guard) must still succeed" do
      assert aggregate(%{"CHANGES" => "failure"}) == 1
    end

    test "A5 UAT tooling may be skipped by reuse only when it passed in the PR run" do
      assert aggregate(%{"UAT_FILTER" => "true", "REUSE_UAT" => "false"}) == 1
      assert aggregate(%{"UAT_FILTER" => "true", "REUSE_UAT" => "true", "REUSE" => "false"}) == 1
    end
  end

  describe "W the wiring" do
    setup do
      %{jobs: @ci_yml |> YamlElixir.read_from_file!() |> Map.fetch!("jobs")}
    end

    test "W1 the decision job runs only on merge_group, read-only, never required by name", %{
      jobs: jobs
    } do
      job = jobs["merge-group-reuse"]
      assert job["if"] == "${{ github.event_name == 'merge_group' }}"
      refute Map.has_key?(job, "needs")

      assert job["permissions"] == %{
               "actions" => "read",
               "contents" => "read",
               "pull-requests" => "read"
             }
    end

    test "W2 every heavy leg waits for the decision and skips only on the literal true", %{
      jobs: jobs
    } do
      for {id, output} <- [
            {"backend_static", "reuse"},
            {"backend_shard", "reuse"},
            {"uat_tooling", "uat"},
            {"frontend", "frontend"},
            {"mobile", "mobile"}
          ] do
        assert "merge-group-reuse" in jobs[id]["needs"], id
        assert jobs[id]["if"] =~ "!cancelled()", id
        assert jobs[id]["if"] =~ "needs.merge-group-reuse.outputs.#{output} != 'true'", id
      end
    end

    test "W3 the guards do not read the decision", %{jobs: jobs} do
      refute inspect(jobs["changes"], limit: :infinity) =~ "merge-group-reuse"
      refute inspect(jobs["full_run_marker"], limit: :infinity) =~ "merge-group-reuse"
    end

    test "W4 the aggregator takes reuse only from a successful decision on merge_group", %{
      jobs: jobs
    } do
      step = hd(jobs["backend"]["steps"])

      assert step["env"]["REUSE"] ==
               "${{ github.event_name == 'merge_group' && needs.merge-group-reuse.result == 'success' && needs.merge-group-reuse.outputs.reuse == 'true' }}"
    end

    test "W5 stock e2e asks the same script, only on merge_group" do
      decide =
        @e2e_yml
        |> YamlElixir.read_from_file!()
        |> get_in(["jobs", "stock_e2e", "steps"])
        |> Enum.find(&(&1["id"] == "decide"))

      assert decide["run"] =~ ~s([ "$EVENT_NAME" = "merge_group" ])
      assert decide["run"] =~ "scripts/ci_merge_group_reuse.py --workflow stock-e2e.yml"
      assert decide["run"] =~ "grep -qx 'reuse=true'"
    end
  end
end
