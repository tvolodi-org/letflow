defmodule Letflow.Definitions.SolutionPackOverridesDocTest do
  @moduledoc """
  T-5664 (finding F-562-3 of `docs/status/after-merge-review-t5649.md`): the storage
  sentence of `Letflow.Definitions.SolutionPackOverrides` states the settled rule and no
  longer describes a conflict that no longer exists.

    * the moduledoc says the override row carries no `tenant_id` column and names decision
      0006 D2 (the tenant schema is the isolation boundary);
    * it no longer claims that 0006 D2 "wins over" 0069 D6 (0069 D6 was amended on
      2027-01-01 and says the same) and no longer points at the settled question as an open
      one.

  The fact itself is pinned by the DB test of the module
  (`test/letflow/definitions/solution_pack_overrides_test.exs`, S2-1a: the columns of the
  table `solution_pack_overrides`); this test holds the DOCUMENT to it. No database:
  `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @module Letflow.Definitions.SolutionPackOverrides

  defp moduledoc do
    {:docs_v1, _, :elixir, _, %{"en" => doc}, _, _} = Code.fetch_docs(@module)
    doc
  end

  test "the storage sentence states the settled rule of 0006 D2" do
    doc = moduledoc()

    assert doc =~ ~r/carries\s+no\s+`tenant_id`\s+column/
    assert doc =~ "0006 D2"
  end

  test "the storage sentence no longer states the conflict the amendment closed" do
    doc = moduledoc()

    refute doc =~ "wins over 0069 D6"
    refute doc =~ "open question 4"
  end
end
