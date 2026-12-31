defmodule Letflow.Modules.Hr.OrderHistoryTest do
  @moduledoc """
  T-4826 (HR slice H2; the gap analysis of the BA page `docs/bp/hr-gap-analysis.md`, proposal
  P-02, BP-HR-23): the history of one order, `GET /orders/:id/history`.

  Tests: H-1 the history names the facts of the order's life (created, changed, executed,
  approved), each with the actor, the display name of the actor and the instant; H-2 a deleted
  draft keeps its history (the delete event is its last row) and is gone from the register;
  H-3 an unknown id, a malformed id, another tenant's order and an id of another type answer the
  same 404 (INV-5, INV-10); H-4 a caller without `:HrAccess` is refused with the same answer for
  a real and an unknown id; H-5 the rows carry no field values of the order (INV-2: the body of an
  order may hold personal data).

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
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  @officer_roles ["TASK_WORKER"]

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4826-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4826-b")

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
     officer: officer,
     ob: officer_b.id,
     c1: card!(a.schema_name, "working"),
     cb: card!(b.schema_name, "working")}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4826 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4826-install-trace")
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
    |> assign(:trace_id, "t4826-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  # A bonus order of the kind `k`: the date is today, so the year rule of the approval holds
  # whatever the year of the run is.
  defp bonus(ids, extra) do
    lines = Enum.map(ids, &%{"employee_id" => &1, "amount" => "150000.50"})

    Map.merge(
      %{
        "kind" => "bonus",
        "order_date" => Letflow.HrYearClock.today() |> Date.to_iso8601(),
        "basis" => "Quarter results",
        "employees" => ids,
        "body" => %{"reason" => "Quarter results", "lines" => lines}
      },
      extra
    )
  end

  defp create!(t, o, ids, extra \\ %{}) do
    conn = hr_call(t, :post, "/orders", o, bonus(ids, extra))
    assert conn.status == 201, conn.resp_body
    body_of(conn)
  end

  test "H-1: the history names the facts of the order's life", ctx do
    %{a: a, o: o, officer: officer, c1: c1} = ctx
    id = create!(a, o, [c1])["record_id"]

    # a change of a draft is a fact of its own, not a state move
    assert hr_call(a, :patch, "/orders/#{id}", o, %{"basis" => "Another basis"}).status == 200
    assert hr_call(a, :post, "/orders/#{id}/approve", o).status == 200

    conn = hr_call(a, :get, "/orders/#{id}/history", o)
    assert conn.status == 200, conn.resp_body
    page = body_of(conn)
    assert page["truncated"] == false

    items = page["items"]
    assert Enum.map(items, & &1["event"]) == ["created", "changed", "executed", "approved"]

    for item <- items do
      assert item["actor_id"] == o
      assert item["actor_display_name"] == officer.display_name
      assert item["at"] =~ ~r/\A\d{4}-\d{2}-\d{2}T/
      assert Map.keys(item) |> Enum.sort() == ["actor_display_name", "actor_id", "at", "event"]
    end
  end

  test "H-2: a deleted draft keeps its history; the delete event is its last row", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = create!(a, o, [c1])["record_id"]

    assert hr_call(a, :delete, "/orders/#{id}", o).status == 204

    # the draft is gone from the register and from the read of one order
    assert hr_call(a, :get, "/orders/#{id}", o).status == 404
    assert body_of(hr_call(a, :get, "/orders", o))["items"] == []

    conn = hr_call(a, :get, "/orders/#{id}/history", o)
    assert conn.status == 200, conn.resp_body
    items = body_of(conn)["items"]
    assert Enum.map(items, & &1["event"]) == ["created", "deleted"]
    assert List.last(items)["actor_id"] == o
  end

  test "H-3: an unknown id, a malformed id, another tenant's order and another type: one 404",
       ctx do
    %{a: a, b: b, o: o, ob: ob, c1: c1, cb: cb} = ctx
    create!(a, o, [c1])
    foreign = create!(b, ob, [cb])["record_id"]

    unknown = hr_call(a, :get, "/orders/#{Ecto.UUID.generate()}/history", o)
    malformed = hr_call(a, :get, "/orders/not-a-uuid/history", o)
    other = hr_call(a, :get, "/orders/#{foreign}/history", o)
    # the card of the same tenant: a real id, but of another type (INV-5)
    other_type = hr_call(a, :get, "/orders/#{c1}/history", o)

    assert unknown.status == 404
    assert malformed.status == 404
    assert other.status == 404
    assert other_type.status == 404
    assert unknown.resp_body == malformed.resp_body
    assert unknown.resp_body == other.resp_body
    assert unknown.resp_body == other_type.resp_body
  end

  test "H-4: a caller without HrAccess is refused with the same answer for a real and an unknown id",
       ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = create!(a, o, [c1])["record_id"]

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      real = hr_call_as(a, :get, "/orders/#{id}/history", o, roles)
      unknown = hr_call_as(a, :get, "/orders/#{Ecto.UUID.generate()}/history", o, roles)

      assert real.status == 403
      assert unknown.status == 403
      assert real.resp_body == unknown.resp_body
    end
  end

  test "H-5: the rows carry no field values of the order", ctx do
    %{a: a, o: o, c1: c1} = ctx

    id =
      create!(a, o, [c1], %{
        "basis" => "Secret basis text",
        "body" => %{
          "reason" => "Secret reason text",
          "lines" => [%{"employee_id" => c1, "amount" => "10.00"}]
        }
      })["record_id"]

    conn = hr_call(a, :get, "/orders/#{id}/history", o)
    assert conn.status == 200, conn.resp_body
    refute conn.resp_body =~ "Secret basis text"
    refute conn.resp_body =~ "Secret reason text"
    refute conn.resp_body =~ c1
  end
end
