defmodule Letflow.CiFixProofTest do
  @moduledoc """
  T-4731: the Extended proof of a `fix(` PR while main is red (scripts/ci_fix_proof.py).

    * D: dispatch rules (fork, foreign branch, tag absent, non-fix title: no dispatch);
    * M: marker rules in real temp git repositories (proof head ancestor of main, not an ancestor,
      red sha not an ancestor of the proof head, unmerged proof, squash merge);
    * R: a fix let into the queue while its proof ran, whose proof then turned RED, sets the tag
      again on the fix's merge commit (`reopen:<sha>`);
    * G: the merge-queue guard accepts success/pending only;
    * T: a red extended run is a flake only when a push run ran and passed the very tests (T-5377);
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
      {b, _} = :binary.match(ci, ~s(bash scripts/ci_mark_main_red.sh "$sha"))
      assert a < b
      # the lookup needs the actions scope and no ambient RUNNER_TEMP under `set -u`
      assert ci =~ ~S|tmp="${RUNNER_TEMP:-$(mktemp -d)}"|
      assert ci =~ "full-run-flake-log"
    end
  end

  describe "green push twin rule (T-4818, T-5377)" do
    @sha String.duplicate("a", 40)
    @cal "test/letflow/modules/hr/calendar_print_test.exs"
    @cat "test/letflow/modules/catalog_items/router_test.exs"
    @other "test/letflow/security_probe/g04_dlq_surface_test.exs"
    @gate "Backend gate (mix letflow.check)"

    # the shapes of a real job log: every line carries the runner's timestamp
    defp stamp(lines), do: Enum.map_join(lines, "", &"2026-12-28T01:02:50.9760064Z #{&1}\n")

    defp red_log(tests, opts \\ []) do
      reported = Keyword.get(opts, :reported, "4/4")
      failures = Keyword.get(opts, :failures, length(tests))

      headings =
        tests
        |> Enum.with_index(1)
        |> Enum.flat_map(fn {path, i} ->
          [
            "  #{i}) test case #{i} (Letflow.T#{i}Test)",
            "##[error]     #{path}:153",
            "     Assertion failed"
          ]
        end)

      partitions =
        Keyword.get(opts, :partitions, [
          "partition 1: 3 tests, 0 properties, 0 failures, exit 0",
          "partition 2: 2 tests, 0 properties, 0 failures, exit 0",
          "partition 3: 2 tests, 1 property, 0 failures, exit 0",
          "partition 4: 2 tests, 0 properties, #{failures} failures, exit 2"
        ])

      stamp(
        partitions ++
          [
            "combined: 9 tests, 0 properties, #{failures} failures (8/9 passed) -- #{reported} partitions reported (slice 1..4 of 32)"
          ] ++ headings
      )
    end

    # a readable failure in partition 4 next to a partition 2 that failed for its own reason
    defp other_failure(partition_2, runner_line) do
      runner_line_stamped = stamp([runner_line])

      runner_line_stamped <>
        red_log([@cal],
          partitions: [
            "partition 1: 3 tests, 0 properties, 0 failures, exit 0",
            partition_2,
            "partition 3: 2 tests, 0 properties, 0 failures, exit 0",
            "partition 4: 2 tests, 0 properties, 1 failures, exit 2"
          ]
        )
    end

    # a green push shard log: the files ExUnit ran are in the slowest-modules block
    defp green_log(files) do
      stamp(
        Enum.flat_map(files, fn f ->
          [
            "test_parallel: partition 1 slowest: Letflow.SomeTest (5.0ms)",
            "test_parallel: partition 1 slowest:  [#{f}]"
          ]
        end)
      )
    end

    defp gate_log(leg \\ "backend_shard"),
      do: stamp(["##[error]#{leg} result is 'failure', expected 'success'"])

    defp rjob(id, name, conclusion \\ "failure"),
      do: %{id: id, name: name, conclusion: conclusion}

    defp pjob(id, run, name, conclusion \\ "success", event \\ "push"),
      do: %{id: id, run_id: run, event: event, name: name, conclusion: conclusion}

    defp twin(tmp, jobs, twins, logs, extra \\ []) do
      dir = Path.join(tmp, "logs")
      File.rm_rf!(dir)
      File.mkdir_p!(dir)
      Enum.each(logs, fn {id, text} -> File.write!(Path.join(dir, "#{id}.log"), text) end)
      f = Path.join(tmp, "failed.json")
      j = Path.join(tmp, "twins.json")
      File.write!(f, Jason.encode!(jobs))
      File.write!(j, Jason.encode!(twins))

      py(
        [
          "twin-check",
          "--sha",
          @sha,
          "--run-id",
          "200",
          "--jobs-file",
          f,
          "--twins-file",
          j,
          "--logs-dir",
          dir
        ] ++ extra
      )
    end

    # the live shape of 28 Dec: two shards and the aggregate gate red, the push run green
    defp live do
      jobs = [
        rjob(1, "Backend shard 1/8"),
        rjob(2, "Backend shard 7/8"),
        rjob(3, @gate),
        rjob(4, "Frontend gate (npm run check)", "success"),
        %{id: 5, name: "Selective CI markers (main)", conclusion: nil}
      ]

      twins = [pjob(11, 100, "Backend shard 1/8"), pjob(12, 100, "Backend shard 7/8")]
      logs = %{1 => red_log([@cal]), 2 => red_log([@cat]), 3 => gate_log()}
      {jobs, twins, logs}
    end

    test "T1 the push run ran and passed every failed test: no marker", %{tmp_dir: t} do
      {jobs, twins, logs} = live()
      # the file may have run in another shard of the push run than the red one
      logs = Map.merge(logs, %{11 => green_log([@other]), 12 => green_log([@cal, @cat])})
      {out, 0} = twin(t, jobs, twins, logs)
      assert out =~ "twin: sha #{@sha} red in run 200"
      assert out =~ "push run 100"
    end

    test "T2 green same-named jobs that did NOT select the red test: marker (the live case)", %{
      tmp_dir: t
    } do
      {jobs, twins, logs} = live()
      not_selected = Map.merge(logs, %{11 => green_log([@other]), 12 => green_log([@other])})
      assert {"red\n", 1} = twin(t, jobs, twins, not_selected)

      # one of the two ran, the other did not
      half = Map.merge(logs, %{11 => green_log([@cal]), 12 => green_log([@other])})
      assert {"red\n", 1} = twin(t, jobs, twins, half)

      # a manifest or plan line that names the file is no proof that it ran
      named = stamp(["test_parallel: unlisted file #{@cal} -> partition 4"])
      logs = Map.merge(logs, %{11 => named, 12 => green_log([@cat])})
      assert {"red\n", 1} = twin(t, jobs, twins, logs)
    end

    test "T3 only a successful PUSH job proves anything", %{tmp_dir: t} do
      {jobs, _, logs} = live()
      logs = Map.merge(logs, %{11 => green_log([@cal, @cat])})

      for twins <- [
            [pjob(11, 100, "Backend shard 1/8", "failure")],
            [pjob(11, 100, "Backend shard 1/8", "success", "workflow_dispatch")],
            []
          ] do
        assert {"red\n", 1} = twin(t, jobs, twins, logs)
      end
    end

    test "T4 unreadable failed tests or ran tests fail closed", %{tmp_dir: t} do
      {jobs, twins, logs} = live()
      ok = Map.merge(logs, %{11 => green_log([@cal]), 12 => green_log([@cat])})
      assert {_, 0} = twin(t, jobs, twins, ok)

      broken = [
        # the red job's log could not be fetched, or names no failed test
        Map.delete(ok, 1),
        Map.put(ok, 1, stamp(["** (CompileError) boom"])),
        # a partition did not report; a failure without a heading; a setup_all failure
        Map.put(ok, 1, red_log([@cal], reported: "3/4")),
        Map.put(ok, 1, red_log([@cal], failures: 2)),
        Map.put(
          ok,
          1,
          red_log([@cal]) <>
            stamp(["  2) Letflow.XTest: failure on setup_all callback, all tests invalidated"])
        ),
        # a partition failed for a reason its parsed failures do not explain
        Map.put(
          ok,
          1,
          other_failure(
            "partition 2: 382 tests, 0 properties, 0 failures, exit 1",
            "test_parallel: ERROR partition 2 was killed by this script's watchdog after 900s: x"
          )
        ),
        Map.put(
          ok,
          1,
          other_failure(
            "partition 2: 2 tests, 0 properties, 0 failures, exit 2",
            "test_parallel: WARNING partition 2 exit 2 but 0 parsed failures (see design section 2.2/OQ-5)"
          )
        ),
        Map.put(
          ok,
          1,
          other_failure(
            "partition 2: 2 tests, 0 properties, 1 failures, exit 1",
            "test_parallel: WARNING partition 2 exit code / parsed count mismatch (exit=1, failures=1)"
          )
        ),
        # the per-partition lines are missing, so no partition outcome can be checked
        Map.put(ok, 1, red_log([@cal], partitions: [])),
        # the twin's log could not be fetched or lists no ran file
        Map.drop(ok, [11, 12]),
        Map.merge(ok, %{11 => stamp(["ok"]), 12 => stamp(["ok"])}),
        # the gate failed for another leg, or its log is unreadable
        Map.put(ok, 3, gate_log("uat_tooling")),
        Map.delete(ok, 3)
      ]

      for logs <- broken, do: assert({"red\n", 1} = twin(t, jobs, twins, logs))

      # a failed job with no tests to read, a cancelled job, or the gate alone
      for extra <- [rjob(6, "Frontend gate (npm run check)"), rjob(6, "x", "cancelled")] do
        assert {"red\n", 1} =
                 twin(t, jobs ++ [extra], twins, Map.put(ok, 6, stamp(["npm ERR!"])))
      end

      assert {"red\n", 1} = twin(t, [rjob(3, @gate)], twins, ok)

      {out, 1} =
        py(["twin-check", "--sha", @sha, "--run-id", "1", "--jobs-file", "/nonexistent/x"])

      assert out =~ "red"
    end

    test "T5 marker set, a push twin that ran the test appears later: cleared", %{tmp_dir: t} do
      {jobs, twins, logs} = live()
      logs = Map.merge(logs, %{11 => green_log([@cal]), 12 => green_log([@cat])})
      {out, 0} = twin(t, jobs, twins, logs, ["--clear"])
      assert out =~ "cleared: sha #{@sha} red in run 200"
      assert out =~ "green in push run 100"
    end

    test "T6 ci.yml feeds both paths with the job logs, before the tag is set" do
      ci = File.read!(@ci_yml)
      {a, _} = :binary.match(ci, "ci_fix_proof.py twin-check --sha")
      {b, _} = :binary.match(ci, ~s(bash scripts/ci_mark_main_red.sh "$sha"))
      assert a < b
      assert ci =~ "twin-check --clear"
      assert length(String.split(ci, ~s(--logs-dir "$tmp/logs"))) == 3
      assert ci =~ "actions/jobs/$1/logs"
      # the list of ran files must not be cut below the size of a partition
      assert ci =~ "--slowest-modules 1000"
    end
  end
end
