defmodule Letflow.Modules.Hr.DismissalTest do
  @moduledoc """
  T-4451 (HR slice H4, build task H4-1; design `docs/bp/hr/h4-dismissal.md`): the dismissal
  documents and the `dismissal` order. D-1..D-6 are the refusal rules R1 to R6 (nothing written);
  D-7 the copied fields; D-8 the notice series; D-9 the other tenant and a user without the HR
  permission; D-12..D-18 (T-4452, build task H4-2) the effects at approval, their reversal by the
  cancelling order and the one-dismissal rule at approval; D-19..D-24 (T-4698, build task H5-5)
  the proposal of the unused leave days, the date it stands on, the bound of the days and the
  `compensation` movement of the approval and of the cancelling order.

  `async: false` (tenant provisioning). Invented people only (D-261).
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
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.LeaveMovements
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4451-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4451-b")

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

    officer = officer!(a.schema_name)
    officer_b = officer!(b.schema_name)
    other = user!(a.schema_name).id
    Process.put(:no_hr_role, other)

    {:ok, a: a, b: b, o: officer.id, ob: officer_b.id, other: other}
  end

  # The HR permission is a role grant (T-4555); the officers hold it through TENANT_ADMIN, and the
  # user in `:no_hr_role` calls with a role that has no grant.
  defp officer!(schema) do
    officer = user!(schema)

    {:ok, _} =
      TenantGrants.put_role(schema, :TENANT_ADMIN, ["HrAccess"], %{
        user_id: officer.id,
        credential: "test",
        trace_id: "t4451-grant-trace"
      })

    officer
  end

  defp roles_of(user_id),
    do: if(Process.get(:no_hr_role) == user_id, do: ["PROCESS_OPERATOR"], else: ["TENANT_ADMIN"])

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4451 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4451-install-trace")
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

  defp hr_call(t, method, path, user_id, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles_of(user_id)})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4451-trace")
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

  defp day(offset), do: Letflow.HrYearClock.today() |> Date.add(offset) |> Date.to_iso8601()

  defp rows(t, type) do
    from(r in Letflow.Entities.Record.Latest, where: r.entity_type == ^type and not r.deleted)
    |> Repo.all(prefix: t.schema_name)
  end

  # A working employee with an assignment, opened the real way: an approved contract and an
  # approved hiring order. The hiring started 30 days ago; a probation ends in 60 days.
  defp hired!(ctx, opts \\ []) do
    %{a: a, o: o} = ctx
    cand = card!(a.schema_name, "candidate")
    position = Ecto.UUID.generate()
    unit = Ecto.UUID.generate()

    probation =
      if Keyword.get(opts, :probation, true),
        do: %{
          "probation_months" => 3,
          "probation_from" => day(-30),
          "probation_to" => day(60)
        },
        else: %{"probation_months" => 0, "probation_reason" => "Invented reason"}

    contract =
      put!(
        a.schema_name,
        "hr_contract",
        Map.merge(probation, %{
          "employee_id" => cand,
          "contract_date" => day(-31),
          "kind" => "open_ended",
          "start_date" => day(-30),
          "position_id" => position,
          "unit_id" => unit,
          "salary" => 250_000,
          "state" => "approved"
        })
      )

    put!(a.schema_name, "hr_contract_register", %{
      "contract_id" => contract,
      "contract_date" => day(-31),
      "employee_id" => cand,
      "kind" => "open_ended",
      "start_date" => day(-30),
      "state" => "valid"
    })

    order = %{
      "kind" => "hiring",
      "order_date" => day(0),
      "basis" => "Labour contract",
      "employees" => [cand],
      "body" => %{"contract_id" => contract}
    }

    %{"record_id" => id} = ok!(hr_call(a, :post, "/orders", o, order), 201)
    ok!(hr_call(a, :post, "/orders/#{id}/approve", o), 200)
    %{emp: cand, position: position, unit: unit, contract: contract}
  end

  defp ok!(conn, status) do
    assert conn.status == status, conn.resp_body
    body_of(conn)
  end

  defp refused!(conn, code) do
    assert conn.status == 422, conn.resp_body
    assert conn.resp_body =~ ~s("#{code}")
  end

  defp doc(emp, kind, extra \\ %{}) do
    base = %{"kind" => kind, "employee_id" => emp, "document_date" => day(0)}
    base = if kind == "notice", do: Map.put(base, "grounds", ["Invented ground"]), else: base
    Map.merge(base, extra)
  end

  defp document(ctx, attrs),
    do: hr_call(ctx.a, :post, "/dismissal-documents", ctx.o, attrs)

  defp approved!(ctx, emp, kind) do
    %{"record_id" => id} = ok!(document(ctx, doc(emp, kind)), 201)
    ok!(hr_call(ctx.a, :post, "/dismissal-documents/#{id}/approve", ctx.o), 200)
  end

  defp dismissal(emp, body) do
    %{
      "kind" => "dismissal",
      "order_date" => day(0),
      "basis" => "Invented basis",
      "employees" => [emp],
      "body" => Map.merge(%{"type" => "agreement", "last_working_day" => day(10)}, body)
    }
  end

  defp order(ctx, emp, body),
    do: hr_call(ctx.a, :post, "/orders", ctx.o, dismissal(emp, body))

  defp skipped, do: %{"application_not_needed_reason" => "Invented reason"}

  defp dismissal_orders(ctx),
    do: Enum.filter(rows(ctx.a, "hr_order"), &(&1.field_values["kind"] == "dismissal"))

  test "D-1 (R1): a candidate and a dismissed employee are refused, nothing is written", ctx do
    for status <- ["candidate", "dismissed"] do
      emp = card!(ctx.a.schema_name, status)
      refused!(document(ctx, doc(emp, "application")), "not_working")
      refused!(order(ctx, emp, skipped()), "not_working")
    end

    assert rows(ctx.a, "hr_dismissal_document") == []
    assert dismissal_orders(ctx) == []
  end

  test "D-2 (R2): the probation type needs a probation that is unmarked and still running", ctx do
    none = hired!(ctx, probation: false)
    refused!(document(ctx, doc(none.emp, "notice")), "no_probation")
    body = %{"type" => "probation_failed", "notice_id" => Ecto.UUID.generate()}
    refused!(order(ctx, none.emp, body), "no_probation")

    running = hired!(ctx)
    late = Map.put(body, "last_working_day", day(61))
    refused!(order(ctx, running.emp, late), "probation_over")

    path = "/employees/#{running.emp}/probation-passed"
    ok!(hr_call(ctx.a, :post, path, ctx.o), 200)
    refused!(document(ctx, doc(running.emp, "notice")), "already_passed")
    refused!(order(ctx, running.emp, body), "already_passed")

    # the agreement type does not look at the probation
    ok!(order(ctx, none.emp, skipped()), 201)
  end

  test "D-3c: an assignment with no opening order still gives position and unit, and no contract",
       ctx do
    # An explicit nil is refused by the definition (type check), so the key is simply absent.
    for _once <- [:absent] do
      %{emp: emp, position: position, unit: unit, contract: contract} = hired!(ctx)

      [row] =
        for r <- rows(ctx.a, "hr_assignment"), r.field_values["employee_id"] == emp, do: r

      values = Map.delete(row.field_values, "opening_order_id")

      attrs = %{
        entity_type: "hr_assignment",
        record_id: row.record_id,
        field_values: values,
        actor_id: Ecto.UUID.generate(),
        idempotency_key: Ecto.UUID.generate()
      }

      # scope-all: SEC-518-R1 (test fixture: invented record)
      {:ok, _} = Records.update_record(attrs, ctx.a.schema_name, ManagedTypes.owner_for!(Hr))

      %{"body" => body} = ok!(order(ctx, emp, skipped()), 201)
      assert body["position_id"] == position
      assert body["unit_id"] == unit
      # T-5221: no order, so the contract comes from the register row of the hiring (case b)
      assert body["contract_id"] == contract
      assert body["contract_date"] == day(-31)
    end
  end

  # T-5221: the assignment names no opening order (a contract written from the card).
  defp drop_opening_order!(ctx, emp) do
    [row] = for r <- rows(ctx.a, "hr_assignment"), r.field_values["employee_id"] == emp, do: r

    attrs = %{
      entity_type: "hr_assignment",
      record_id: row.record_id,
      field_values: Map.delete(row.field_values, "opening_order_id"),
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented record)
    {:ok, _} = Records.update_record(attrs, ctx.a.schema_name, ManagedTypes.owner_for!(Hr))
  end

  defp register_rows(ctx, emp),
    do: for(r <- rows(ctx.a, "hr_contract_register"), r.field_values["employee_id"] == emp, do: r)

  defp delete_register!(ctx, emp) do
    for r <- register_rows(ctx, emp) do
      # scope-all: SEC-518-R1 (test fixture: invented record)
      {:ok, _} =
        Records.delete_record(
          %{
            entity_type: "hr_contract_register",
            record_id: r.record_id,
            actor_id: Ecto.UUID.generate(),
            idempotency_key: Ecto.UUID.generate()
          },
          ctx.a.schema_name,
          ManagedTypes.owner_for!(Hr)
        )
    end
  end

  test "D-3d (T-5221, a): with an opening order the contract is that of the order", ctx do
    %{emp: emp, contract: contract} = hired!(ctx)
    %{"body" => body} = ok!(order(ctx, emp, skipped()), 201)
    assert body["contract_id"] == contract
    assert body["contract_date"] == day(-31)
    assert is_binary(body["contract_number"])
  end

  test "D-3e (T-5221, b): no order, two register rows: the one in force at the last day", ctx do
    %{emp: emp, contract: contract} = hired!(ctx)
    drop_opening_order!(ctx, emp)

    old =
      put!(ctx.a.schema_name, "hr_contract", %{
        "employee_id" => emp,
        "contract_date" => day(-400),
        "kind" => "open_ended",
        "start_date" => day(-400),
        "end_date" => day(-100),
        "probation_months" => 0,
        "probation_reason" => "Invented reason",
        "position_id" => Ecto.UUID.generate(),
        "unit_id" => Ecto.UUID.generate(),
        "salary" => 100_000,
        "state" => "approved"
      })

    # an earlier contract that ended before the hiring started: not in force
    put!(ctx.a.schema_name, "hr_contract_register", %{
      "contract_id" => old,
      "contract_date" => day(-400),
      "employee_id" => emp,
      "kind" => "open_ended",
      "start_date" => day(-400),
      "end_date" => day(-100),
      "state" => "valid"
    })

    %{"body" => body} = ok!(order(ctx, emp, skipped()), 201)
    assert body["contract_id"] == contract
    assert body["contract_date"] == day(-31)
    assert is_binary(body["contract_number"])
  end

  test "D-3f (T-5221, c): no order and no register row: three fields empty, no error", ctx do
    %{emp: emp, position: position} = hired!(ctx)
    drop_opening_order!(ctx, emp)
    delete_register!(ctx, emp)
    %{"body" => body} = ok!(order(ctx, emp, skipped()), 201)
    assert body["position_id"] == position
    for k <- ~w(contract_id contract_date contract_number), do: refute(Map.has_key?(body, k))
  end

  test "D-3 (R3): a last working day before the start of the assignment is refused", ctx do
    %{emp: emp} = hired!(ctx)
    early = Map.put(skipped(), "last_working_day", day(-31))
    refused!(order(ctx, emp, early), "date_before_assignment")
    assert dismissal_orders(ctx) == []
    ok!(order(ctx, emp, Map.put(skipped(), "last_working_day", day(-30))), 201)
  end

  test "D-3b (INV-8): an unreadable stored date is a field refusal, not a raise" do
    alias Letflow.Modules.Hr.Dismissal
    day = Date.utc_today()

    assert {:error, {:field_invalid, "probation_end_date"}} =
             Dismissal.check_probation("probation_failed", %{"probation_end_date" => "soon"}, day)

    assert {:error, {:field_invalid, "from_date"}} =
             Dismissal.check_start(%{"from_date" => "soon"}, day)
  end

  test "D-4 (R4): one open dismissal order per employee; a deleted draft frees it", ctx do
    %{emp: emp} = hired!(ctx)
    %{"record_id" => id} = ok!(order(ctx, emp, skipped()), 201)

    refused!(order(ctx, emp, skipped()), "dismissal_open")
    refused!(document(ctx, doc(emp, "application")), "dismissal_open")
    assert length(dismissal_orders(ctx)) == 1

    # the order itself can still be edited
    edited = %{"body" => dismissal(emp, Map.put(skipped(), "compensation_days", 3))["body"]}
    %{"body" => body} = ok!(hr_call(ctx.a, :patch, "/orders/#{id}", ctx.o, edited), 200)
    assert body["compensation_days"] == 3

    assert hr_call(ctx.a, :delete, "/orders/#{id}", ctx.o).status == 204
    ok!(order(ctx, emp, skipped()), 201)
  end

  test "D-5 (R5): the basis is an approved document of the type, or a reason (application)",
       ctx do
    %{emp: emp} = hired!(ctx)
    %{emp: other} = hired!(ctx)
    %{"record_id" => draft} = ok!(document(ctx, doc(emp, "application")), 201)
    foreign = approved!(ctx, other, "application")["record_id"]
    notice = approved!(ctx, emp, "notice")["record_id"]

    for body <- [
          %{},
          %{"application_not_needed_reason" => "  "},
          %{"application_id" => draft},
          %{"application_id" => foreign},
          %{"application_id" => notice},
          %{"type" => "probation_failed", "notice_id" => draft}
        ] do
      refused!(order(ctx, emp, body), "basis_missing")
    end

    # the notice can not be marked not needed
    skip = Map.put(skipped(), "type", "probation_failed")
    refused!(order(ctx, emp, skip), "field_invalid")
    refused!(order(ctx, emp, Map.put(skipped(), "type", "own_wish")), "field_invalid")
    assert dismissal_orders(ctx) == []

    ok!(order(ctx, emp, %{"type" => "probation_failed", "notice_id" => notice}), 201)
  end

  test "D-6 (R6): days are whole and not negative, the amount is not negative", ctx do
    %{emp: emp} = hired!(ctx)

    for {key, value} <- [
          {"compensation_days", -1},
          {"compensation_days", 1.5},
          {"compensation_days", "5"},
          {"compensation_amount", "-1"},
          {"compensation_amount", "1.005"},
          {"compensation_amount", 100}
        ] do
      refused!(order(ctx, emp, Map.put(skipped(), key, value)), "field_invalid")
    end

    assert dismissal_orders(ctx) == []

    body = Map.merge(skipped(), %{"compensation_days" => 0, "compensation_amount" => "0"})
    ok!(order(ctx, emp, body), 201)
  end

  test "D-7: the order copies position, unit and contract of the hiring", ctx do
    hired = hired!(ctx)
    application = approved!(ctx, hired.emp, "application")
    refute Map.has_key?(application, "number")
    assert application["position_id"] == hired.position

    order = ok!(order(ctx, hired.emp, %{"application_id" => application["record_id"]}), 201)
    body = order["body"]
    assert body["position_id"] == hired.position
    assert body["unit_id"] == hired.unit
    assert body["contract_id"] == hired.contract
    assert body["contract_date"] == day(-31)
    assert is_binary(body["contract_number"])
  end

  describe "the effects at approval and their reversal (H4-2)" do
    defp dismissed!(ctx) do
      hired = hired!(ctx)
      body = Map.merge(skipped(), %{"compensation_days" => 5, "compensation_amount" => "1500.50"})
      %{"record_id" => id} = ok!(order(ctx, hired.emp, body), 201)
      order = ok!(approve(ctx, id), 200)
      Map.merge(hired, %{order: order, id: id})
    end

    defp approve(ctx, id), do: hr_call(ctx.a, :post, "/orders/#{id}/approve", ctx.o)

    defp card(ctx, emp), do: ok!(hr_call(ctx.a, :get, "/employees/#{emp}", ctx.o), 200)

    defp assignments(ctx, emp) do
      for r <- rows(ctx.a, "hr_assignment"),
          r.field_values["employee_id"] == emp,
          do: r.field_values
    end

    defp org_active?(ctx, emp) do
      {:ok, card} = Letflow.Modules.ReadApi.lookup(ctx.a.schema_name, emp, ["hr_employee_card"])
      Org.active_employee?(ctx.a.schema_name, card["org_employee_id"])
    end

    defp cancelling!(ctx, id) do
      attrs = %{
        "order_date" => "2026-06-15",
        "reason" => "Invented reason",
        "basis" => "Invented basis"
      }

      ok!(hr_call(ctx.a, :post, "/orders/#{id}/cancel", ctx.o, attrs), 201)["record_id"]
    end

    test "D-12: approval closes the assignment, dismisses the card, retires the org employee",
         ctx do
      %{emp: emp, order: order, id: id} = dismissed!(ctx)

      assert order["state"] == "approved"
      assert is_binary(order["number"])
      assert order["body"]["compensation_days"] == 5
      assert order["body"]["compensation_amount"] == "1500.50"

      assert [%{"to_date" => to, "closing_order_id" => ^id}] = assignments(ctx, emp)
      assert to == day(10)

      assert %{"status" => "dismissed", "dismissal_date" => date} = card(ctx, emp)
      assert date == day(10)
      refute org_active?(ctx, emp)
    end

    test "D-13: a dismissed card is read-only and can not be dismissed again", ctx do
      %{emp: emp} = dismissed!(ctx)

      path = "/employees/#{emp}"
      refused!(hr_call(ctx.a, :patch, path, ctx.o, %{"surname" => "Other"}), "card_read_only")
      refused!(order(ctx, emp, skipped()), "not_working")
      refused!(document(ctx, doc(emp, "application")), "not_working")
    end

    test "D-14: the cancelling order reopens the assignment and returns the employee to working",
         ctx do
      %{emp: emp, id: id} = dismissed!(ctx)

      ok!(approve(ctx, cancelling!(ctx, id)), 200)

      assert ok!(hr_call(ctx.a, :get, "/orders/#{id}", ctx.o), 200)["state"] == "cancelled"
      assert [row] = assignments(ctx, emp)
      refute Map.has_key?(row, "to_date")
      refute Map.has_key?(row, "closing_order_id")

      view = card(ctx, emp)
      assert view["status"] == "working"
      refute Map.has_key?(view, "dismissal_date")
      assert org_active?(ctx, emp)

      history = ok!(hr_call(ctx.a, :get, "/employees/#{emp}/history", ctx.o), 200)["items"]
      changes = for %{"field" => "status"} = r <- history, do: {r["old_value"], r["new_value"]}
      assert Enum.take(changes, -2) == [{"working", "dismissed"}, {"dismissed", "working"}]

      # editable again, and one new dismissal may be opened
      ok!(hr_call(ctx.a, :patch, "/employees/#{emp}", ctx.o, %{"citizenship" => "Invented"}), 200)
      ok!(order(ctx, emp, skipped()), 201)
    end

    test "D-15: a working card without an assignment is dismissed and restored", ctx do
      emp = card!(ctx.a.schema_name, "working")
      %{"record_id" => id} = ok!(order(ctx, emp, skipped()), 201)
      ok!(approve(ctx, id), 200)
      assert card(ctx, emp)["status"] == "dismissed"
      refute org_active?(ctx, emp)

      ok!(approve(ctx, cancelling!(ctx, id)), 200)
      assert card(ctx, emp)["status"] == "working"
      assert org_active?(ctx, emp)
    end

    defp balance(ctx, emp),
      do: ok!(hr_call(ctx.a, :get, "/employees/#{emp}/leave-balance", ctx.o), 200)

    defp correct!(ctx, emp, days),
      do:
        ok!(
          hr_call(ctx.a, :post, "/employees/#{emp}/leave-balance/corrections", ctx.o, %{
            "days" => days,
            "reason" => "Invented opening balance"
          }),
          201
        )

    defp kinds(ctx, emp), do: for(m <- balance(ctx, emp)["movements"], do: {m["kind"], m["days"]})

    # The balance of the card at a date, read through the route (the query `as_of`; the helper
    # `hr_call` puts the query in the conn, so the route reads it as it is).
    defp balance_at(ctx, emp, as_of),
      do:
        ok!(
          hr_call(ctx.a, :get, "/employees/#{emp}/leave-balance", ctx.o, %{}, %{"as_of" => as_of}),
          200
        )

    # The whole days of a balance: the proposal is the floor of it (the fraction below one day
    # stays in the register, D1: whole calendar days).
    defp whole_days(balance),
      do:
        balance["recalculated_balance"]
        |> Decimal.new()
        |> Decimal.round(0, :floor)
        |> Decimal.to_integer()

    test "D-19 (H5-5): an absent compensation_days is proposed from the balance; a sent one wins",
         ctx do
      %{emp: emp} = hired!(ctx)
      correct!(ctx, emp, "20.75")

      proposed = ok!(order(ctx, emp, skipped()), 201)
      assert proposed["body"]["compensation_days"] == whole_days(balance_at(ctx, emp, day(0)))

      %{emp: other} = hired!(ctx)
      correct!(ctx, other, "20.75")
      typed = ok!(order(ctx, other, Map.put(skipped(), "compensation_days", 3)), 201)
      assert typed["body"]["compensation_days"] == 3

      %{emp: zero} = hired!(ctx)
      correct!(ctx, zero, "-50")
      none = ok!(order(ctx, zero, skipped()), 201)
      refute Map.has_key?(none["body"], "compensation_days")
    end

    test "D-22 (H5-5): the proposal stands on the order date, not on the last working day", ctx do
      %{emp: emp} = hired!(ctx)
      correct!(ctx, emp, "20.75")

      # The last working day is 40 days ahead: at least one accrual month lies between the order
      # date and that day in every month of the year, so the two balances cannot be equal.
      body = Map.merge(skipped(), %{"last_working_day" => day(40)})
      proposed = ok!(order(ctx, emp, body), 201)

      assert proposed["body"]["compensation_days"] == whole_days(balance_at(ctx, emp, day(0)))

      refute balance_at(ctx, emp, day(40))["recalculated_balance"] ==
               balance_at(ctx, emp, day(0))["recalculated_balance"]
    end

    test "D-23 (R6, H5-5): the days of the order are the days one movement of the register holds",
         ctx do
      %{emp: emp} = hired!(ctx)

      # 1000 days do not fit one movement of the register: the draft refuses them with the plain
      # field refusal (an order that could not be stored would answer 500 at the approval).
      refused!(order(ctx, emp, Map.put(skipped(), "compensation_days", 1000)), "field_invalid")
      assert dismissal_orders(ctx) == []

      # 999 days fit: the order is approved and the movement is written.
      %{"record_id" => id} =
        ok!(order(ctx, emp, Map.put(skipped(), "compensation_days", 999)), 201)

      ok!(approve(ctx, id), 200)
      assert {"compensation", "-999.00"} in kinds(ctx, emp)
    end

    test "D-24 (INV-8, H5-5): a movement the register cannot hold is refused, not written", ctx do
      %{emp: emp} = hired!(ctx)

      order = %{
        "record_id" => Ecto.UUID.generate(),
        "employees" => [emp],
        "order_date" => day(0),
        "body" => %{"compensation_days" => 1000}
      }

      assert {:error, :days_invalid} =
               LeaveMovements.record_compensation(ctx.a.schema_name, order, %{actor_id: ctx.o})

      assert kinds(ctx, emp) == []
    end

    test "D-20 (H5-5): approval writes the compensation movement, the cancelling order writes it back",
         ctx do
      %{emp: emp, id: id} = dismissed!(ctx)

      assert {"compensation", "-5.00"} in kinds(ctx, emp)
      assert Decimal.equal?(Decimal.new(balance(ctx, emp)["balance"]), Decimal.new("-5.00"))

      ok!(approve(ctx, cancelling!(ctx, id)), 200)

      assert {"compensation", "-5.00"} in kinds(ctx, emp)
      assert {"returned", "5.00"} in kinds(ctx, emp)
      assert Decimal.equal?(Decimal.new(balance(ctx, emp)["balance"]), Decimal.new(0))
    end

    test "D-21 (H5-5): an order with no days writes no movement and its reversal none either",
         ctx do
      %{emp: emp} = hired!(ctx)
      %{"record_id" => id} = ok!(order(ctx, emp, Map.put(skipped(), "compensation_days", 0)), 201)
      ok!(approve(ctx, id), 200)
      assert kinds(ctx, emp) == []
      ok!(approve(ctx, cancelling!(ctx, id)), 200)
      assert kinds(ctx, emp) == []
    end

    test "D-16: the rules are checked again at approval; a refusal writes nothing", ctx do
      %{emp: emp} = hired!(ctx)
      notice = approved!(ctx, emp, "notice")["record_id"]
      body = %{"type" => "probation_failed", "notice_id" => notice}
      %{"record_id" => id} = ok!(order(ctx, emp, body), 201)
      ok!(hr_call(ctx.a, :post, "/employees/#{emp}/probation-passed", ctx.o), 200)

      refused!(approve(ctx, id), "already_passed")

      assert ok!(hr_call(ctx.a, :get, "/orders/#{id}", ctx.o), 200)["state"] == "draft"
      assert [row] = assignments(ctx, emp)
      refute row["to_date"]
      assert card(ctx, emp)["status"] == "working"
      assert org_active?(ctx, emp)
      assert length(rows(ctx.a, "hr_order_reg_ls")) == 1
    end

    test "D-17 (R4): a second open dismissal order is refused at approval", ctx do
      %{emp: emp} = hired!(ctx)
      %{"record_id" => id} = ok!(order(ctx, emp, skipped()), 201)
      [%{field_values: fv}] = dismissal_orders(ctx)
      put!(ctx.a.schema_name, "hr_order", fv)

      refused!(approve(ctx, id), "dismissal_open")
      assert card(ctx, emp)["status"] == "working"
      assert org_active?(ctx, emp)
    end

    test "D-18 (INV-10): another tenant and a user without the HR permission can not apply or undo",
         ctx do
      %{emp: emp} = hired!(ctx)
      %{"record_id" => draft} = ok!(order(ctx, emp, skipped()), 201)
      approve_path = "/orders/#{draft}/approve"

      assert hr_call(ctx.b, :post, approve_path, ctx.ob).status == 404
      assert hr_call(ctx.a, :post, approve_path, ctx.other).status == 403
      assert card(ctx, emp)["status"] == "working"
      assert org_active?(ctx, emp)

      ok!(approve(ctx, draft), 200)

      attrs = %{
        "order_date" => "2026-06-15",
        "reason" => "Invented reason",
        "basis" => "Invented basis"
      }

      cancel_path = "/orders/#{draft}/cancel"
      assert hr_call(ctx.b, :post, cancel_path, ctx.ob, attrs).status == 404
      assert hr_call(ctx.a, :post, cancel_path, ctx.other, attrs).status == 403

      undo = "/orders/#{cancelling!(ctx, draft)}/approve"
      assert hr_call(ctx.b, :post, undo, ctx.ob).status == 404
      assert hr_call(ctx.a, :post, undo, ctx.other).status == 403
      assert card(ctx, emp)["status"] == "dismissed"
      refute org_active?(ctx, emp)
    end
  end

  test "D-8: a notice gets its own yearly number at approval, never on the draft", ctx do
    %{emp: emp} = hired!(ctx)
    %{emp: other} = hired!(ctx)

    draft = ok!(document(ctx, doc(emp, "notice", %{"postal_address" => "Invented 1"})), 201)
    refute Map.has_key?(draft, "number")
    assert rows(ctx.a, "hr_notice_register") == []

    path = "/dismissal-documents/#{draft["record_id"]}/approve"
    first = ok!(hr_call(ctx.a, :post, path, ctx.o), 200)
    assert first["state"] == "approved"
    assert first["postal_address"] == "Invented 1"
    refused!(hr_call(ctx.a, :post, path, ctx.o), "document_not_draft")

    second = approved!(ctx, other, "notice")
    year = String.slice(day(0), 0, 4)
    assert first["number"] == "HR-#{year}-01"
    assert second["number"] == "HR-#{year}-02"

    refused!(document(ctx, doc(emp, "notice", %{"grounds" => []})), "field_invalid")
    refused!(document(ctx, doc(emp, "application", %{"grounds" => ["x"]})), "field_not_allowed")
    long = String.duplicate("x", 501)
    refused!(document(ctx, doc(emp, "application", %{"free_text" => long})), "field_invalid")
  end

  test "D-9: another tenant and a user without the HR permission reach nothing", ctx do
    %{a: a, b: b, ob: ob} = ctx
    %{emp: emp} = hired!(ctx)
    application = approved!(ctx, emp, "application")["record_id"]
    %{"record_id" => draft} = ok!(document(ctx, doc(emp, "application")), 201)

    assert hr_call(b, :get, "/dismissal-documents/#{draft}", ob).status == 404
    assert hr_call(b, :post, "/dismissal-documents/#{draft}/approve", ob).status == 404

    refused!(
      hr_call(b, :post, "/dismissal-documents", ob, doc(emp, "application")),
      "employees_invalid"
    )

    own = card!(b.schema_name, "working")
    body = dismissal(own, %{"application_id" => application})
    refused!(hr_call(b, :post, "/orders", ob, body), "basis_missing")

    assert hr_call(a, :post, "/dismissal-documents", ctx.other, doc(emp, "application")).status ==
             403

    assert hr_call(a, :get, "/dismissal-documents/#{draft}", ctx.other).status == 403
    assert hr_call(a, :post, "/dismissal-documents/#{draft}/approve", ctx.other).status == 403
  end

  test "D-10: a draft is deleted; an approved document is cancelled, not deleted", ctx do
    %{emp: emp} = hired!(ctx)
    %{"record_id" => draft} = ok!(document(ctx, doc(emp, "application")), 201)
    path = "/dismissal-documents/#{draft}"

    refused!(hr_call(ctx.a, :post, path <> "/cancel", ctx.o), "document_not_approved")
    assert hr_call(ctx.a, :delete, path, ctx.other).status == 403
    assert hr_call(ctx.b, :delete, path, ctx.ob).status == 404
    assert hr_call(ctx.a, :delete, path, ctx.o).status == 204
    assert hr_call(ctx.a, :get, path, ctx.o).status == 404

    application = approved!(ctx, emp, "application")["record_id"]
    path = "/dismissal-documents/#{application}"
    refused!(hr_call(ctx.a, :delete, path, ctx.o), "document_not_draft")
    assert hr_call(ctx.a, :post, path <> "/cancel", ctx.other).status == 403
    assert hr_call(ctx.b, :post, path <> "/cancel", ctx.ob).status == 404

    %{"record_id" => order_id} =
      ok!(order(ctx, emp, %{"application_id" => application}), 201)

    refused!(hr_call(ctx.a, :post, path <> "/cancel", ctx.o), "dismissal_open")
    assert hr_call(ctx.a, :delete, "/orders/#{order_id}", ctx.o).status == 204

    assert ok!(hr_call(ctx.a, :post, path <> "/cancel", ctx.o), 200)["state"] == "cancelled"
    assert ok!(hr_call(ctx.a, :get, path, ctx.o), 200)["state"] == "cancelled"
    refused!(hr_call(ctx.a, :post, path <> "/cancel", ctx.o), "document_not_approved")
    refused!(order(ctx, emp, %{"application_id" => application}), "basis_missing")
  end

  test "D-11: a cancelled notice gives its number back if last, else leaves a gap", ctx do
    %{emp: emp} = hired!(ctx)
    %{emp: other} = hired!(ctx)
    year = String.slice(day(0), 0, 4)
    first = approved!(ctx, emp, "notice")
    second = approved!(ctx, other, "notice")
    cancel = &hr_call(ctx.a, :post, "/dismissal-documents/#{&1["record_id"]}/cancel", ctx.o)

    # not the last number: it stays on the cancelled notice as a gap
    assert ok!(cancel.(first), 200)["number"] == "HR-#{year}-01"

    # the last number goes back to the series and is given again
    refute Map.has_key?(ok!(cancel.(second), 200), "number")
    assert approved!(ctx, emp, "notice")["number"] == "HR-#{year}-02"
  end
end
