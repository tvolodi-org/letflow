defmodule Letflow.GitignoreSymlinkTest do
  @moduledoc """
  T-5362: the ignore rules of the repository cover a dependency directory that is a
  SYMLINK, not only a directory.

  A pattern that ends in a slash matches a DIRECTORY only, and git does not follow a
  symlink when it decides whether a path is a directory: a link standing where a
  dependency directory belongs is therefore not ignored, and a checkpoint commit
  (`git add -A` over the worktree) picks it up as a tracked file of mode 120000. That
  is what happened on the branch of T-5357: the link `web/node_modules` was committed
  by the checkpoint commit and removed by the next one -- nothing reached main, but the
  link was in the tree in between.

  The rules of the repository therefore name the dependency directories WITHOUT a
  trailing slash, which matches the directory, everything under it and a link of the
  same name.

  The test proves both halves, and it proves them on the rules of THIS repository:

    * the scratch proof -- a throwaway git repository outside the repository, seeded
      with the `.gitignore` of this repository, holds a LINK at each dependency path;
      `git check-ignore -v` must name the rule that covers it. A rule with a trailing
      slash does not match the link, so the proof fails on the rules as they were.
    * the no-tracked-file half -- `git ls-files -ci --exclude-standard` in this
      repository is empty: no file that is tracked becomes ignored by the rules, so
      the change cannot hide a tracked file.

  Pure: no database, no network, no clock.
  """

  use ExUnit.Case, async: true
  @moduletag :unit
  @moduletag :tmp_dir

  @root Path.expand("../..", __DIR__)

  # The dependency directories of the repository. A lane may hold any of them as a
  # link (the team never junctioned or symlinked one on purpose -- see
  # `docs/agents/instructions/core-directives.md`, "Never junction or symlink a large
  # dependency directory" -- but a tool or a copy of a checkout can leave one behind).
  @dependency_paths ["web/node_modules", "node_modules", "deps", "_build"]

  # The rules under test: the file of THIS repository, read at run time.
  @rules ".gitignore"

  describe "the rules of the repository" do
    test "cover a dependency path that is a SYMLINK", %{tmp_dir: tmp} do
      for path <- @dependency_paths do
        repo = scratch_repo(tmp, path, :link)

        {out, code} = git(repo, ["check-ignore", "--no-index", "-v", path])

        assert code == 0,
               "the rules of the repository do not ignore a LINK at #{path}: " <>
                 "a checkpoint commit would pick the link up as a tracked file " <>
                 "(check-ignore exited #{code}): #{out}"

        assert out =~ @rules,
               "the link at #{path} is ignored, but not by a rule of #{@rules}: #{out}"
      end
    end

    test "still cover a dependency path that is a DIRECTORY", %{tmp_dir: tmp} do
      for path <- @dependency_paths do
        repo = scratch_repo(tmp, path, :directory)
        inside = Path.join([repo, path, "package.json"])
        File.write!(inside, "{}\n")

        {out, code} =
          git(repo, ["check-ignore", "--no-index", "-v", Path.join(path, "package.json")])

        assert code == 0,
               "the rules of the repository do not ignore the files of the directory " <>
                 "#{path} any more: #{out}"
      end
    end

    test "ignore no tracked file of the repository" do
      {out, code} = git(@root, ["ls-files", "-ci", "--exclude-standard"])

      assert code == 0, "git ls-files -ci exited #{code}: #{out}"

      assert out == "",
             "a tracked file of the repository is ignored by the rules of the repository: " <>
               "the file would disappear from the tree at the next commit: #{out}"
    end
  end

  # A throwaway git repository outside the repository, holding the rules of this
  # repository and, at `path`, either a LINK (to a directory that exists, so the path
  # is a link to a directory and not a link to nothing) or a real DIRECTORY.
  defp scratch_repo(tmp, path, kind) do
    repo = Path.join(tmp, "scratch-#{kind}-" <> Path.basename(path))
    File.mkdir_p!(repo)

    {out, 0} = System.cmd("git", ["init", "--quiet", repo], stderr_to_stdout: true)

    assert out == "", "git init said: #{out}"

    File.write!(Path.join(repo, @rules), File.read!(Path.join(@root, @rules)))

    at = Path.join(repo, path)
    File.mkdir_p!(Path.dirname(at))

    case kind do
      :link ->
        target = Path.join(repo, "target")
        File.mkdir_p!(target)
        File.write!(Path.join(target, "package.json"), "{}\n")
        File.ln_s!(target, at)

      :directory ->
        File.mkdir_p!(at)
    end

    repo
  end

  defp git(dir, args) do
    System.cmd("git", args, cd: dir, stderr_to_stdout: true)
  end
end
