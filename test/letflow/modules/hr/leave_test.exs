defmodule Letflow.Modules.Hr.LeaveTest do
  @moduledoc """
  T-4457 (HR H5-2, `docs/bp/hr/h5-vacation.md` sections 1, 2, 8): the leave application and the
  `leave` order through the HR routes: the count (D3), R1 to R6, the warnings D5 and A-18, and the
  cross-tenant negatives of the four new routes (INV-10). Invented people only (D-261).
  `async: false` (tenant provisioning).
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

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4457-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4457-b")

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

        {:ok, _} =
          TenantGrants.put_role(t.schema_name, :TENANT_ADMIN, ["HrAccess", "HrOrdersSignRead"], %{
            user_id: officer.id,
            credential: "test",
            trace_id: "leave-grant-trace"
          })

        officer.id
      end

    emp = card!(a.schema_name, "working")
    colleague = card!(a.schema_name, "working")
    for c <- [emp, colleague], do: assignment!(a.schema_name, c, "2026-01-15")

    {:ok,
     a: a, b: b, o: o, ob: ob, emp: emp, colleague: colleague, other: user!(a.schema_name).id}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4457 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4457-install-trace")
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

  # An invented card written under the hr Owner (the generic routes refuse the managed type).
  defp card!(schema, status) do
    n = System.unique_integer([:positive])

    fv = %{
      "org_employee_id" => org_employee!(schema),
      "surname" => "Testov#{n}",
      "name" => "Aman",
      "gender" => "male",
      "status" => status
    }

    owner = ManagedTypes.owner_for!(Hr)

    attrs = %{
      entity_type: "hr_employee_card",
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented card)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, owner)
    r.record_id
  end

  # An invented org employee (the card's real foreign key points at it), made through the org API.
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

  # The role grant sits on TENANT_ADMIN (T-4555); a caller marked as no officer holds a role without it.
  defp roles_of(user_id),
    do: if(Process.get(:no_hr_role) == user_id, do: ["PROCESS_OPERATOR"], else: ["TENANT_ADMIN"])

  defp hr_call(t, method, path, user_id, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles_of(user_id)})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4457-trace")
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
  defp app_body(emp, extra \\ %{}) do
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

  defp apply!(t, o, emp, extra \\ %{}) do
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

  defp order_body(emp, app_id, extra \\ %{}) do
    %{
      "kind" => "leave",
      "order_date" => "2026-04-12",
      "basis" => "Application",
      "employees" => [emp],
      "body" => Map.merge(%{"application_id" => app_id}, extra)
    }
  end

  defp order!(t, o, emp, app_id, extra \\ %{}) do
    created = hr_call(t, :post, "/orders", o, order_body(emp, app_id, extra))
    assert created.status == 201, created.resp_body
    body_of(created)
  end

  defp approve(t, o, order), do: hr_call(t, :post, "/orders/#{order["record_id"]}/approve", o)

  defp refused(conn, code) do
    assert conn.status == 422, "#{conn.status} #{conn.resp_body}"
    assert conn.resp_body =~ code
  end

  test "L-1 a draft counts without the holiday, shows the balance and warns when it is exceeded",
       %{a: a, o: o, emp: emp} do
    app = apply!(a, o, emp)

    assert app["state"] == "draft"
    assert %{"days" => 6, "setting" => "excluded"} = app["count"]
    assert [%{"date" => "2026-05-01"}] = app["count"]["excluded"]
    # two full months from 15 January to 10 April: 24 / 12 * 2
    assert app["balance"] == "4.00"
    assert app["warnings"] == [%{"code" => "balance_exceeded", "excess" => "2.00"}]

    # leave without pay never warns about the balance
    assert apply!(a, o, emp, %{"leave_type" => "unpaid_leave"})["warnings"] == []

    patched =
      hr_call(a, :patch, "/leave-applications/#{app["record_id"]}", o, %{
        "date_to" => "2026-04-30"
      })

    assert patched.status == 200, patched.resp_body
    assert %{"count" => %{"days" => 2}, "warnings" => []} = body_of(patched)
  end

  test "L-2 approval stores the count; the order copies it, is numbered in K and stores it",
       %{a: a, o: o, emp: emp} do
    app = approved_app!(a, o, emp, %{"pay_month" => "April 2026"})

    assert %{"state" => "approved", "counted_days" => 6, "excluded_holidays" => 1} = app
    assert app["holidays_setting"] == "excluded"

    order = order!(a, o, emp, app["record_id"], %{"date_to" => "2026-05-04"})
    assert order["series"] == "k"
    assert order["body"]["date_from"] == "2026-04-29"
    assert order["body"]["pay_month"] == "April 2026"
    assert order["count"]["days"] == 5

    done = approve(a, o, order)
    assert done.status == 200, done.resp_body
    stored = body_of(done)
    assert stored["number"]
    assert %{"counted_days" => 5, "excluded_holidays" => 1} = stored["body"]
    assert stored["body"]["holidays_setting"] == "excluded"

    # D3: a later change of the setting changes new counts, not the approved order
    {:ok, tenant} = Identity.get_tenant(a.tenant_id)

    {:ok, _} =
      Identity.update_tenant_settings(tenant.slug, %{
        settings: %{"leave.public_holidays" => "counted"}
      })

    again = hr_call(a, :get, "/orders/#{order["record_id"]}", o)
    assert body_of(again)["body"]["counted_days"] == 5

    later = apply!(a, o, emp, %{"date_from" => "2026-06-01", "date_to" => "2026-06-03"})
    assert later["count"]["setting"] == "counted"
    assert later["balance"] == "-1.00"
  end

  test "L-3 R6 and R1: no done application, or an employee not working, writes nothing", %{
    a: a,
    o: o,
    emp: emp,
    colleague: colleague
  } do
    draft = apply!(a, o, emp)["record_id"]
    theirs = approved_app!(a, o, colleague)["record_id"]

    for id <- [draft, theirs, Ecto.UUID.generate()] do
      refused(hr_call(a, :post, "/orders", o, order_body(emp, id)), "application_not_done")
    end

    for status <- ["candidate", "dismissed"] do
      card = card!(a.schema_name, status)
      before = count(a, "hr_leave_application")
      refused(hr_call(a, :post, "/leave-applications", o, app_body(card)), "employee_not_working")
      assert count(a, "hr_leave_application") == before
    end

    assert count(a, "hr_order") == 0

    # not needed with a reason: the order takes type and dates from its own body
    skipped =
      hr_call(a, :post, "/leave-applications", o, %{
        "employee_id" => emp,
        "application_date" => "2026-04-10",
        "not_needed_reason" => "handed in on paper"
      })

    assert skipped.status == 201
    assert %{"state" => "not_needed", "record_id" => id} = body_of(skipped)

    order =
      order!(a, o, emp, id, Map.take(app_body(emp), ~w(leave_type date_from date_to)))

    assert order["count"]["days"] == 6
  end

  test "L-4 R2 and R3: dates, the assignment start and a span of holidays only", %{
    a: a,
    o: o,
    emp: emp
  } do
    for {extra, code} <- [
          {%{"date_to" => "2026-04-28"}, "leave_dates_invalid"},
          {%{"date_to" => "2027-05-05"}, "leave_dates_invalid"},
          {%{"date_from" => "2026-01-10"}, "leave_before_start"},
          {%{"date_from" => "2026-05-01", "date_to" => "2026-05-01"}, "leave_days_zero"},
          {%{"leave_type" => "sick_leave"}, "field_invalid"}
        ] do
      refused(hr_call(a, :post, "/leave-applications", o, app_body(emp, extra)), code)
    end

    assert count(a, "hr_leave_application") == 0
  end

  test "L-5 R4 own overlap is refused, a colleague's is a warning; a cancel frees the days", %{
    a: a,
    o: o,
    emp: emp,
    colleague: colleague
  } do
    first = approved_app!(a, o, emp)["record_id"]
    second = approved_app!(a, o, emp)["record_id"]
    one = order!(a, o, emp, first)
    two = order!(a, o, emp, second)
    assert approve(a, o, one).status == 200

    refused(approve(a, o, two), "leave_overlap")
    refused(hr_call(a, :post, "/leave-applications", o, app_body(emp)), "leave_overlap")

    assert [%{"code" => "balance_exceeded"}, %{"code" => "colleague_on_leave"}] =
             apply!(a, o, colleague)["warnings"]

    cancel =
      hr_call(a, :post, "/orders/#{one["record_id"]}/cancel", o, %{
        "reason" => "error",
        "basis" => "memo",
        "order_date" => "2026-04-13"
      })

    assert cancel.status == 201, cancel.resp_body
    assert approve(a, o, body_of(cancel)).status == 200
    assert apply!(a, o, emp)["balance"] == "4.00"
    assert approve(a, o, two).status == 200
  end

  test "L-6 R5: a year with no calendar warns on the draft and refuses the approval", %{
    a: a,
    o: o,
    emp: emp
  } do
    app = apply!(a, o, emp, %{"date_from" => "2026-12-28", "date_to" => "2027-01-05"})
    assert app["count"] == nil
    assert [%{"code" => "calendar_missing", "year" => 2027}] = app["warnings"]

    path = "/leave-applications/#{app["record_id"]}"
    no_calendar = hr_call(a, :post, path <> "/approve", o)
    refused(no_calendar, "calendar_missing")
    assert body_of(no_calendar)["year"] == 2027
    assert body_of(hr_call(a, :get, path, o))["state"] == "draft"

    # the order of an application "not needed" is refused at its approval too, with no number
    skipped =
      hr_call(a, :post, "/leave-applications", o, %{
        "employee_id" => emp,
        "application_date" => "2026-04-10",
        "not_needed_reason" => "handed in on paper"
      })

    order =
      order!(a, o, emp, body_of(skipped)["record_id"], %{
        "leave_type" => "annual_leave",
        "date_from" => "2026-12-28",
        "date_to" => "2027-01-05"
      })

    refused(approve(a, o, order), "calendar_missing")
    after_refusal = body_of(hr_call(a, :get, "/orders/#{order["record_id"]}", o))
    assert after_refusal["state"] == "draft"
    refute after_refusal["number"]
  end

  test "L-9 a null pay month is no pay month; it is kept on annual leave only", %{
    a: a,
    o: o,
    emp: emp
  } do
    app = apply!(a, o, emp, %{"pay_month" => nil})
    refute Map.has_key?(app, "pay_month")

    path = "/leave-applications/#{apply!(a, o, emp, %{"pay_month" => "May"})["record_id"]}"
    cleared = hr_call(a, :patch, path, o, %{"pay_month" => nil})
    assert cleared.status == 200, cleared.resp_body
    refute Map.has_key?(body_of(cleared), "pay_month")
    assert hr_call(a, :post, path <> "/approve", o).status == 200

    unpaid = apply!(a, o, emp, %{"leave_type" => "unpaid_leave", "pay_month" => "May"})
    refute Map.has_key?(unpaid, "pay_month")
  end

  test "L-10 an employee id in upper case meets the same rules (R2, R4)", %{
    a: a,
    o: o,
    emp: emp
  } do
    upper = String.upcase(emp)
    first = approved_app!(a, o, upper)
    assert first["employee_id"] == emp
    second = approved_app!(a, o, emp)["record_id"]

    one = order!(a, o, upper, first["record_id"])
    assert one["employees"] == [emp]
    assert approve(a, o, one).status == 200

    refused(hr_call(a, :post, "/leave-applications", o, app_body(upper)), "leave_overlap")
    refused(hr_call(a, :post, "/orders", o, order_body(upper, second)), "leave_overlap")

    early = app_body(upper, %{"date_from" => "2026-01-10", "date_to" => "2026-01-12"})
    refused(hr_call(a, :post, "/leave-applications", o, early), "leave_before_start")

    # an assignment row that names the card in upper case still counts for R2
    card = card!(a.schema_name, "working")
    assignment!(a.schema_name, String.upcase(card), "2026-05-01")
    refused(hr_call(a, :post, "/leave-applications", o, app_body(card)), "leave_before_start")
  end

  test "L-11 an approved leave order waits for the signature (it has a print form since H5-4)", %{
    a: a,
    o: o,
    emp: emp
  } do
    order = order!(a, o, emp, approved_app!(a, o, emp)["record_id"])
    assert approve(a, o, order).status == 200

    # T-4459 (H5-4) gives the leave kind its print form (`hr_order_leave`), so the leave order
    # waits for the director's signature like every other printable kind (the moduledoc of
    # `Letflow.Modules.Hr.SignatureOrders` said so before the template existed).
    listed = hr_call(a, :get, "/orders-for-signature", o)
    assert listed.status == 200, listed.resp_body
    assert [item] = body_of(listed)["items"]
    assert item["kind"] == "leave"
    assert item["id"] == order["record_id"]

    path = "/orders-for-signature/#{order["record_id"]}"
    read = hr_call(a, :get, path, o)
    assert read.status == 200, read.resp_body
    # the fields of the kind of the order are in the director's read
    assert body_of(read)["leave_type"] == "Ежегодный оплачиваемый отпуск"

    assert hr_call(a, :post, path <> "/print", o).status == 200
  end

  test "L-8 a draft application is deleted; an approved one is not", %{a: a, o: o, emp: emp} do
    path = "/leave-applications/#{apply!(a, o, emp)["record_id"]}"

    assert hr_call(a, :delete, path, o).status == 204
    assert hr_call(a, :get, path, o).status == 404
    assert hr_call(a, :delete, path, o).status == 404

    done = "/leave-applications/#{approved_app!(a, o, emp)["record_id"]}"
    refused(hr_call(a, :delete, done, o), "application_not_draft")
    assert body_of(hr_call(a, :get, done, o))["state"] == "approved"
  end

  test "L-7 INV-5 / INV-10: another tenant and a non-officer reach nothing", %{
    a: a,
    b: b,
    o: o,
    ob: ob,
    other: other,
    emp: emp
  } do
    id = apply!(a, o, emp)["record_id"]
    path = "/leave-applications/#{id}"
    Process.put(:no_hr_role, other)

    calls = [{:get, path}, {:patch, path}, {:post, path <> "/approve"}, {:delete, path}]

    for {method, p} <- calls do
      assert hr_call(b, method, p, ob).status == 404
      assert hr_call(a, method, p, other).status == 403
    end

    refused(hr_call(b, :post, "/leave-applications", ob, app_body(emp)), "employees_invalid")
    assert hr_call(a, :post, "/leave-applications", other, app_body(emp)).status == 403
    assert count(b, "hr_leave_application") == 0
    assert body_of(hr_call(a, :get, path, o))["state"] == "draft"
  end
end
