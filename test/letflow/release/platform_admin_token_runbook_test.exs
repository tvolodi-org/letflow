defmodule Letflow.Release.PlatformAdminTokenRunbookTest do
  @moduledoc """
  GH 2579 (T14): the operator runbook `docs/runbooks/platform-admin-token-reissue.md` names both
  release wrappers, and every release function it names exists. Spec: `test/specs/GH-2579.md`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @path "docs/runbooks/platform-admin-token-reissue.md"

  test "T14: the runbook names both wrappers and only release functions that exist" do
    functions =
      Regex.scan(~r/Letflow\.Release\.([a-z_0-9]+)/, File.read!(@path))
      |> Enum.map(&List.last/1)

    assert "platform_admin_token_inventory" in functions
    assert "reissue_platform_admin_token" in functions

    exported = for {name, _} <- Letflow.Release.__info__(:functions), do: Atom.to_string(name)
    assert Enum.reject(functions, &(&1 in exported)) == []
  end
end
