defmodule Letflow.Modules.PrintDepartmentWordTest do
  @moduledoc """
  T-5355: the print vocabulary names a department with the word of the glossary.

  `docs/glossary-ui.md` (row `org.unit`) decides one word per language for the unit of the
  company structure: en "department", ru "подразделение", kk "бөлімше". T-5127 swept the web
  catalogs; the print vocabulary kept the old words ("Org unit", "Organisation unit"), so this
  test guards it: every en print label of a department carries the glossary word and none of
  the old spellings.

  The vocabulary is the label table of every printed layout of the product (the assets count
  sheet, the stock document act and the stock count paper) and the catalog of the print forms
  (`priv/print_forms/messages.json`). Pure: it reads the compiled tables and the compiled
  catalog, no database.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Assets.CountSheetPrint
  alias Letflow.Modules.Stock.CountPrint
  alias Letflow.Modules.Stock.DocumentPrint

  # The old en words of a department, in every spelling the print vocabulary used.
  @old_words ~r/\borg\.?\s*unit\b|\borgani[sz]ation\s+unit\b/i

  # The word of the glossary, in the case the label carries it.
  @glossary_word "department"

  test "every en print label of a department carries the glossary word and no old spelling" do
    labels = department_labels()

    assert labels != [],
           "the print vocabulary holds no department label: the guard would be blind"

    for {name, texts} <- labels do
      en = Map.get(texts, "en") || Map.get(texts, :en)

      assert is_binary(en) and en != "", "#{name} has no en text"
      refute Regex.match?(@old_words, en), "#{name} says #{inspect(en)}"
      assert String.contains?(String.downcase(en), @glossary_word), "#{name} says #{inspect(en)}"
    end
  end

  # Every label of the print vocabulary whose key names a department, with its texts.
  defp department_labels do
    tables = [
      {"CountSheetPrint", CountSheetPrint.labels()},
      {"StockDocumentPrint", DocumentPrint.labels()},
      {"StockCountPrint", CountPrint.labels()}
    ]

    tables =
      Enum.flat_map(tables, fn {table, labels} ->
        for {key, texts} <- labels,
            key |> Atom.to_string() |> String.contains?("org_unit"),
            do: {"#{table}.#{key}", texts}
      end)

    catalog =
      for {key, texts} <- FormPrint.catalog(),
          String.contains?(key, "org_unit"),
          is_map(texts),
          do: {"FormPrint.#{key}", texts}

    tables ++ catalog
  end
end
