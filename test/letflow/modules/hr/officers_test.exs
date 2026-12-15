defmodule Letflow.Modules.Hr.OfficersTest do
  @moduledoc """
  T-4405 (HR slice H1, build task B2; design `docs/bp/hr/h1-module-shell.md` section 3.2): the
  Chief HR Officer list, its two routes and `:HrAccess` at the request edge.

  Tests: O-1 the list starts empty; O-2 PUT/GET round trip with one audit line per change;
  O-3 a user of another tenant is refused and nothing is written; O-4 bad bodies; O-5 only
  `:HrOfficersManage` (the tenant administrator) may use the routes; O-6 a listed user passes the
  edge of an `:HrAccess` route, an unlisted one and the administrator do not; O-7 another tenant's
  list never applies (INV-10); O-8 a stored garbage value reads as no grant.

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  Invented users only (D-261).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Audit
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Identity.User
  alias Letflow.Api.HrOfficers, as: Officers
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.TenantModule
  alias Letflow.Routers.Me, as: MeRouter
  alias Letflow.Routers.NumberSequences, as: SeqRouter
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])
  @seq_opts SeqRouter.init([])
  @me_opts MeRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4405-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4405-b")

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

    {:ok,
     a: a, b: b, u1: user!(a.schema_name), u2: user!(a.schema_name), ub: user!(b.schema_name)}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4405 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4405-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "officer#{n}",
      "email" => "officer#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  defp hr(t, method, path, roles, body \\ %{}, user_id \\ Ecto.UUID.generate()) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4405-trace")
    |> HrRouter.call(@hr_opts)
  end

  # An `:HrAccess` route of core (T-4374): an unknown key is 404 for a caller who passes the edge.
  defp counter_edit(t, roles, user_id) do
    conn(:put, "/nope/counter")
    |> Map.put(:body_params, %{"counter" => 1, "reason" => "carry over"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4405-trace")
    |> SeqRouter.call(@seq_opts)
  end

  defp officers(conn), do: Jason.decode!(conn.resp_body)["officers"]

  # T-4411 (HR slice H1, row W3): the answer of the access route the SPA reads for its menu and its
  # page guards. A per-user grant has to be in it, else the HR screens of a named officer are
  # unreachable in the SPA.
  defp access(t, roles, user_id) do
    conn(:get, "/access")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> MeRouter.call(@me_opts)
  end

  defp permissions(conn), do: Jason.decode!(conn.resp_body)["permissions"]

  defp audit_lines(t) do
    {:ok, %{items: items}} =
      Audit.list_entries(%{prefix: t.schema_name, page_size: 100, resource_type: "hr_officers"})

    items
  end

  test "O-1: the list is empty after install", %{a: a} do
    conn = hr(a, :get, "/officers", ["TENANT_ADMIN"])
    assert conn.status == 200
    assert officers(conn) == []
  end

  test "O-2: PUT then GET round trip, one audit line per change", %{a: a, u1: u1, u2: u2} do
    body = %{"officers" => [u1.id, u2.id], "reason" => "named by the director"}
    conn = hr(a, :put, "/officers", ["TENANT_ADMIN"], body)
    assert conn.status == 200, conn.resp_body
    assert Enum.sort(officers(conn)) == Enum.sort([u1.id, u2.id])

    assert Enum.sort(officers(hr(a, :get, "/officers", ["TENANT_ADMIN"]))) ==
             Enum.sort([u1.id, u2.id])

    conn = hr(a, :put, "/officers", ["TENANT_ADMIN"], %{body | "officers" => [u1.id]})
    assert officers(conn) == [u1.id]

    assert [_, _] = audit_lines(a)
    # the other settings keys of the row are kept
    assert %TenantModule{} = Repo.get_by(TenantModule, [module_id: "hr"], prefix: a.schema_name)

    conn = hr(a, :put, "/officers", ["TENANT_ADMIN"], %{body | "officers" => []})
    assert officers(conn) == []
  end

  test "O-3: a user of another tenant or an unknown id is refused, nothing written", %{
    a: a,
    u1: u1,
    ub: ub
  } do
    for bad <- [ub.id, Ecto.UUID.generate(), "not-a-uuid"] do
      body = %{"officers" => [u1.id, bad], "reason" => "x"}
      assert hr(a, :put, "/officers", ["TENANT_ADMIN"], body).status == 404
    end

    assert Officers.list(a.schema_name) == []
    assert audit_lines(a) == []
  end

  test "O-4: a malformed body is a 422 with a fixed text", %{a: a, u1: u1} do
    for {body, text} <- [
          {%{"officers" => "x", "reason" => "r"}, "invalid_officers"},
          {%{"reason" => "r"}, "invalid_officers"},
          {%{"officers" => [1], "reason" => "r"}, "invalid_officers"},
          {%{"officers" => [u1.id]}, "invalid_reason"},
          {%{"officers" => [u1.id], "reason" => "  "}, "invalid_reason"},
          {%{"officers" => [u1.id], "reason" => String.duplicate("x", 501)}, "invalid_reason"}
        ] do
      conn = hr(a, :put, "/officers", ["TENANT_ADMIN"], body)
      assert conn.status == 422
      assert conn.resp_body =~ text
    end

    assert Officers.list(a.schema_name) == []
  end

  test "O-5: only the tenant administrator may use the routes", %{a: a, u1: u1} do
    body = %{"officers" => [u1.id], "reason" => "r"}

    for roles <- [[], ["TENANT_AUDITOR"], ["STOREKEEPER"], ["TASK_WORKER"]] do
      assert hr(a, :get, "/officers", roles).status == 403, inspect(roles)
      assert hr(a, :put, "/officers", roles, body).status == 403, inspect(roles)
    end

    assert Officers.list(a.schema_name) == []
  end

  test "O-6: a listed user passes an HrAccess route, an unlisted user and the admin do not", %{
    a: a,
    u1: u1,
    u2: u2
  } do
    assert counter_edit(a, [], u1.id).status == 403
    assert counter_edit(a, ["TENANT_ADMIN"], u1.id).status == 403

    body = %{"officers" => [u1.id], "reason" => "named"}
    assert hr(a, :put, "/officers", ["TENANT_ADMIN"], body).status == 200

    # past the edge: the unknown key answers 404, not 403
    assert counter_edit(a, [], u1.id).status == 404
    assert counter_edit(a, ["TENANT_ADMIN"], u1.id).status == 404
    assert counter_edit(a, [], u2.id).status == 403
    assert counter_edit(a, ["TENANT_ADMIN"], u2.id).status == 403

    # removed again: no access
    assert hr(a, :put, "/officers", ["TENANT_ADMIN"], %{body | "officers" => []}).status == 200
    assert counter_edit(a, [], u1.id).status == 403
  end

  test "O-7: another tenant's list never applies (INV-10)", %{a: a, b: b, u1: u1} do
    body = %{"officers" => [u1.id], "reason" => "named"}
    assert hr(a, :put, "/officers", ["TENANT_ADMIN"], body).status == 200

    # the same user id in tenant B (not listed there, and not a user there)
    assert counter_edit(b, [], u1.id).status == 403
    assert Officers.grants_for(u1.id, b.schema_name) == []
    assert Officers.grants_for(u1.id, a.schema_name) == [:HrAccess]
    assert officers(hr(b, :get, "/officers", ["TENANT_ADMIN"])) == []
    # a tenant_id in the body is never read
    conn = hr(b, :put, "/officers", ["TENANT_ADMIN"], Map.put(body, "tenant_id", a.tenant_id))
    assert conn.status == 404
  end

  test "O-8: a stored value that is not a list of strings reads as no grant", %{a: a, u1: u1} do
    for bad <- [%{"hr_officers" => "x"}, %{"hr_officers" => [1, 2]}, %{}] do
      row = Repo.get_by!(TenantModule, [module_id: "hr"], prefix: a.schema_name)

      row
      |> TenantModule.settings_changeset(%{settings: bad})
      |> Repo.update!(prefix: a.schema_name)

      assert Officers.grants_for(u1.id, a.schema_name) == []
    end

    assert Officers.grants_for(nil, a.schema_name) == []
    assert Officers.grants_for(u1.id, nil) == []
  end

  test "O-9: the access answer of the SPA carries the grant of a listed user", %{
    a: a,
    b: b,
    u1: u1,
    u2: u2
  } do
    # nobody holds HR yet: the answer names no HR permission
    refute "HrAccess" in permissions(access(a, ["TENANT_ADMIN"], u1.id))
    refute "HrAccess" in permissions(access(a, [], u1.id))

    body = %{"officers" => [u1.id], "reason" => "named"}
    assert hr(a, :put, "/officers", ["TENANT_ADMIN"], body).status == 200

    # the named user holds HR with no role of his own, and with the administrator's role
    assert "HrAccess" in permissions(access(a, [], u1.id))
    assert "HrAccess" in permissions(access(a, ["TENANT_ADMIN"], u1.id))
    # an unlisted user of the same tenant does not
    refute "HrAccess" in permissions(access(a, [], u2.id))
    # the list of another tenant never applies (INV-10)
    refute "HrAccess" in permissions(access(b, [], u1.id))
  end
end
