defmodule Letflow.Scripts.UatToolingTest do
  @moduledoc """
  T-2606 (G18): the UAT runner (`scripts/uat/runner.py`) and the static check of the process files
  (`scripts/uat/check_processes.py`) are Python tooling with their own stdlib unit tests in
  `scripts/uat/tests`. No mix test maps to them, so the product CI would never run them: this test runs
  the whole suite, so a change of the runner is checked by the backend gate.

  The suite is pure: fake HTTP servers on 127.0.0.1, a fake mail trap, no database, no network, no model.
  It takes about a minute: T-3316 added a scripted server that answers after 35 s, because a step timeout
  has to be read on a real socket.
  """
  use ExUnit.Case, async: true
  @moduletag :unit

  # The suite above waits for a REAL late answer (the scripted server of the step timeout answers after
  # 35 s): about 60 s on an idle host, and over the runner's 120 s per-file stall limit on a loaded CI
  # runner (T-3319, run 46198142800 -- the same shape as the rehearsal3 scenario proof test). The tags say
  # so; the stall watchdog (scripts/test_parallel.sh, TEST_PARALLEL_FILE_TIMEOUT_S) reads the
  # file_stall_limit_s of the running test and allows this file that much. The test still measures the
  # same thing: the suite exits 0 and prints "OK".
  @moduletag timeout: 600_000
  @moduletag file_stall_limit_s: 360

  @root Path.expand("../..", __DIR__)
  @tests Path.join([@root, "scripts", "uat", "tests"])

  test "the unit tests of the UAT tooling pass" do
    {out, code} =
      System.cmd("python3", ["-I", "-B", "-m", "unittest", "discover", "-s", @tests],
        cd: @root,
        stderr_to_stdout: true
      )

    assert code == 0, out
    assert out =~ "OK", out
  end

  test "the suite of the UAT tooling is there (a rule that cannot fail is caught here)" do
    assert File.dir?(@tests)
    assert File.exists?(Path.join(@tests, "test_platform_residue.py"))
    assert File.exists?(Path.join(@tests, "test_wait_mail.py"))
  end
end
