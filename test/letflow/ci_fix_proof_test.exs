defmodule Letflow.CiFixProofTest do
  @moduledoc """
  T-4731: the Extended proof of a `fix(` PR while main is red (scripts/ci_fix_proof.py).

    * D: dispatch rules (fork, foreign branch, tag absent, non-fix title: no dispatch);
    * M: marker rules in real temp git repositories (proof head ancestor of main, not an ancestor,
      red sha not an ancestor of the proof head, unmerged proof, squash merge);
    * R: a fix let into the queue while its proof ran, whose proof then turned RED, sets the tag
      again on the fix's merge commit (`reopen:<sha>`);
    * G: the merge-queue guard accepts success/pending only;
    * W: the wiring in ci.yml.
  """

  use ExUnit.Case, async: true
  @moduletag :unit
  @moduletag :tmp_dir

  @root Path.expand("../..", __DIR__)
  @script Path.join(@root, "scripts/ci_fix_proof.py")
  @ci_yml Path.join(@root, ".github/workflows/ci.yml")

  defp py(args, opts \\ []) do
    System.cmd("python3", ["-I", @script | args], [stderr_to_stdout: true] ++ opts)
  end

  defp git(dir, args) do
    {out, 0} = System.cmd("git", ["-C", dir | args], stderr_to_stdout: true)
    String.trim(out)
  end

  defp commit(dir, name) do
    File.write!(Path.join(dir, name), name)
    git(dir, ["add", name])

    git(dir, [
      "-c",
      "user.name=t",
      "-c",
      "user.email=t@example.invalid",
      "commit",
      "-q",
      "-m",
      name
    ])

    git(dir, ["rev-parse", "HEAD"])
  end

  # main: base -> red ; branch `fix` from red: proof ; main then merges the fix (--no-ff) = merged
  defp repo(dir) do
    git(dir, ["init", "-q", "-b", "main"])
    base = commit(dir, "base")
    red = commit(dir, "red")
    git(dir, ["checkout", "-q", "-b", "fix"])
    proof = commit(dir, "fix")
    git(dir, ["checkout", "-q", "main"])
    %{base: base, red: red, proof: proof}
  end

  defp dispatch(overrides) do
    args =
      Map.merge(
        %{
          event: "pull_request",
          title: "fix(ci): x",
          tag: "1",
          base: "o/r",
          head_repo: "o/r",
          head_ref: "team/T-4731"
        },
        Map.new(overrides)
      )

    py([
      "dispatch-check",
      "--event",
      args.event,
      "--title",
      args.title,
      "--tag-exists",
      args.tag,
      "--base-repo",
      args.base,
      "--head-repo",
      args.head_repo,
      "--head-ref",
      args.head_ref
    ])
  end

  describe "dispatch rules" do
    test "D1 engine branch, same repo, fix title, tag present: dispatch" do
      assert {"dispatch=true" <> _, 0} = dispatch([])
      assert {"dispatch=true" <> _, 0} = dispatch(title: "chore: y [main-fix]")
    end

    test "D2 a fork gets no dispatch" do
      assert {"dispatch=false reason=head repository" <> _, 0} = dispatch(head_repo: "evil/r")
      assert {"dispatch=false" <> _, 0} = dispatch(head_repo: "")
    end

    test "D3 a foreign branch name gets no dispatch" do
      for ref <- ["feature/x", "team/T-1; rm", "main", "team/T-", "xteam/T-5"] do
        assert {"dispatch=false reason=head branch" <> _, 0} = dispatch(head_ref: ref)
      end
    end

    test "D4 tag absent, non-fix title or other event: no dispatch" do
      assert {"dispatch=false reason=main is not red" <> _, 0} = dispatch(tag: "0")
      assert {"dispatch=false reason=title" <> _, 0} = dispatch(title: "feat: x")
      assert {"dispatch=false reason=not a pull_request" <> _, 0} = dispatch(event: "push")
    end
  end

  describe "marker rules" do
    @describetag :tmp_dir

    test "M1 merged proof head (ancestor of main) with red as its ancestor clears", %{tmp_dir: d} do
      r = repo(d)

      git(d, [
        "-c",
        "user.name=t",
        "-c",
        "user.email=t@e.invalid",
        "merge",
        "-q",
        "--no-ff",
        "fix",
        "-m",
        "m"
      ])

      main = git(d, ["rev-parse", "HEAD"])

      assert {"clears=true\n", 0} =
               py([
                 "proof-clears",
                 "--repo-dir",
                 d,
                 "--red",
                 r.red,
                 "--proof",
                 r.proof,
                 "--main",
                 main
               ])

      # equal counts as an ancestor
      assert {_, 0} =
               py([
                 "proof-clears",
                 "--repo-dir",
                 d,
                 "--red",
                 r.red,
                 "--proof",
                 main,
                 "--main",
                 main
               ])
    end

    test "M2 proof head that is not an ancestor of main (unmerged PR) never clears", %{tmp_dir: d} do
      r = repo(d)
      main = git(d, ["rev-parse", "main"])

      assert {"clears=false\n", 1} =
               py([
                 "proof-clears",
                 "--repo-dir",
                 d,
                 "--red",
                 r.red,
                 "--proof",
                 r.proof,
                 "--main",
                 main
               ])
    end

    test "M3 red sha not an ancestor of the proof head never clears", %{tmp_dir: d} do
      r = repo(d)
      git(d, ["checkout", "-q", "-b", "old", r.base])
      old = commit(d, "old")
      git(d, ["checkout", "-q", "main"])

      git(d, [
        "-c",
        "user.name=t",
        "-c",
        "user.email=t@e.invalid",
        "merge",
        "-q",
        "--no-ff",
        "old",
        "-m",
        "m"
      ])

      main = git(d, ["rev-parse", "HEAD"])

      assert {"clears=false\n", 1} =
               py([
                 "proof-clears",
                 "--repo-dir",
                 d,
                 "--red",
                 r.red,
                 "--proof",
                 old,
                 "--main",
                 main
               ])
    end

    test "M4 squash merge: the merge commit stands in for the proof head", %{tmp_dir: d} do
      r = repo(d)
      git(d, ["merge", "-q", "--squash", "fix"])

      git(d, [
        "-c",
        "user.name=t",
        "-c",
        "user.email=t@e.invalid",
        "commit",
        "-q",
        "-m",
        "fix (#9)"
      ])

      main = git(d, ["rev-parse", "HEAD"])

      assert {_, 1} =
               py([
                 "proof-clears",
                 "--repo-dir",
                 d,
                 "--red",
                 r.red,
                 "--proof",
                 r.proof,
                 "--main",
                 main
               ])

      assert {_, 0} =
               py([
                 "proof-clears",
                 "--repo-dir",
                 d,
                 "--red",
                 r.red,
                 "--proof",
                 r.proof,
                 "--main",
                 main,
                 "--merged",
                 main
               ])
    end

    test "M5 garbage shas are refused, not trusted", %{tmp_dir: d} do
      repo(d)

      assert {_, 1} =
               py(["proof-clears", "--repo-dir", d, "--red", "x", "--proof", "y", "--main", "z"])
    end
  end

  describe "reconcile" do
    @describetag :tmp_dir

    test "R1 green proof of a merged fix clears; unmerged proof leaves the tag", %{tmp_dir: d} do
      r = repo(d)
      pre = git(d, ["rev-parse", "main"])
      git(d, ["merge", "-q", "--squash", "fix"])

      git(d, [
        "-c",
        "user.name=t",
        "-c",
        "user.email=t@e.invalid",
        "commit",
        "-q",
        "-m",
        "fix (#9)"
      ])

      main = git(d, ["rev-parse", "HEAD"])
      base = ["reconcile", "--repo-dir", d, "--red", r.red, "--main"]

      assert {"clear\n", 0} =
               py(base ++ [main, "--proof", r.proof, "--state", "success", "--merged", main])

      assert {"none\n", 0} =
               py(base ++ [pre, "--proof", r.proof, "--state", "success", "--merged", ""])

      assert {"none\n", 0} =
               py(base ++ [main, "--proof", r.proof, "--state", "pending", "--merged", main])
    end

    test "R2 a fix merged while its proof ran, proof then RED: tag set again on the fix merge", %{
      tmp_dir: d
    } do
      r = repo(d)
      git(d, ["merge", "-q", "--squash", "fix"])

      git(d, [
        "-c",
        "user.name=t",
        "-c",
        "user.email=t@e.invalid",
        "commit",
        "-q",
        "-m",
        "fix (#9)"
      ])

      merge = git(d, ["rev-parse", "HEAD"])

      for state <- ["failure", "error"] do
        assert {out, 0} =
                 py([
                   "reconcile",
                   "--repo-dir",
                   d,
                   "--red",
                   r.red,
                   "--main",
                   merge,
                   "--proof",
                   r.proof,
                   "--state",
                   state,
                   "--merged",
                   merge
                 ])

        assert out == "reopen:#{merge}\n"
      end

      # a red proof of a fix that is NOT merged does not touch the tag
      assert {"none\n", 0} =
               py([
                 "reconcile",
                 "--repo-dir",
                 d,
                 "--red",
                 r.red,
                 "--main",
                 r.red,
                 "--proof",
                 r.proof,
                 "--state",
                 "failure",
                 "--merged",
                 merge
               ])
    end
  end

  describe "queue guard and body line" do
    test "G1 success and pending pass; failure, error and missing block" do
      assert {"ok: " <> _, 0} = py(["gate", "--state", "success"])
      assert {"ok: " <> _, 0} = py(["gate", "--state", "pending"])

      for s <- ["failure", "error", ""] do
        assert {"BLOCK: " <> _, 1} = py(["gate", "--state", s])
      end
    end

    test "G2 the proof line is the one check_pr_gates.sh reads" do
      assert {"Extended proof: run 77 success\n", 0} =
               py(["proof-line", "--run-id", "77", "--conclusion", "success"])
    end
  end

  describe "wiring in ci.yml" do
    test "W1 jobs, input, guard and marker call the script" do
      ci = File.read!(@ci_yml)
      assert ci =~ "proof_for_pr:"
      assert ci =~ "  fix_proof:"
      assert ci =~ "  proof_status:"
      assert ci =~ "ci_fix_proof.py dispatch-check"
      assert ci =~ "ci_fix_proof.py gate"
      assert ci =~ "ci_fix_proof.py reconcile"
      assert ci =~ "context=extended-proof"
      # the dispatch job never runs for a fork pull request
      assert ci =~ "github.event.pull_request.head.repo.full_name == github.repository"
    end

    test "W2 every job that reads pulls or statuses declares the scope" do
      ci = File.read!(@ci_yml)

      job = fn name ->
        [_, rest] = String.split(ci, "\n  #{name}:\n", parts: 2)
        rest |> String.split(~r/\n  [a-z_-]+:\n/, parts: 2) |> hd()
      end

      for {name, scopes} <- [
            {"changes", ["contents: read", "pull-requests: read", "statuses: read"]},
            {"proof_status", ["pull-requests: read", "statuses: write"]},
            {"full_run_marker", ["actions: read", "pull-requests: read", "statuses: read"]}
          ],
          scope <- scopes do
        assert job.(name) =~ scope, "job #{name} must declare #{scope}"
      end

      # a refused dispatch writes no pending status
      assert ci =~ "if ! gh workflow run ci.yml"
      # the push path reconciles with the PR's own merge commit
      assert ci =~ ~s(--merged "$pr_merge")
    end

    test "W3 every proof job a PR run skips is in the merge-group reuse allow-list" do
      ci = File.read!(@ci_yml)
      reuse = File.read!(Path.join(@root, "scripts/ci_merge_group_reuse.py"))

      for name <- ["Extended proof dispatch (fix PR)", "Extended proof verdict (fix PR)"] do
        assert ci =~ "name: #{name}"
        assert reuse =~ ~s("#{name}"), "#{name} must be in CI_MAY_SKIP"
      end

      # the dispatcher takes its script from the PR head and fails loudly without it
      assert ci =~ "gave no decision"
      # the queue guard refuses a ref that names no pull request
      assert ci =~ "names no pull request"
      # the dispatch input is validated before use
      assert ci =~ "proof_for_pr must be a pull request number"
    end
  end

  describe "flake rule (T-4739)" do
    @describetag :tmp_dir
    @sha String.duplicate("a", 40)

    defp flake(tmp_dir, runs, extra \\ []) do
      file = Path.join(tmp_dir, "runs.json")
      body = if is_binary(runs), do: runs, else: Jason.encode!(%{"workflow_runs" => runs})
      File.write!(file, body)

      pfile = Path.join(tmp_dir, "parts.txt")
      File.write!(pfile, Enum.join(extra, "\n"))

      py([
        "flake-check",
        "--sha",
        @sha,
        "--run-id",
        "200",
        "--runs-file",
        file,
        "--partitions-file",
        pfile
      ])
    end

    defp run(id, sha, conclusion, event),
      do: %{"id" => id, "head_sha" => sha, "conclusion" => conclusion, "event" => event}

    test "F1 red + green of the same sha: a flake line with the partitions, no tag", %{tmp_dir: t} do
      {out, 0} =
        flake(t, [run(100, @sha, "success", "workflow_dispatch")], [
          "Backend shard 4/8",
          "Backend gate (mix letflow.check)"
        ])

      assert out =~ "flake: sha #{@sha} red in run 200, green in run 100"
      # names with spaces survive whole, one per entry
      assert out =~ "(failed: Backend shard 4/8, Backend gate (mix letflow.check))"
    end

    test "F2 red alone: red", %{tmp_dir: t} do
      assert {"red\n", 1} = flake(t, [])
    end

    test "F3 green on a DIFFERENT sha: red", %{tmp_dir: t} do
      other = String.duplicate("b", 40)
      assert {"red\n", 1} = flake(t, [run(100, other, "success", "schedule")])
    end

    test "F4 the lookup fails (garbage, missing file): red, fail closed", %{tmp_dir: t} do
      assert {"red\n", 1} = flake(t, "not json")

      {out, 1} =
        py(["flake-check", "--sha", @sha, "--run-id", "200", "--runs-file", "/nonexistent/x"])

      assert out =~ "red"
    end

    test "F5 the run itself, a failed run and a pull_request run are no green proof", %{
      tmp_dir: t
    } do
      runs = [
        run(200, @sha, "success", "schedule"),
        run(101, @sha, "failure", "schedule"),
        run(102, @sha, "success", "pull_request"),
        # a push run is bounded (never the full suite): no green proof either
        run(103, @sha, "success", "push")
      ]

      assert {"red\n", 1} = flake(t, runs)
    end

    test "F6 the workflow wires the flake check before the tag is set" do
      ci = File.read!(@ci_yml)
      assert ci =~ "ci_fix_proof.py flake-check"
      {a, _} = :binary.match(ci, "flake-check")
      {b, _} = :binary.match(ci, ~s(if newer ci-main-red; then\n                git tag -f))
      assert a < b
      # the lookup needs the actions scope and no ambient RUNNER_TEMP under `set -u`
      assert ci =~ ~S|tmp="${RUNNER_TEMP:-$(mktemp -d)}"|
      assert ci =~ "full-run-flake-log"
    end
  end

  describe "green push twin rule (T-4818)" do
    @sha String.duplicate("a", 40)
    @jobs ["Backend shard 8/8", "Backend gate (mix letflow.check)"]

    defp pjob(run, name, conclusion, event \\ "push"),
      do: %{run_id: run, event: event, name: name, conclusion: conclusion}

    defp twin(tmp, failed, twins, extra \\ []) do
      f = Path.join(tmp, "failed.txt")
      j = Path.join(tmp, "twins.json")
      File.write!(f, Enum.join(failed, "\n"))
      File.write!(j, Jason.encode!(twins))

      py(
        ["twin-check", "--sha", @sha, "--run-id", "200", "--failed-file", f, "--twins-file", j] ++
          extra
      )
    end

    test "T1 dispatch red, every failed job has a green push twin: no marker", %{tmp_dir: t} do
      twins = Enum.map(@jobs, &pjob(100, &1, "success"))
      {out, 0} = twin(t, @jobs, twins)
      assert out =~ "twin: sha #{@sha} red in run 200"
      assert out =~ "push run 100"
    end

    test "T2 a failed job without a twin (extended-only, red or missing twin): marker", %{
      tmp_dir: t
    } do
      only_extended = @jobs ++ ["Extended only job"]
      twins = Enum.map(@jobs, &pjob(100, &1, "success"))
      assert {"red\n", 1} = twin(t, only_extended, twins)

      red_twin = [
        pjob(100, "Backend shard 8/8", "failure"),
        pjob(100, "Backend gate (mix letflow.check)", "success")
      ]

      assert {"red\n", 1} = twin(t, @jobs, red_twin)
      assert {"red\n", 1} = twin(t, @jobs, [])
    end

    test "T3 a push run is the only twin source; a red push run never reaches the check", %{
      tmp_dir: t
    } do
      # green jobs of a dispatched/PR run are no twin; an empty failed list is no proof
      twins = Enum.map(@jobs, &pjob(100, &1, "success", "workflow_dispatch"))
      assert {"red\n", 1} = twin(t, @jobs, twins)
      assert {"red\n", 1} = twin(t, [], [pjob(100, "x", "success")])
      ci = File.read!(@ci_yml)

      # the twin check sits only in the schedule|workflow_dispatch failure branch, after the lookup
      {a, _} = :binary.match(ci, "ci_fix_proof.py twin-check --sha")
      {b, _} = :binary.match(ci, ~s(if newer ci-main-red; then\n                git tag -f))
      assert a < b
    end

    test "T4 marker set, a green twin appears later: cleared, the line names both run ids", %{
      tmp_dir: t
    } do
      twins = Enum.map(@jobs, &pjob(101, &1, "success"))
      {out, 0} = twin(t, @jobs, twins, ["--clear"])
      assert out =~ "cleared: sha #{@sha} red in run 200"
      assert out =~ "green in push run 101"
      ci = File.read!(@ci_yml)
      assert ci =~ "twin-check --clear"
    end

    test "T5 unreadable input fails closed", %{tmp_dir: t} do
      {out, 1} =
        py(["twin-check", "--sha", @sha, "--run-id", "1", "--failed-file", "/nonexistent/x"])

      assert out =~ "red"
      _ = t
    end
  end
end
