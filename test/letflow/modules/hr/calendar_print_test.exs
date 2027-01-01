Code.require_file("../org/org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Hr.CalendarPrintTest do
  @moduledoc """
  T-4832 (HR slice 9, build task H9-2; design `docs/bp/hr/h9-working-calendar.md` section 6): the
  printed working calendar of a year -- the FILLED sheet and the EMPTY one.

  The days the test reads are the KZ rows of 2026 of the pack
  (`priv/country_pack/KZ/working_calendar_2026.json`), the platform's own table. Invented people (D-261).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Audit.Entry
  alias Letflow.CompanyTemplateFixture, as: C
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.CalendarPrint
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.Hr.WorkingCalendar
  alias Letflow.OrgFixture
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  # The role that carries the HR permission in this tenant (T-4555): a plain tenant role, so the
  # grant is the normal per-role overlay and not an administrator's catch-all.
  @officer_role :TASK_WORKER
  @form "hr_working_calendar"

  setup do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4832")

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
    end)

    {:ok, _} = EventTypes.seed!(t.schema_name)
    assert install(t.tenant_id, "org").status == 201
    assert install(t.tenant_id, "hr").status == 201
    officer = user!(t.schema_name)

    # The company of the sheet and the head that signs it: the letterhead of the tenant, which
    # BOTH sheets carry (the rule of the month sheet). The head is the Company signer valid on
    # the first day of the printed year.
    company = company!(t.schema_name, "c4832")

    {:ok, _} =
      Signers.create(
        t.schema_name,
        %{
          "legal_entity_id" => company,
          "name" => "Invented Head",
          "title" => "Director",
          "valid_from" => "2026-01-01"
        },
        %{actor_id: officer.id}
      )

    {:ok, _} =
      TenantGrants.put_role(t.schema_name, @officer_role, ["HrAccess"], %{user_id: officer.id})

    [t: t, o: officer.id]
  end

  test "C-1: the sheet is a shipped layout of the platform and a KZ default" do
    cat = Letflow.Documents.FormPrint.catalog()

    assert {:ok, layout} = Letflow.Documents.FormPrint.layout(@form)
    assert Letflow.Documents.FormPrint.validate_layout(layout, cat) == :ok
    assert @form in Letflow.CountryPack.print_forms("KZ")
  end

  test "C-2: the filled print carries the months table and the register of the days", %{t: t} do
    assert {:ok, @form, data} = CalendarPrint.data(t.schema_name, "2026", "ru")

    # the months table: the 31 rows of a day of a month and the 12 columns of the months
    months = data["months"]
    assert length(months) == 31
    assert Enum.map(months, & &1["day"]) == Enum.map(1..31, &Integer.to_string/1)
    assert Map.keys(hd(months)) |> Enum.sort() == Enum.sort(["day" | Enum.map(1..12, &"m#{&1}")])

    # the register: the days of the country calendar of 2026, the first one is the New Year
    assert length(data["days"]) == 20

    assert hd(data["days"]) == %{
             "date" => "01.01.2026",
             "kind" => "Праздничный день",
             "name" => "New Year"
           }

    # the cell of that day carries the letter of its kind; a plain day carries no letter
    assert Enum.at(months, 0)["m1"] == "П"
    assert Enum.at(months, 1)["m2"] == ""
  end

  test "C-3: the filled print of a year with no days is refused, the empty one is not", %{t: t} do
    assert {:error, :calendar_year_empty} = CalendarPrint.data(t.schema_name, "2030", "ru")

    assert {:ok, @form, data} = CalendarPrint.empty_data(t.schema_name, "2030", "ru")
    assert data["days"] == []
    assert length(data["months"]) == 31
    assert Enum.all?(data["months"], &(&1["m1"] == ""))
  end

  test "C-4: the route prints the sheet of a year and the empty one", %{t: t, o: o} do
    conn = hr_call(t, :get, "/working-calendar/print?year=2026", o)
    assert conn.status == 200
    assert [content_type] = Plug.Conn.get_resp_header(conn, "content-type")
    assert content_type =~ "application/pdf"
    assert byte_size(conn.resp_body) > 0

    conn = hr_call(t, :get, "/working-calendar/print-empty?year=2030", o)
    assert conn.status == 200
    assert byte_size(conn.resp_body) > 0
  end

  test "C-5: the route refuses the year with no days and a bad year and format", %{t: t, o: o} do
    conn = hr_call(t, :get, "/working-calendar/print?year=2030", o)
    assert conn.status == 422
    assert body_of(conn)["reason"] == "calendar_year_empty"

    conn = hr_call(t, :get, "/working-calendar/print?year=20x6", o)
    assert conn.status == 422
    assert body_of(conn)["reason"] == "field_invalid"

    conn = hr_call(t, :get, "/working-calendar/print?year=2026&format=txt", o)
    assert conn.status == 422
    assert body_of(conn)["reason"] == "invalid_format"
  end

  test "C-6: a caller without the HR permission is refused on both routes", %{t: t} do
    other = user!(t.schema_name)

    for path <- ["/working-calendar/print?year=2026", "/working-calendar/print-empty?year=2026"] do
      # the tenant administrator holds no HrAccess (D9): the grant is the per-role overlay
      assert hr_call_as(t, :get, path, other.id, :TENANT_ADMIN).status == 403
    end
  end

  test "C-7: the docx prints the tenant's own copy of the template, the pdf of that form is refused",
       %{t: t, o: o} do
    # the platform pdf of the year, before the tenant has a copy of the template
    platform = hr_call(t, :get, "/working-calendar/print?year=2026", o)
    assert platform.status == 200

    C.active!(t.schema_name, @form, "ru")

    # the docx of a tenant with an own active copy is filled from that copy (0089 S3)
    conn = hr_call(t, :get, "/working-calendar/print?year=2026&format=docx", o)
    assert conn.status == 200, conn.resp_body
    assert docx_text(conn.resp_body) =~ C.marker()

    # The PDF of a form that would print from the company's own template is refused (0089 D6 as
    # amended on 27 Dec 2026, T-5368): the PDF would carry the platform text and the Word file
    # the company's own, so a person could sign the wrong document. The route of the calendar
    # answers the code in the `reason` of the body, like every other refusal of it
    # (lib/letflow/modules/hr/router.ex::calendar_print_error/2): the reader of the calendar reads
    # one refusal shape. The web reads the `reason` and the `detail` both
    # (web/src/hooks/printLayoutNotice.ts::isPdfOwnTemplate).
    refused = hr_call(t, :get, "/working-calendar/print?year=2026", o)
    assert refused.status == 422
    assert body_of(refused)["reason"] == "pdf_own_template"

    # the empty sheet is the same form, so its PDF is refused the same way
    empty = hr_call(t, :get, "/working-calendar/print-empty?year=2026", o)
    assert empty.status == 422
    assert body_of(empty)["reason"] == "pdf_own_template"

    # a refused print prints nothing, so it writes no print log line: the two prints that
    # answered 200 (the platform pdf and the docx) are the only lines
    printed =
      Enum.filter(audit_entries(t.schema_name), &(&1.action == "hr.working_calendar_printed"))

    assert Enum.sort(Enum.map(printed, & &1.after_state["format"])) == ["docx", "pdf"]
  end

  test "C-12: the refusal follows the language of the print", %{t: t, o: o} do
    # the copy of the Kazakh sheet of the calendar
    C.active!(t.schema_name, @form, "kk")

    # the Russian print is not the form of that copy: it stays the platform layout
    ru = hr_call(t, :get, "/working-calendar/print?year=2026", o)
    assert ru.status == 200
    assert [content_type] = Plug.Conn.get_resp_header(ru, "content-type")
    assert content_type =~ "application/pdf"

    # the Kazakh print would use that copy: its PDF is refused
    kk = hr_call(t, :get, "/working-calendar/print?year=2026&lang=kk", o)
    assert kk.status == 422
    assert body_of(kk)["reason"] == "pdf_own_template"
  end

  test "C-13: an outdated copy leaves the pdf the platform layout", %{t: t, o: o} do
    # the copy of the template that does not pass the check any more
    C.outdated!(t.schema_name, t.tenant_id, @form, "ru")

    # the copy is not used, so the PDF is the platform layout as before
    conn = hr_call(t, :get, "/working-calendar/print?year=2026", o)
    assert conn.status == 200
    assert [content_type] = Plug.Conn.get_resp_header(conn, "content-type")
    assert content_type =~ "application/pdf"

    # and the Word file falls back to the standard layout (the copy is not used either)
    word = hr_call(t, :get, "/working-calendar/print?year=2026&format=docx", o)
    assert word.status == 200
    refute docx_text(word.resp_body) =~ C.marker()
  end

  test "C-8: the filled print writes the print log line, the empty print writes none",
       %{t: t, o: o} do
    conn = hr_call(t, :get, "/working-calendar/print?year=2026", o)
    assert conn.status == 200

    printed =
      Enum.filter(audit_entries(t.schema_name), &(&1.action == "hr.working_calendar_printed"))

    assert length(printed) == 1

    entry = hd(printed)
    assert entry.actor_id == o
    assert entry.resource_type == "hr_working_calendar"
    assert entry.resource_id == "2026"
    assert entry.after_state == %{"year" => "2026", "format" => "pdf"}

    # the empty print carries no day of the calendar and writes no line
    before = length(audit_entries(t.schema_name))
    conn = hr_call(t, :get, "/working-calendar/print-empty?year=2026", o)
    assert conn.status == 200
    assert length(audit_entries(t.schema_name)) == before
  end

  test "C-9: the company, the BIN and the head come from the records, on both sheets", %{t: t} do
    assert {:ok, @form, data} = CalendarPrint.data(t.schema_name, "2026", "ru")

    assert data["org_name"] == "LE c4832"
    assert data["org_bin"] == "123456789012"
    assert data["head"] == "Invented Head"
    assert data["head_position"] == "Director"

    # The EMPTY sheet is the same sheet with the cells empty: it keeps the letterhead of the
    # tenant (the company, the BIN, the head) and the year, and carries no day of the calendar
    # (no date, no letter, no name) and no register.
    assert {:ok, @form, empty} = CalendarPrint.empty_data(t.schema_name, "2026", "ru")
    assert empty["org_name"] == "LE c4832"
    assert empty["org_bin"] == "123456789012"
    assert empty["head"] == "Invented Head"
    assert empty["head_position"] == "Director"
    assert empty["year"] == "2026"
    assert empty["days"] == []
    assert length(empty["months"]) == 31
    assert Enum.all?(empty["months"], &(&1["m1"] == ""))
  end

  test "C-10: two active legal entities leave the company, the BIN and the head blank", %{t: t} do
    # no company's name, BIN or head stands over the calendar of another (the rule of the month
    # sheet)
    company!(t.schema_name, "c4832b")

    assert {:ok, @form, data} = CalendarPrint.data(t.schema_name, "2026", "ru")

    assert [data["org_name"], data["org_bin"], data["head"], data["head_position"]] == [
             "",
             "",
             "",
             ""
           ]
  end

  test "C-11: the company's own days are the calendar that prints, with the letter of their kind",
       %{t: t, o: o} do
    # the company's own year: the country rows become the company's own days
    assert {:ok, _} = WorkingCalendar.take_over(t.schema_name, "2026", %{actor_id: o})

    # a day the officer writes (a weekend worked instead) stands on the sheet with its own letter
    assert {:ok, _} =
             WorkingCalendar.create(
               t.schema_name,
               %{"date" => "2026-01-03", "kind" => "worked_instead", "name" => "Worked instead"},
               %{actor_id: o}
             )

    assert {:ok, @form, data} = CalendarPrint.data(t.schema_name, "2026", "ru")

    # the cell of the third of January carries the letter of its kind ("Р"), the cell of the first
    # of January the letter of the holiday of the country's table ("П")
    assert Enum.at(data["months"], 2)["m1"] == "Р"
    assert Enum.at(data["months"], 0)["m1"] == "П"

    # and the register holds the day the officer wrote
    assert Enum.find(data["days"], &(&1["date"] == "03.01.2026")) == %{
             "date" => "03.01.2026",
             "kind" => "Рабочий день",
             "name" => "Worked instead"
           }
  end

  # An active legal entity of the tenant: the company of the sheet.
  defp company!(schema, code) do
    schema
    |> OrgFixture.create!("org_legal_entity", OrgFixture.values("org_legal_entity", code, %{}))
    |> Map.fetch!(:record_id)
  end

  defp audit_entries(schema), do: Repo.all(Entry, prefix: schema)

  # The text of a printed docx: the marker of the tenant's own copy is only in the text.
  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    xml |> String.replace("</w:p>", "\n") |> String.replace(~r/<[^>]+>/, "")
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4832 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4832-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "hrofficer#{n}",
      "email" => "hrofficer#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  # The call with the granted role: the officer reaches the route, a role without the grant does
  # not (the tenant administrator has no HrAccess, D9).
  defp hr_call(t, method, path, user_id), do: hr_call_as(t, method, path, user_id, @officer_role)

  defp hr_call_as(t, method, path, user_id, role) do
    conn(method, path)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: user_id,
      tenant_id: t.tenant_id,
      roles: [to_string(role)]
    })
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4832-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)
end
