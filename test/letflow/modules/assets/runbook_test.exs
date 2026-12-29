defmodule Letflow.Modules.Assets.RunbookTest do
  @moduledoc """
  REQ-749 / GH #3893 criterion 6: the "Assets module limits" section of
  `docs/runbooks/wms-foundation.md` is a contiguous numbered list whose cited paths exist (A8-RUN-1),
  and `docs/roles.md` names the module's atoms and the storekeeper overlay (A8-RUN-2). No network and
  no database.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @runbook Path.expand("../../../../docs/runbooks/wms-foundation.md", __DIR__)
  @roles Path.expand("../../../../docs/roles.md", __DIR__)
  @heading "## Assets module limits"

  defp section do
    @runbook
    |> File.read!()
    |> String.split("\n")
    |> Enum.drop_while(&(&1 != @heading))
    |> Enum.drop(1)
    |> Enum.take_while(&(not String.starts_with?(&1, "## ")))
    |> Enum.join("\n")
  end

  test "A8-RUN-1 the section is a numbered list 1..N and every cited path exists" do
    text = section()

    numbers =
      Regex.scan(~r/^(\d+)\. /m, text) |> Enum.map(&(&1 |> List.last() |> String.to_integer()))

    assert numbers != []
    assert numbers == Enum.to_list(1..length(numbers))

    for [path] <- Regex.scan(~r{`((?:lib|docs)/[A-Za-z0-9_./-]+\.[a-z]+)`}, text) do
      assert File.exists?(Path.expand("../../../../" <> path, __DIR__)), path
    end
  end

  test "A8-RUN-2 docs/roles.md names the assets atoms and the storekeeper overlay" do
    text = File.read!(@roles)

    assert text =~ "per-tenant STOREKEEPER overlay of exactly `AssetsRead` and `AssetsPost`"

    for atom <-
          ~w(AssetsCardWrite AssetsPost AssetsReverse AssetsRead AssetsReconcile AssetsCountOrder AssetsCountRecord AssetsApprove AssetsWithdraw),
        do: assert(text =~ "`#{atom}`")
  end
end
