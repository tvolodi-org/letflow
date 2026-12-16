defmodule Letflow.Documents.FormPrintGridTest do
  @moduledoc """
  T-4415 (HR slice H6, build task H6-5): the GRID block of the print module -- the core change
  the check of the design (`docs/bp/hr/h6-timesheet.md` section 5) asks for: the columns of a
  month sheet are data (the day columns of the month, the kinds counted in the totals), while the
  columns of a table are layout data and the layout schema holds at most fifteen of them.

  Pure (no database): the layout, the model and the two renderers.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.PrintLayout

  defp docx_xml(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    xml
  end

  defp docx_text(bin),
    do: bin |> docx_xml() |> String.replace("</w:p>", "\n") |> String.replace(~r/<[^>]+>/, "")

  # A grid of three leading columns, the day columns of a month and the trailing columns: the
  # shape of the month sheet.
  defp grid_data(days) do
    %{
      "columns" => [
        %{"key" => "no", "label" => "hr_timesheet.c_no", "width" => 5},
        %{"key" => "full_name", "label" => "hr_timesheet.c_name", "width" => 26},
        %{"key" => "position", "label" => "hr_timesheet.c_position", "width" => 22}
      ],
      "days" =>
        for d <- 1..days do
          %{
            "key" => "d#{d}",
            "no" => Integer.to_string(d),
            "weekday" => "hr_timesheet.weekday.#{rem(d - 1, 7) + 1}",
            "width" => 3
          }
        end,
      "totals_columns" => [
        %{"key" => "days", "label" => "hr_timesheet.c_days", "width" => 6},
        %{"key" => "hours", "label" => "hr_timesheet.c_hours", "width" => 6}
      ],
      "rows" => [
        %{
          "no" => "1",
          "full_name" => "Invented Employee",
          "position" => "Engineer",
          "d1" => "8",
          "d2" => "Б",
          "days" => "20",
          "hours" => "160"
        }
      ]
    }
  end

  defp grid_layout do
    %{
      "form_layout_version" => 1,
      "form" => "grid_probe",
      "blocks" => [
        %{
          "type" => "grid",
          "grid_rows" => "rows",
          "grid_columns" => "columns",
          "grid_days" => "days",
          "grid_totals" => "totals_columns"
        }
      ]
    }
  end

  test "G-1 the shipped KZ template of the timesheet validates" do
    {:ok, layout} = FormPrint.layout("hr_timesheet")
    assert FormPrint.validate_layout(layout, FormPrint.catalog()) == :ok

    assert Enum.any?(layout["blocks"], &(&1["type"] == "grid"))
    assert layout["page"]["orientation"] == "landscape"
  end

  test "G-2 the grid resolves into the columns of the data with two header levels" do
    model = FormPrint.resolve(grid_layout(), grid_data(28), "ru", FormPrint.catalog())

    assert [{:grid, %{columns: columns, rows: rows}}] = model
    assert length(columns) == 3 + 28 + 2
    assert length(rows) == 1

    # The leading column spans both header lines; the day column carries the number of the day
    # over the weekday; the trailing column spans both lines as well.
    assert [%{key: "no", groups: ["№ п/п"], label: ""} | _] = columns

    assert Enum.at(columns, 3) == %{
             key: "d1",
             no: 4,
             label: "пн",
             group: nil,
             groups: ["1"],
             span: false,
             width: 3
           }

    assert Enum.at(columns, -1) == %{
             key: "hours",
             no: 33,
             label: "",
             group: nil,
             groups: ["Часы"],
             span: false,
             width: 6
           }
  end

  test "G-3 the grid renders in both formats: a wide table of the day columns" do
    data = grid_data(31)

    assert {:ok, pdf} = FormPrint.build("hr_timesheet", data, "ru", :pdf)
    assert <<"%PDF", _rest::binary>> = pdf

    assert {:ok, docx} = FormPrint.build("hr_timesheet", data, "ru", :docx)
    text = docx_text(docx)

    assert text =~ "Фамилия, имя, отчество"
    assert text =~ "пн"
    assert text =~ "31"
    assert text =~ "Invented Employee"
  end

  test "G-4 a grid without columns prints nothing and does not raise" do
    data = %{grid_data(28) | "columns" => [], "days" => [], "totals_columns" => []}

    assert {:ok, pdf} = FormPrint.build("hr_timesheet", data, "ru", :pdf)
    assert <<"%PDF", _rest::binary>> = pdf

    # The grid prints nothing: the caption of its leading column, the weekday of a day column
    # and the row itself are absent. The other blocks of the template are still printed.
    assert {:ok, docx} = FormPrint.build("hr_timesheet", data, "ru", :docx)
    text = docx_text(docx)

    refute text =~ "Фамилия, имя, отчество"
    refute text =~ "пн"
    refute text =~ "Invented Employee"
  end

  test "G-6 the grid opt-in is for the platform renderer only: a tenant layout is refused it" do
    layout = %{
      "layout_schema_version" => 1,
      "blocks" => [
        %{"type" => "page", "size" => "A4", "margin_mm" => 10, "font" => "dejavu-sans"},
        %{
          "type" => "table",
          "entity_type" => "t",
          "grid" => true,
          "columns" => [%{"field_name" => "a", "header" => "A", "width" => 1}]
        }
      ]
    }

    declared = %{"t" => ["a"]}
    assert {:error, violations} = PrintLayout.validate(layout, declared, [])
    assert Enum.any?(violations, &(&1.path == ["blocks", 1, "grid"]))
    assert PrintLayout.validate(layout, declared, grid: true) == :ok
  end

  test "G-5 the wording of a column comes from the catalog, a missing key prints blank" do
    data = %{
      grid_data(2)
      | "columns" => [%{"key" => "no", "label" => "hr_timesheet.c_missing", "width" => 5}]
    }

    model = FormPrint.resolve(grid_layout(), data, "ru", FormPrint.catalog())
    assert [{:grid, %{columns: [first | _]}}] = model
    assert first.groups == [""]
  end
end
