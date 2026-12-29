defmodule Letflow.Modules.Org.RunbookTest do
  @moduledoc """
  GH #2662 / REQ-506 AC6 (spec `test/specs/GH-2662.md`, tests B-*): `docs/runbooks/wms-foundation.md`
  has the "Org module limits" section with a numbered list, and every limit names a GH number
  or a code path that exists on this checkout; every cited `path::name`
  resolves. No network and no database.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @runbook Path.expand("../../../../docs/runbooks/wms-foundation.md", __DIR__)
  @root Path.expand("../../../..", __DIR__)

  @path_re ~r{`?((?:lib|priv|test|docs|config)/[A-Za-z0-9_./-]+\.[a-z]+[a-z0-9]*)(?::(\d+))?`?}
  @gh_re ~r/GH #(\S+)/
  @symbol_re ~r{((?:lib|priv|test|config)/[A-Za-z0-9_./-]+\.[a-z]+)::(@?[A-Za-z0-9_]+[?!]?)}

  # Returns the numbered items of the section as `[{number, text}]`.
  defp items do
    lines = @runbook |> File.read!() |> String.split("\n")

    section =
      lines
      |> Enum.drop_while(&(&1 != "## Org module limits"))
      |> Enum.drop(1)
      |> Enum.take_while(&(not String.starts_with?(&1, "## ")))

    section
    |> Enum.reduce([], fn line, acc ->
      case {Regex.run(~r/^(\d+)\. (.*)$/, line), acc} do
        {[_, n, rest], _} -> [{String.to_integer(n), rest} | acc]
        {nil, [{n, text} | tail]} -> [{n, text <> " " <> String.trim(line)} | tail]
        {nil, []} -> []
      end
    end)
    |> Enum.reverse()
  end

  test "B-02: the section is a numbered list 1..N" do
    numbers = Enum.map(items(), &elem(&1, 0))
    assert numbers != []
    assert numbers == Enum.to_list(1..length(numbers))
  end

  test "B-03: every limit names a GH number or a code path" do
    for {n, text} <- items() do
      gh? = Regex.match?(@gh_re, text)
      path? = Regex.match?(@path_re, text)
      assert gh? or path?, "limit #{n} cites neither a GH number nor a path"
    end
  end

  test "B-04: every GH reference is a plain number" do
    refs = for {_n, text} <- items(), [_, ref] <- Regex.scan(@gh_re, text), do: ref
    assert refs != []

    for ref <- refs do
      assert Regex.match?(~r/^\d+[).,;:]*$/, ref), "GH ref #{inspect(ref)} is not a plain number"
    end
  end

  test "B-05: every cited path exists and every cited line is within the file" do
    cited =
      for {n, text} <- items(),
          [_, path | line] <- Regex.scan(@path_re, text) do
        {n, path, line}
      end

    assert cited != []

    for {n, path, line} <- cited do
      full = Path.join(@root, path)
      assert File.exists?(full), "limit #{n}: cited path #{path} does not exist"

      case line do
        [l] when l != "" ->
          count = full |> File.read!() |> String.split("\n") |> length()
          line_no = String.to_integer(l)

          assert line_no >= 1 and line_no <= count,
                 "limit #{n}: #{path}:#{line_no} is beyond the #{count}-line file"

        _ ->
          :ok
      end
    end
  end

  test "B-06: every cited path::name still exists in the cited file" do
    section = items() |> Enum.map_join("\n", &elem(&1, 1))
    cited = Regex.scan(@symbol_re, section, capture: :all_but_first)
    assert cited != []

    for [path, name] <- cited do
      assert @root |> Path.join(path) |> File.read!() =~ name,
             "#{path} no longer holds #{name}"
    end
  end

  test "REQ-665 P4: the runbook names the write routes and both permissions" do
    text = items() |> Enum.map_join("\n", &elem(&1, 1))
    assert text =~ "OrgStructureWrite"
    assert text =~ "OrgEmployeesWrite"
    assert text =~ "/api/v1/modules/org/"
  end
end
