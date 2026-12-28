defmodule Letflow.Modules.Hr.CalendarPrint do
  @moduledoc """
  T-4832 (HR slice 9, build task H9-2; design `docs/bp/hr/h9-working-calendar.md` section 6):
  the printed working calendar of a year -- the FILLED sheet and the EMPTY one.

  A form is DATA: `priv/print_forms/hr_working_calendar.json` is the KZ default layout of the
  sheet (the months table and the register of the days) and the wording is
  `priv/print_forms/messages.json`. The platform renders it (`Letflow.Documents.FormPrint.build/5`);
  the `.docx` of a tenant that has an own active copy of the template is filled from that copy
  (0089 S3, `Letflow.Documents.OfficialFormTemplates.print_docx/5`), while the PDF of a form with
  such a copy is refused (0089 D6 as amended on 27 Dec 2026, T-5368: the PDF would carry the
  platform text and the Word file the company's own, so the sheet prints as Word only). With no
  copy, an outdated one or an unknown state the PDF is the platform layout as before.

  The sheet of a year carries two tables. The MONTHS table has the 31 rows of a day of a month and
  the 12 columns of the months; the cell carries the LETTER of the kind of that day (the weekdays
  carry no letter). The REGISTER of the days has one row per day: the date, the kind and the name.
  The letter and the name of a kind are the wording of the template, so the tenant's copy of the
  `.docx` carries them.

  The EMPTY print (A-4) is the same sheet with the cells empty: the rows of the months table
  without a letter and no register (the officer's copy for the year). It is never refused for an
  empty year -- an empty calendar is exactly what the officer asks for; the refusal
  `calendar_year_empty` belongs to the FILLED print of a year with no days.

  Nothing is invented: a value the platform does not hold prints blank. The company is the one
  legal entity of the tenant (no company, or more than one, prints blank -- the rule of the month
  sheet). The head is the Company signer valid on the first day of the printed year (the date of
  the document -- the rule of the order print); the line of the person who prepared the sheet stays
  blank (the paper signature). No masking, encryption, reveal action or read log (D-277).

  The FILLED print writes the PRINT LOG LINE (the control of the slice, `docs/bp/hr/controls.md`
  section 5: every print of a prefilled document): who printed the calendar of which year, when
  (the audit entry's own instant). The year and the format only, never the printed text. The EMPTY
  print is the same sheet with the cells empty: it carries the year, the company (the name and the
  BIN) and the head (the Company signer of the first day of the printed year) -- the letterhead
  of the tenant -- but no day of the calendar (no date, no letter, no name) and an empty register,
  so it prints no day of the calendar and writes no print log line.
  """

  alias Letflow.Audit
  alias Letflow.Modules.Hr.PrintValues
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.Hr.WorkingCalendar
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @form "hr_working_calendar"
  @company "org_legal_entity"
  @days_in_month 31
  @months_in_year 12

  @doc """
  The form and the data of the FILLED print of the calendar of `year`: `{:ok, form, data}`.
  A year with no days is refused (`{:error, :calendar_year_empty}`); a year the platform does not
  know is refused (`{:error, {:field_invalid, "year"}}`).
  """
  @spec data(String.t(), term(), String.t()) :: {:ok, String.t(), map()} | {:error, term()}
  def data(prefix, year, lang) when is_binary(prefix) and is_binary(lang) do
    with {:ok, page} <- WorkingCalendar.list(prefix, %{"year" => year}) do
      days = days_of(page["items"])

      if days == [] do
        {:error, :calendar_year_empty}
      else
        {:ok, @form, build(prefix, page, days, lang)}
      end
    end
  end

  @doc """
  The form and the data of the EMPTY print of the calendar of `year`: `{:ok, form, data}`.
  The same sheet with the cells empty and no register: the officer fills it by hand. The empty
  print is never refused for a year with no days.
  """
  @spec empty_data(String.t(), term(), String.t()) :: {:ok, String.t(), map()} | {:error, term()}
  def empty_data(prefix, year, lang) when is_binary(prefix) and is_binary(lang) do
    with {:ok, page} <- WorkingCalendar.list(prefix, %{"year" => year}) do
      {:ok, @form, build(prefix, page, [], lang)}
    end
  end

  @doc """
  Writes the print log line of the FILLED print: who printed the calendar of which year, when (the
  audit entry's own instant). The year and the format only, never the printed text. The pattern is
  the one of the director's print (`Letflow.Modules.Hr.SignatureOrders.log_print/4`): ids and
  numbers, no state of a record is written (the print changes nothing).
  """
  @spec log_print(String.t(), String.t(), String.t(), term(), String.t() | nil) ::
          :ok | {:error, term()}
  def log_print(prefix, year, format, actor_id, trace_id)
      when is_binary(prefix) and is_binary(year) and is_binary(format) do
    attrs = %{
      actor_id: actor_id,
      action: "hr.working_calendar_printed",
      resource_type: "hr_working_calendar",
      resource_id: year,
      before_state: %{"year" => year},
      after_state: %{"year" => year, "format" => format},
      trace_id: trace_id
    }

    case Audit.insert_entry(Repo, attrs, prefix) do
      {:ok, _entry} -> :ok
      {:error, reason} -> {:error, {:audit_failed, reason}}
    end
  end

  # -- the data of the sheet ----------------------------------------------------------------------

  defp build(prefix, page, days, lang) do
    company = company(prefix)
    head = head(prefix, company, page["year"])

    %{
      "org_name" => PrintValues.text(company["name"]),
      "org_bin" => PrintValues.text(company["bin"]),
      "year" => Integer.to_string(page["year"]),
      "months" => months(days, page["year"], lang),
      "days" => register(days, lang),
      "prepared_by" => "",
      "prepared_by_position" => "",
      "head" => PrintValues.text(head["name"]),
      "head_position" => PrintValues.text(head["title"])
    }
  end

  # The days of the calendar the sheet prints: the ACTIVE rows (a cancelled row acts as no kind)
  # in the order of the date.
  defp days_of(items) do
    items
    |> Enum.filter(&(&1["state"] == "active"))
    |> Enum.sort_by(&{&1["date"], &1["kind"]})
  end

  # The months table: the 31 rows of a day of a month and the 12 columns of the months. The cell
  # carries the letter of the kind of that day; a day the calendar holds no row for, and a day of
  # a month that is shorter (the 30th of February), carry nothing.
  defp months(days, year, lang) do
    letters = letters(days, lang)

    for day <- 1..@days_in_month do
      Enum.reduce(1..@months_in_year, %{"day" => Integer.to_string(day)}, fn month, acc ->
        Map.put(acc, "m#{month}", cell(letters, year, month, day))
      end)
    end
  end

  # The letter of every date the calendar holds: the letter of the kind of that date. A date
  # carries ONE row -- the officer edits the row that is there (D2), the write path refuses a
  # second row for a date (`calendar_day_exists`) and the database holds one row per date (the
  # unique index `hr_calendar_days_date_index` of the year and the date) -- so the letter of a
  # date is the letter of its kind, with no choice to make.
  defp letters(days, lang) do
    Enum.reduce(days, %{}, fn day, acc ->
      letter = PrintValues.word_of("hr_working_calendar.letter." <> day["kind"], lang)
      Map.put_new(acc, day["date"], letter)
    end)
  end

  defp cell(letters, year, month, day) do
    if day <= Date.days_in_month(Date.new!(year, month, 1)) do
      Map.get(letters, Date.to_iso8601(Date.new!(year, month, day)), "")
    else
      ""
    end
  end

  # The register of the days: the date, the kind and the name of every day of the calendar.
  defp register(days, lang) do
    for day <- days do
      %{
        "date" => date(day["date"]),
        "kind" => PrintValues.word_of("hr_working_calendar.kind." <> day["kind"], lang),
        "name" => PrintValues.text(day["name"])
      }
    end
  end

  # The date of the register: the KZ form style "01.01.2026".
  defp date(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, day} -> pad(day.day) <> "." <> pad(day.month) <> "." <> Integer.to_string(day.year)
      _ -> ""
    end
  end

  defp date(_value), do: ""

  defp pad(value) when value < 10, do: "0" <> Integer.to_string(value)
  defp pad(value), do: Integer.to_string(value)

  # -- the people and the company ------------------------------------------------------------------

  # The company of the sheet: the one legal entity of the tenant. No company, or more than one,
  # gives an empty company: the name and the BIN print blank rather than one company's over the
  # calendar of another (the rule of the month sheet).
  defp company(prefix) do
    case ReadApi.list_active(prefix, @company) do
      {:ok, [one]} -> one
      _ -> %{}
    end
  end

  # The head of the sheet: the Company signer valid on the first day of the printed year (the date
  # of the document -- the rule of the order print). No signer for that date prints a blank.
  defp head(prefix, company, year) do
    case Signers.signer_on(prefix, company["record_id"], Date.new!(year, 1, 1)) do
      {:ok, period} -> period
      _ -> %{}
    end
  end
end
