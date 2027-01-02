defmodule Letflow.Modules.Hr.OrdersTest do
  @moduledoc """
  T-4425 (HR slice H2, build task B2; design `docs/bp/hr/h2-order-engine.md` 4.4, 5.1, 6): draft
  orders through the HR routes.

  Tests: R-1 create a bonus draft (state draft, series k, no number); R-2 read it back and list it
  with the filters; R-3 edit; R-4 delete (read then 404); R-5 refusals write nothing (unknown
  kind, cancellation, no employees, a candidate card, a foreign card, blank basis, a 501-byte
  basis, bad amount, forbidden key); R-6 a non-draft is neither edited nor deleted; R-7 a caller
  without `:HrAccess` is refused with the same answer for a real and an unknown id (INV-5);
  R-8 tenant B never sees or touches an order of tenant A (INV-10).
  B5 (T-4428): the print of the filled order and the empty form, the two states after the
  approval (`printed`, `closed`), their history facts and their refusals.

  `async: false`: tenant provisioning switches the sandbox to `:auto`. Invented people only (D-261).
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
  alias Letflow.HrYearClock
  alias Letflow.Identity.TenantSettings
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  # T-4555 (owner D-276 point 1): the HR access is a ROLE permission now. The officer holds TASK_WORKER,
  # which the tenant administrator granted `:HrAccess` to; the tenant administrator himself holds no grant
  # (the HR permission is not part of any catch-all).
  @officer_roles ["TASK_WORKER"]
  @other_roles ["TENANT_ADMIN"]

  # REQ-940 (SR-17): the kinds the module writes by hand, the ones whose start is draft in the
  # registry (`Letflow.Modules.Hr.OrderKinds.starts/0`), in the order of that registry: the bonus,
  # the work on a day off, the overtime, the business trip and the transfer.
  @hand_written_kinds ["bonus", "weekend_work", "overtime", "business_trip", "transfer"]

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4425-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4425-b")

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

    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

    officer_b = user!(b.schema_name)

    {:ok, _} =
      TenantGrants.put_role(b.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer_b.id})

    {:ok,
     a: a,
     b: b,
     o: officer.id,
     ob: officer_b.id,
     c1: card!(a.schema_name, "working"),
     c2: card!(a.schema_name, "working"),
     cand: card!(a.schema_name, "candidate"),
     cb: card!(b.schema_name, "working"),
     other: user!(a.schema_name).id}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4425 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4425-install-trace")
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

  defp hr_call(t, method, path, user_id, body \\ %{}, query \\ %{}),
    do: hr_call_as(t, method, path, user_id, @officer_roles, body, query)

  defp hr_call_as(t, method, path, user_id, roles, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4425-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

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

  defp create!(t, o, ids) do
    conn = hr_call(t, :post, "/orders", o, bonus(ids))
    assert conn.status == 201
    body_of(conn)
  end

  test "R-1: create a bonus draft", %{a: a, o: o, c1: c1, c2: c2} do
    order = create!(a, o, [c1, c2])
    assert order["state"] == "draft"
    assert order["series"] == "k"
    assert order["kind"] == "bonus"
    assert order["employees"] == [c1, c2]
    refute Map.has_key?(order, "register_row_id")
  end

  test "R-2: read and list with filters", %{a: a, o: o, c1: c1, c2: c2} do
    order = create!(a, o, [c1])
    _other = hr_call(a, :post, "/orders", o, bonus([c2], %{"order_date" => "2025-01-05"}))

    got = hr_call(a, :get, "/orders/#{order["record_id"]}", o)
    assert got.status == 200
    assert body_of(got)["basis"] == "Quarter results"

    all = body_of(hr_call(a, :get, "/orders", o))
    assert length(all["items"]) == 2
    assert all["truncated"] == false
    # newest date first
    assert hd(all["items"])["order_date"] == "2026-03-10"

    assert [%{"record_id" => id}] =
             body_of(hr_call(a, :get, "/orders", o, %{}, %{"year" => "2026"}))["items"]

    assert id == order["record_id"]
    assert body_of(hr_call(a, :get, "/orders", o, %{}, %{"series" => "p"}))["items"] == []

    assert body_of(hr_call(a, :get, "/orders", o, %{}, %{"state" => "draft", "series" => "k"}))[
             "items"
           ]
           |> length() == 2

    assert hr_call(a, :get, "/orders", o, %{}, %{"series" => "zz"}).status == 422
    assert hr_call(a, :get, "/orders", o, %{}, %{"year" => "20x6"}).status == 422
  end

  test "R-3: edit a draft", %{a: a, o: o, c1: c1, c2: c2} do
    order = create!(a, o, [c1])
    id = order["record_id"]
    body = %{"basis" => "New basis", "employees" => [c2], "body" => bonus([c2])["body"]}
    conn = hr_call(a, :patch, "/orders/#{id}", o, body)
    assert conn.status == 200
    assert body_of(conn)["basis"] == "New basis"
    assert body_of(conn)["employees"] == [c2]
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["employees"] == [c2]

    for key <- ~w(kind state series register_row_id) do
      assert hr_call(a, :patch, "/orders/#{id}", o, %{key => "x"}).status == 422
    end

    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "draft"
  end

  test "R-4: delete a draft", %{a: a, o: o, c1: c1} do
    id = create!(a, o, [c1])["record_id"]
    assert hr_call(a, :delete, "/orders/#{id}", o).status == 204
    assert hr_call(a, :get, "/orders/#{id}", o).status == 404
    assert hr_call(a, :delete, "/orders/#{id}", o).status == 404
    assert body_of(hr_call(a, :get, "/orders", o))["items"] == []
  end

  test "R-5: refusals write nothing", %{a: a, o: o, c1: c1, cand: cand, cb: cb} do
    refuse = fn body, code ->
      conn = hr_call(a, :post, "/orders", o, body)
      assert conn.status == 422, "expected 422 for #{code}, got #{conn.status}"
      assert body_of(conn)["detail"] =~ code or conn.resp_body =~ code
    end

    refuse.(bonus([c1], %{"kind" => "nonsense"}), "unknown_order_kind")
    refuse.(bonus([c1], %{"kind" => "cancellation"}), "unknown_order_kind")
    refuse.(bonus([]), "employees_invalid")
    refuse.(bonus([c1, c1]), "employees_invalid")
    refuse.(bonus([cand]), "employees_invalid")
    refuse.(bonus([cb]), "employees_invalid")
    refuse.(bonus([Ecto.UUID.generate()]), "employees_invalid")
    refuse.(bonus([c1], %{"basis" => "  "}), "field_invalid")
    refuse.(bonus([c1], %{"basis" => String.duplicate("a", 501)}), "field_invalid")
    refuse.(bonus([c1], %{"title" => String.duplicate("a", 501)}), "field_invalid")
    refuse.(bonus([c1], %{"order_date" => "2026-13-40"}), "field_invalid")

    refuse.(
      bonus([c1], %{
        "body" => %{"reason" => "x", "lines" => [%{"employee_id" => c1, "amount" => "0"}]}
      }),
      "field_invalid"
    )

    refuse.(
      bonus([c1], %{
        "body" => %{"reason" => "x", "lines" => [%{"employee_id" => c1, "amount" => "1.234"}]}
      }),
      "field_invalid"
    )

    refuse.(
      bonus([c1], %{
        "body" => %{"reason" => "x", "lines" => [%{"employee_id" => cb, "amount" => "5"}]}
      }),
      "field_invalid"
    )

    refuse.(bonus([c1], %{"state" => "approved"}), "field_not_allowed")
    refuse.(bonus([c1], %{"tenant_id" => "x"}), "field_not_allowed")

    assert body_of(hr_call(a, :get, "/orders", o))["items"] == []
  end

  test "R-6: a non-draft is neither edited nor deleted", %{a: a, o: o, c1: c1} do
    id = create!(a, o, [c1])["record_id"]
    approve_for_test!(a, id)
    assert hr_call(a, :patch, "/orders/#{id}", o, %{"basis" => "x"}).status == 422
    assert hr_call(a, :delete, "/orders/#{id}", o).status == 422
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "approved"
  end

  # B3 builds approval; the test moves the state with the module authority.
  defp approve_for_test!(t, id) do
    {:ok, rec} = Letflow.Modules.ReadApi.lookup(t.schema_name, id, ["hr_order"])
    fv = Map.drop(rec, ["record_id", "entity_type"]) |> Map.put("state", "approved")

    attrs = %{
      entity_type: "hr_order",
      record_id: id,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: state move)
    {:ok, _} = Records.update_record(attrs, t.schema_name, ManagedTypes.owner_for!(Hr))
  end

  # T-4750: the "New order" menu of the register is built from the registry of the server, so the
  # kinds the officer may create and the start of each one come from the route.
  test "T-4750: the officer reads the kinds of the register with the start of each one", ctx do
    %{a: a, o: o} = ctx

    conn = hr_call(a, :get, "/order-kinds", o)
    assert conn.status == 200

    items = body_of(conn)["items"]
    assert Enum.map(items, & &1["kind"]) == Letflow.Modules.Hr.OrderKinds.kinds()

    for item <- items do
      assert item["available"] == true
      assert item["permission"] == "HrAccess"
      assert is_binary(item["start"])
    end

    # T-4835 (the gap analysis P-10, BP-HR-81): the transfer order opens as a draft.
    assert Enum.find(items, &(&1["kind"] == "transfer"))["start"] == "draft"
    assert Enum.find(items, &(&1["kind"] == "bonus"))["start"] == "draft"
    assert Enum.find(items, &(&1["kind"] == "hiring"))["start"] == "hiring"
    assert Enum.find(items, &(&1["kind"] == "leave"))["tab"] == "leave"
    # the dismissal has one form per type: the menu offers one entry per type
    assert Enum.find(items, &(&1["kind"] == "dismissal"))["types"] == [
             "agreement",
             "probation_failed"
           ]
  end

  test "T-4750: a caller without the HR access creates no kind", ctx do
    %{a: a, other: other} = ctx

    # the tenant administrator without the HR permission
    assert hr_call_as(a, :get, "/order-kinds", other, @other_roles).status == 403

    # a reader of the orders for signature (the director's read-only HR right): he may read, not create
    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :STOREKEEPER, ["HrOrdersSignRead"], %{user_id: other})

    assert hr_call_as(a, :get, "/order-kinds", other, ["STOREKEEPER"]).status == 403
  end

  test "R-7: no HrAccess is refused the same for a real and an unknown id", ctx do
    %{a: a, o: o, c1: c1, other: other} = ctx
    id = create!(a, o, [c1])["record_id"]
    real = hr_call_as(a, :get, "/orders/#{id}", other, @other_roles)
    unknown = hr_call_as(a, :get, "/orders/#{Ecto.UUID.generate()}", other, @other_roles)
    assert real.status == unknown.status
    assert real.status == 403
    assert hr_call_as(a, :get, "/orders", other, @other_roles).status == 403
    assert hr_call_as(a, :post, "/orders", other, @other_roles, bonus([c1])).status == 403
    assert hr_call_as(a, :delete, "/orders/#{id}", other, @other_roles).status == 403
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "draft"
  end

  test "R-8: another tenant never sees or touches the order", ctx do
    %{a: a, b: b, o: o, ob: ob, c1: c1} = ctx
    id = create!(a, o, [c1])["record_id"]
    assert hr_call(b, :get, "/orders/#{id}", ob).status == 404
    assert hr_call(b, :patch, "/orders/#{id}", ob, %{"basis" => "x"}).status == 404
    assert hr_call(b, :delete, "/orders/#{id}", ob).status == 404
    assert body_of(hr_call(b, :get, "/orders", ob))["items"] == []
    # a tenant_id in the body is never read
    assert hr_call(b, :post, "/orders", ob, bonus([c1], %{"tenant_id" => a.tenant_id})).status ==
             422

    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["basis"] == "Quarter results"
  end

  # --- T-4442 (H7-1): documents of an employee and the unlinked-kinds setting -------------------

  test "H7-1a: a bonus order shows on the card of every listed employee, not on others", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx
    c3 = card!(a.schema_name, "working")
    id = create!(a, o, [c1, c2])["record_id"]

    for c <- [c1, c2] do
      conn = hr_call(a, :get, "/employees/#{c}/documents", o)
      assert conn.status == 200
      assert [%{"record_id" => ^id, "kind" => "bonus"}] = body_of(conn)["items"]
    end

    assert body_of(hr_call(a, :get, "/employees/#{c3}/documents", o))["items"] == []
  end

  test "H7-1b: the employee as a line only (not in employees) is listed", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx
    id = create!(a, o, [c1])["record_id"]
    # a hand-built row whose line names c2 but whose employees list does not
    fv = Map.drop(body_of(hr_call(a, :get, "/orders/#{id}", o)), ["record_id", "entity_type"])

    lines = [
      %{"employee_id" => c1, "amount" => "1.00"},
      %{"employee_id" => c2, "amount" => "2.00"}
    ]

    fv = put_in(fv, ["body", "lines"], lines)

    attrs = %{
      entity_type: "hr_order",
      record_id: id,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: line without the employees entry)
    {:ok, _} = Records.update_record(attrs, a.schema_name, ManagedTypes.owner_for!(Hr))
    items = body_of(hr_call(a, :get, "/employees/#{c2}/documents", o))["items"]
    assert [%{"record_id" => ^id}] = items
  end

  test "H7-1c: a deleted draft is gone from the card", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = create!(a, o, [c1])["record_id"]
    assert hr_call(a, :delete, "/orders/#{id}", o).status == 204
    assert body_of(hr_call(a, :get, "/employees/#{c1}/documents", o))["items"] == []
  end

  test "H7-1d: INV-10 another tenant's card id, an unknown and a malformed id answer 404", ctx do
    %{a: a, b: b, o: o, ob: ob, c1: c1, cb: cb} = ctx
    create!(a, o, [c1])
    assert hr_call(b, :get, "/employees/#{c1}/documents", ob).status == 404
    assert hr_call(a, :get, "/employees/#{cb}/documents", o).status == 404
    assert hr_call(a, :get, "/employees/#{Ecto.UUID.generate()}/documents", o).status == 404
    assert hr_call(a, :get, "/employees/not-a-uuid/documents", o).status == 404
  end

  test "H7-1e: INV-5 a caller without HrAccess gets the same refusal for any id", ctx do
    %{a: a, o: o, c1: c1, other: other} = ctx
    create!(a, o, [c1])
    real = hr_call_as(a, :get, "/employees/#{c1}/documents", other, @other_roles)

    unknown =
      hr_call_as(a, :get, "/employees/#{Ecto.UUID.generate()}/documents", other, @other_roles)

    assert real.status == 403 and unknown.status == 403
    assert real.resp_body == unknown.resp_body
  end

  test "H7-1f: the unlinked kinds start as the kinds written by hand and follow the module setting",
       ctx do
    %{a: a, o: o, c1: c1} = ctx
    assert Hr.Settings.default_unlinked_kinds() == @hand_written_kinds

    assert body_of(hr_call(a, :get, "/employees/#{c1}/documents", o))["unlinked_kinds"] ==
             @hand_written_kinds

    assert {:error, :invalid_kinds} = Hr.Settings.put_unlinked_kinds(a.schema_name, ["nope"])

    assert {:error, :invalid_kinds} =
             Hr.Settings.put_unlinked_kinds(a.schema_name, ["cancellation"])

    assert {:ok, ["bonus"]} = Hr.Settings.put_unlinked_kinds(a.schema_name, ["bonus", "bonus"])
    assert Hr.Settings.unlinked_kinds(a.schema_name) == ["bonus"]
    assert {:ok, []} = Hr.Settings.put_unlinked_kinds(a.schema_name, [])

    conn = hr_call(a, :get, "/employees/#{c1}/documents", o)
    assert {conn.status, body_of(conn)["unlinked_kinds"]} == {200, []}
    # the other keys of the settings row survive (the role grants live there)
    assert TenantGrants.load(a.schema_name) == %{TASK_WORKER: [:HrAccess]}
  end

  test "T1: the two defaults agree and name the kinds the registry starts as a draft" do
    default = Hr.Settings.default_unlinked_kinds()

    # the module and the tenant settings carry the same list (one default, two places)
    assert default == TenantSettings.hr_default_unlinked_kinds()
    assert default == @hand_written_kinds

    # every kind of the default is a kind the registry starts as a draft
    starts = OrderKinds.starts()

    for kind <- default do
      assert %{start: :draft} = Map.get(starts, kind)
    end

    # and the default holds exactly those kinds, so a new draft kind cannot drift away from it
    draft_kinds = for {kind, %{start: :draft}} <- starts, do: kind
    assert Enum.sort(default) == Enum.sort(draft_kinds)
  end

  # --- T-4426 (B3): execute and approve, mode one person ---------------------------------------

  defp approve(t, user, id), do: hr_call(t, :post, "/orders/#{id}/approve", user)

  defp events(t, id) do
    {:ok, rows} =
      Letflow.Entities.RecordHistory.events_page(t.schema_name, "hr_order", id, nil, 50)

    rows
  end

  test "B3-1: approve numbers the order, sets approved, writes the register row", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx
    id = create!(a, o, [c1])["record_id"]
    conn = approve(a, o, id)
    assert conn.status == 200
    order = body_of(conn)
    assert order["state"] == "approved"
    assert order["number"] == "HR-2026-01-К"
    assert is_binary(order["register_row_id"])

    reg =
      Repo.one(
        from(r in Letflow.Entities.Record.Latest,
          where: r.record_id == ^order["register_row_id"] and r.entity_type == "hr_order_reg_k"
        ),
        prefix: a.schema_name
      )

    assert reg.field_values["order_id"] == id
    assert reg.field_values["approved_by"] == o
    assert reg.field_values["employee_short_names"] =~ "Testov"

    # the next order of the series gets the next number
    id2 = create!(a, o, [c2])["record_id"]
    assert body_of(approve(a, o, id2))["number"] == "HR-2026-02-К"
  end

  # T-5589: the register, the card's document list and the order's own read carry the number of an
  # approved order (the web screens show it and the cancel dialog searches by it).
  test "B3-7: an approved order carries its number in every read, a draft carries none", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = create!(a, o, [c1])["record_id"]
    draft_id = create!(a, o, [c1])["record_id"]
    assert approve(a, o, id).status == 200

    for path <- ["/orders", "/employees/#{c1}/documents"] do
      items = body_of(hr_call(a, :get, path, o))["items"]
      by_id = Map.new(items, &{&1["record_id"], &1})
      assert by_id[id]["number"] == "HR-2026-01-К"
      refute Map.has_key?(by_id[draft_id], "number")
    end

    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["number"] == "HR-2026-01-К"
    refute Map.has_key?(body_of(hr_call(a, :get, "/orders/#{draft_id}", o)), "number")
  end

  test "B3-2: two separate history facts, executed then approved, by the actor", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = create!(a, o, [c1])["record_id"]
    before = length(events(a, id))
    assert approve(a, o, id).status == 200
    new = Enum.drop(events(a, id), before)
    assert length(new) == 2
    assert Enum.all?(new, &(to_string(&1.actor_id) == o))
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "approved"
  end

  test "B3-3: a second approve and an edit of an approved order are refused", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = create!(a, o, [c1])["record_id"]
    assert approve(a, o, id).status == 200
    conn = approve(a, o, id)
    assert conn.status == 422
    assert body_of(conn)["error"] == "order_not_draft" or conn.resp_body =~ "order_not_draft"
    assert hr_call(a, :patch, "/orders/#{id}", o, %{"basis" => "x"}).status == 422
  end

  test "B3-4: the year rule refuses and no number is used", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx
    old = hr_call(a, :post, "/orders", o, bonus([c1], %{"order_date" => "2025-03-10"}))
    old_id = body_of(old)["record_id"]
    conn = approve(a, o, old_id)
    assert conn.status == 422
    assert conn.resp_body =~ "order_date_outside_period"
    assert body_of(hr_call(a, :get, "/orders/#{old_id}", o))["state"] == "draft"
    id = create!(a, o, [c2])["record_id"]
    assert body_of(approve(a, o, id))["number"] == "HR-2026-01-К"
  end

  # T-5689 (the owner, 2 Jan 2027): an order dated in December may be approved in January, and it
  # is numbered in the sequence of the year of its OWN date, so the year of the number and the
  # year of the order never differ.
  test "T-5689: an order dated in December is approved in January and takes the number of its own year",
       ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx
    :ok = HrYearClock.pin_at(~U[2027-01-05 06:00:00Z])

    december = hr_call(a, :post, "/orders", o, bonus([c1], %{"order_date" => "2026-12-20"}))
    assert december.status == 201
    conn = approve(a, o, body_of(december)["record_id"])
    assert conn.status == 200
    assert body_of(conn)["number"] == "HR-2026-01-К"

    # the sequence of 2027 is untouched by that order: the next order of 2027 takes number 1 of it
    january = hr_call(a, :post, "/orders", o, bonus([c2], %{"order_date" => "2027-01-15"}))
    assert body_of(approve(a, o, body_of(january)["record_id"]))["number"] == "HR-2027-01-К"
  end

  # T-5689: the year of the rule is the year of the tenant, not of UTC. At 22:00 UTC of the last
  # day of December the tenant (Asia/Almaty) is already in the new year.
  test "T-5689: the year of the rule is the year of the tenant, not of UTC", ctx do
    %{a: a, o: o, c1: c1} = ctx
    :ok = HrYearClock.pin_at(~U[2026-12-31 22:00:00Z])

    created = hr_call(a, :post, "/orders", o, bonus([c1], %{"order_date" => "2027-01-05"}))
    assert created.status == 201
    conn = approve(a, o, body_of(created)["record_id"])
    assert conn.status == 200
    assert body_of(conn)["number"] == "HR-2027-01-К"
  end

  # T-5689: the window ends at December of the year before the approval; an order older than
  # that is still refused, and the refusal uses no number.
  test "T-5689: an order older than December of the year before the approval is refused", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx
    :ok = HrYearClock.pin_at(~U[2027-01-05 06:00:00Z])

    old = hr_call(a, :post, "/orders", o, bonus([c1], %{"order_date" => "2026-11-30"}))
    old_id = body_of(old)["record_id"]
    conn = approve(a, o, old_id)
    assert conn.status == 422
    assert conn.resp_body =~ "order_date_outside_period"
    assert body_of(hr_call(a, :get, "/orders/#{old_id}", o))["state"] == "draft"

    # A December of an OLDER year is refused too: the exception is one year wide, so a rule that
    # only looked at the month of the order date would take this order and would pass the three
    # cases above.
    older = hr_call(a, :post, "/orders", o, bonus([c1], %{"order_date" => "2025-12-31"}))
    older_id = body_of(older)["record_id"]
    older_conn = approve(a, o, older_id)
    assert older_conn.status == 422
    assert older_conn.resp_body =~ "order_date_outside_period"
    assert body_of(hr_call(a, :get, "/orders/#{older_id}", o))["state"] == "draft"

    # no number was used: the first order of 2027 takes number 1 of the sequence of 2027
    current = hr_call(a, :post, "/orders", o, bonus([c2], %{"order_date" => "2027-01-10"}))
    assert body_of(approve(a, o, body_of(current)["record_id"]))["number"] == "HR-2027-01-К"
  end

  # T-5689: the window of the exception is JANUARY alone: the order of December is approved on the
  # last day of January and refused on the first of February.
  test "T-5689: the order of December is approved in January only", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx

    :ok = HrYearClock.pin_at(~U[2027-01-31 06:00:00Z])
    december = hr_call(a, :post, "/orders", o, bonus([c1], %{"order_date" => "2026-12-20"}))
    conn = approve(a, o, body_of(december)["record_id"])
    assert conn.status == 200
    assert body_of(conn)["number"] == "HR-2026-01-К"

    :ok = HrYearClock.pin_at(~U[2027-02-01 06:00:00Z])
    february = hr_call(a, :post, "/orders", o, bonus([c2], %{"order_date" => "2026-12-25"}))
    february_id = body_of(february)["record_id"]
    refused = approve(a, o, february_id)
    assert refused.status == 422
    assert refused.resp_body =~ "order_date_outside_period"
    assert body_of(hr_call(a, :get, "/orders/#{february_id}", o))["state"] == "draft"
  end

  test "B3-5: a refused post rolls the whole approval back", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx

    fv = %{
      "kind" => "cancellation",
      "series" => "k",
      "state" => "draft",
      "order_date" => "2026-03-10",
      "basis" => "x",
      "body" => %{},
      "employees" => [c1]
    }

    attrs = %{
      entity_type: "hr_order",
      field_values: fv,
      actor_id: o,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: a cancelling draft that cites nothing)
    {:ok, %{record: r}} = Records.create_record(attrs, a.schema_name, ManagedTypes.owner_for!(Hr))
    before = length(events(a, r.record_id))
    conn = approve(a, o, r.record_id)
    assert conn.status == 422
    assert conn.resp_body =~ "order_not_cancellable"
    assert length(events(a, r.record_id)) == before
    assert body_of(hr_call(a, :get, "/orders/#{r.record_id}", o))["state"] == "draft"
    id = create!(a, o, [c2])["record_id"]
    assert body_of(approve(a, o, id))["number"] == "HR-2026-01-К"
  end

  test "B3-6: no HrAccess is 403, another tenant 404, unknown id 404", ctx do
    %{a: a, b: b, o: o, ob: ob, c1: c1, other: other} = ctx
    id = create!(a, o, [c1])["record_id"]
    assert hr_call_as(a, :post, "/orders/#{id}/approve", other, @other_roles).status == 403
    assert approve(b, ob, id).status == 404
    assert approve(a, o, Ecto.UUID.generate()).status == 404
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "draft"
  end

  # --- T-4427 (B4): cancel by a cancelling order ---------------------------------------------------

  defp cancel(t, user, id, body \\ %{"reason" => "Entered in error", "basis" => "Memo 5"}),
    do:
      hr_call(
        t,
        :post,
        "/orders/#{id}/cancel",
        user,
        Map.put_new(body, "order_date", "2026-06-15")
      )

  defp approved!(t, o, ids) do
    id = create!(t, o, ids)["record_id"]
    assert approve(t, o, id).status == 200
    id
  end

  defp gap_lines(t, id),
    do: Letflow.NumberSequences.list_gap_log(t.schema_name, record_ids: [id])

  test "B4-1: cancel creates a draft citing the order, same series and employees", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx
    id = approved!(a, o, [c1, c2])
    conn = cancel(a, o, id)
    assert conn.status == 201
    d = body_of(conn)
    assert d["kind"] == "cancellation" and d["state"] == "draft" and d["series"] == "k"
    assert d["cancels_order_id"] == id and d["employees"] == [c1, c2]
    assert d["body"]["reason"] == "Entered in error"
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "approved"
  end

  test "B4-2: approving the cancelling order cancels the old one and logs a gap", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])
    cid = body_of(cancel(a, o, id))["record_id"]
    conn = approve(a, o, cid)
    assert conn.status == 200
    assert body_of(conn)["number"] == "HR-2026-02-К"
    old = body_of(hr_call(a, :get, "/orders/#{id}", o))
    assert old["state"] == "cancelled" and old["cancelled_by_order_id"] == cid
    reg = old["register_row_id"]
    assert [%{outcome: "gap", number: 1}] = gap_lines(a, reg)
    assert hr_call(a, :patch, "/orders/#{id}", o, %{"basis" => "x"}).status == 422
  end

  test "B4-3: a second cancel of the same order is refused", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])
    cid = body_of(cancel(a, o, id))["record_id"]
    # an open cancelling draft already cites it
    conn = cancel(a, o, id)
    assert conn.status == 422 and conn.resp_body =~ "order_not_cancellable"
    assert approve(a, o, cid).status == 200
    conn = cancel(a, o, id)
    assert conn.status == 422 and conn.resp_body =~ "order_not_cancellable"

    assert length(gap_lines(a, body_of(hr_call(a, :get, "/orders/#{id}", o))["register_row_id"])) ==
             1
  end

  test "B4-4: a cancelling order and a draft are not cancellable", ctx do
    %{a: a, o: o, c1: c1} = ctx
    draft = create!(a, o, [c1])["record_id"]
    assert cancel(a, o, draft).status == 422
    id = approved!(a, o, [c1])
    cid = body_of(cancel(a, o, id))["record_id"]
    assert approve(a, o, cid).status == 200
    conn = cancel(a, o, cid)
    assert conn.status == 422 and conn.resp_body =~ "order_not_cancellable"
  end

  test "B4-5: refusals write nothing: blank reason, bad key, bad date", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])
    assert cancel(a, o, id, %{"reason" => " ", "basis" => "x"}).status == 422
    assert cancel(a, o, id, %{"reason" => "r"}).status == 422
    assert cancel(a, o, id, %{"reason" => "r", "basis" => "b", "state" => "x"}).status == 422

    assert cancel(a, o, id, %{"reason" => "r", "basis" => "b", "order_date" => "nope"}).status ==
             422

    {:ok, %{items: items}} = Letflow.Modules.Hr.Orders.list(a.schema_name, %{"state" => "draft"})
    assert items == []
  end

  # T-5590: the default date of the cancelling draft is today in the TENANT zone (Asia/Almaty, UTC+5),
  # by the clock the year rule reads: in the last UTC hours of a year the draft is of the NEW year.
  test "B4-9: the default date of a cancelling draft is today in the tenant zone", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])

    Application.put_env(:letflow, :number_sequences_clock, fn -> ~U[2030-12-31 20:00:00Z] end)

    # not through `cancel/4`: that helper names an order_date, and this is about the default
    body = %{"reason" => "Entered in error", "basis" => "Memo 5"}
    d = body_of(hr_call(a, :post, "/orders/#{id}/cancel", o, body))
    assert d["order_date"] == "2031-01-01"
    assert approve(a, o, d["record_id"]).status == 200
  end

  test "B4-6: a cancelling draft is edited without employees; create refuses the kind", ctx do
    %{a: a, o: o, c1: c1, c2: c2} = ctx
    id = approved!(a, o, [c1])
    cid = body_of(cancel(a, o, id))["record_id"]
    assert hr_call(a, :patch, "/orders/#{cid}", o, %{"employees" => [c2]}).status == 422
    conn = hr_call(a, :patch, "/orders/#{cid}", o, %{"basis" => "Memo 6"})
    assert conn.status == 200 and body_of(conn)["basis"] == "Memo 6"
    assert hr_call(a, :post, "/orders", o, %{"kind" => "cancellation"}).status == 422
  end

  test "B4-7: access: no HrAccess 403, another tenant and unknown id 404", ctx do
    %{a: a, b: b, o: o, ob: ob, c1: c1, other: other} = ctx
    id = approved!(a, o, [c1])

    assert hr_call_as(a, :post, "/orders/#{id}/cancel", other, @other_roles, %{
             "order_date" => "2026-06-15",
             "reason" => "Entered in error",
             "basis" => "Memo 5"
           }).status == 403

    assert cancel(b, ob, id).status == 404
    assert cancel(a, o, Ecto.UUID.generate()).status == 404
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "approved"
  end

  # --- T-4428 (B5): the print of an order and the two states after the approval -------------------

  defp print(t, user, id, query \\ %{}),
    do: hr_call(t, :post, "/orders/#{id}/print", user, %{}, query)

  defp close(t, user, id), do: hr_call(t, :post, "/orders/#{id}/close", user)

  defp empty_form(t, user, query),
    do: hr_call(t, :get, "/orders/print-empty", user, %{}, query)

  # The text of a printed `.docx`: the runs of `word/document.xml` as one string.
  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)
    String.replace(xml, ~r/<[^>]*>/, " ")
  end

  # The content type of a printed form (the print sets it without a charset).
  defp content_type(conn),
    do: conn |> Plug.Conn.get_resp_header("content-type") |> List.first()

  test "B5-1: the print of the filled order answers the form and sets printed", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])
    before = body_of(hr_call(a, :get, "/orders/#{id}", o))

    conn = print(a, o, id)
    assert conn.status == 200
    assert content_type(conn) == "application/pdf"
    assert byte_size(conn.resp_body) > 0

    after_print = body_of(hr_call(a, :get, "/orders/#{id}", o))
    assert after_print["state"] == "printed"
    # the number is fixed: the register row of the approval is the same one
    assert after_print["register_row_id"] == before["register_row_id"]
    assert after_print["basis"] == before["basis"]
  end

  test "B5-2: the print and the close are two history facts by the actor", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])

    before = length(events(a, id))
    assert print(a, o, id).status == 200
    printed = Enum.drop(events(a, id), before)
    assert length(printed) == 1
    assert to_string(hd(printed).actor_id) == o

    before = length(events(a, id))
    conn = close(a, o, id)
    assert conn.status == 200
    assert body_of(conn)["state"] == "closed"
    closed = Enum.drop(events(a, id), before)
    assert length(closed) == 1
    assert to_string(hd(closed).actor_id) == o
  end

  test "B5-3: only an approved or a printed order is printed", ctx do
    %{a: a, o: o, c1: c1} = ctx
    draft = create!(a, o, [c1])["record_id"]

    conn = print(a, o, draft)
    assert conn.status == 422
    assert conn.resp_body =~ "order_not_approved"
    assert body_of(hr_call(a, :get, "/orders/#{draft}", o))["state"] == "draft"

    id = approved!(a, o, [c1])
    assert print(a, o, id).status == 200
    # a reprint keeps the state printed
    assert print(a, o, id).status == 200
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "printed"

    assert close(a, o, id).status == 200
    conn = print(a, o, id)
    assert conn.status == 422
    assert conn.resp_body =~ "order_not_approved"
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "closed"
  end

  test "B5-4: only a printed order is closed", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])

    conn = close(a, o, id)
    assert conn.status == 422
    assert conn.resp_body =~ "order_not_printed"
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "approved"

    assert print(a, o, id).status == 200
    assert close(a, o, id).status == 200
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "closed"
    # a closed order is not closed twice
    assert close(a, o, id).status == 422
  end

  test "B5-5: the empty form of a kind and its refusals", ctx do
    %{a: a, o: o} = ctx

    conn = empty_form(a, o, %{"kind" => "bonus"})
    assert conn.status == 200
    assert content_type(conn) == "application/pdf"
    assert byte_size(conn.resp_body) > 0

    conn = empty_form(a, o, %{"kind" => "cancellation", "format" => "docx", "lang" => "kk"})
    assert conn.status == 200

    assert content_type(conn) ==
             "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

    assert empty_form(a, o, %{"kind" => "nope"}).status == 422
    assert empty_form(a, o, %{"kind" => "nope"}).resp_body =~ "unknown_order_kind"
    assert empty_form(a, o, %{"kind" => "bonus", "format" => "txt"}).status == 422
    assert empty_form(a, o, %{"kind" => "bonus", "lang" => "en"}).status == 422
  end

  test "B5-6: access: no HrAccess 403, another tenant and unknown id 404", ctx do
    %{a: a, b: b, o: o, ob: ob, c1: c1, other: other} = ctx
    id = approved!(a, o, [c1])

    assert hr_call_as(a, :post, "/orders/#{id}/print", other, @other_roles, %{}, %{}).status ==
             403

    assert print(b, ob, id).status == 404
    assert print(a, o, Ecto.UUID.generate()).status == 404
    assert hr_call_as(a, :post, "/orders/#{id}/close", other, @other_roles).status == 403
    assert close(b, ob, id).status == 404
    assert close(a, o, Ecto.UUID.generate()).status == 404

    assert hr_call_as(a, :get, "/orders/print-empty", other, @other_roles, %{}, %{
             "kind" => "bonus"
           }).status == 403

    # The EMPTY form reads no tenant data: it is the platform template of the kind, so the
    # officer of another tenant gets the same form (a 404 would say the kind is unknown).
    assert empty_form(b, ob, %{"kind" => "bonus"}).status == 200

    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "approved"
  end

  test "B5-7: the filled print carries the printed number, the date and the short names", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])

    conn = print(a, o, id, %{"format" => "docx", "lang" => "ru"})
    assert conn.status == 200
    text = docx_text(conn.resp_body)

    # The PRINTED number is the plain number padded and the letters of the series (design 4.2,
    # source S3: "№ NN-Л/С"), NOT the system label the register shows.
    assert text =~ "№ 01-К"
    refute text =~ "HR-2026-01-К"
    # The date of the order in the Russian convention of the printed forms, and the short names
    # of the employees (never an IIN).
    assert text =~ "10.03.2026"
    assert text =~ "Testov"
  end
end
