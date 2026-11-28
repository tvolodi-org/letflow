defmodule Letflow.Routers.DefinitionsStartableTest do
  @moduledoc """
  `GET /api/v1/definitions/startable` (T-3297, START-2a): the menu entries the caller may
  start. Requests use real API tokens through the full `Letflow.Router`, and every hidden /
  listed case is compared with what `POST /api/v1/instances` answers the same caller (SF-04:
  the same check on both doors).

  `async: false`: the platform tenant pin is application configuration, which is VM-global.
  """

  use Letflow.DataCase, async: false

  import Plug.Conn, only: [put_req_header: 3]
  import Plug.Test, only: [conn: 3]

  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.Startable
  alias Letflow.Identity
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx
  alias Letflow.Support.ScopedGrantsFixture
  alias Letflow.Support.ScopeOnFixture

  @path "/definitions/startable"

  defp label(text), do: %{"en" => text, "ru" => text <> " ru", "kk" => text <> " kk"}

  defp entry(text), do: %{"label" => label(text), "group" => "sales"}

  defp graph(entry, node_attrs \\ %{}) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "task",
          "node_type" => "HUMAN_TASK",
          "attributes" => Map.merge(%{"role" => "approver"}, node_attrs)
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "task"},
        %{"id" => "e2", "source" => "task", "target" => "end"}
      ],
      "entry" => entry
    }
  end

  # A stored definition in the given state; `extra` are columns the write path does not take.
  defp definition!(schema, name, graph, extra \\ []) do
    row =
      %ProcessDefinition{}
      |> ProcessDefinition.create_changeset(%{
        name: name,
        version: "1.0.0",
        graph: graph,
        created_by: Ecto.UUID.generate()
      })
      |> Ecto.Changeset.change(Keyword.merge([status: :active], extra))
      |> Repo.insert!(prefix: schema)

    row
  end

  defp token!(ctx, roles) do
    user = S.insert_user!(ctx.schema_name, "t3297")

    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: roles, expires_at: nil}, prefix: ctx.schema_name)

    plaintext
  end

  defp request(ctx, token, method, path, body) do
    conn(method, "/api/v1" <> path, body && Jason.encode!(body))
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer " <> token)
    |> put_req_header("x-tenant-slug", ctx.slug)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp startable(ctx, token) do
    conn = request(ctx, token, :get, @path, nil)
    assert conn.status == 200, conn.resp_body
    Jason.decode!(conn.resp_body)
  end

  defp names(ctx, token), do: Enum.map(startable(ctx, token)["items"], & &1["name"])

  defp start_status(ctx, token, name) do
    request(ctx, token, :post, "/instances", %{
      "definition_name" => name,
      "initial_variables" => %{}
    }).status
  end

  describe "in one tenant" do
    setup do
      tenant = S.tenant!()
      %{tenant: tenant}
    end

    test "answers name, label, group and may_start only, ordered by name", %{tenant: t} do
      definition!(t.schema_name, "b-order", graph(Map.put(entry("B"), "permission_hint", "X")))
      definition!(t.schema_name, "a-order", graph(entry("A")))

      body = startable(t, token!(t, ["PROCESS_OPERATOR"]))

      assert body == %{
               "truncated" => false,
               "items" => [
                 %{
                   "name" => "a-order",
                   "label" => label("A"),
                   "group" => "sales",
                   "may_start" => true
                 },
                 %{
                   "name" => "b-order",
                   "label" => label("B"),
                   "group" => "sales",
                   "may_start" => true
                 }
               ]
             }
    end

    test "lists only ACTIVE definitions with a well-formed entry", %{tenant: t} do
      definition!(t.schema_name, "listed", graph(entry("Listed")))
      definition!(t.schema_name, "no-entry", graph(nil))

      definition!(
        t.schema_name,
        "no-entry-key",
        Map.delete(graph(nil), "entry")
      )

      definition!(t.schema_name, "bad-entry", graph(%{"label" => "only", "group" => "sales"}))
      definition!(t.schema_name, "text-entry", graph("menu"))

      for status <- [:draft, :deprecated, :archived] do
        definition!(t.schema_name, "is-#{status}", graph(entry("No")), status: status)
      end

      assert names(t, token!(t, ["TENANT_ADMIN"])) == ["listed"]
    end

    test "a caller without InstancesStart gets an empty list, not a 403, and cannot start",
         %{tenant: t} do
      definition!(t.schema_name, "listed", graph(entry("Listed")))

      for role <- ["TASK_WORKER", "CANDIDATE", "TENANT_AUDITOR"] do
        token = token!(t, [role])

        assert startable(t, token) == %{"items" => [], "truncated" => false}, role
        assert start_status(t, token, "listed") == 403, role
      end

      assert start_status(t, token!(t, ["PROCESS_OPERATOR"]), "listed") == 201
    end

    test "an unauthenticated request is refused", %{tenant: t} do
      conn =
        conn(:get, "/api/v1" <> @path, nil)
        |> put_req_header("x-tenant-slug", t.slug)
        |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

      assert conn.status == 401
    end

    test "the DECLARED start permission hides the entry exactly where the start answers 404",
         %{tenant: t} do
      definition!(t.schema_name, "admins-only", graph(entry("Admins")),
        start_permission: "UsersGroupsRolesManage"
      )

      definition!(t.schema_name, "unknown-permission", graph(entry("Unknown")),
        start_permission: "NoSuchPermission"
      )

      operator = token!(t, ["PROCESS_OPERATOR"])
      admin = token!(t, ["TENANT_ADMIN"])

      assert names(t, operator) == []
      assert start_status(t, operator, "admins-only") == 404
      assert start_status(t, operator, "unknown-permission") == 404

      assert names(t, admin) == ["admins-only"]
      assert start_status(t, admin, "admins-only") == 201
      assert start_status(t, admin, "unknown-permission") == 404
    end

    test "a module-only definition and one of an uninstalled module are hidden", %{tenant: t} do
      definition!(
        t.schema_name,
        "module-only",
        graph(entry("Module"), %{"module_writes" => [%{"module" => "stock"}]})
      )

      definition!(t.schema_name, "uninstalled-owner", graph(entry("Gone")),
        owner_module: "ghost",
        owner_module_version: "1.0.0",
        owner_manifest_hash: String.duplicate("a", 64),
        owner_body_hash: String.duplicate("b", 64)
      )

      Repo.insert!(
        %TenantModule{
          module_id: "ghost",
          version: "1.0.0",
          installed_at: DateTime.utc_now(),
          status: :uninstalled
        },
        prefix: t.schema_name
      )

      admin = token!(t, ["TENANT_ADMIN"])

      assert names(t, admin) == []
      assert start_status(t, admin, "module-only") == 404
      assert start_status(t, admin, "uninstalled-owner") == 404
    end

    test "a definition waiting for re-activation is listed with may_start false", %{tenant: t} do
      definition!(t.schema_name, "stale", graph(entry("Stale")),
        needs_reactivation_at: DateTime.utc_now(),
        needs_reactivation_reason: "test"
      )

      admin = token!(t, ["TENANT_ADMIN"])

      assert [%{"name" => "stale", "may_start" => false}] = startable(t, admin)["items"]
      assert start_status(t, admin, "stale") == 409
      # Hidden, not flagged, for a caller without the route permission.
      assert names(t, token!(t, ["TASK_WORKER"])) == []
    end

    test "another tenant's entries are never listed", %{tenant: t} do
      other = S.tenant!()
      definition!(t.schema_name, "only-here", graph(entry("Here")))

      assert names(other, token!(other, ["TENANT_ADMIN"])) == []
      assert names(t, token!(t, ["TENANT_ADMIN"])) == ["only-here"]
    end

    test "an activated definition appears (the real write and activation path)", %{tenant: t} do
      {:ok, draft} =
        Definitions.create(
          %{
            name: "through-the-api",
            version: "1.0.0",
            graph: graph(entry("Api")),
            created_by: Ecto.UUID.generate()
          },
          prefix: t.schema_name
        )

      admin = token!(t, ["TENANT_ADMIN"])
      assert names(t, admin) == []

      {:ok, _} = Definitions.activate(draft.id, prefix: t.schema_name)
      assert names(t, admin) == ["through-the-api"]
    end

    test "the examined definitions are bounded and the cut is reported", %{tenant: t} do
      for i <- 1..(Startable.max_entries() + 1) do
        name = "bulk-" <> String.pad_leading(Integer.to_string(i), 4, "0")
        definition!(t.schema_name, name, graph(entry("Bulk")))
      end

      body = startable(t, token!(t, ["TENANT_ADMIN"]))

      assert body["truncated"]
      assert length(body["items"]) == Startable.max_entries()
    end
  end

  describe "the DERIVED permission of a platform process (INV-10)" do
    setup do
      tenants = PlatformFx.three_tenants!()
      PlatformFx.pin!(tenants.p.tenant_id)
      admin = Fx.user!(tenants.p.schema_name, "admin")
      Fx.platform_admin!(tenants.p.schema_name, admin)

      %{platform: tenants.p, company: tenants.a, admin: admin}
    end

    defp platform_graph do
      %{
        "nodes" => [
          %{"id" => "start", "node_type" => "START"},
          %{
            "id" => "call",
            "node_type" => "SERVICE_TASK",
            "attributes" => %{
              "platform_call" =>
                Fx.call("tenant.create", %{
                  "slug" => %{"var" => "slug"},
                  "name" => %{"const" => "Acme"}
                })
            }
          },
          %{"id" => "end", "node_type" => "END"}
        ],
        "edges" => [
          %{"id" => "e1", "source" => "start", "target" => "call"},
          %{"id" => "e2", "source" => "call", "target" => "end"}
        ],
        "entry" => entry("Register tenant")
      }
    end

    defp platform_definition!(schema) do
      definition!(schema, "platform.register_tenant", platform_graph(),
        start_permission: "TenantsManage"
      )
    end

    test "the platform administrator sees it; everyone else gets an empty list", ctx do
      platform_definition!(ctx.platform.schema_name)
      # The same definition planted in a company tenant: the derived requirement is
      # platform-scope, so not even its administrator may start or see it.
      platform_definition!(ctx.company.schema_name)

      admin_token = PlatformFx.mint_token!(ctx.platform, ["PLATFORM_ADMIN"])
      operator_token = PlatformFx.mint_token!(ctx.platform, ["PROCESS_OPERATOR"])
      company_token = PlatformFx.mint_token!(ctx.company, ["TENANT_ADMIN"])

      platform = Map.put(ctx.platform, :slug, ctx.platform.tenant.slug)
      company = Map.put(ctx.company, :slug, ctx.company.tenant.slug)

      assert names(platform, admin_token) == ["platform.register_tenant"]
      assert names(platform, operator_token) == []
      assert names(company, company_token) == []

      assert start_status(platform, operator_token, "platform.register_tenant") == 404
      assert start_status(company, company_token, "platform.register_tenant") == 404
    end

    test "a parent whose sub-process child needs the permission is hidden too", ctx do
      platform_definition!(ctx.platform.schema_name)

      parent = %{
        "nodes" => [
          %{"id" => "start", "node_type" => "START"},
          %{
            "id" => "sp",
            "node_type" => "SUB_PROCESS",
            "attributes" => %{"definition_name" => "platform.register_tenant"}
          },
          %{"id" => "end", "node_type" => "END"}
        ],
        "edges" => [
          %{"id" => "e1", "source" => "start", "target" => "sp"},
          %{"id" => "e2", "source" => "sp", "target" => "end"}
        ],
        "entry" => entry("Parent")
      }

      definition!(ctx.platform.schema_name, "parent", parent)
      platform = Map.put(ctx.platform, :slug, ctx.platform.tenant.slug)
      operator = PlatformFx.mint_token!(ctx.platform, ["PROCESS_OPERATOR"])

      assert names(platform, operator) == []
      assert start_status(platform, operator, "parent") == 404
    end
  end

  describe "under scope enforcement (decision 0051): the class of POST /instances" do
    setup do
      fx = ScopedGrantsFixture.tenant!("t3297-scope")
      definition!(fx.schema_name, "listed", graph(entry("Listed")))
      %{fx: fx, scoped: ScopeOnFixture.scoped_holder!(fx, "PROCESS_OPERATOR")}
    end

    defp call(ctx, user_id, roles, mode, method, path, body) do
      router =
        if path == "/startable", do: Letflow.Routers.Definitions, else: Letflow.Routers.Instances

      ScopeOnFixture.call(router, method, path, ctx.fx, user_id, roles, mode, body)
    end

    test "on: a scoped holder gets an empty list, as the start route refuses them", ctx do
      user = ctx.scoped.id

      list = call(ctx, user, ["PROCESS_OPERATOR"], :on, :get, "/startable", nil)
      assert list.status == 200, list.resp_body
      assert Jason.decode!(list.resp_body)["items"] == []

      start =
        call(ctx, user, ["PROCESS_OPERATOR"], :on, :post, "/", %{
          "definition_name" => "listed",
          "initial_variables" => %{}
        })

      assert start.status == 403
    end

    test "on: the tenant-wide administrator sees it; off: the scoped holder does too", ctx do
      admin = call(ctx, ctx.fx.admin.id, ["TENANT_ADMIN"], :on, :get, "/startable", nil)
      assert [%{"name" => "listed"}] = Jason.decode!(admin.resp_body)["items"]

      off = call(ctx, ctx.scoped.id, ["PROCESS_OPERATOR"], :off, :get, "/startable", nil)
      assert [%{"name" => "listed"}] = Jason.decode!(off.resp_body)["items"]
    end
  end
end
