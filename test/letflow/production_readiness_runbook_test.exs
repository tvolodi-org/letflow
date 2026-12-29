defmodule Letflow.ProductionReadinessRunbookTest do
  @moduledoc """
  REQ-785 (GH #4057): `docs/runbooks/production-readiness.md` keeps its Settings table in step with
  `config/runtime.exs`. The set N of setting names is derived at run time (every
  `LETFLOW_*`/`OIDC_*` token plus every first argument of `System.get_env("NAME"...)`); no count is
  pinned. The check is shown to bite on an in-memory copy with a row removed and one with an extra row.
  No database.
  """

  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)
  @runbook Path.join(@root, "docs/runbooks/production-readiness.md")
  @runtime Path.join(@root, "config/runtime.exs")

  defp names_in_runtime do
    src = File.read!(@runtime)

    prefixed = Regex.scan(~r/\b(?:LETFLOW|OIDC)_[A-Z0-9_]+\b/, src) |> Enum.map(&hd/1)

    getenv =
      Regex.scan(~r/System\.get_env\(\s*"([^"]+)"/, src)
      |> Enum.map(fn [_, name] -> name end)
      |> Enum.filter(&Regex.match?(~r/^[A-Z][A-Z0-9_]*$/, &1))

    MapSet.new(prefixed ++ getenv)
  end

  defp settings_section(markdown) do
    [_, rest] = String.split(markdown, "\n## Settings\n", parts: 2)
    hd(String.split(rest, "\n## ", parts: 2))
  end

  defp table_names(markdown) do
    markdown
    |> settings_section()
    |> String.split("\n")
    |> Enum.flat_map(fn line ->
      case Regex.run(~r/^\|\s*`([^`]+)`\s*\|/, line) do
        [_, name] -> [name]
        _ -> []
      end
    end)
  end

  defp check(markdown, names) do
    rows = MapSet.new(table_names(markdown))
    missing = names |> MapSet.difference(rows) |> Enum.sort()
    extra = rows |> MapSet.difference(names) |> Enum.sort()

    if missing == [] and extra == [], do: :ok, else: {:error, %{missing: missing, extra: extra}}
  end

  setup_all do
    {:ok, markdown: File.read!(@runbook)}
  end

  test "T1 every setting of runtime.exs has a row and no row names another setting", %{
    markdown: md
  } do
    assert MapSet.size(names_in_runtime()) > 0
    assert check(md, names_in_runtime()) == :ok
  end

  test "T2 a copy with one row removed fails and names it", %{markdown: md} do
    victim = "LETFLOW_SECRETS_MASTER_KEY"

    copy =
      md
      |> String.split("\n")
      |> Enum.reject(&String.starts_with?(&1, "| `#{victim}` |"))
      |> Enum.join("\n")

    assert {:error, %{missing: missing}} = check(copy, names_in_runtime())
    assert victim in missing
  end

  test "T3 a copy with an extra row fails and names it", %{markdown: md} do
    extra_row = "| `LETFLOW_NOT_A_SETTING` | no | nothing | none |\n"
    # inside the Settings table, directly above its last row
    copy = String.replace(md, "| `RESERVED_HEADROOM` |", extra_row <> "| `RESERVED_HEADROOM` |")
    refute copy == md

    assert {:error, %{extra: extra}} = check(copy, names_in_runtime())
    assert "LETFLOW_NOT_A_SETTING" in extra
  end
end
