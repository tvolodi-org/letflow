defmodule Letflow.QaModulesUninstallFlagTest do
  @moduledoc """
  T-4492: the QA web bundle is built with the module lifecycle flag on.

  The module lifecycle screen (uninstall, reactivate -- and the install half of the same
  screen) is gated by ONE build-time Vite variable, `VITE_MODULES_UNINSTALL_ENABLED`,
  read by `isModulesUninstallEnabled/0` (`web/src/config/modulesUninstallFlag.ts`,
  REQ-630 / decision 0066 D8 slice 5). With the flag off the nav item is not rendered
  and the route answers NotFoundPage, so on QA the screen was unreachable: the owner
  signed in to sss-co and saw only Company administration (the group's English label, renamed
  in T-4512).

  The QA deploy script builds the bundle in a throwaway node:22 container (the QA host
  has no Node), so the flag reaches the bundle as an `-e` argument of that one `docker
  run`. This file pins:

    * T1 the QA script passes the flag to the frontend build container, next to the
      other two `-e` lines;
    * T2 the flag reaches nothing else: it is a build argument of the web bundle only,
      never of the backend image and never of the app container;
    * T3 no other deploy script, compose file, CI workflow, Dockerfile or committed env
      file enables it -- the QA script is the only file of the repository that may, and
      it is the only place that builds a deployable web bundle;
    * T4 the flag reaches the bundle as the exact string `true` (the helper turns on for
      that value and for nothing else);
    * T5 the script still parses.

  Static reads of the tracked files. No docker, no database.
  """

  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)
  @qa_script Path.join(@root, "deploy/redeploy-qa.sh")
  @var "VITE_MODULES_UNINSTALL_ENABLED"

  # A line that turns the flag on, in every form it can take in a committed file: an
  # env file (`NAME=true`), a compose entry (`- NAME=true`), a Dockerfile (`ENV NAME=true`
  # / `ARG NAME=true`), a shell export and a `docker run` argument (`-e NAME=true`).
  # The `docker run` form is the one the QA deploy script uses, so a detector that does
  # not cover it would pass over the very file that matters.
  @enables ~r/^\s*(?!#)(?:export\s+|ENV\s+|ARG\s+|-\s+|-\w+\s+)?#{@var}\s*[=:]\s*["']?true\b/im

  defp read(path), do: path |> File.read!() |> String.replace("\r\n", "\n")

  # Every line of the file that turns the flag on.
  defp enabling_lines(path) do
    path
    |> read()
    |> String.split("\n")
    |> Enum.filter(&(&1 =~ @enables))
  end

  # The committed deploy and CI files: every file under deploy/ and the CI workflow
  # files, except the env templates (those are env files, not build files).
  #
  # The scan stops at the workflow directory on purpose: the workflows are the CI
  # build inputs, and a workflow CAN switch a build variable on. The other tracked
  # files under .github/ (the issue template, the labels, the PR template) are
  # not build inputs -- nothing reads them while a bundle is built -- and the
  # backend gate does not treat them as inputs either, so a test that opened
  # them would read files the gate never reads.
  defp build_files do
    (Path.wildcard(Path.join(@root, "deploy/**/*"), match_dot: true) ++
       Path.wildcard(Path.join(@root, ".github/workflows/*"), match_dot: true))
    |> Enum.filter(&File.regular?/1)
    |> Enum.reject(&(Path.basename(&1) |> String.starts_with?(".env")))
  end

  # The committed env templates and the vite config: none of them may enable the flag.
  defp env_files do
    web_env =
      @root
      |> Path.join("web")
      |> Path.join(".env*")
      |> Path.wildcard()
      |> Enum.reject(&String.ends_with?(&1, ".local"))

    (web_env ++
       [
         Path.join(@root, ".env.example"),
         Path.join(@root, "deploy/.env.example"),
         Path.join(@root, "web/vite.config.ts")
       ])
    |> Enum.filter(&File.regular?/1)
  end

  describe "the QA deploy script" do
    test "T1 it passes the flag to the frontend build container, next to the other -e lines" do
      src = read(@qa_script)

      # the throwaway container that builds the bundle
      assert src =~ ~s|sh -c "npm ci && npm run build"|

      {flag_at, _} = :binary.match(src, "-e #{@var}=true")
      {front_at, _} = :binary.match(src, ~s|sh -c "npm ci && npm run build"|)

      assert flag_at < front_at, "the flag is not passed to the frontend build container"

      # next to the other two build arguments: the three -e lines stand together
      assert src =~
               ~r/-e VITE_OIDC_AUTHORITY=[^\n]*\n\s*-e VITE_OIDC_CLIENT_ID=[^\n]*\n\s*-e #{@var}=true/
    end

    test "T2 the flag is a build argument of the web bundle and of nothing else" do
      src = read(@qa_script)

      lines = enabling_lines(@qa_script)

      assert length(lines) == 1,
             "the script enables the flag #{length(lines)} times (expected once): #{inspect(lines)}"

      assert hd(lines) =~ ~s|-e #{@var}=true|

      # not a build argument of the backend image: the flag is a web build variable,
      # the server never reads it
      refute src =~ ~s|--build-arg #{@var}|

      {build_at, _} = :binary.match(src, "docker build -f deploy/Dockerfile")
      {flag_at, _} = :binary.match(src, "-e #{@var}=true")
      assert build_at < flag_at, "the flag is passed to the backend image build"

      # and the app container is not given it either
      refute read(Path.join(@root, "deploy/docker-compose.qa.yml")) =~ @var
    end

    test "T3 the QA script is the only committed file that enables the flag" do
      others =
        build_files()
        |> Enum.reject(&(&1 == @qa_script))
        |> Enum.filter(&(enabling_lines(&1) != []))

      assert others == [],
             "only deploy/redeploy-qa.sh may enable #{@var}, but these files do: #{inspect(others)}"

      # no committed env file and no vite config enables it
      for file <- env_files() do
        assert enabling_lines(file) == [],
               "#{Path.relative_to(file, @root)} enables #{@var}"
      end
    end

    test "T4 the flag reaches the bundle as the exact string true" do
      lines = enabling_lines(@qa_script)

      assert [line] = lines, "the script enables the flag: #{inspect(lines)}"

      # only the exact value "true" turns the screen on (isModulesUninstallEnabled/0):
      # "TRUE", "1" and "on" leave it off, so the build argument must carry "true"
      assert line =~ ~r/-e #{@var}=true(\s|$)/
    end

    test "T5 the script still parses" do
      assert {_out, 0} = System.cmd("bash", ["-n", @qa_script])
    end
  end
end
