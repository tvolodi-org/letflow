defmodule Letflow.CiRequiredJobsTest do
  @moduledoc """
  T-4749: a job of ci.yml marked REQUIRED is a leg of the aggregator `backend`
  (scripts/ci_required_jobs_check.py).
  """

  use ExUnit.Case, async: true
  @moduletag :unit
  @moduletag :tmp_dir

  @root Path.expand("../..", __DIR__)
  @script Path.join(@root, "scripts/ci_required_jobs_check.py")
  @ci_yml Path.join(@root, ".github/workflows/ci.yml")

  defp run(path),
    do: System.cmd("python3", ["-I", @script, "--workflow", path], stderr_to_stdout: true)

  test "the real workflow: every REQUIRED job is covered by the aggregator" do
    assert {out, 0} = run(@ci_yml)
    assert out =~ "covered by the aggregator"
  end

  test "product_citations is a leg of the aggregator and its result is read" do
    yml = File.read!(@ci_yml)
    assert yml =~ ~r/needs: \[[^\]]*product_citations[^\]]*\]\n\s+if: \$\{\{ always\(\) \}\}/
    assert yml =~ "needs.product_citations.result"
  end

  test "a copy without the job in needs fails and names the job", %{tmp_dir: tmp} do
    copy = Path.join(tmp, "ci.yml")

    File.write!(
      copy,
      String.replace(File.read!(@ci_yml), "uat_tooling, product_citations,", "uat_tooling,")
    )

    assert {out, 1} = run(copy)
    assert out =~ "product_citations: marked REQUIRED but not in `needs`"
  end

  test "a copy where the aggregator never reads the result fails", %{tmp_dir: tmp} do
    copy = Path.join(tmp, "ci.yml")

    File.write!(
      copy,
      String.replace(File.read!(@ci_yml), "needs.product_citations.result", "needs.x.result")
    )

    assert {out, 1} = run(copy)
    assert out =~ "result is not read"
  end
end
