Code.require_file("../org/org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Hr.TimesheetPrintTest do
  @moduledoc """
  T-4415 (HR slice H6, build task H6-5; design `docs/bp/hr/h6-timesheet.md` sections 4.1 and 5):
  the printed form of the month sheet -- the filled one and the empty one -- and the print routes.

  Tests: TP-1 the print data holds the grid of the month (the leading columns, the day columns of
  the month, the columns of the kinds counted in the totals) and the cells of the rows; TP-2 the
  empty print holds the employees and no cell; TP-3 the routes answer the printed form; TP-4 the
  refusals (no `HrAccess` -- the grant is a ROLE grant of one tenant, T-4555 --, a month outside
  the year).

  Invented people only (D-261). `async: false`: tenant provisioning switches the sandbox to
  `:auto`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Hr.TimesheetPrint
  alias Letflow.OrgFixture
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4415-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4415-b")

    on_exit(fn ->
      for t <- [a, b] do
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
      end
    end)

    for t <- [a, b] do
      {:ok, _} = EventTypes.seed!(t.schema_name)
      assert install(t.tenant_id, "org").status == 201
      assert install(t.tenant_id, "hr").status == 201
    end

    unit = OrgFixture.unit_id!(a.schema_name, "U-A")
    one = card!(a, unit, "Employeea", "working")
    officer = user!(a.schema_name)
    other = user!(a.schema_name).id

    # T-4555 (owner D-276 point 1): the HR access is a ROLE grant -- the tenant administrator gives
    # a role the `:HrAccess` permission and every holder of that role has it. The Chief HR
    # Officer list is gone, so the grant below is the only way in. Tenant b gets no grant at all:
    # a grant is per tenant and does not travel.
    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

    {:ok, a: a, b: b, one: one, o: officer.id, other: other}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4415 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4415-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp card!(t, unit, surname, status) do
    attrs = %{
      "code" => "000#{System.unique_integer([:positive])}",
      "org_unit_id" => unit,
      "surname" => surname,
      "name" => "Testov",
      "gender" => "male",
      "status" => status
    }

    {:ok, card} = Cards.create(t.schema_name, attrs, %{actor_id: Ecto.UUID.generate()})
    card["record_id"]
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "hrprint#{n}",
      "email" => "hrprint#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  defp hr_call(t, method, path, user_id, query \\ %{}, roles \\ ["TASK_WORKER"]) do
    conn(method, path)
    |> Map.put(:body_params, %{})
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4415-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp print_data(t, year \\ 2026, month \\ 2) do
    {:ok, form, data} = TimesheetPrint.data(t.schema_name, year, month, "ru", %{})
    {form, data}
  end

  test "TP-1 the print data holds the grid of the month and the cells of the rows", ctx do
    {form, data} = print_data(ctx.a)

    assert form == "hr_timesheet"
    assert data["month_year"] == "февраль 2026"
    assert data["norm_days"] == "20"
    assert data["norm_hours"] == "160"

    # The leading columns, the day columns of February and the trailing columns (the days, the
    # hours and one column per kind the codes table counts in the totals).
    assert Enum.map(data["columns"], & &1["key"]) == ["no", "full_name", "position"]
    assert length(data["days"]) == 28
    assert hd(data["days"])["key"] == "d1"
    assert hd(data["days"])["weekday"] == "hr_timesheet.weekday.7"

    assert Enum.map(data["totals_columns"], & &1["key"]) == [
             "days",
             "hours",
             "count_annual_leave",
             "count_sick_leave",
             "count_business_trip",
             "count_absence"
           ]

    assert Enum.map(data["totals_columns"], &(&1["code"] || "")) == [
             "",
             "",
             "О",
             "Б",
             "К",
             "Н"
           ]

    [row] = data["rows"]
    assert row["no"] == "1"
    assert row["full_name"] =~ "Employeea"

    # The cell of a day off carries the code of the day off ("В" of the KZ codes table), the cell
    # of a working day carries the hours (the first of February 2026 is a Sunday, the second is
    # a working day).
    assert row["d1"] == "В"
    assert row["d2"] == "8"
    assert row["days"] == "20"
    assert row["hours"] == "160"
  end

  test "TP-2 the empty print holds the employees and no cell", ctx do
    {:ok, form, data} =
      TimesheetPrint.empty_data(ctx.a.schema_name, 2026, 2, "ru", %{})

    assert form == "hr_timesheet"
    assert [row] = data["rows"]
    assert row["full_name"] =~ "Employeea"
    assert row["d1"] == ""
    assert row["days"] == ""
    assert row["hours"] == ""
  end

  test "TP-3 the routes answer the printed form", ctx do
    got = hr_call(ctx.a, :get, "/timesheets/2026/2/print", ctx.o)
    assert got.status == 200
    assert get_resp_header(got, "content-type") |> List.first() =~ "application/pdf"
    assert <<"%PDF", _rest::binary>> = got.resp_body

    docx = hr_call(ctx.a, :get, "/timesheets/2026/2/print", ctx.o, %{"format" => "docx"})
    assert docx.status == 200
    assert get_resp_header(docx, "content-type") |> List.first() =~ "wordprocessingml"

    empty =
      hr_call(ctx.a, :get, "/timesheets/print-empty", ctx.o, %{"year" => "2026", "month" => "2"})

    assert empty.status == 200
    assert <<"%PDF", _rest::binary>> = empty.resp_body

    assert hr_call(ctx.a, :get, "/timesheets/2026/2/print", ctx.o, %{"format" => "xls"}).status ==
             422

    assert hr_call(ctx.a, :get, "/timesheets/2026/13/print", ctx.o).status == 422
  end

  test "TP-4 a caller without HrAccess is refused the print of the sheet", ctx do
    # The administrator's catch-all carries no HR access: no built-in role holds `:HrAccess`, so
    # the tenant administrator is refused as well.
    assert hr_call(ctx.a, :get, "/timesheets/2026/2/print", ctx.other, %{}, ["TENANT_ADMIN"]).status ==
             403

    assert hr_call(ctx.b, :get, "/timesheets/2026/2/print", ctx.other, %{}, ["TENANT_ADMIN"]).status ==
             403

    # The grant is per tenant and does not travel: the holder of the granted role of tenant a is
    # refused by tenant b (INV-10).
    assert hr_call(ctx.b, :get, "/timesheets/2026/2/print", ctx.o, %{}, ["TASK_WORKER"]).status ==
             403
  end
end
