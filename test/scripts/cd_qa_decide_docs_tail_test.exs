defmodule Letflow.Scripts.CdQaDecideDocsTailTest do
  @moduledoc """
  T-4284: the docs-tail rule of `scripts/cd_qa_decide.sh` (QA CD only), run with bash against a
  throwaway git repository. QA sits at base commit Q; the tip's own push run is not green.
  """

  use ExUnit.Case, async: true
  @moduletag :unit
  @moduletag :tmp_dir

  # built by concatenation: a literal docs path would make the docs-test selector pick this file
  @d "do" <> "cs"
  @lib "li" <> "b"
  @req "requirements" <> ".yaml"
  @script Path.expand("../../scripts/cd_qa_decide.sh", __DIR__)
  @git_env [
    {"GIT_AUTHOR_NAME", "t"},
    {"GIT_AUTHOR_EMAIL", "t@example.invalid"},
    {"GIT_COMMITTER_NAME", "t"},
    {"GIT_COMMITTER_EMAIL", "t@example.invalid"},
    {"GIT_CONFIG_NOSYSTEM", "1"}
  ]

  defp d(rest), do: Path.join(@d, rest)

  defp git!(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir, env: @git_env, stderr_to_stdout: true)
    String.trim(out)
  end

  defp commit!(repo, files, msg \\ "c") do
    for {path, content} <- files do
      full = Path.join(repo, path)
      File.mkdir_p!(Path.dirname(full))
      File.rm(full)

      if match?({:link, _}, content),
        do: File.ln_s!(elem(content, 1), full),
        else: File.write!(full, content)
    end

    git!(repo, ["add", "-A"])
    git!(repo, ["commit", "--quiet", "--allow-empty", "-m", msg])
    git!(repo, ["rev-parse", "HEAD"])
  end

  setup %{tmp_dir: dir} do
    repo = Path.join(dir, "repo")
    File.mkdir_p!(repo)
    git!(repo, ["init", "--quiet", "--initial-branch=main"])
    git!(repo, ["config", "commit.gpgsign", "false"])
    q = commit!(repo, %{(@lib <> "/a.ex") => "1", d("a.md") => "1", d(@req) => "1"})
    {:ok, repo: repo, q: q}
  end

  defp run(repo, q, tip, sha_runs, tip_run \\ "in_progress", extra \\ []) do
    base = [
      # Outside the nightly window (T-5535): the rule must not depend on the wall clock.
      {"CD_NOW", "1200"},
      {"RUN_SHA", String.duplicate("a", 40)},
      {"TIP", tip},
      {"TIP_GIT", tip},
      {"TIP_RUN", tip_run},
      {"SHA_RUNS", sha_runs},
      {"QA_HEALTH", ~s|{"sha":"#{q}"}|}
    ]

    env = Enum.to_list(Map.merge(Map.new(base), Map.new(extra)))

    {out, status} = System.cmd("bash", [@script], cd: repo, env: env)
    assert status == 0, out
    out
  end

  defp green(sha), do: "#{sha} success"

  defp assert_deploys(out, c),
    do:
      assert(
        out == "deploy=true\nreason=cd-qa: tip carries only docs commits after #{c}, C is green\n"
      )

  defp assert_old_rule(out, tip),
    do: assert(out =~ "deploy=false\nreason=cd-qa: not tip" and out =~ "tip #{tip}")

  test "docs-only commits after a green code commit deploy", %{repo: r, q: q} do
    c = commit!(r, %{"lib/b.ex" => "2"})
    commit!(r, %{d("x.md") => "x"})
    tip = commit!(r, %{~s(README.md) => "r", ~s(CHANGELOG.md) => "c", d("runbooks/y.md") => "y"})
    assert_deploys(run(r, q, tip, green(c)), c)
  end

  test "a docs-only commit after a RED or still-running code commit does not deploy", %{
    repo: r,
    q: q
  } do
    c = commit!(r, %{"lib/b.ex" => "2"})
    tip = commit!(r, %{d("x.md") => "x"})

    for word <- ["failure", "in_progress", "cancelled", "none"] do
      assert_old_rule(run(r, q, tip, "#{c} #{word}"), tip)
    end

    # no run known for C at all
    assert_old_rule(run(r, q, tip, ""), tip)
    # a green run of ANOTHER commit does not count
    assert_old_rule(run(r, q, tip, green(tip)), tip)
  end

  test "a commit touching docs/ AND lib/ is code", %{repo: r, q: q} do
    c = commit!(r, %{d("x.md") => "x", (@lib <> "/z.ex") => "z"})
    tip = commit!(r, %{d("y.md") => "y"})
    assert_deploys(run(r, q, tip, green(c)), c)
    # and it needs ITS run green: a green run of the older code commit is not enough
    assert_old_rule(run(r, q, tip, "#{c} failure"), tip)
  end

  test "the requirements registry under the docs tree is code", %{repo: r, q: q} do
    c = commit!(r, %{d(@req) => "2"})
    tip = commit!(r, %{d("x.md") => "x"})
    assert_old_rule(run(r, q, tip, "#{c} failure"), tip)
    assert_deploys(run(r, q, tip, green(c)), c)
  end

  test "a symlink under docs/ is code", %{repo: r, q: q} do
    tip = commit!(r, %{d("x.md") => {:link, "../" <> @lib <> "/a.ex"}})
    assert_old_rule(run(r, q, tip, ""), tip)
  end

  test "*.md outside the list is code (priv, lib, web/src, deploy, .github)", %{repo: r, q: q} do
    # a ~w list, not quoted literals: the path-filter scan reads quoted path literals
    for path <-
          ~w(priv/modules/m/README.md lib/n.md web/src/n.md deploy/n.md .github/n.md scripts/n.md
             test/n.md web/tests/n.md docsx/n.md README.md.bak) do
      tip = commit!(r, %{path => "x"})
      assert_old_rule(run(r, q, tip, ""), tip)
    end
  end

  test "README.md alone is docs; a nested README.md is not", %{repo: r, q: q} do
    c = commit!(r, %{"lib/b.ex" => "2"})
    tip = commit!(r, %{~s(README.md) => "r"})
    assert_deploys(run(r, q, tip, green(c)), c)
    tip2 = commit!(r, %{Path.join("web", ~s(README.md)) => "r"})
    assert_old_rule(run(r, q, tip2, green(c)), tip2)
  end

  test "a rename and a mode change touching a listed path are code", %{repo: r, q: q} do
    c = commit!(r, %{"lib/b.ex" => "2"})
    git!(r, ["mv", d("a.md"), d("renamed.md")])
    tip = commit!(r, %{})
    assert_old_rule(run(r, q, tip, green(c)), tip)

    git!(r, ["update-index", "--chmod=+x", d("renamed.md")])
    git!(r, ["commit", "--quiet", "-m", "mode"])
    tip2 = git!(r, ["rev-parse", "HEAD"])
    assert_old_rule(run(r, q, tip2, green(c)), tip2)
  end

  test "more than 50 commits is the old rule", %{repo: r, q: q} do
    c = commit!(r, %{"lib/b.ex" => "2"})
    for i <- 1..50, do: commit!(r, %{d("n#{i}.md") => "x"})
    tip = git!(r, ["rev-parse", "HEAD"])
    assert_old_rule(run(r, q, tip, green(c)), tip)
  end

  test "a merge commit in the range is the old rule", %{repo: r, q: q} do
    git!(r, ["checkout", "--quiet", "-b", "side"])
    commit!(r, %{d("side.md") => "s"})
    git!(r, ["checkout", "--quiet", "main"])
    c = commit!(r, %{"lib/b.ex" => "2"})
    git!(r, ["merge", "--quiet", "--no-ff", "-m", "m", "side"])
    tip = git!(r, ["rev-parse", "HEAD"])
    assert_old_rule(run(r, q, tip, green(c)), tip)
  end

  test "a shallow clone is the old rule", %{repo: r, q: q, tmp_dir: dir} do
    c = commit!(r, %{"lib/b.ex" => "2"})
    tip = commit!(r, %{d("x.md") => "x"})
    shallow = Path.join(dir, "shallow")
    git!(dir, ["clone", "--quiet", "--depth=3", "file://" <> r, shallow])
    out = run(shallow, q, tip, green(c))
    assert_old_rule(out, tip)
  end

  test "no code commit in the range is the old rule", %{repo: r, q: q} do
    tip = commit!(r, %{d("x.md") => "x"})
    assert_old_rule(run(r, q, tip, ""), tip)
  end

  test "an unknown QA sha stays the old rule for a non-green tip", %{repo: r, q: _q} do
    c = commit!(r, %{"lib/b.ex" => "2"})
    tip = commit!(r, %{d("x.md") => "x"})
    assert_old_rule(run(r, String.duplicate("f", 40), tip, green(c)), tip)
  end

  test "a red tip run (failure) is never helped by the rule", %{repo: r, q: q} do
    c = commit!(r, %{"lib/b.ex" => "2"})
    tip = commit!(r, %{d("x.md") => "x"})
    assert_old_rule(run(r, q, tip, green(c), "failure"), tip)
  end

  test "manual and scheduled runs use the rule too; the nightly hold wins for a CI run", %{
    repo: r,
    q: q
  } do
    c = commit!(r, %{"lib/b.ex" => "2"})
    tip = commit!(r, %{d("x.md") => "x"})

    for event <- ["schedule", "workflow_dispatch"] do
      extra = [{"CD_EVENT", event}, {"CD_NOW", "2300"}, {"RUN_SHA", ""}]
      assert_deploys(run(r, q, tip, green(c), "in_progress", extra), c)
    end

    held = run(r, q, tip, green(c), "in_progress", [{"CD_NOW", "2300"}])
    assert held =~ "deploy=false\nreason=cd-qa: held: nightly window"
  end
end
