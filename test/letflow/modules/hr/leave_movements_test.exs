defmodule Letflow.Modules.Hr.LeaveMovementsTest do
  @moduledoc """
  T-4458 (HR H5-3, `docs/bp/hr/h5-vacation.md` sections 3 and 8): the register of the leave
  balance — the `taken` movement of an approved annual-leave order, the `returned` movement of
  its cancelling order, the correction (R7) and the plain read of the stored balance. Invented
  people only (D-261). `async: false` (tenant provisioning).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.HrOfficers, as: Officers
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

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
        {:ok, _} = Officers.put(t.schema_name, [officer.id], "test", %{user_id: officer.id})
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
    conn(method, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: ["TENANT_ADMIN"]})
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

  test "B-5 INV-5 / INV-10: another tenant and a non-officer reach nothing", %{
    a: a,
    b: b,
    o: o,
    ob: ob,
    emp: emp,
    other: other
  } do
    path = "/employees/#{emp}/leave-balance"

    assert hr_call(b, :get, path, ob).status == 404
    assert hr_call(a, :get, path, other).status == 403

    assert hr_call(b, :post, path <> "/corrections", ob, %{"days" => "1", "reason" => "x"}).status ==
             404

    assert hr_call(a, :post, path <> "/corrections", other, %{"days" => "1", "reason" => "x"}).status ==
             403

    # an id that is not a card of this tenant is the same 404
    assert hr_call(a, :get, "/employees/#{Ecto.UUID.generate()}/leave-balance", o).status == 404
    assert count(b, "hr_leave_movement") == 0
    assert count(a, "hr_leave_movement") == 0
  end
end
