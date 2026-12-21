defmodule Letflow.CiMarkMainRedTest do
  @moduledoc """
  T-4917: scripts/ci_mark_main_red.sh sets (never clears) the `ci-main-red` tag. Local git
  repositories only: a bare repo stands in for `origin`, no GitHub.
  """

  use ExUnit.Case, async: true
  @moduletag :unit
  @moduletag :tmp_dir

  @root Path.expand("../..", __DIR__)
  @script Path.join(@root, "scripts/ci_mark_main_red.sh")
  @ci_yml Path.join(@root, ".github/workflows/ci.yml")

  defp git(dir, args), do: System.cmd("git", args, cd: dir, stderr_to_stdout: true)

  defp git!(dir, args) do
    {out, 0} = git(dir, args)
    String.trim(out)
  end

  # origin (bare) + a clone with three commits c1 < c2 < c3 on main
  defp setup_repo(tmp) do
    origin = Path.join(tmp, "origin.git")
    work = Path.join(tmp, "work")
    File.mkdir_p!(work)
    git!(tmp, ["init", "-q", "--bare", origin])
    git!(work, ["init", "-q", "-b", "main"])
    git!(work, ["config", "user.email", "t@example.invalid"])
    git!(work, ["config", "user.name", "t"])
    git!(work, ["remote", "add", "origin", origin])

    shas =
      for n <- 1..3 do
        git!(work, ["commit", "-q", "--allow-empty", "-m", "c#{n}"])
        git!(work, ["rev-parse", "HEAD"])
      end

    git!(work, ["push", "-q", "origin", "main"])
    {work, origin, shas}
  end

  defp run(work, sha) do
    env = [{"GITHUB_STEP_SUMMARY", Path.join(work, ".git/summary.txt")}]
    System.cmd("bash", [@script, sha], cd: work, env: env, stderr_to_stdout: true)
  end

  defp remote_tag(origin) do
    case git(origin, ["rev-parse", "-q", "--verify", "refs/tags/ci-main-red"]) do
      {out, 0} -> String.trim(out)
      _ -> nil
    end
  end

  test "a red sha writes the tag once; a second call is a no-op", %{tmp_dir: tmp} do
    {work, origin, [_, c2, _]} = setup_repo(tmp)
    assert {out, 0} = run(work, c2)
    assert out =~ "ci-main-red -> #{c2}"
    assert remote_tag(origin) == c2
    assert {out2, 0} = run(work, c2)
    assert out2 =~ "already on #{c2}"
    assert remote_tag(origin) == c2
  end

  test "a newer red sha moves the tag forward", %{tmp_dir: tmp} do
    {work, origin, [c1, _, c3]} = setup_repo(tmp)
    assert {_, 0} = run(work, c1)
    assert {_, 0} = run(work, c3)
    assert remote_tag(origin) == c3
  end

  test "an older sha never overwrites a newer tag", %{tmp_dir: tmp} do
    {work, origin, [c1, _, c3]} = setup_repo(tmp)
    assert {_, 0} = run(work, c3)
    assert {out, 0} = run(work, c1)
    assert out =~ "not an ancestor"
    assert remote_tag(origin) == c3
  end

  test "a clone without the tag locally still sees the remote tag", %{tmp_dir: tmp} do
    {work, origin, [c1, _, c3]} = setup_repo(tmp)
    assert {_, 0} = run(work, c3)
    git!(work, ["tag", "-d", "ci-main-red"])
    assert {_, 0} = run(work, c1)
    assert remote_tag(origin) == c3
  end

  test "the workflow: backend, frontend and mobile call the script on main non-PR runs" do
    yml = File.read!(@ci_yml)
    {:ok, wf} = YamlElixir.read_from_string(yml)

    for job <- ~w(backend frontend mobile) do
      j = wf["jobs"][job]
      assert j["permissions"]["contents"] == "write"
      step = Enum.find(j["steps"], &(&1["name"] =~ "Mark main red early"))
      assert step["run"] =~ "ci_mark_main_red.sh"
      assert step["if"] =~ "failure()"
      assert step["if"] =~ "refs/heads/main"
      assert step["if"] =~ "!= 'pull_request'"
      assert step["if"] =~ "!= 'merge_group'"
    end

    # full_run_marker uses the same script and still holds the only clear rule
    marker = wf["jobs"]["full_run_marker"]
    text = Enum.map_join(marker["steps"], "\n", &(&1["run"] || ""))
    assert text =~ "ci_mark_main_red.sh"
    assert text =~ "git push origin :refs/tags/ci-main-red"
  end
end
