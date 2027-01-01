Code.require_file("../org/org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Hr.TimesheetsTest do
  @moduledoc """
  T-4412 (HR slice H6, build task H6-1; design `docs/bp/hr/h6-timesheet.md` 3.1 to 3.3): the time
  register, the month row and the month sheet read.

  Tests: TS-1 the rows are the working cards by full name and the cells come from the calendar, the
  norm is the working days times the hours; TS-2 the first read creates one open month row, the
  second reuses it; TS-3 an order row replaces the calendar kind and an overtime row adds hours
  beside it, the totals follow the codes table flags; TS-4 a correction wins over an order; TS-5
  two different absence kinds on one day are a conflict; TS-6 the two module settings change the
  hours and the rounding, and refuse invalid values; TS-7 a closed month returns its frozen sheet;
  TS-8 an invalid month is refused; TS-9 another tenant never sees the rows (INV-1); TS-10 the two
  types are restricted at install.

  February 2026 has no public holiday in the KZ calendar: 20 working days (Mon 2 Feb is one).
  `async: false`: tenant provisioning switches the sandbox to `:auto`. Invented people only (D-261).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Modules.Hr.Settings
  alias Letflow.Modules.Hr.Timesheets
  alias Letflow.OrgFixture
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4412-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4412-b")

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
    two = card!(a, unit, "Employeeb", "working")
    _candidate = card!(a, unit, "Candidatec", "candidate")
    {:ok, a: a, b: b, one: one, two: two}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4412 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4412-install-trace")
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

  defp record!(t, card, date, kind, source, extra \\ %{}) do
    fv =
      Map.merge(
        %{"employee_card_id" => card, "date" => date, "kind" => kind, "source" => source},
        extra
      )

    entry = %{
      entity_type: "hr_time_record",
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: "t4412:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture, hr module tenant-wide type)
    {:ok, _} = Records.create_record(entry, t.schema_name, ManagedTypes.owner_for!(Hr))
  end

  defp sheet!(t, month \\ 2) do
    {:ok, s} = Timesheets.sheet(t.schema_name, 2026, month, %{actor_id: Ecto.UUID.generate()})
    s
  end

  defp row(s, card), do: Enum.find(s["rows"], &(&1["card_id"] == card))
  defp cell(row, day), do: Enum.at(row["cells"], day - 1)
  defp num(d), do: Decimal.to_string(d, :normal)

  test "TS-1: rows by full name from working cards, cells from the calendar, the norm", ctx do
    s = sheet!(ctx.a)
    assert Enum.map(s["rows"], & &1["card_id"]) == [ctx.one, ctx.two]
    assert s["state"] == "open"
    assert s["norm"]["working_days"] == 20
    assert num(s["norm"]["hours"]) == "160"
    r = row(s, ctx.one)
    assert length(r["cells"]) == 28

    assert %{"kind" => "worked_day", "source" => "calendar"} = c2 = cell(r, 2)
    assert num(c2["hours"]) == "8"
    assert %{"kind" => "day_off", "hours" => nil} = cell(r, 7)
    assert r["totals"]["days"] == 20
    assert num(r["totals"]["hours"]) == "160"
    assert s["warnings"]["calendar_missing"] == false
  end

  test "TS-2: the first read creates one open month row, the second reuses it", ctx do
    first = sheet!(ctx.a)
    second = sheet!(ctx.a)
    assert first["month_id"] == second["month_id"]

    rows =
      Repo.all(from(l in Latest, where: l.entity_type == "hr_timesheet_month"),
        prefix: ctx.a.schema_name
      )

    assert [%{field_values: %{"year" => 2026, "month" => 2, "state" => "open"}}] = rows
    assert sheet!(ctx.a, 3)["month_id"] != first["month_id"]
  end

  test "TS-3: an order row replaces the kind, overtime adds hours; totals follow the flags",
       ctx do
    record!(ctx.a, ctx.one, "2026-02-03", "sick_leave", "order")
    record!(ctx.a, ctx.one, "2026-02-04", "overtime", "order", %{"hours" => "2.5"})
    record!(ctx.a, ctx.one, "2026-02-07", "holiday_work", "order", %{"hours" => "4"})
    r = row(sheet!(ctx.a), ctx.one)

    assert %{"kind" => "sick_leave", "code" => "Б", "hours" => nil} = cell(r, 3)
    assert %{"kind" => "worked_day", "extra" => [%{"kind" => "overtime"} = e]} = cell(r, 4)
    assert num(e["hours"]) == "2.5"
    assert %{"kind" => "day_off", "extra" => [%{"kind" => "holiday_work"}]} = cell(r, 7)
    assert r["totals"]["days"] == 19
    assert num(r["totals"]["hours"]) == "158.5"
    assert r["totals"]["counts"]["sick_leave"] == 1
    # the other employee is untouched
    assert row(sheet!(ctx.a), ctx.two)["totals"]["days"] == 20
  end

  test "TS-4: a correction wins over an order", ctx do
    record!(ctx.a, ctx.one, "2026-02-03", "annual_leave", "order")

    record!(ctx.a, ctx.one, "2026-02-03", "worked_day", "correction", %{
      "hours" => "6",
      "reason" => "came in"
    })

    c = row(sheet!(ctx.a), ctx.one) |> cell(3)
    assert %{"kind" => "worked_day", "source" => "correction", "conflict" => false} = c
    assert num(c["hours"]) == "6"
  end

  test "TS-5: two different absence kinds on one day are a conflict", ctx do
    record!(ctx.a, ctx.one, "2026-02-05", "business_trip", "order")
    record!(ctx.a, ctx.one, "2026-02-05", "annual_leave", "order")
    s = sheet!(ctx.a)
    c = row(s, ctx.one) |> cell(5)
    assert c["conflict"] == true
    assert Enum.sort(c["kinds"]) == ["annual_leave", "business_trip"]
    assert s["warnings"]["conflicts"] == [%{"card_id" => ctx.one, "date" => "2026-02-05"}]
  end

  test "TS-6: the settings change the hours and the rounding and refuse bad values", ctx do
    prefix = ctx.a.schema_name
    assert Decimal.equal?(Settings.hours_per_day(prefix), 8)
    assert Decimal.equal?(Settings.hours_rounding(prefix), Decimal.new("0.01"))

    assert {:ok, _} = Settings.put_hours_per_day(prefix, "6.5")
    assert {:ok, _} = Settings.put_hours_rounding(prefix, "1")
    # the other keys of the row survive
    assert Decimal.equal?(Settings.hours_per_day(prefix), Decimal.new("6.5"))

    s = sheet!(ctx.a)
    assert num(row(s, ctx.one) |> cell(2) |> Map.fetch!("hours")) == "7"
    assert num(s["norm"]["hours"]) == "130"

    for bad <- ["0", "25", "abc", "1.234", nil, "123456789"],
        do: assert({:error, :invalid_hours_per_day} = Settings.put_hours_per_day(prefix, bad))

    assert {:error, :invalid_hours_rounding} = Settings.put_hours_rounding(prefix, "0.3")
    assert num(Timesheets.round_hours(Decimal.new("2.3"), Decimal.new("0.25"))) == "2.25"
  end

  test "TS-7: a closed month returns its frozen sheet", ctx do
    entry = %{
      entity_type: "hr_timesheet_month",
      field_values: %{
        "year" => 2026,
        "month" => 4,
        "state" => "closed",
        "frozen_sheet" => %{"year" => 2026, "month" => 4, "rows" => [], "norm" => %{}}
      },
      actor_id: Ecto.UUID.generate(),
      idempotency_key: "t4412:closed"
    }

    # scope-all: SEC-518-R1 (test fixture, hr module tenant-wide type)
    {:ok, _} = Records.create_record(entry, ctx.a.schema_name, ManagedTypes.owner_for!(Hr))
    s = sheet!(ctx.a, 4)
    assert s["state"] == "closed"
    assert s["rows"] == []
  end

  test "TS-8: an invalid month or year is refused", ctx do
    p = ctx.a.schema_name
    assert {:error, :invalid_month} = Timesheets.sheet(p, 2026, 13)
    assert {:error, :invalid_month} = Timesheets.sheet(p, 2026, 0)
    assert {:error, :invalid_month} = Timesheets.sheet(p, 1999, 2)
    assert {:error, :invalid_month} = Timesheets.sheet(p, "2026", 2)
  end

  test "TS-9: another tenant never sees the rows of this one (INV-1)", ctx do
    record!(ctx.a, ctx.one, "2026-02-03", "sick_leave", "order")
    s = sheet!(ctx.b)
    assert s["rows"] == []
    assert s["month_id"] != sheet!(ctx.a)["month_id"]
  end

  test "TS-10: the two new types are restricted at install", ctx do
    types =
      Repo.all(from(r in "entity_type_restrictions", select: r.entity_type),
        prefix: ctx.a.schema_name
      )

    assert "hr_time_record" in types
    assert "hr_timesheet_month" in types
  end

  # T-5634: the month is closed on the day of the tenant. The database clock is faked for one
  # connection (a `now()` found before `pg_catalog`), so the run day does not decide: at 20:00 UTC on
  # 27 February it is already the 28th, the last day of the month, in Almaty and not in Pago Pago.
  test "T-5634: a month is closed on the day of the tenant, not on the UTC day", ctx do
    actor = %{actor_id: Ecto.UUID.generate()}

    Repo.checkout(fn ->
      Repo.query!("CREATE SCHEMA t5634_clock")

      try do
        Repo.query!("""
        CREATE FUNCTION t5634_clock.now() RETURNS timestamptz LANGUAGE sql STABLE
        AS $$ SELECT timestamptz '2026-02-27 20:00:00+00' $$
        """)

        Repo.query!("SET search_path = t5634_clock, pg_catalog, public")

        timezone!(ctx.a.tenant_id, "Pacific/Pago_Pago")
        assert {:error, :month_not_ended} = Timesheets.close(ctx.a.schema_name, 2026, 2, actor)

        timezone!(ctx.a.tenant_id, "Asia/Almaty")
        assert {:ok, %{"state" => "closed"}} = Timesheets.close(ctx.a.schema_name, 2026, 2, actor)
      after
        Repo.query!("RESET search_path")
        Repo.query!("DROP SCHEMA t5634_clock CASCADE")
      end
    end)
  end

  defp timezone!(tenant_id, zone) do
    Repo.query!(
      "UPDATE tenants SET settings = coalesce(settings, '{}'::jsonb) || $1 WHERE id = $2",
      [%{"timezone" => zone}, Ecto.UUID.dump!(tenant_id)]
    )
  end
end
