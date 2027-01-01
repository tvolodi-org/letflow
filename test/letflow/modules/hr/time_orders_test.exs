Code.require_file("../org/org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Hr.TimeOrdersTest do
  @moduledoc """
  T-4591 (HR slice H6, entity half of build task H6-3; design `docs/bp/hr/h6-timesheet.md` 4.2):
  the three order kinds about working time as plain documents.

  Tests: TO-1 the checks of a work-on-a-day-off order; TO-2 the checks of an overtime order (the
  basis is the consent); TO-3 the checks of a business trip order and its calendar days; TO-4 a
  draft is edited and deleted through the routes and every refusal is a 422 that writes nothing;
  TO-5 approval numbers the order, prints the filled form and a cancelling
  order cancels it; TO-6 another tenant's card is refused (INV-10); TO-7 the empty print of each of
  the three kinds builds a pdf and a docx.

  T-4697 (workflow half): TO-8 an approval writes the time rows (one `holiday_work` row per date and
  employee, one `overtime` row, one `business_trip` row per calendar day) and the cancelling order
  removes them; TO-9 an approval or a cancelling order with a day in a closed month is a 422
  `timesheet_month_closed` that writes and numbers nothing.

  Invented people only (D-261). `async: false`: tenant provisioning switches the sandbox to `:auto`.
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Hr.TimeOrders
  alias Letflow.Modules.Hr.Timesheets
  alias Letflow.OrgFixture
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4591-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4591-b")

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
    officer = user!(a.schema_name)

    # T-4555 (owner D-276 point 1): the HR access is a ROLE permission now (the Chief HR Officer
    # list is gone with the trunk commit 23df6cfa1). The officer's role TASK_WORKER carries the
    # `:HrAccess` permission the tenant administrator granted to it.
    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

    {:ok,
     a: a, b: b, o: officer.id, one: card!(a, unit, "Employeea"), two: card!(a, unit, "Employeeb")}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4591 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4591-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp card!(t, unit, surname) do
    attrs = %{
      "code" => "000#{System.unique_integer([:positive])}",
      "org_unit_id" => unit,
      "surname" => surname,
      "name" => "Testov",
      "gender" => "male",
      "status" => "working"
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

  defp hr_call(ctx, method, path, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: ctx.o,
      tenant_id: ctx.a.tenant_id,
      # The role that carries the `:HrAccess` permission (T-4555, owner D-276 point 1).
      roles: ["TASK_WORKER"]
    })
    |> assign(:scoped_opts, prefix: ctx.a.schema_name)
    |> assign(:trace_id, "t4591-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp draft(kind, ids, body) do
    # today in the K and P series (they restart every year)
    %{
      "kind" => kind,
      "order_date" => Date.to_iso8601(Letflow.HrYearClock.today()),
      "basis" => "Invented basis",
      "employees" => ids,
      "body" => body
    }
  end

  defp create(ctx, attrs),
    do: Orders.create(ctx.a.schema_name, attrs, %{actor_id: Ecto.UUID.generate()})

  # 7 and 8 February 2026 are a Saturday and a Sunday of the KZ calendar, 9 February a Monday.
  defp weekend(ids, dates \\ [%{"date" => "2026-02-07", "hours" => "6"}]),
    do: draft("weekend_work", ids, %{"dates" => dates, "consent" => true})

  defp overtime(ids, hours \\ "2.25"),
    do: draft("overtime", ids, %{"date" => "2026-02-03", "hours" => hours})

  defp trip(ids, from \\ "2026-02-03", to \\ "2026-02-06"),
    do:
      draft("business_trip", ids, %{
        "destination" => "Invented City",
        "purpose" => "Meeting",
        "from" => from,
        "to" => to,
        "daily_rate" => "10 units"
      })

  defp day(date, hours), do: %{"date" => date, "hours" => hours}

  test "TO-1: work on a day off: dates must be days off, hours valid, one date at least", ctx do
    one = [ctx.one]

    assert {:ok, %{"state" => "draft", "series" => "k"}} =
             create(
               ctx,
               weekend([ctx.one, ctx.two], [day("2026-02-07", "6"), day("2026-02-08", "4.5")])
             )

    refused = fn dates, reason -> assert {:error, ^reason} = create(ctx, weekend(one, dates)) end

    refused.([day("2026-02-07", "6"), day("2026-02-09", "4")], :date_is_working_day)
    refused.([day("2026-02-07", "0")], :hours_invalid)
    refused.([day("2026-02-07", "24.5")], :hours_invalid)
    refused.([day("2026-02-07", "1.234")], :hours_invalid)
    refused.([day("2026-02-07", 6)], :hours_invalid)
    refused.([], :dates_required)
    refused.([day("2026-02-07", "2"), day("2026-02-07", "3")], {:field_invalid, "body"})
    refused.([day("nope", "2")], {:field_invalid, "body"})
    refused.("x", {:field_invalid, "body"})

    assert {:error, {:field_invalid, "body"}} =
             create(ctx, draft("weekend_work", one, %{"dates" => [], "extra" => "x"}))
  end

  test "TO-2: overtime: hours with two decimals, one employee, the basis is the consent", ctx do
    one = [ctx.one]
    assert {:ok, %{"series" => "k"}} = create(ctx, overtime(one))
    assert {:error, :hours_invalid} = create(ctx, overtime(one, "0"))
    assert {:error, :hours_invalid} = create(ctx, overtime(one, "2.255"))
    assert {:error, :consent_required} = create(ctx, Map.put(overtime(one), "basis", "  "))
    assert {:error, :consent_required} = create(ctx, Map.delete(overtime(one), "basis"))

    assert {:error, {:field_invalid, "basis"}} =
             create(ctx, Map.put(overtime(one), "basis", String.duplicate("a", 501)))

    assert {:error, :employees_invalid} = create(ctx, overtime([ctx.one, ctx.two]))
  end

  test "TO-3: business trip: period, destination, byte bounds, calendar days", ctx do
    one = [ctx.one]
    assert {:ok, %{"series" => "p", "body" => body}} = create(ctx, trip(one))
    assert TimeOrders.trip_calendar_days(body) == 4
    assert {:error, :period_invalid} = create(ctx, trip(one, "2026-02-06", "2026-02-03"))
    assert {:error, {:field_invalid, "body"}} = create(ctx, trip(one, "nope", "2026-02-04"))

    assert {:error, :destination_required} =
             create(
               ctx,
               draft("business_trip", one, %{"from" => "2026-02-03", "to" => "2026-02-04"})
             )

    long = put_in(trip(one), ["body", "purpose"], String.duplicate("a", 501))
    assert {:error, {:field_invalid, "body"}} = create(ctx, long)
  end

  test "TO-4: a draft is edited and deleted; a refusal is a 422 and writes nothing", ctx do
    created = hr_call(ctx, :post, "/orders", overtime([ctx.one]))
    assert created.status == 201
    id = Jason.decode!(created.resp_body)["record_id"]

    refused = hr_call(ctx, :patch, "/orders/#{id}", %{"body" => %{"date" => "2026-02-03"}})
    assert refused.status == 422
    assert Jason.decode!(refused.resp_body)["detail"] == "hours_invalid"

    blank = hr_call(ctx, :patch, "/orders/#{id}", %{"basis" => " "})
    assert Jason.decode!(blank.resp_body)["detail"] == "consent_required"

    edited =
      hr_call(ctx, :patch, "/orders/#{id}", %{"body" => %{"date" => "2026-02-04", "hours" => "3"}})

    assert edited.status == 200
    assert Jason.decode!(edited.resp_body)["body"]["hours"] == "3"
    assert hr_call(ctx, :delete, "/orders/#{id}").status == 204
    assert hr_call(ctx, :get, "/orders/#{id}").status == 404

    for {attrs, code} <- [
          {weekend([ctx.one], [day("2026-02-09", "4")]), "date_is_working_day"},
          {weekend([ctx.one], []), "dates_required"},
          {trip([ctx.one], "2026-02-06", "2026-02-03"), "period_invalid"},
          {draft("business_trip", [ctx.one], %{}), "destination_required"}
        ] do
      conn = hr_call(ctx, :post, "/orders", attrs)
      assert conn.status == 422
      assert Jason.decode!(conn.resp_body)["detail"] == code
    end

    assert Jason.decode!(hr_call(ctx, :get, "/orders").resp_body)["items"] == []
  end

  test "TO-5: approval numbers the order; print and cancel", ctx do
    for {attrs, text} <- [
          {weekend([ctx.one, ctx.two]), "07.02.2026"},
          {overtime([ctx.one]), "2.25"},
          {trip([ctx.one]), "Invented City"}
        ] do
      {:ok, order} = create(ctx, attrs)
      id = order["record_id"]
      approved = hr_call(ctx, :post, "/orders/#{id}/approve")
      assert approved.status == 200
      assert is_binary(Jason.decode!(approved.resp_body)["number"])

      conn = hr_call(ctx, :post, "/orders/#{id}/print", %{}, %{"format" => "docx"})
      assert conn.status == 200
      {:ok, files} = :zip.unzip(conn.resp_body, [:memory])
      {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
      assert xml =~ text
      assert xml =~ "Employeea"
      if attrs["kind"] == "business_trip", do: assert(xml =~ "10 units")

      cancel =
        hr_call(ctx, :post, "/orders/#{id}/cancel", %{
          "order_date" => "2026-06-15",
          "reason" => "Invented",
          "basis" => "Invented"
        })

      assert cancel.status == 201
      cancel_id = Jason.decode!(cancel.resp_body)["record_id"]
      assert hr_call(ctx, :post, "/orders/#{cancel_id}/approve").status == 200
      assert {:ok, %{"state" => "cancelled"}} = Orders.get(ctx.a.schema_name, id)
    end

    query = from(r in Latest, where: r.entity_type == "hr_time_record" and not r.deleted)
    assert Repo.all(query, prefix: ctx.a.schema_name) == []
  end

  defp time_rows(ctx) do
    from(r in Latest, where: r.entity_type == "hr_time_record" and not r.deleted)
    |> Repo.all(prefix: ctx.a.schema_name)
    |> Enum.map(& &1.field_values)
  end

  defp approve!(ctx, attrs) do
    {:ok, order} = create(ctx, attrs)
    id = order["record_id"]
    assert hr_call(ctx, :post, "/orders/#{id}/approve").status == 200
    id
  end

  defp cancel_draft!(ctx, id) do
    cancel =
      hr_call(ctx, :post, "/orders/#{id}/cancel", %{
        "order_date" => "2026-06-15",
        "reason" => "Invented",
        "basis" => "Invented"
      })

    assert cancel.status == 201
    Jason.decode!(cancel.resp_body)["record_id"]
  end

  test "TO-8: approval writes the time rows and the cancelling order removes them", ctx do
    w =
      approve!(
        ctx,
        weekend([ctx.one, ctx.two], [day("2026-02-07", "6"), day("2026-02-08", "4.5")])
      )

    rows = time_rows(ctx)
    assert length(rows) == 4
    assert Enum.all?(rows, &(&1["kind"] == "holiday_work" and &1["order_id"] == w))

    assert Enum.sort(Enum.map(rows, & &1["date"])) ==
             ~w(2026-02-07 2026-02-07 2026-02-08 2026-02-08)

    o = approve!(ctx, overtime([ctx.one]))
    t = approve!(ctx, trip([ctx.one]))
    rows = time_rows(ctx)

    assert [%{"hours" => "2.25", "date" => "2026-02-03"}] =
             Enum.filter(rows, &(&1["order_id"] == o))

    trip_rows = Enum.filter(rows, &(&1["order_id"] == t))

    assert Enum.map(trip_rows, & &1["date"]) |> Enum.sort() ==
             ~w(2026-02-03 2026-02-04 2026-02-05 2026-02-06)

    assert Enum.all?(
             trip_rows,
             &(&1["kind"] == "business_trip" and not Map.has_key?(&1, "hours"))
           )

    c = cancel_draft!(ctx, t)
    assert hr_call(ctx, :post, "/orders/#{c}/approve").status == 200
    assert Enum.filter(time_rows(ctx), &(&1["order_id"] == t)) == []
    assert length(time_rows(ctx)) == 5
  end

  test "TO-9: a day in a closed month refuses the approval and the cancelling order", ctx do
    {:ok, order} = create(ctx, overtime([ctx.one]))
    id = order["record_id"]

    close = fn ->
      Timesheets.close(ctx.a.schema_name, 2026, 2, %{actor_id: ctx.o, today: ~D[2026-03-05]})
    end

    assert {:ok, _} = close.()
    refused = hr_call(ctx, :post, "/orders/#{id}/approve")
    assert refused.status == 422
    assert Jason.decode!(refused.resp_body)["detail"] == "timesheet_month_closed"
    assert {:ok, %{"state" => "draft"}} = Orders.get(ctx.a.schema_name, id)
    assert time_rows(ctx) == []

    assert {:ok, _} =
             Timesheets.reopen(ctx.a.schema_name, 2026, 2, %{"reason" => "Invented"}, %{
               actor_id: ctx.o
             })

    assert hr_call(ctx, :post, "/orders/#{id}/approve").status == 200
    c = cancel_draft!(ctx, id)

    # the month closes only when every kind used in it has a code
    {:ok, _} =
      Letflow.TimeCodes.put_row(
        ctx.a.schema_name,
        "overtime",
        %{"code" => "ОТ", "legend" => "Overtime"},
        %{
          user_id: ctx.o
        }
      )

    assert {:ok, _} = close.()
    refused = hr_call(ctx, :post, "/orders/#{c}/approve")
    assert refused.status == 422
    assert Jason.decode!(refused.resp_body)["detail"] == "timesheet_month_closed"
    assert length(time_rows(ctx)) == 1
    assert {:ok, %{"state" => "approved"}} = Orders.get(ctx.a.schema_name, id)
  end

  test "TO-7: the empty print of each of the three kinds builds a pdf and a docx", ctx do
    for kind <- ~w(weekend_work overtime business_trip), format <- ["pdf", "docx"] do
      conn = hr_call(ctx, :get, "/orders/print-empty", %{}, %{"kind" => kind, "format" => format})
      assert conn.status == 200
      assert byte_size(conn.resp_body) > 0
    end
  end

  test "TO-6: a card of another tenant is refused (INV-10)", ctx do
    foreign = card!(ctx.b, OrgFixture.unit_id!(ctx.b.schema_name, "U-B"), "Foreigna")

    for attrs <- [weekend([foreign]), overtime([foreign]), trip([foreign])] do
      assert {:error, :employees_invalid} = create(ctx, attrs)
    end
  end
end
