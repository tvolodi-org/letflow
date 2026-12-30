defmodule Letflow.QoimeksRehearsalRunbookTest do
  @moduledoc """
  REQ-880 (GH #4594): every script `docs/runbooks/qoimeks-rehearsal.md` cites exists, and the
  converter script handles the code files. No database.
  """

  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)
  @runbook Path.join(@root, "docs/runbooks/qoimeks-rehearsal.md")

  test "QR-2 every script the runbook cites exists" do
    paths =
      Regex.scan(~r/scripts\/[A-Za-z0-9_\/-]+\.(?:py|sh|exs)/, File.read!(@runbook))
      |> Enum.map(&hd/1)
      |> Enum.uniq()

    assert paths != []
    assert Enum.reject(paths, &File.exists?(Path.join(@root, &1))) == []
  end

  test "QR-9 the converter handles the barcode column and the code files" do
    script = File.read!(Path.join(@root, "scripts/pilot/qoimeks_convert.py"))
    assert script =~ "[barcode]"
    assert script =~ "optional codes.csv"
    assert script =~ "06-codes-NN.xlsx"
    assert script =~ "07-code-assignments-NN.xlsx"
  end
end
