defmodule Letflow.QoimeksMoveP7RunbookTest do
  @moduledoc """
  T-2858: in `docs/runbooks/qoimeks-move-p7.md` (en) and `.ru.md` the steps and the checks are numbered
  without a gap, every cited file and script exists, the dry-run scenario writes nothing and holds every
  step id the runbook cites. No database.
  """

  use ExUnit.Case, async: true

  @root Path.expand("../..", __DIR__)
  @en Path.join(@root, "docs/runbooks/qoimeks-move-p7.md")
  @ru Path.join(@root, "docs/runbooks/qoimeks-move-p7.ru.md")
  @scenario Path.join(@root, "test/uat/processes/BP-QOIMEKS-P7-dry-run.json")

  defp step_numbers(md) do
    md
    |> String.split("\n")
    |> Enum.flat_map(fn line ->
      case Regex.run(~r/^\| (\d+) \| \*\*/, line) do
        [_, n] -> [String.to_integer(n)]
        _ -> []
      end
    end)
  end

  defp check_numbers(md) do
    md
    |> String.split("\n")
    |> Enum.flat_map(fn line ->
      case Regex.run(~r/^\| (\d) \| [^*]/, line) do
        [_, n] -> [String.to_integer(n)]
        _ -> []
      end
    end)
  end

  for {name, path} <- [en: @en, ru: @ru] do
    describe "#{name} runbook" do
      @path path

      test "the steps are numbered from 0 without a gap" do
        md = File.read!(@path)
        numbers = step_numbers(md)
        assert numbers != []
        assert numbers == Enum.to_list(0..(length(numbers) - 1))
      end

      test "the checks are numbered from 1 without a gap" do
        md = File.read!(@path)
        numbers = check_numbers(md)
        assert numbers != []
        assert numbers == Enum.to_list(1..length(numbers))
      end

      test "every cited script, runbook and doc exists" do
        md = File.read!(@path)

        paths =
          Regex.scan(~r/`((?:docs|scripts|test)\/[A-Za-z0-9_.\/-]+\.(?:md|py|sh|exs|json))`/, md)
          |> Enum.map(fn [_, p] -> p end)
          |> Enum.uniq()

        assert paths != []
        assert Enum.filter(paths, &(not File.exists?(Path.join(@root, &1)))) == []
      end
    end
  end

  test "the scenario's step ids are the ones the runbook cites, and it writes nothing" do
    scenario = @scenario |> File.read!() |> Jason.decode!()
    ids = Enum.map(scenario["steps"], & &1["id"])

    assert scenario["cleanup"] == []
    assert scenario["id"] == "BP-QOIMEKS-P7-dry-run"
    # nothing is written: every call is a read, or a call the scenario expects to be refused
    for s <- scenario["steps"] do
      assert s["do"]["api"] == "GET" or Map.has_key?(s, "expect_refused"),
             "step #{s["id"]} writes"
    end

    cited = Regex.scan(~r/\bq\d+\b/, File.read!(@en)) |> Enum.map(&hd/1)
    assert cited != []
    assert Enum.reject(cited, &(&1 in ids)) == []
  end
end
