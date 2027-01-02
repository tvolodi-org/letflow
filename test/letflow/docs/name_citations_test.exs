defmodule Letflow.Docs.NameCitationsTest do
  @moduledoc """
  T-4673: the current-state doc pages cite code by NAME (`path::NAME`), never by line (`path:LINE`).

  A `path:LINE` pointer goes stale as soon as a change adds a line above the code it names, and the
  stale pointer then stops the next change that touches the page. The pages below were converted to
  the name form the business-process map uses (`docs/bp/`). This test keeps them there:

    * a code citation with a line number, or a bare continuation span such as `:267`, is refused;
    * a `path::NAME` citation must hold: `path` is a file of the repository (written from the
      repository root) and `NAME` occurs in it as a whole token.

  The rules live in `violations/1` (a function of the page text), run on the REAL pages (nothing
  may be reported) and on SEEDED bad text (each rule must fire). Every page under `docs/guides/` is
  covered, so a new guide is covered from its first commit. No database: `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit
  @moduletag :companion

  @guides "docs/guides/"
  @pages [
    "docs/roles.md",
    "docs/runbooks/wms-foundation.md",
    "docs/agents/instructions/security-invariants.md",
    # The item audit of L-06 (T-5696): written in the name form from the start, so every
    # pointer of the report names a symbol the file defines.
    "docs/status/item-audit-L-06.md"
  ]

  @ext "(?:exs|ex|tsx|ts|dart|py|lua)"

  defp violations(text) do
    line_form =
      for [hit] <- Regex.scan(~r"(?<![\w./:-])[\w./-]+\.#{@ext}:\d+", text),
          do: "line citation: #{hit}"

    bare =
      for [hit] <- Regex.scan(~r/`:\d+(?:-\d+)?`/, text), do: "bare line citation: #{hit}"

    names =
      for [ref, path, name] <-
            Regex.scan(~r"(?<![\w./:-])([\w./-]+\.#{@ext})::(@?\w+(?:\.\w+)*[?!]?)", text),
          problem = name_problem(path, name),
          problem != nil,
          do: "#{ref}: #{problem}"

    line_form ++ bare ++ names
  end

  defp name_problem(path, name) do
    case File.read(path) do
      {:ok, source} ->
        unless Regex.match?(~r/(?<![\w@])#{Regex.escape(name)}(?![\w?!])/, source),
          do: "the file does not contain the name"

      {:error, _} ->
        "no such file (write the path from the repository root)"
    end
  end

  test "the converted pages cite code by name, and every name holds" do
    guides = Path.wildcard(@guides <> "**/*.md")
    assert "docs/guides/adding-an-application-module.md" in guides

    found =
      for page <- guides ++ @pages,
          violation <- violations(File.read!(page)),
          do: "#{page}: #{violation}"

    assert found == [], Enum.join(found, "\n")
  end

  describe "seeded text" do
    test "a new path:LINE in a guide is refused" do
      text =
        File.read!("docs/guides/adding-an-application-module.md") <>
          "\nSee `lib/letflow/modules/catalog.ex:64`.\n"

      assert violations(text) == ["line citation: lib/letflow/modules/catalog.ex:64"]
    end

    test "a short path, a range and a web path are refused" do
      assert violations("`authorization.ex:448`") == ["line citation: authorization.ex:448"]
      assert [_] = violations("(web/src/App.tsx:10-20)")
    end

    test "a bare continuation span is refused" do
      assert violations("`fetch_rationale/1` at `:267`") == ["bare line citation: `:267`"]
    end

    test "a name that holds is accepted" do
      assert violations("`lib/letflow/modules/catalog.ex::@modules`") == []
      assert violations("`lib/letflow/api/authorization.ex::role_allows?`") == []
    end

    test "a name the file does not contain is refused" do
      assert [violation] = violations("`lib/letflow/modules/catalog.ex::no_such_name_t4673`")
      assert violation =~ "does not contain the name"
    end

    test "a path that is not a file of the repository is refused" do
      assert [violation] = violations("`catalog.ex::validate`")
      assert violation =~ "no such file"
    end
  end
end
