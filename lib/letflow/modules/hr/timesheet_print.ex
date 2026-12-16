defmodule Letflow.Modules.Hr.TimesheetPrint do
  @moduledoc """
  T-4415 (HR slice H6, build task H6-5; design `docs/bp/hr/h6-timesheet.md` sections 4.1 and 5):
  the printed form of the month sheet -- the FILLED one and the EMPTY one.

  A form is DATA: `priv/print_forms/hr_timesheet.json` is the KZ default layout of the sheet (the
  sample's layout, design section 5) and the wording is `priv/print_forms/messages.json`. The
  platform renders it (`Letflow.Documents.FormPrint.build/5`).

  The CHECK of the design (section 5: "whether the template mechanism can render a table with a
  variable number of day columns and per-row totals") answers NO, so the GRID block of the print
  module was added as a CORE change (T-4415): the columns of a table are layout data and the
  layout schema holds at most fifteen of them, while a month sheet has the day columns of the
  month (28 to 31) and the columns of the kinds counted in the totals. The grid block takes its
  columns from the DATA, so the day columns follow the month and the kind columns follow the
  codes table of the tenant (D-268 item 4: the codes are a translation table).

  The EMPTY print (A-4) is the same template with the cells empty and the employees listed: the
  rows of the sheet, the names and the positions, no code and no total.

  Nothing is invented: a value the platform does not hold prints blank. The company name and BIN
  are the legal entity of the unit of the employees; the head is the Company signer valid on the
  last day of the month (H1 `signer_on/3`); the line of the person who prepared the sheet stays
  blank (the paper signature). No masking, encryption, reveal action or read log (D-277,
  postponed). Invented data only (D-261).

  LEFT OUT of this slice (design section 5 names both): the shading of weekends and holidays and
  the page break after every 15 rows. The grid block has neither.
  """

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.Hr.Timesheets
  alias Letflow.Modules.ReadApi

  @form "hr_timesheet"
  @card "hr_employee_card"
  @employee "org_employee"
  @unit "org_unit"
  @company "org_legal_entity"
  @position "org_position"

  @doc """
  The form and the data of the FILLED print of the month `year`/`month`: `{:ok, form, data}`.

  The data carries the sheet: the organisation, the title, the norm, the grid (the rows of the
  employees, the cells with the codes and the hours, the totals of the row) and the legend of the
  codes used in the month. A month outside 1..12 answers `{:error, :invalid_month}`.
  """
  @spec data(String.t(), term(), term(), String.t(), map()) ::
          {:ok, String.t(), map()} | {:error, term()}
  def data(prefix, year, month, lang, opts \\ %{}) do
    with {:ok, sheet} <- Timesheets.sheet(prefix, year, month, opts) do
      {:ok, @form, build(prefix, sheet, lang, :filled)}
    end
  end

  @doc """
  The form and the data of the EMPTY print of the month `year`/`month`: `{:ok, form, data}`.

  The same template, the same rows and the same columns, but every cell and every total is empty
  (the sheet is filled by hand).
  """
  @spec empty_data(String.t(), term(), term(), String.t(), map()) ::
          {:ok, String.t(), map()} | {:error, term()}
  def empty_data(prefix, year, month, lang, opts \\ %{}) do
    with {:ok, sheet} <- Timesheets.sheet(prefix, year, month, opts) do
      {:ok, @form, build(prefix, sheet, lang, :empty)}
    end
  end

  # -- the data of the form --------------------------------------------------------------------

  defp build(prefix, sheet, lang, mode) do
    rows = sheet["rows"] || []
    table = Timesheets.codes_table(prefix, sheet["year"], sheet["month"])
    days = days_of(sheet)
    company = company(prefix, rows)
    head = head(prefix, company, sheet)

    %{
      "org_name" => text(company["name"]),
      "org_bin" => text(company["bin"]),
      "month_year" => month_year(sheet, lang),
      "norm_days" => text(sheet["norm"]["working_days"]),
      "norm_hours" => hours_text(sheet["norm"]["hours"]),
      "columns" => leading_columns(),
      "days" => days,
      "totals_columns" => totals_columns(table),
      "rows" => print_rows(prefix, rows, days, table, mode),
      "legend" => legend(sheet),
      "prepared_by" => "",
      "prepared_by_position" => "",
      "head" => text(head["name"]),
      "head_position" => text(head["title"])
    }
  end

  # The leading columns of the grid: the row number, the full name and the position.
  defp leading_columns do
    [
      %{"key" => "no", "label" => "hr_timesheet.c_no", "width" => 5},
      %{"key" => "full_name", "label" => "hr_timesheet.c_name", "width" => 26},
      %{"key" => "position", "label" => "hr_timesheet.c_position", "width" => 22}
    ]
  end

  # The day columns of the month: the number of the day over the weekday of that day.
  defp days_of(sheet) do
    year = sheet["year"]
    month = sheet["month"]
    count = Date.days_in_month(Date.new!(year, month, 1))

    for day <- 1..count do
      date = Date.new!(year, month, day)

      %{
        "key" => "d#{day}",
        "no" => Integer.to_string(day),
        "weekday" => "hr_timesheet.weekday.#{Date.day_of_week(date)}",
        "width" => 3
      }
    end
  end

  # The trailing columns: the days and the hours of the row and one column per kind that the
  # codes table counts in the totals (the KZ default flags O, B, K and N). The caption of a kind
  # column is the code of the tenant (the codes table is the translation table). The code
  # "hours" is not a caption but a marker ("the cell shows the number of hours"), so a kind with
  # that code holds no column.
  defp totals_columns(table) do
    [
      %{"key" => "days", "label" => "hr_timesheet.c_days", "width" => 6},
      %{"key" => "hours", "label" => "hr_timesheet.c_hours", "width" => 6}
    ] ++
      for i <- table, i.in_totals, is_binary(i.code), i.code != "hours" do
        %{"key" => "count_#{i.kind}", "code" => i.code, "width" => 5}
      end
  end

  # The rows of the grid: one per employee, the cells of the days and the totals of the row. The
  # empty print holds the names and the positions only.
  defp print_rows(prefix, rows, days, table, mode) do
    rows
    |> Enum.with_index(1)
    |> Enum.map(fn {row, no} ->
      cells = row["cells"] || []

      day_values =
        days
        |> Enum.zip(cells)
        |> Map.new(fn {day, cell} ->
          {day["key"], if(mode == :filled, do: cell_text(cell, table), else: "")}
        end)

      row
      |> base_row(prefix, no, mode)
      |> Map.merge(day_values)
      |> put_counts(row, mode)
    end)
  end

  defp base_row(row, prefix, no, mode) do
    totals = row["totals"] || %{}

    %{
      "no" => Integer.to_string(no),
      "full_name" => text(row["full_name"]),
      "position" => position_name(prefix, row),
      "days" => if(mode == :filled, do: text(totals["days"]), else: ""),
      "hours" => if(mode == :filled, do: hours_text(totals["hours"]), else: "")
    }
  end

  # The count of every kind that the codes table counts in the totals; a kind that was not used
  # in the month holds no count (the column stays empty).
  defp put_counts(line, row, mode) do
    counts = (row["totals"] || %{})["counts"] || %{}

    Enum.reduce(counts, line, fn {kind, n}, acc ->
      Map.put(acc, "count_#{kind}", if(mode == :filled and n > 0, do: text(n), else: ""))
    end)
  end

  # The text of one cell: the hours of a day that counts as worked, the code of the kind
  # otherwise; a conflict shows the codes of both kinds, the extra hours (overtime, work on a day
  # off) are added to the cell.
  defp cell_text(cell, table) do
    base =
      cond do
        cell["conflict"] -> Enum.map_join(cell["kinds"] || [], "/", &code_of(&1, table))
        cell["hours"] && counts_as_worked?(cell["kind"], table) -> hours_text(cell["hours"])
        true -> code_text(cell["code"])
      end

    extra = for e <- cell["extra"] || [], e["hours"], do: "+" <> hours_text(e["hours"])

    base <> Enum.join(extra, "")
  end

  # The code "hours" is a marker of the codes table ("the cell shows the number of hours"), not a
  # caption of the sheet: a cell of such a kind without hours is empty.
  defp code_text("hours"), do: ""
  defp code_text(code), do: text(code)

  defp counts_as_worked?(kind, table) do
    Enum.any?(table, &(&1.kind == kind and &1.counts_as_worked == true))
  end

  defp code_of(kind, table) do
    case Enum.find_value(table, &(&1.kind == kind and &1.code)) do
      "hours" -> ""
      code -> code || ""
    end
  end

  # The legend of the codes used in the month: the code and its meaning. The code "hours" is not a
  # code but a marker ("the cell shows the number of hours"), so it holds no line of the legend.
  defp legend(sheet) do
    for l <- sheet["legend"] || [], l["code"] != "hours" do
      %{"code" => text(l["code"]), "legend" => text(l["legend"])}
    end
  end

  # -- the people and the company ----------------------------------------------------------------

  # The position of the employee: the name of the position record (the sheet holds its id).
  defp position_name(prefix, row) do
    with id when is_binary(id) <- row["position_id"],
         {:ok, position} <- ReadApi.lookup(prefix, id, [@position]) do
      text(position["name"])
    else
      _ -> ""
    end
  end

  # The company of the sheet: the one legal entity of the units of the employees. No company, or
  # employees of more than one company, gives an empty company: the name, the BIN and the head
  # print blank rather than one company's over the rows of another.
  defp company(prefix, rows) do
    companies =
      rows
      |> Enum.map(&company_of(prefix, &1))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq_by(& &1["record_id"])

    case companies do
      [one] -> one
      _ -> %{}
    end
  end

  defp company_of(prefix, row) do
    with id when is_binary(id) <- row["card_id"],
         {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
         {:ok, employee} <- ReadApi.lookup(prefix, card["org_employee_id"], [@employee]),
         {:ok, unit} <- ReadApi.lookup(prefix, employee["org_unit_id"], [@unit]),
         {:ok, company} <- ReadApi.lookup(prefix, unit["legal_entity_id"], [@company]) do
      company
    else
      _ -> nil
    end
  end

  # The head of the sheet: the Company signer valid on the last day of the month (H1 `signer_on/3`).
  defp head(prefix, company, sheet) do
    last = Date.end_of_month(Date.new!(sheet["year"], sheet["month"], 1))

    case Signers.signer_on(prefix, company["record_id"], Date.to_iso8601(last)) do
      {:ok, period} -> period
      _ -> %{}
    end
  end

  # -- the wording -------------------------------------------------------------------------------

  # The month and the year of the sheet ("декабрь 2026"). The title of the sheet itself is the
  # wording of the catalog ("Табель"), a title block prints a fixed text; the month and the year
  # are the data. The name of the month is platform wording of the print catalog (the Kazakh
  # text of the template is out of this slice, design section 9).
  defp month_year(sheet, lang) do
    month = catalog_text("hr_timesheet.month.#{sheet["month"]}", lang)
    year = Integer.to_string(sheet["year"])

    if month == "", do: year, else: month <> " " <> year
  end

  defp catalog_text(key, lang) do
    case FormPrint.catalog()[key] do
      %{"ru" => ru, "kk" => kk} -> Map.get(%{"ru" => ru, "kk" => kk}, lang, "")
      _ -> ""
    end
  end

  defp hours_text(nil), do: ""
  defp hours_text(%Decimal{} = hours), do: Decimal.to_string(hours, :normal)
  defp hours_text(value), do: text(value)

  defp text(value) when is_binary(value), do: value
  defp text(value) when is_integer(value), do: Integer.to_string(value)
  defp text(_value), do: ""
end
