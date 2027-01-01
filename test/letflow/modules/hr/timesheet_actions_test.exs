Code.require_file("../org/org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Hr.TimesheetActionsTest do
  @moduledoc """
  T-4413 (HR slice H6, build task H6-2; design `docs/bp/hr/h6-timesheet.md` 4.1): corrections, close
  with the frozen sheet, reopen, history, the six month routes, `record_order_days/3` and its
  reversal.

  Tests: TA-1 a correction wins, replaces the same cell and moves the totals; TA-2 the refusals of a
  correction (reason, day outside employment, hours); TA-3 removing a correction; TA-4 close freezes
  the sheet and a closed month refuses changes; TA-5 the close refusals (month not ended, conflict,
  kind without code); TA-6 reopen needs a reason and leaves it in the history; TA-7 the order days
  writer, its reversal and the closed-month refusal; TA-8 the routes; TA-9 no HrAccess is refused the
  same for a real and an unknown id; TA-10 another tenant (INV-10); TA-11 the cell carries the id of its
  own correction (the screen of the officer removes it with that id).

  Invented people only (D-261). `async: false`: tenant provisioning switches the sandbox to `:auto`.
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Api.TenantGrants
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Hr.Timesheets
  alias Letflow.OrgFixture
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])
  @early ~D[2026-02-10]
  @late ~D[2026-03-01]

  # T-4555 (owner D-276 point 1): the HR access is a ROLE permission now. The officer holds TASK_WORKER,
  # which the tenant administrator granted `:HrAccess` to; the tenant administrator himself holds no grant
  # (the HR permission is not part of any catch-all).
  @officer_roles ["TASK_WORKER"]
  @other_roles ["TENANT_ADMIN"]

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4413-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4413-b")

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
    candidate = card!(a, unit, "Candidatec", "candidate")
    officer = user!(a.schema_name)

    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

    officer_b = user!(b.schema_name)

    {:ok, _} =
      TenantGrants.put_role(b.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer_b.id})

    {:ok,
     a: a,
     b: b,
     one: one,
     two: two,
     cand: candidate,
     o: officer.id,
     ob: officer_b.id,
     other: user!(a.schema_name).id}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4413 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4413-install-trace")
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
      "username" => "hrofficer#{n}",
      "email" => "hrofficer#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  defp hr_call(t, method, path, user_id, body \\ %{}),
    do: hr_call_as(t, method, path, user_id, @officer_roles, body)

  defp hr_call_as(t, method, path, user_id, roles, body \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, %{})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4413-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)
  defp opts, do: %{actor_id: Ecto.UUID.generate(), today: @late}

  defp corr(card, date, kind, hours, reason \\ "came in"),
    do: %{"card_id" => card, "date" => date, "kind" => kind, "hours" => hours, "reason" => reason}

  defp correct!(t, attrs) do
    {:ok, c} = Timesheets.correct(t.schema_name, 2026, 2, attrs, opts())
    c
  end

  test "TA-11 the sheet names the kinds a correction may give hours to", %{a: a} do
    kinds = sheet!(a)["hour_kinds"]
    assert "worked_day" in kinds and "overtime" in kinds and "holiday_work" in kinds
    refute "sick_leave" in kinds
  end

  defp sheet!(t, month \\ 2) do
    {:ok, s} = Timesheets.sheet(t.schema_name, 2026, month, %{actor_id: Ecto.UUID.generate()})
    s
  end

  defp row(s, card), do: Enum.find(s["rows"], &(&1["card_id"] == card))
  defp cell(row, day), do: Enum.at(row["cells"], day - 1)
  defp num(d), do: Decimal.to_string(Decimal.new(to_string(d)), :normal)

  test "TA-1: a correction wins over the calendar, replaces the same cell, moves the totals",
       ctx do
    c = correct!(ctx.a, corr(ctx.one, "2026-02-03", "sick_leave", nil, "doctor's note"))
    assert c["kind"] == "sick_leave"
    r = row(sheet!(ctx.a), ctx.one)
    assert %{"kind" => "sick_leave", "code" => "Б", "source" => "correction"} = cell(r, 3)
    assert r["totals"]["days"] == 19

    correct!(ctx.a, corr(ctx.one, "2026-02-03", "worked_day", "6"))
    r = row(sheet!(ctx.a), ctx.one)
    assert %{"kind" => "worked_day", "source" => "correction"} = c3 = cell(r, 3)
    assert num(c3["hours"]) == "6"
    assert num(r["totals"]["hours"]) == "158"

    rows =
      Repo.all(
        from(l in Latest,
          where: l.entity_type == "hr_time_record" and l.record_id == ^c["id"]
        ),
        prefix: ctx.a.schema_name
      )

    assert [%{field_values: %{"kind" => "worked_day"}}] = rows
    {:ok, %{"items" => items}} = Timesheets.history(ctx.a.schema_name, 2026, 2)

    assert [%{"event" => "correction", "old" => nil}, %{"old" => %{"kind" => "sick_leave"}}] =
             items
  end

  test "TA-2: the refusals of a correction write nothing", ctx do
    p = ctx.a.schema_name
    put = fn attrs -> Timesheets.correct(p, 2026, 2, attrs, opts()) end

    assert {:error, :reason_required} = put.(corr(ctx.one, "2026-02-03", "worked_day", "6", "  "))

    assert {:error, :reason_required} =
             put.(Map.delete(corr(ctx.one, "2026-02-03", "worked_day", "6"), "reason"))

    assert {:error, :reason_too_long} =
             put.(corr(ctx.one, "2026-02-03", "worked_day", "6", String.duplicate("x", 501)))

    assert {:error, :reason_too_long} =
             put.(corr(ctx.one, "2026-02-03", "worked_day", "6", String.duplicate("x", 5000)))

    assert {:error, :day_outside_employment} =
             put.(corr(ctx.cand, "2026-02-03", "worked_day", "6"))

    assert {:error, {:field_invalid, "date"}} =
             put.(corr(ctx.one, "2026-03-03", "worked_day", "6"))

    assert {:error, {:field_invalid, "date"}} = put.(corr(ctx.one, "nope", "worked_day", "6"))

    assert {:error, {:field_invalid, "card_id"}} =
             put.(corr("x", "2026-02-03", "worked_day", "6"))

    assert {:error, {:field_invalid, "kind"}} = put.(corr(ctx.one, "2026-02-03", "dancing", "6"))
    assert {:error, :hours_invalid} = put.(corr(ctx.one, "2026-02-03", "worked_day", "25"))
    assert {:error, :hours_invalid} = put.(corr(ctx.one, "2026-02-03", "worked_day", "-1"))
    assert {:error, :hours_invalid} = put.(corr(ctx.one, "2026-02-03", "worked_day", "abc"))
    # a kind that takes no hours
    assert {:error, :hours_invalid} = put.(corr(ctx.one, "2026-02-03", "sick_leave", "4"))

    # all kinds of one day together: 20 hours of overtime plus a 6 hour correction
    {:ok, 1} =
      Timesheets.record_order_days(p, Ecto.UUID.generate(), [
        %{card_id: ctx.one, date: ~D[2026-02-04], kind: "overtime", hours: "20"}
      ])

    assert {:error, :hours_invalid} = put.(corr(ctx.one, "2026-02-04", "worked_day", "6"))
    assert row(sheet!(ctx.a), ctx.one)["totals"]["days"] == 20
    assert {:ok, %{"items" => []}} = Timesheets.history(p, 2026, 2)
    assert {:error, :invalid_month} = Timesheets.correct(p, 2026, 13, %{}, opts())
  end

  test "TA-3: removing a correction computes the cell again; another id is not found", ctx do
    p = ctx.a.schema_name
    c = correct!(ctx.a, corr(ctx.one, "2026-02-03", "sick_leave", nil))
    assert :ok = Timesheets.uncorrect(p, 2026, 2, c["id"], opts())

    assert %{"kind" => "worked_day", "source" => "calendar"} =
             row(sheet!(ctx.a), ctx.one) |> cell(3)

    assert {:error, :not_found} = Timesheets.uncorrect(p, 2026, 2, c["id"], opts())
    assert {:error, :not_found} = Timesheets.uncorrect(p, 2026, 2, "nope", opts())

    # an order row is not a correction, and a correction of another month is not of this one
    {:ok, 1} =
      Timesheets.record_order_days(p, Ecto.UUID.generate(), [
        %{card_id: ctx.one, date: ~D[2026-02-05], kind: "sick_leave"}
      ])

    [%{record_id: oid}] =
      Repo.all(
        from(l in Latest, where: l.entity_type == "hr_time_record" and not l.deleted),
        prefix: p
      )

    assert {:error, :not_found} = Timesheets.uncorrect(p, 2026, 2, oid, opts())

    {:ok, c2} =
      Timesheets.correct(p, 2026, 3, corr(ctx.one, "2026-03-03", "sick_leave", nil), opts())

    assert {:error, :not_found} = Timesheets.uncorrect(p, 2026, 2, c2["id"], opts())
    {:ok, %{"items" => items}} = Timesheets.history(p, 2026, 2)
    assert Enum.map(items, & &1["event"]) == ["correction", "correction_removed"]
  end

  test "TA-4: close freezes the sheet and a closed month refuses changes", ctx do
    p = ctx.a.schema_name
    c = correct!(ctx.a, corr(ctx.one, "2026-02-03", "sick_leave", nil))
    assert {:ok, closed} = Timesheets.close(p, 2026, 2, opts())
    assert closed["state"] == "closed"
    assert row(closed, ctx.one) |> cell(3) |> Map.get("code") == "Б"

    # the month row carries the snapshot and who closed it
    [m] = Repo.all(from(l in Latest, where: l.entity_type == "hr_timesheet_month"), prefix: p)
    assert m.field_values["state"] == "closed"
    assert m.field_values["codes_snapshot"]["sick_leave"]["code"] == "Б"
    assert m.field_values["closed_by"]

    # a later record does not move the frozen sheet
    {:ok, 1} =
      Timesheets.record_order_days(p, Ecto.UUID.generate(), [
        %{card_id: ctx.two, date: ~D[2026-03-04], kind: "sick_leave"}
      ])

    assert row(sheet!(ctx.a), ctx.one) |> cell(3) |> Map.get("kind") == "sick_leave"

    assert {:error, :timesheet_month_closed} =
             Timesheets.correct(
               p,
               2026,
               2,
               corr(ctx.one, "2026-02-04", "worked_day", "6"),
               opts()
             )

    assert {:error, :timesheet_month_closed} = Timesheets.uncorrect(p, 2026, 2, c["id"], opts())
    assert {:error, :timesheet_month_closed} = Timesheets.close(p, 2026, 2, opts())

    assert {:error, :timesheet_month_closed} =
             Timesheets.record_order_days(p, Ecto.UUID.generate(), [
               %{card_id: ctx.one, date: ~D[2026-02-09], kind: "annual_leave"}
             ])
  end

  test "TA-5: the refusals of a close", ctx do
    p = ctx.a.schema_name
    assert {:error, :month_not_ended} = Timesheets.close(p, 2026, 2, %{opts() | today: @early})

    assert {:ok, _} =
             Timesheets.close(p, 2026, 2, %{opts() | today: ~D[2026-02-28]})
             |> then(&reopen_ok(&1, p))

    # a conflict names the employee and the day
    Timesheets.record_order_days(p, Ecto.UUID.generate(), [
      %{card_id: ctx.one, date: ~D[2026-03-05], kind: "business_trip"}
    ])

    Timesheets.record_order_days(p, Ecto.UUID.generate(), [
      %{card_id: ctx.one, date: ~D[2026-03-05], kind: "annual_leave"}
    ])

    assert {:error, {:timesheet_conflict, [%{"card_id" => c, "date" => "2026-03-05"}]}} =
             Timesheets.close(p, 2026, 3, %{opts() | today: ~D[2026-04-01]})

    assert c == ctx.one

    # a kind of the month with no code
    correct =
      Timesheets.correct(p, 2026, 4, corr(ctx.two, "2026-04-06", "study_leave", nil), opts())

    assert {:ok, _} = correct

    assert {:error, {:time_code_missing, ["study_leave"]}} =
             Timesheets.close(p, 2026, 4, %{opts() | today: ~D[2026-05-01]})

    # the month is still open after every refusal
    assert sheet!(ctx.a, 4)["state"] == "open"
  end

  defp reopen_ok({:ok, _}, p) do
    {:ok, s} = Timesheets.reopen(p, 2026, 2, %{"reason" => "cleanup"}, opts())
    {:ok, s}
  end

  test "TA-6: reopen needs a reason; the history keeps close and reopen", ctx do
    p = ctx.a.schema_name
    assert {:error, :month_not_closed} = Timesheets.reopen(p, 2026, 2, %{"reason" => "x"}, opts())
    {:ok, _} = Timesheets.close(p, 2026, 2, opts())
    assert {:error, :reason_required} = Timesheets.reopen(p, 2026, 2, %{}, opts())
    assert {:error, :reason_required} = Timesheets.reopen(p, 2026, 2, %{"reason" => " "}, opts())
    assert sheet!(ctx.a)["state"] == "closed"

    assert {:ok, %{"state" => "open"}} =
             Timesheets.reopen(p, 2026, 2, %{"reason" => "wrong day"}, opts())

    assert {:ok, _} =
             Timesheets.correct(
               p,
               2026,
               2,
               corr(ctx.one, "2026-02-04", "worked_day", "7"),
               opts()
             )

    {:ok, %{"items" => items}} = Timesheets.history(p, 2026, 2)
    assert Enum.map(items, & &1["event"]) == ["close", "reopen", "correction"]
    assert Enum.at(items, 1)["reason"] == "wrong day"
    assert Enum.all?(items, &(&1["actor_id"] && &1["at"]))
  end

  test "TA-7: the order days writer, its reversal, and the same call twice", ctx do
    p = ctx.a.schema_name
    order = Ecto.UUID.generate()

    days = [
      %{card_id: ctx.one, date: ~D[2026-02-09], kind: "annual_leave"},
      %{card_id: ctx.one, date: ~D[2026-02-10], kind: "annual_leave"}
    ]

    assert {:ok, 2} = Timesheets.record_order_days(p, order, days)
    assert {:ok, 2} = Timesheets.record_order_days(p, order, days)
    r = row(sheet!(ctx.a), ctx.one)
    assert %{"kind" => "annual_leave", "code" => "О", "source" => "order"} = cell(r, 9)
    assert r["totals"]["days"] == 18

    assert {:ok, 2} = Timesheets.reverse_order_days(p, order)
    assert {:ok, 0} = Timesheets.reverse_order_days(p, order)
    assert row(sheet!(ctx.a), ctx.one)["totals"]["days"] == 20

    # a closed month refuses the reversal too
    # (a reversed order's idempotency keys stay spent, so a second order carries the rows)
    order2 = Ecto.UUID.generate()
    assert {:ok, 2} = Timesheets.record_order_days(p, order2, days)
    {:ok, _} = Timesheets.close(p, 2026, 2, opts())
    assert {:error, :timesheet_month_closed} = Timesheets.reverse_order_days(p, order2)
  end

  test "TA-8: the routes: sheet, correct, remove, close, reopen, history", ctx do
    %{a: a, o: o, one: one} = ctx
    base = "/timesheets/2026/2"
    got = hr_call(a, :get, base, o)
    assert got.status == 200
    assert body_of(got)["state"] == "open"

    made =
      hr_call(a, :post, base <> "/corrections", o, corr(one, "2026-02-03", "sick_leave", nil))

    assert made.status == 201
    id = body_of(made)["id"]
    assert hr_call(a, :delete, base <> "/corrections/#{id}", o).status == 204
    assert hr_call(a, :delete, base <> "/corrections/#{id}", o).status == 404

    bad =
      hr_call(a, :post, base <> "/corrections", o, corr(one, "2026-02-03", "sick_leave", nil, ""))

    assert bad.status == 422
    assert bad.resp_body =~ "reason_required"

    assert hr_call(a, :post, base <> "/close", o).status == 200

    refused =
      hr_call(a, :post, base <> "/corrections", o, corr(one, "2026-02-03", "sick_leave", nil))

    assert refused.status == 422 and refused.resp_body =~ "timesheet_month_closed"
    assert hr_call(a, :post, base <> "/reopen", o, %{}).status == 422
    assert hr_call(a, :post, base <> "/reopen", o, %{"reason" => "fix"}).status == 200
    items = body_of(hr_call(a, :get, base <> "/history", o))["items"]

    assert Enum.map(items, & &1["event"]) == [
             "correction",
             "correction_removed",
             "close",
             "reopen"
           ]

    # every line names its actor, so the screen does not show the raw id (owner checklist 5)
    name = Repo.get!(User, o, prefix: a.schema_name).display_name
    assert Enum.map(items, & &1["actor_display_name"]) == List.duplicate(name, 4)

    assert hr_call(a, :get, "/timesheets/2026/13", o).status == 422
    assert hr_call(a, :get, "/timesheets/20x6/2", o).status == 422
  end

  test "TA-9: no HrAccess is refused the same for a real and an unknown id", ctx do
    %{a: a, o: o, one: one, other: other} = ctx
    c = correct!(a, corr(one, "2026-02-03", "sick_leave", nil))

    real =
      hr_call_as(
        a,
        :delete,
        "/timesheets/2026/2/corrections/#{c["id"]}",
        other,
        @other_roles
      )

    unknown =
      hr_call_as(
        a,
        :delete,
        "/timesheets/2026/2/corrections/#{Ecto.UUID.generate()}",
        other,
        @other_roles
      )

    assert real.status == 403 and unknown.status == 403
    assert hr_call_as(a, :get, "/timesheets/2026/2", other, @other_roles).status == 403
    assert hr_call_as(a, :post, "/timesheets/2026/2/close", other, @other_roles).status == 403

    assert hr_call_as(a, :post, "/timesheets/2026/2/reopen", other, @other_roles, %{
             "reason" => "x"
           }).status == 403

    assert hr_call_as(a, :get, "/timesheets/2026/2/history", other, @other_roles).status == 403

    assert hr_call_as(
             a,
             :post,
             "/timesheets/2026/2/corrections",
             other,
             @other_roles,
             corr(one, "2026-02-03", "worked_day", "1")
           ).status == 403

    assert row(sheet!(a), one) |> cell(3) |> Map.get("kind") == "sick_leave"
    assert body_of(hr_call(a, :get, "/timesheets/2026/2", o))["state"] == "open"
  end

  test "TA-10: another tenant never reads or changes the month (INV-10)", ctx do
    %{a: a, b: b, ob: ob, one: one} = ctx
    c = correct!(a, corr(one, "2026-02-03", "sick_leave", nil))
    assert hr_call(b, :delete, "/timesheets/2026/2/corrections/#{c["id"]}", ob).status == 404
    assert body_of(hr_call(b, :get, "/timesheets/2026/2", ob))["rows"] == []

    # a card of tenant A is not a row of tenant B, and a tenant_id in the body is never read
    foreign = corr(one, "2026-02-03", "sick_leave", nil) |> Map.put("tenant_id", a.tenant_id)
    assert hr_call(b, :post, "/timesheets/2026/2/corrections", ob, foreign).status == 422
    assert row(sheet!(a), one) |> cell(3) |> Map.get("source") == "correction"
    assert sheet!(b)["month_id"] != sheet!(a)["month_id"]
  end

  test "TA-11: the cell carries the id of its own correction, and that id removes it", ctx do
    %{a: a, one: one} = ctx
    c = correct!(a, corr(one, "2026-02-03", "sick_leave", nil, "doctor's note"))
    r = row(sheet!(a), one)
    assert %{"correction_id" => id, "source" => "correction"} = cell(r, 3)
    assert id == c["id"]

    # a cell of another day carries no id: the id of one cell never names another
    assert %{"correction_id" => nil, "source" => "calendar"} = cell(r, 4)

    assert :ok = Timesheets.uncorrect(a.schema_name, 2026, 2, id, opts())
    r = row(sheet!(a), one)
    assert %{"source" => "calendar", "correction_id" => nil, "kind" => "worked_day"} = cell(r, 3)
  end
end
