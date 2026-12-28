defmodule Letflow.Documents.FormTemplate.ConstantsFillTest do
  @moduledoc """
  T-5365 (design T-5359 part b): how a company's constants fill a company template, and the
  warnings of an upload. Pure: no database.
  """
  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Documents.FormTemplate
  alias Letflow.Documents.FormTemplate.{Keys, Xml}
  alias Letflow.FormTemplateDocx, as: D

  @system "System Org"

  defp template(names),
    do: D.valid("z2") |> D.body(Enum.map_join(names, &D.p/1)) |> D.zip()

  # The text of the first `count` paragraphs: `D.body/2` puts the names of this test first.
  defp added(bytes, count) do
    {:ok, tree} = bytes |> D.unpack() |> Map.fetch!("word/document.xml") |> Xml.parse()

    tree
    |> Xml.named("w:p")
    |> Enum.map(fn p -> p |> Xml.named("w:t") |> Enum.map_join(&Xml.text/1) end)
    |> Enum.take(count)
  end

  defp cells(value, kk \\ nil, ru \\ nil),
    do: %{"value" => value, "value_kk" => kk, "value_ru" => ru}

  defp fill!(names, constants, lang \\ "ru") do
    data = %{"org_name" => @system, "localized" => %{"kk" => %{"org_name" => "System KK"}}}

    assert {:ok, bytes} =
             FormTemplate.fill("z2", template(names), data, lang, constants: constants)

    added(bytes, length(names))
  end

  test "CF1 a constant fills a name the system does not hold, per language" do
    names = ~w(work_schedule work_schedule.kk work_schedule.ru)

    assert fill!(names, %{"work_schedule" => cells("9-18")}) == ["9-18", "9-18", "9-18"]

    assert fill!(names, %{"work_schedule" => cells("9-18", "KK", "RU")}) == ["9-18", "KK", "RU"]

    # `{{x}}` takes the plain value, then the value in the language of the print.
    assert fill!(names, %{"work_schedule" => cells(nil, "KK", "RU")}, "ru") == ["RU", "KK", "RU"]
    assert fill!(names, %{"work_schedule" => cells(nil, "KK", "RU")}, "kk") == ["KK", "KK", "RU"]
  end

  test "CF2 a set cell replaces the system value; an empty cell never hides it" do
    names = ~w(org_name org_name.kk org_name.ru)

    assert fill!(names, %{}) == [@system, "System KK", @system]
    assert fill!(names, %{"org_name" => cells(nil)}) == [@system, "System KK", @system]
    assert fill!(names, %{"org_name" => cells(nil, nil, "RU")}) == ["RU", "System KK", "RU"]
    assert fill!(names, %{"org_name" => cells("Plain")}) == ["Plain", "Plain", "Plain"]

    # Clearing the cell brings the system value back.
    assert fill!(names, %{"org_name" => cells(nil, "KK", nil)}) == [@system, "KK", @system]
    assert fill!(names, %{"org_name" => cells(nil, nil, nil)}) == [@system, "System KK", @system]
  end

  test "CF3 a constant's text is printed as typed: a mark inside it is not filled again" do
    assert fill!(["signer_preamble"], %{
             "signer_preamble" => cells("{{org_name}} <w:t>&")
           }) == ["{{org_name}} <w:t>&"]
  end

  test "CF4 upload warnings: a constant is a known name and a clash is named" do
    bytes = template(~w(org_name org_name.kk work_schedule.ru unset_one nobody))

    constants = %{
      "org_name" => cells("x"),
      "work_schedule" => cells("y"),
      "unset_one" => cells(nil)
    }

    assert {:ok, %{summary: %{warnings: warnings}}} =
             FormTemplate.check("z2", bytes, constants: constants)

    by_code = Enum.group_by(warnings, & &1.code, & &1.name)
    assert Enum.sort(by_code["constant_replaces_system"]) == ["org_name", "org_name.kk"]
    assert Enum.sort(by_code["unknown_name"]) == ["nobody", "unset_one"]

    {:ok, %{summary: %{warnings: none}}} = FormTemplate.check("z2", bytes)
    refute Enum.any?(none, &(&1.code == "constant_replaces_system"))
  end

  test "CF5 a constant name has no dot, so it never names a legal word or a table line" do
    {:ok, keys} = Keys.for_form("z2")
    dotted = keys.legal ++ Enum.flat_map(keys.tables, & &1.lines)
    assert Enum.all?(dotted, &String.contains?(&1, "."))
  end
end
