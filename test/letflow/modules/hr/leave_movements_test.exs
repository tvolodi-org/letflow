defmodule Letflow.Modules.Hr.LeaveMovementsTest do
  @moduledoc """
  T-4458 (HR H5-3, `docs/bp/hr/h5-vacation.md` sections 3 and 8): the register of the leave
  balance — the `taken` movement of an approved annual-leave order, the `returned` movement of
  its cancelling order, the correction (R7) and the plain read of the stored balance. Invented
  people only (D-261). `async: false` (tenant provisioning).

  The officer holds the HR permission the NORMAL way (T-4555, owner D-276 point 1, 14 Dec 2026):
  the tenant administrator grants a role the permission through the tenant overlay and every
  user who holds that role gets the HR data. There is no Chief HR Officer list any more.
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
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  # The role that carries the HR permission in these tenants (T-4555): a plain tenant role, so
  # the grant is the normal per-role overlay and not an administrator's catch-all.
  @officer_role :TASK_WORKER

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4458-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4458-b")

    on_exit(fn ->
      for t <- [a, b] do
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
      end
    end)

    [o, ob] =
      for t <- [a, b] do
        {:ok, _} = EventTypes.seed!(t.schema_name)
        assert install(t.tenant_id, "org").status == 201
        assert install(t.tenant_id, "hr").status == 201
        officer = user!(t.schema_name)

        # T-4555 (owner D-276 point 1, 14 Dec 2026): the HR access follows the normal model --
        # the tenant administrator grants a ROLE the permission and every user who holds that role
        # gets the HR data. There is no Chief HR Officer list any more.
        {:ok, _} =
          TenantGrants.put_role(t.schema_name, @officer_role, ["HrAccess"], %{user_id: officer.id})

        officer.id
      end

    emp = card!(a.schema_name, "working")
    for c <- [emp], do: assignment!(a.schema_name, c, "2026-01-15")

    {:ok, a: a, b: b, o: o, ob: ob, emp: emp, other: user!(a.schema_name).id}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4458 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4458-install-trace")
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

  defp card!(schema, status) do
    n = System.unique_integer([:positive])

    fv = %{
      "org_employee_id" => org_employee!(schema),
      "surname" => "Testov#{n}",
      "name" => "Aman",
      "gender" => "male",
      "status" => status
    }

    attrs = %{
      entity_type: "hr_employee_card",
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented card)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, ManagedTypes.owner_for!(Hr))
    r.record_id
  end

  defp org_employee!(schema) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end
    bin = String.pad_leading("#{n}", 12, "1")

    {:ok, le} =
      Org.create_legal_entity(
        schema,
        %{"code" => "LE#{n}", "name" => "Co #{n}", "bin" => bin},
        o.()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => le["record_id"]},
        o.()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => "Unit",
          "legal_entity_id" => le["record_id"],
          "site_id" => site["record_id"]
        },
        o.()
      )

    {:ok, emp} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit["record_id"]
        },
        o.()
      )

    emp["record_id"]
  end

  defp hr_call(t, method, path, user_id, body \\ %{}) do
    hr_call_as(t, method, path, user_id, @officer_role, body)
  end

  # The same call with the caller's own roles: the granted role reaches the route, a role
  # without the grant does not (T-4555 R-2 and R-3: a tenant administrator gets no HR access
  # by catch-all).
  defp hr_call_as(t, method, path, user_id, role, body) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: [to_string(role)]})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4458-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp put!(schema, type, fv) do
    attrs = %{
      entity_type: type,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented record)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, ManagedTypes.owner_for!(Hr))
    r.record_id
  end

  defp assignment!(schema, emp, from_date) do
    put!(schema, "hr_assignment", %{
      "employee_id" => emp,
      "unit_id" => Ecto.UUID.generate(),
      "position_id" => Ecto.UUID.generate(),
      "from_date" => from_date,
      "opening_order_id" => Ecto.UUID.generate()
    })
  end

  defp count(t, type) do
    Repo.aggregate(from(r in Latest, where: r.entity_type == ^type), :count,
      prefix: t.schema_name
    )
  end

  # 2026-05-01 is a public holiday of KZ inside the span: 7 calendar days, 6 counted.
  defp app_body(emp, extra) do
    Map.merge(
      %{
        "employee_id" => emp,
        "application_date" => "2026-04-10",
        "leave_type" => "annual_leave",
        "date_from" => "2026-04-29",
        "date_to" => "2026-05-05"
      },
      extra
    )
  end

  defp apply!(t, o, emp, extra) do
    created = hr_call(t, :post, "/leave-applications", o, app_body(emp, extra))
    assert created.status == 201, created.resp_body
    body_of(created)
  end

  defp approved_app!(t, o, emp, extra \\ %{}) do
    id = apply!(t, o, emp, extra)["record_id"]
    done = hr_call(t, :post, "/leave-applications/#{id}/approve", o)
    assert done.status == 200, done.resp_body
    body_of(done)
  end

  defp order!(t, o, emp, app_id, extra \\ %{}) do
    created =
      hr_call(t, :post, "/orders", o, %{
        "kind" => "leave",
        "order_date" => "2026-04-12",
        "basis" => "Application",
        "employees" => [emp],
        "body" => Map.merge(%{"application_id" => app_id}, extra)
      })

    assert created.status == 201, created.resp_body
    body_of(created)
  end

  defp approve(t, o, order), do: hr_call(t, :post, "/orders/#{order["record_id"]}/approve", o)

  defp refused(conn, code) do
    assert conn.status == 422, "#{conn.status} #{conn.resp_body}"
    assert conn.resp_body =~ code
  end

  defp balance(t, o, emp), do: hr_call(t, :get, "/employees/#{emp}/leave-balance", o)

  defp correct(t, o, emp, body),
    do: hr_call(t, :post, "/employees/#{emp}/leave-balance/corrections", o, body)

  test "B-1 the stored balance of a card is the sum of its movements; a correction is one of them",
       %{a: a, o: o, emp: emp} do
    empty = balance(a, o, emp)
    assert empty.status == 200, empty.resp_body
    assert %{"employee_card_id" => ^emp, "balance" => "0.00", "movements" => []} = body_of(empty)

    today = Date.utc_today()

    created =
      correct(a, o, emp, %{"days" => "1.5", "reason" => "the opening balance of the tenant"})

    assert created.status == 201, created.resp_body
    movement = body_of(created)
    assert movement["kind"] == "correction"
    assert movement["source"] == "correction"
    assert movement["days"] == "1.50"
    assert movement["reason"] == "the opening balance of the tenant"
    assert movement["date"] in [Date.to_iso8601(today), Date.to_iso8601(Date.add(today, 1))]

    read = body_of(balance(a, o, emp))
    assert read["balance"] == "1.50"
    assert [%{"kind" => "correction", "days" => "1.50", "id" => id}] = read["movements"]
    assert id == movement["id"]
    assert count(a, "hr_leave_movement") == 1
  end

  test "B-1b the date of a correction and the default as_of are the day of the tenant, not of the server",
       %{a: a, o: o, emp: emp} do
    day = Date.to_iso8601(Letflow.OtherDayZone.set!(a.tenant_id))
    refute day == Date.to_iso8601(Date.utc_today())

    created = correct(a, o, emp, %{"days" => "1.5", "reason" => "the opening balance"})
    assert created.status == 201, created.resp_body
    assert body_of(created)["date"] == day

    assert body_of(balance(a, o, emp))["as_of"] == day
  end

  test "B-2 R7: a correction needs a reason and a days value that is neither zero nor too exact",
       %{a: a, o: o, emp: emp} do
    for {body, code} <- [
          {%{"days" => "1.5"}, "reason_required"},
          {%{"days" => "1.5", "reason" => "   "}, "reason_required"},
          {%{"days" => "1.5", "reason" => String.duplicate("x", 600)}, "reason_too_long"},
          {%{"days" => "0", "reason" => "zero"}, "days_invalid"},
          {%{"days" => "0.00", "reason" => "zero"}, "days_invalid"},
          {%{"days" => "1.234", "reason" => "too exact"}, "days_invalid"},
          {%{"days" => "abc", "reason" => "not a number"}, "days_invalid"},
          # a NaN and the infinities are not days: a NaN has no order and the comparison of it
          # raises, so the route must refuse it with the typed error, never a 500 (INV-8)
          {%{"days" => "NaN", "reason" => "not a number"}, "days_invalid"},
          {%{"days" => "-NaN", "reason" => "not a number"}, "days_invalid"},
          {%{"days" => "Infinity", "reason" => "not a number"}, "days_invalid"},
          {%{"days" => "1000", "reason" => "too many"}, "days_invalid"},
          {%{"reason" => "no days at all"}, "days_invalid"},
          {%{"days" => "1.5", "reason" => "ok", "kind" => "taken"}, "field_not_allowed"}
        ] do
      refused(correct(a, o, emp, body), code)
    end

    # a negative correction is a correction too (the officer takes days back)
    assert correct(a, o, emp, %{"days" => "-2.25", "reason" => "days taken back"}).status == 201
    assert body_of(balance(a, o, emp))["balance"] == "-2.25"
    assert count(a, "hr_leave_movement") == 1
  end

  test "B-3 the approval of an annual-leave order writes the taken movement; a leave without pay writes none",
       %{a: a, o: o, emp: emp} do
    order = order!(a, o, emp, approved_app!(a, o, emp)["record_id"])
    assert approve(a, o, order).status == 200

    read = body_of(balance(a, o, emp))
    assert read["balance"] == "-6.00"

    assert [
             %{
               "kind" => "taken",
               "days" => "-6.00",
               "source" => "order",
               "source_id" => source_id,
               "date" => "2026-04-12"
             }
           ] = read["movements"]

    assert source_id == order["record_id"]

    # a leave without pay does not change the balance
    unpaid =
      order!(
        a,
        o,
        emp,
        approved_app!(a, o, emp, %{
          "leave_type" => "unpaid_leave",
          "date_from" => "2026-06-01",
          "date_to" => "2026-06-03"
        })["record_id"]
      )

    assert approve(a, o, unpaid).status == 200
    assert body_of(balance(a, o, emp))["balance"] == "-6.00"
    assert count(a, "hr_leave_movement") == 1
  end

  test "B-4 the cancelling order writes the returned movement; the register only grows",
       %{a: a, o: o, emp: emp} do
    order = order!(a, o, emp, approved_app!(a, o, emp)["record_id"])
    assert approve(a, o, order).status == 200

    cancel =
      hr_call(a, :post, "/orders/#{order["record_id"]}/cancel", o, %{
        "reason" => "the leave was not taken",
        "basis" => "memo",
        "order_date" => "2026-04-20"
      })

    assert cancel.status == 201, cancel.resp_body
    cancelling = body_of(cancel)
    assert approve(a, o, cancelling).status == 200

    read = body_of(balance(a, o, emp))
    assert read["balance"] == "0.00"

    cancelling_id = cancelling["record_id"]

    assert [
             %{"kind" => "returned", "days" => "6.00", "source_id" => ^cancelling_id},
             %{"kind" => "taken", "days" => "-6.00"}
           ] = read["movements"]

    # the taken row stays: the register only grows
    assert count(a, "hr_leave_movement") == 2
  end

  test "B-5 INV-5 / INV-10: another tenant and a caller without the grant reach nothing", %{
    a: a,
    b: b,
    o: o,
    ob: ob,
    emp: emp,
    other: other
  } do
    path = "/employees/#{emp}/leave-balance"

    assert hr_call(b, :get, path, ob).status == 404

    # a caller whose role carries no HR grant (the tenant administrator gets no HR access by
    # catch-all, T-4555 R-3) is refused at the edge
    assert hr_call_as(a, :get, path, other, :TENANT_ADMIN, %{}).status == 403

    assert hr_call(b, :post, path <> "/corrections", ob, %{"days" => "1", "reason" => "x"}).status ==
             404

    assert hr_call_as(
             a,
             :post,
             path <> "/corrections",
             other,
             :TENANT_ADMIN,
             %{"days" => "1", "reason" => "x"}
           ).status == 403

    # an id that is not a card of this tenant is the same 404
    assert hr_call(a, :get, "/employees/#{Ecto.UUID.generate()}/leave-balance", o).status == 404
    assert count(b, "hr_leave_movement") == 0
    assert count(a, "hr_leave_movement") == 0
  end

  # T-4593: the computed side of the balance (design section 3, D4).
  defp recalc(t, o, emp, as_of, query \\ "") do
    read = hr_call(t, :get, "/employees/#{emp}/leave-balance?as_of=#{as_of}#{query}", o)
    assert read.status == 200, read.resp_body
    body_of(read)
  end

  test "B-6 the accrual counts full months from the assignment start, also from a month end",
       %{a: a, o: o, emp: emp} do
    for {as_of, earned} <- [
          {"2025-12-31", "0.00"},
          {"2026-02-14", "0.00"},
          {"2026-02-15", "2.00"},
          {"2026-04-10", "4.00"},
          {"2027-01-15", "24.00"}
        ] do
      assert %{"as_of" => ^as_of, "earned" => ^earned, "recalculated_balance" => ^earned} =
               recalc(a, o, emp, as_of)
    end

    late = card!(a.schema_name, "working")
    assignment!(a.schema_name, late, "2026-01-31")

    for {as_of, earned} <- [
          {"2026-02-27", "0.00"},
          {"2026-02-28", "2.00"},
          {"2026-03-30", "2.00"},
          {"2026-04-30", "6.00"}
        ] do
      assert recalc(a, o, late, as_of)["earned"] == earned
    end
  end

  test "B-7 without an assignment nothing is earned and the balance is the stored sum", %{
    a: a,
    o: o
  } do
    bare = card!(a.schema_name, "working")

    assert %{"earned" => nil, "recalculated_balance" => "0.00"} = recalc(a, o, bare, "2026-04-10")

    assert correct(a, o, bare, %{"days" => "3.25", "reason" => "opening balance"}).status == 201
    assert %{"earned" => nil, "recalculated_balance" => "3.25"} = recalc(a, o, bare, "2026-04-10")
  end

  test "B-8 a changed days-per-year setting recalculates every month; nothing is stored", %{
    a: a,
    o: o,
    emp: emp
  } do
    assert recalc(a, o, emp, "2026-04-15")["earned"] == "6.00"

    {:ok, tenant} = Identity.get_tenant(a.tenant_id)

    {:ok, _} =
      Identity.update_tenant_settings(tenant.slug, %{settings: %{"leave.days_per_year" => 28}})

    assert recalc(a, o, emp, "2026-04-15")["earned"] == "7.00"

    lines = recalc(a, o, emp, "2026-04-15", "&accrual=months")["accrual"]

    assert lines == [
             %{"date" => "2026-02-15", "days" => "2.33"},
             %{"date" => "2026-03-15", "days" => "2.34"},
             %{"date" => "2026-04-15", "days" => "2.33"}
           ]

    refute Map.has_key?(recalc(a, o, emp, "2026-04-15"), "accrual")
    assert count(a, "hr_leave_movement") == 0
  end

  test "B-9 the balance is the earned days plus the movements; a leave is subtracted once", %{
    a: a,
    o: o,
    emp: emp
  } do
    assert correct(a, o, emp, %{"days" => "5.5", "reason" => "opening balance"}).status == 201
    assert correct(a, o, emp, %{"days" => "-1.25", "reason" => "days taken back"}).status == 201
    assert recalc(a, o, emp, "2026-04-15")["recalculated_balance"] == "10.25"

    order = order!(a, o, emp, approved_app!(a, o, emp)["record_id"])
    assert approve(a, o, order).status == 200

    read = recalc(a, o, emp, "2026-04-15")
    assert %{"earned" => "6.00", "balance" => "-1.75", "recalculated_balance" => "4.25"} = read

    # the draft of a later application is warned against the same balance
    later =
      apply!(a, o, emp, %{
        "application_date" => "2026-04-15",
        "date_from" => "2026-06-01",
        "date_to" => "2026-06-10"
      })

    assert later["balance"] == read["recalculated_balance"]
    assert [%{"code" => "balance_exceeded", "excess" => "5.75"}] = later["warnings"]
  end

  test "B-10 an as_of that is not a date is a 422; for another tenant it is still the 404", %{
    a: a,
    b: b,
    o: o,
    ob: ob,
    emp: emp
  } do
    path = "/employees/#{emp}/leave-balance"

    for query <- [
          "as_of=tomorrow",
          "as_of=2026-02-30",
          "as_of=9999-12-31",
          "as_of=",
          "as_of[x]=1",
          "accrual=years"
        ] do
      refused(hr_call(a, :get, "#{path}?#{query}", o), "field_invalid")
    end

    assert hr_call(b, :get, "#{path}?as_of=tomorrow", ob).status == 404
  end
end
