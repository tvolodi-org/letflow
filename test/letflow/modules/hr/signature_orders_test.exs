defmodule Letflow.Modules.Hr.SignatureOrdersTest do
  @moduledoc """
  T-4443 (HR slice H7, build task H7-2; design `docs/bp/hr/h7-bonus-director-open-processes.md`
  D2 and D3): the director's permission `:HrOrdersSignRead` and the orders-for-signature read.

  Tests: S-1 the list holds approved and printed orders only, oldest first, with "+N more";
  S-2 the one-order answer carries the printed fields and nothing of the card (no birth date, no
  IIN); S-3 the director's print leaves the state as it was and writes one print log line;
  S-4 a draft, a closed, an unknown id and the employee card answer 404, and a change route is
  refused; S-5 the tenant administrator without the grant and an unlisted user are refused as not
  found; S-6 another tenant's list and orders never apply (INV-10); S-7 an officer reads the list
  too; S-8 the grant is the stored overlay only (a garbage value reads as no grant); S-9 the overlay
  keeps the other role's grants, audits the change and refuses an atom outside the closed set.

  T-4555 (owner D-276 point 1): the director's right is a ROLE permission now, not a per-user list:
  the tenant grants `:HrOrdersSignRead` to a role and every user who holds that role reads the list.

  T-5310 (REQ-951): the answer of the one-order read carries the fields of the kind of the order,
  not only the ones of the hiring, the leave and the dismissal kinds. S-10 the transfer order
  carries the new unit, the new position and the date of the move; S-11 the cancelling order
  carries the number and the date of the order it cites; S-12 the weekend work, the overtime and
  the business trip carry their own fields; S-13 the dismissal order carries the days of the
  compensation in words and the basis document; S-14 the hiring order carries the fields of its
  kind; S-15 the answer of a bonus order carries no field of another kind, no flag of a printed
  form and no BIN.

  `async: false`: tenant provisioning switches the sandbox to `:auto`. Invented people only (D-261).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Audit.Entry
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.Modules.TenantModule
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4443-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4443-b")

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

    officer = user!(a.schema_name)
    officer_b = user!(b.schema_name)
    director = user!(a.schema_name).id

    # T-4555: the HR permissions are granted to ROLES, not to named people. The Chief HR Officer's
    # role carries both HR permissions, the director's role only the director's one.
    grant!(a.schema_name, :TASK_WORKER, ["HrAccess", "HrOrdersSignRead"])
    grant!(b.schema_name, :TASK_WORKER, ["HrAccess", "HrOrdersSignRead"])
    grant!(a.schema_name, :PROCESS_OPERATOR, ["HrOrdersSignRead"])

    {:ok,
     a: a,
     b: b,
     o: officer.id,
     ob: officer_b.id,
     c1: card!(a.schema_name, "working"),
     c2: card!(a.schema_name, "working"),
     cand: card!(a.schema_name, "candidate"),
     cb: card!(b.schema_name, "working"),
     other: user!(a.schema_name).id,
     director: director}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4443 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4443-install-trace")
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

  # The tenant administrator grants a role its permissions (T-4555: the normal model).
  defp grant!(schema, role, permissions) do
    {:ok, _} =
      TenantGrants.put_role(schema, role, permissions, %{
        user_id: Ecto.UUID.generate(),
        credential: "test",
        trace_id: "t4443-grant-trace"
      })
  end

  # An invented card written under the hr Owner (the generic routes refuse the managed type).
  defp card!(schema, status) do
    card_of!(schema, org_employee!(schema), status)
  end

  # An invented card of an org employee of its own.
  defp card_of!(schema, employee_id, status) do
    n = System.unique_integer([:positive])

    fv = %{
      "org_employee_id" => employee_id,
      "surname" => "Testov#{n}",
      "name" => "Aman",
      "gender" => "male",
      "birth_date" => "1990-02-03",
      "iin" => "900203300123",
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

  # The org structure of a card: the company, the site, the unit the employee is in today, the
  # second unit (the one a transfer moves the employee to), the position of that unit and the
  # employee itself. The BIN of a company is unique in the tenant, so it carries the number of
  # the structure.
  defp org!(schema) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end
    bin = String.pad_leading("#{n}", 12, "1")

    {:ok, company} =
      Org.create_legal_entity(
        schema,
        %{"code" => "LE#{n}", "name" => "Co #{n}", "bin" => bin},
        o.()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => company["record_id"]},
        o.()
      )

    {:ok, unit_a} =
      Org.create_unit(
        schema,
        %{
          "code" => "UA#{n}",
          "name" => "Unit A",
          "legal_entity_id" => company["record_id"],
          "site_id" => site["record_id"]
        },
        o.()
      )

    {:ok, unit_b} =
      Org.create_unit(
        schema,
        %{
          "code" => "UB#{n}",
          "name" => "Unit B",
          "legal_entity_id" => company["record_id"],
          "site_id" => site["record_id"]
        },
        o.()
      )

    {:ok, position} =
      Org.create_position(
        schema,
        %{"code" => "P#{n}", "name" => "Engineer #{n}", "org_unit_id" => unit_b["record_id"]},
        o.()
      )

    {:ok, employee} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit_a["record_id"]
        },
        o.()
      )

    %{
      company: company,
      unit_a: unit_a,
      unit_b: unit_b,
      position: position,
      employee: employee["record_id"]
    }
  end

  # The approved labour contract of a candidate card (the step the hiring order copies).
  defp contract!(schema, card, org) do
    attrs = %{
      entity_type: "hr_contract",
      field_values: %{
        "employee_id" => card,
        "contract_date" => "2026-03-01",
        "kind" => "open_ended",
        "start_date" => "2026-03-15",
        "position_id" => org.position["record_id"],
        "unit_id" => org.unit_a["record_id"],
        "salary" => 150_000,
        "probation_months" => 3,
        "probation_from" => "2026-03-15",
        "probation_to" => "2026-06-15",
        "state" => "approved"
      },
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented contract)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, ManagedTypes.owner_for!(Hr))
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
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: ["TASK_WORKER"]})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4443-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  # The number of the overlay's audit lines of the tenant (the grants of the setup wrote theirs).
  defp audit_lines(t) do
    Repo.aggregate(
      from(e in Entry, where: e.action == "tenant.role_grants_changed"),
      :count,
      prefix: t.schema_name
    )
  end

  defp bonus(ids, extra \\ %{}) do
    lines = Enum.map(ids, &%{"employee_id" => &1, "amount" => "150000.50"})

    Map.merge(
      %{
        "kind" => "bonus",
        "order_date" => "2026-03-10",
        "basis" => "Quarter results",
        "employees" => ids,
        "body" => %{"reason" => "Quarter results", "lines" => lines}
      },
      extra
    )
  end

  defp sig(t, method, path, user_id, roles \\ ["PROCESS_OPERATOR"]) do
    conn(method, path)
    |> Map.put(:body_params, %{})
    |> Map.put(:query_params, %{})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4443-sig-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp approved!(t, o, ids, extra \\ %{}) do
    conn = hr_call(t, :post, "/orders", o, bonus(ids, extra))
    assert conn.status == 201
    id = body_of(conn)["record_id"]
    assert hr_call(t, :post, "/orders/#{id}/approve", o).status == 200
    id
  end

  # An order of any kind: the draft is written through the route (the rules of its kind read the
  # body) and the approval numbers it, so the order waits for a signature.
  defp approved_order!(t, o, attrs) do
    conn = hr_call(t, :post, "/orders", o, attrs)
    assert conn.status == 201, conn.resp_body
    id = body_of(conn)["record_id"]
    approved = hr_call(t, :post, "/orders/#{id}/approve", o)
    assert approved.status == 200, approved.resp_body
    id
  end

  defp state_of(t, o, id), do: body_of(hr_call(t, :get, "/orders/#{id}", o))["state"]

  defp ids_of(conn), do: Enum.map(body_of(conn)["items"], & &1["id"])

  defp print_lines(t, id) do
    Repo.all(
      from(e in Entry, where: e.action == "hr.order_printed_by_signer" and e.resource_id == ^id),
      prefix: t.schema_name
    )
  end

  test "S-1: the list holds approved and printed orders, oldest first", ctx do
    %{a: a, o: o, c1: c1, c2: c2, director: d} = ctx
    newer = approved!(a, o, [c1], %{"order_date" => "2026-05-10"})
    older = approved!(a, o, [c1, c2], %{"order_date" => "2026-03-10"})
    printed = approved!(a, o, [c2], %{"order_date" => "2026-04-10"})
    assert hr_call(a, :post, "/orders/#{printed}/print", o).status == 200
    closed = approved!(a, o, [c2], %{"order_date" => "2026-02-10"})
    assert hr_call(a, :post, "/orders/#{closed}/print", o).status == 200
    assert hr_call(a, :post, "/orders/#{closed}/close", o).status == 200
    draft = body_of(hr_call(a, :post, "/orders", o, bonus([c1])))["record_id"]

    conn = sig(a, :get, "/orders-for-signature", d)
    assert conn.status == 200
    assert ids_of(conn) == [older, printed, newer]
    refute draft in ids_of(conn)
    refute closed in ids_of(conn)
    [first | _] = body_of(conn)["items"]
    assert first["kind"] == "bonus" and first["state"] == "approved"
    assert first["employee"] =~ ~r/\+1$/
    assert is_binary(first["number"])
    assert body_of(conn)["truncated"] == false
  end

  test "S-2: one order carries the printed fields and nothing of the card", ctx do
    %{a: a, o: o, c1: c1, director: d} = ctx
    id = approved!(a, o, [c1])
    conn = sig(a, :get, "/orders-for-signature/#{id}", d)
    assert conn.status == 200
    body = body_of(conn)
    assert body["kind"] == "bonus" and body["state"] == "approved"
    assert body["basis"] == "Quarter results"
    assert [%{"amount" => "150000.50"}] = body["lines"]
    refute conn.resp_body =~ "1990-02-03"
    refute conn.resp_body =~ "900203300123"
    refute Map.has_key?(body, "iin") or Map.has_key?(body, "birth_date")
  end

  test "S-3: the director's print keeps the state and writes one print log line", ctx do
    %{a: a, o: o, c1: c1, director: d} = ctx
    id = approved!(a, o, [c1])
    assert print_lines(a, id) == []
    conn = sig(a, :post, "/orders-for-signature/#{id}/print", d)
    assert conn.status == 200
    assert List.first(Plug.Conn.get_resp_header(conn, "content-type")) == "application/pdf"
    assert byte_size(conn.resp_body) > 0
    assert state_of(a, o, id) == "approved"
    assert [line] = print_lines(a, id)
    assert to_string(line.actor_id) == d
    assert sig(a, :post, "/orders-for-signature/#{id}/print", d).status == 200
    assert length(print_lines(a, id)) == 2
    assert state_of(a, o, id) == "approved"
  end

  test "S-4: a draft, a closed order, an unknown id and a card answer 404", ctx do
    %{a: a, o: o, c1: c1, director: d} = ctx
    draft = body_of(hr_call(a, :post, "/orders", o, bonus([c1])))["record_id"]
    closed = approved!(a, o, [c1])
    assert hr_call(a, :post, "/orders/#{closed}/print", o).status == 200
    assert hr_call(a, :post, "/orders/#{closed}/close", o).status == 200

    for id <- [draft, closed, Ecto.UUID.generate(), c1, "not-a-uuid"] do
      assert sig(a, :get, "/orders-for-signature/#{id}", d).status == 404
      assert sig(a, :post, "/orders-for-signature/#{id}/print", d).status == 404
    end

    assert state_of(a, o, closed) == "closed"
    assert state_of(a, o, draft) == "draft"
    # no change route for the director: the HR order routes refuse him at the edge
    assert sig(a, :post, "/orders/#{draft}/approve", d).status == 403
    assert sig(a, :get, "/orders/#{draft}", d).status == 403
    assert state_of(a, o, draft) == "draft"
  end

  test "S-5: the administrator without the grant and an unlisted user get 404", ctx do
    %{a: a, o: o, c1: c1, other: other} = ctx
    id = approved!(a, o, [c1])

    for user <- [other, Ecto.UUID.generate()], roles <- [["TENANT_ADMIN"], []] do
      assert sig(a, :get, "/orders-for-signature", user, roles).status == 404
      assert sig(a, :get, "/orders-for-signature/#{id}", user, roles).status == 404
      assert sig(a, :post, "/orders-for-signature/#{id}/print", user, roles).status == 404
    end

    # the same answer for a real and an unknown id
    real = sig(a, :get, "/orders-for-signature/#{id}", other, ["TENANT_ADMIN"])

    unknown =
      sig(a, :get, "/orders-for-signature/#{Ecto.UUID.generate()}", other, ["TENANT_ADMIN"])

    assert real.resp_body == unknown.resp_body
    assert print_lines(a, id) == []
  end

  test "S-6: another tenant's list and orders never apply (INV-10)", ctx do
    %{a: a, b: b, o: o, ob: ob, c1: c1, director: d} = ctx
    id = approved!(a, o, [c1])
    # the director's role carries the grant in A only
    assert sig(b, :get, "/orders-for-signature", d).status == 404
    assert TenantGrants.load(b.schema_name)[:PROCESS_OPERATOR] == nil
    assert TenantGrants.load(a.schema_name)[:PROCESS_OPERATOR] == [:HrOrdersSignRead]
    # an officer of B reads B's list, which holds nothing of A's order
    conn = sig(b, :get, "/orders-for-signature", ob, ["TASK_WORKER"])
    assert conn.status == 200 and body_of(conn)["items"] == []
    assert sig(b, :get, "/orders-for-signature/#{id}", ob, ["TASK_WORKER"]).status == 404
    assert sig(b, :post, "/orders-for-signature/#{id}/print", ob, ["TASK_WORKER"]).status == 404
  end

  test "S-7: an officer reads the director's list too", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])
    assert ids_of(sig(a, :get, "/orders-for-signature", o, ["TASK_WORKER"])) == [id]
    assert TenantGrants.load(a.schema_name)[:TASK_WORKER] == [:HrAccess, :HrOrdersSignRead]
  end

  test "S-8: a stored value that is not a map of lists reads as no grant", ctx do
    %{a: a, director: d} = ctx

    for bad <- ["x", [1, 2], nil, %{"PROCESS_OPERATOR" => "x"}] do
      row = Repo.get_by!(TenantModule, [module_id: "hr"], prefix: a.schema_name)

      row
      |> TenantModule.settings_changeset(%{
        settings: Map.put(row.settings || %{}, "role_grants", bad)
      })
      |> Repo.update!(prefix: a.schema_name)

      assert TenantGrants.load(a.schema_name)[:PROCESS_OPERATOR] == nil
      assert sig(a, :get, "/orders-for-signature", d).status == 404
    end
  end

  test "S-9: the overlay keeps the other role, audits the change, refuses an atom outside the closed set",
       ctx do
    %{a: a, o: o, director: d} = ctx
    assert TenantGrants.load(a.schema_name)[:TASK_WORKER] == [:HrAccess, :HrOrdersSignRead]
    # the grants of the setup wrote their own audit lines; this test writes one more
    before = audit_lines(a)

    assert {:ok, ["HrOrdersSignRead"]} =
             TenantGrants.put_role(
               a.schema_name,
               :PROCESS_OPERATOR,
               ["HrOrdersSignRead"],
               %{user_id: o}
             )

    # the other role's grants are untouched
    assert TenantGrants.load(a.schema_name)[:TASK_WORKER] == [:HrAccess, :HrOrdersSignRead]
    assert TenantGrants.load(a.schema_name)[:PROCESS_OPERATOR] == [:HrOrdersSignRead]

    # an atom outside the closed set of grantable permissions is refused and nothing is stored
    assert {:error, :invalid_grants} =
             TenantGrants.put_role(
               a.schema_name,
               :PROCESS_OPERATOR,
               ["HrOrdersSignRead", "AssetsApprove"],
               %{user_id: o}
             )

    assert TenantGrants.load(a.schema_name)[:PROCESS_OPERATOR] == [:HrOrdersSignRead]

    # a platform role may not be granted anything
    assert {:error, :invalid_grants} =
             TenantGrants.put_role(
               a.schema_name,
               :PLATFORM_ADMIN,
               ["HrOrdersSignRead"],
               %{user_id: o}
             )

    # one audit line for the change of this test (the grants of the setup wrote their own)
    assert Repo.aggregate(
             from(e in Entry, where: e.action == "tenant.role_grants_changed"),
             :count,
             prefix: a.schema_name
           ) ==
             before + 1

    # the director of A still reads the list
    assert sig(a, :get, "/orders-for-signature", d).status == 200
  end

  # T-5310 (REQ-951): the answer of the director's read carries the fields of the kind of the
  # order. The cases below open one approved order of every kind the print builds fields for and
  # read those fields.
  test "S-10: the transfer order carries the new unit, the new position and the date of the move",
       ctx do
    %{a: a, o: o, director: d} = ctx
    org = org!(a.schema_name)
    card = card_of!(a.schema_name, org.employee, "working")

    id =
      approved_order!(a, o, %{
        "kind" => "transfer",
        "order_date" => "2026-06-01",
        "basis" => "Invented basis",
        "employees" => [card],
        "body" => %{
          "new_unit_id" => org.unit_b["record_id"],
          "new_position_id" => org.position["record_id"],
          "from_date" => "2026-07-01"
        }
      })

    conn = sig(a, :get, "/orders-for-signature/#{id}", d)
    assert conn.status == 200
    body = body_of(conn)
    assert body["kind"] == "transfer"
    # the names of the new unit and of the new position, never their ids
    assert body["new_unit"] == org.unit_b["name"]
    assert body["new_position"] == org.position["name"]
    assert body["from_date"] == "01.07.2026"
    refute conn.resp_body =~ org.unit_b["record_id"]
    refute conn.resp_body =~ org.position["record_id"]
  end

  test "S-11: the cancelling order carries the number and the date of the order it cites", ctx do
    %{a: a, o: o, c1: c1, director: d} = ctx
    cited = approved!(a, o, [c1])
    cited_body = body_of(sig(a, :get, "/orders-for-signature/#{cited}", d))
    assert cited_body["kind"] == "bonus"

    conn =
      hr_call(a, :post, "/orders/#{cited}/cancel", o, %{
        "order_date" => "2026-06-15",
        "reason" => "Invented reason",
        "basis" => "Invented basis"
      })

    assert conn.status == 201, conn.resp_body
    id = body_of(conn)["record_id"]
    assert hr_call(a, :post, "/orders/#{id}/approve", o).status == 200

    body = body_of(sig(a, :get, "/orders-for-signature/#{id}", d))
    assert body["kind"] == "cancellation"
    # the number and the date of the order the cancelling order cites
    assert body["cancels_number"] == cited_body["number"]
    assert body["cancels_date"] == cited_body["order_date"]
    assert body["reason"] == "Invented reason"
  end

  test "S-12: the weekend work, the overtime and the business trip carry their own fields", ctx do
    %{a: a, o: o, director: d} = ctx
    org = org!(a.schema_name)
    card = card_of!(a.schema_name, org.employee, "working")

    weekend =
      approved_order!(a, o, %{
        "kind" => "weekend_work",
        "order_date" => "2026-02-01",
        "basis" => "Invented consent",
        "employees" => [card],
        "body" => %{
          "dates" => [%{"date" => "2026-02-07", "hours" => "6"}],
          "consent" => true,
          "pay_note" => "Invented pay note"
        }
      })

    body = body_of(sig(a, :get, "/orders-for-signature/#{weekend}", d))
    assert body["kind"] == "weekend_work"
    assert body["dates"] == [%{"no" => "1", "date" => "07.02.2026", "hours" => "6"}]
    assert body["consent"] == "+"
    assert body["pay_note"] == "Invented pay note"

    overtime =
      approved_order!(a, o, %{
        "kind" => "overtime",
        "order_date" => "2026-02-01",
        "basis" => "Invented consent",
        "employees" => [card],
        "body" => %{
          "date" => "2026-02-03",
          "hours" => "2.25",
          "pay_multiplier" => "1.5"
        }
      })

    body = body_of(sig(a, :get, "/orders-for-signature/#{overtime}", d))
    assert body["kind"] == "overtime"
    assert body["work_date"] == "03.02.2026"
    assert body["work_hours"] == "2.25"
    assert body["pay_multiplier"] == "1.5"

    trip =
      approved_order!(a, o, %{
        "kind" => "business_trip",
        "order_date" => "2026-02-01",
        "basis" => "Invented basis",
        "employees" => [card],
        "body" => %{
          "destination" => "Invented City",
          "purpose" => "Invented Purpose",
          "from" => "2026-02-03",
          "to" => "2026-02-06",
          "daily_rate" => "10 units",
          "expense_lines" => "Invented lines"
        }
      })

    body = body_of(sig(a, :get, "/orders-for-signature/#{trip}", d))
    assert body["kind"] == "business_trip"
    assert body["destination"] == "Invented City"
    assert body["purpose"] == "Invented Purpose"
    assert body["trip_from"] == "03.02.2026"
    assert body["trip_to"] == "06.02.2026"
    assert body["trip_days"] == "4"
    assert body["daily_rate"] == "10 units"
    assert body["expense_lines"] == "Invented lines"
  end

  test "S-13: the dismissal order carries the days in words and the basis document", ctx do
    %{a: a, o: o, director: d} = ctx
    org = org!(a.schema_name)
    card = card_of!(a.schema_name, org.employee, "working")

    id =
      approved_order!(a, o, %{
        "kind" => "dismissal",
        "order_date" => "2026-04-01",
        "place" => "Almaty",
        "basis" => "Invented basis",
        "employees" => [card],
        "body" => %{
          "type" => "agreement",
          "last_working_day" => "2026-04-30",
          "application_not_needed_reason" => "Invented reason",
          "compensation_days" => 5,
          "compensation_amount" => "1000"
        }
      })

    body = body_of(sig(a, :get, "/orders-for-signature/#{id}", d))
    assert body["kind"] == "dismissal"
    # the days of the compensation in words (the number of the days stays in the answer too)
    assert body["compensation_days"] == "5"
    assert body["compensation_days_words"] == "пять"
    assert body["compensation_amount"] == "1000"
    # the order names no basis document: the date and the number of it stay empty
    assert body["basis_date"] == ""
    assert body["basis_number"] == ""
    # the flags of the printed form are no field of the order: they stay out of the answer
    refute Map.has_key?(body, "no_amount")
    refute Map.has_key?(body, "no_basis_document")
    refute Map.has_key?(body, "no_basis_text")
  end

  test "S-14: the hiring order carries the fields of its kind", ctx do
    %{a: a, o: o, director: d} = ctx
    org = org!(a.schema_name)
    card = card_of!(a.schema_name, org.employee, "candidate")
    contract = contract!(a.schema_name, card, org)

    id =
      approved_order!(a, o, %{
        "kind" => "hiring",
        "order_date" => "2026-03-10",
        "place" => "Almaty",
        "title" => "Hiring",
        "legal_basis" => "Labour Code",
        "basis" => "Labour contract",
        "employees" => [card],
        "body" => %{"contract_id" => contract}
      })

    body = body_of(sig(a, :get, "/orders-for-signature/#{id}", d))
    assert body["kind"] == "hiring"
    assert body["place"] == "Almaty"
    assert body["position"] == org.position["name"]
    assert body["unit"] == org.unit_a["name"]
    assert body["start_date"] == "15 марта 2026 года"
    assert body["salary"] == "150000"
    assert body["salary_words"] == "сто пятьдесят тысяч"
    assert body["probation"] == "15 марта 2026 года - 15 июня 2026 года"
    assert body["legal_basis"] == "Labour Code"
    assert body["acquaintance"] == "Ознакомлен"
  end

  test "S-15: the answer of a bonus order carries no field of another kind and no card",
       ctx do
    %{a: a, o: o, c1: c1, director: d} = ctx
    id = approved!(a, o, [c1])
    conn = sig(a, :get, "/orders-for-signature/#{id}", d)
    assert conn.status == 200
    body = body_of(conn)

    # the keys of the other kinds are not in the answer of a bonus order (the citation of a
    # cancelling order is the one exception: the print builds it for every kind, empty for the
    # others)
    for key <- ~w(new_unit new_position from_date dates consent pay_note work_date work_hours
                   pay_multiplier destination purpose trip_from trip_to trip_days daily_rate
                   expense_lines compensation_days_words basis_date basis_number place employee
                   position unit start_date salary salary_words probation legal_basis
                   acquaintance leave_type date_from date_to days pay_month termination_date
                   contract_number contract_date compensation_days compensation_amount
                   compensation_amount_words) do
      refute Map.has_key?(body, key), "the answer of a bonus order carries #{key}"
    end

    # the flags of a printed form and the BIN of the company stay out of the answer
    refute Map.has_key?(body, "no_amount")
    refute Map.has_key?(body, "no_basis_document")
    refute Map.has_key?(body, "no_basis_text")
    refute Map.has_key?(body, "no_pay_clause")
    refute Map.has_key?(body, "org_bin")
  end
end
