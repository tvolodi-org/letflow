defmodule Letflow.Modules.Hr.AccessTest do
  @moduledoc """
  T-4646 (owner D-286, `docs/bp/platform-module-independence.md` slice 2): the permission of every
  route of the HR module. The table was written and run on the code that still declared the routes
  in `Letflow.Api.Authorization` and in the HR manifest, and passed unchanged after they moved to
  `priv/modules/hr/access.json`: a row that changes here is a change of who may call what.

  This is the module's fast access test: compiled code only, no database. A new route of the
  module is a line in `access.json`, a route in the router and a row here.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.Authorization
  alias Letflow.Api.Authorization.AccessContext
  alias Letflow.Modules.AccessFile
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router

  # A route line of a made-up module's file that declares the permission `MadeUpOwn`.
  @line %{"method" => "GET", "path" => "/things/:id", "permission" => "MadeUpOwn"}

  # {method, path inside /modules/hr, permission}
  @routes [
    {"GET", "/employees", :HrAccess},
    {"POST", "/employees", :HrAccess},
    {"GET", "/employees/print-languages", :HrAccess},
    {"GET", "/employees/print-empty", :HrAccess},
    {"GET", "/employees/:id", :HrAccess},
    {"GET", "/employees/:id/print", :HrAccess},
    {"PATCH", "/employees/:id", :HrAccess},
    {"GET", "/employees/:id/history", :HrAccess},
    {"PUT", "/employees/:id/deductions", :HrAccess},
    {"GET", "/employees/:id/leave-balance", :HrAccess},
    {"POST", "/employees/:id/leave-balance/corrections", :HrAccess},
    {"GET", "/signers", :HrAccess},
    {"POST", "/signers", :HrAccess},
    {"PATCH", "/signers/:id", :HrAccess},
    {"GET", "/orders", :HrAccess},
    {"POST", "/orders", :HrAccess},
    {"GET", "/orders/print-empty", :HrAccess},
    {"GET", "/orders/print-register", :HrAccess},
    {"GET", "/orders/:id", :HrAccess},
    {"PATCH", "/orders/:id", :HrAccess},
    {"DELETE", "/orders/:id", :HrAccess},
    {"GET", "/orders/:id/history", :HrAccess},
    {"GET", "/employees/:id/documents", :HrAccess},
    {"POST", "/orders/:id/approve", :HrAccess},
    {"POST", "/orders/:id/cancel", :HrAccess},
    {"GET", "/timesheets/:year/:month", :HrAccess},
    {"POST", "/timesheets/:year/:month/corrections", :HrAccess},
    {"DELETE", "/timesheets/:year/:month/corrections/:id", :HrAccess},
    {"POST", "/timesheets/:year/:month/close", :HrAccess},
    {"POST", "/timesheets/:year/:month/reopen", :HrAccess},
    {"GET", "/timesheets/:year/:month/history", :HrAccess},
    {"GET", "/timesheets/print-empty", :HrAccess},
    {"GET", "/timesheets/:year/:month/print", :HrAccess},
    {"POST", "/orders/:id/print", :HrAccess},
    {"POST", "/orders/:id/close", :HrAccess},
    {"GET", "/orders-for-signature", :HrOrdersSignRead},
    {"GET", "/orders-for-signature/:id", :HrOrdersSignRead},
    {"POST", "/orders-for-signature/:id/print", :HrOrdersSignRead},
    {"GET", "/hirings", :HrAccess},
    {"POST", "/hirings", :HrAccess},
    {"GET", "/hirings/:id", :HrAccess},
    {"POST", "/hirings/:id/steps/:step/complete", :HrAccess},
    {"POST", "/hirings/:id/steps/:step/not-needed", :HrAccess},
    {"POST", "/hirings/:id/cancel", :HrAccess},
    {"GET", "/employees/:id/contracts", :HrAccess},
    {"POST", "/employees/:id/contracts", :HrAccess},
    {"POST", "/contracts/:id/approve", :HrAccess},
    {"POST", "/employees/:id/probation-passed", :HrAccess},
    {"POST", "/employees/:id/archive", :HrAccess},
    {"POST", "/employees/:id/restore", :HrAccess},
    {"POST", "/dismissal-documents", :HrAccess},
    {"POST", "/leave-applications", :HrAccess},
    {"GET", "/dismissal-documents/:id", :HrAccess},
    {"GET", "/leave-applications/:id", :HrAccess},
    {"POST", "/dismissal-documents/:id/approve", :HrAccess},
    {"PATCH", "/leave-applications/:id", :HrAccess},
    {"DELETE", "/dismissal-documents/:id", :HrAccess},
    {"DELETE", "/leave-applications/:id", :HrAccess},
    {"POST", "/dismissal-documents/:id/cancel", :HrAccess},
    {"POST", "/leave-applications/:id/approve", :HrAccess},
    {"GET", "/registers/contracts", :HrAccess},
    {"GET", "/registers/assignments", :HrAccess},
    {"GET", "/order-kinds", :HrAccess},
    {"GET", "/working-calendar", :HrAccess},
    {"GET", "/working-calendar/:id", :HrAccess},
    {"GET", "/working-calendar/:id/history", :HrAccess},
    {"POST", "/working-calendar", :HrAccess},
    {"POST", "/working-calendar/:year/take-over", :HrAccess},
    {"PATCH", "/working-calendar/:id", :HrAccess},
    {"POST", "/working-calendar/:id/cancel", :HrAccess},
    {"DELETE", "/working-calendar/:id", :HrAccess},
    {"GET", "/working-calendar/print", :HrAccess},
    {"GET", "/working-calendar/print-empty", :HrAccess},
    {"GET", "/series", :HrAccess}
  ]

  describe "the permission of each route" do
    for {method, path, permission} <- @routes do
      test "#{method} #{path} needs #{permission}" do
        assert Authorization.endpoint_policy_key(unquote(method), "/modules/hr" <> unquote(path)) ==
                 unquote(permission)
      end
    end

    test "the counter route of a number series stays a core route that asks for HrAccess" do
      assert Authorization.endpoint_policy_key("PUT", "/number-sequences/:key/counter") ==
               :HrAccess
    end
  end

  test "every route the HR router serves is a row above, with the same permission" do
    assert Enum.sort(Router.__authz_routes__()) == Enum.sort(@routes)
  end

  describe "declared in priv/modules/hr/access.json" do
    test "every route above is in the file, and nothing else" do
      {:ok, access} = AccessFile.parse(File.read!("priv/modules/hr/access.json"))

      declared =
        for r <- access.routes, do: {r.method, r.path, String.to_existing_atom(r.permission)}

      assert Enum.sort(declared) == Enum.sort(@routes)
    end

    test "the catalog serves them and the manifest declares none" do
      manifest = Hr.manifest()

      assert manifest.route_policies == []
      assert Enum.sort(Catalog.route_policies_of(manifest)) == Enum.sort(@routes)
    end

    test "the core names no route of the module" do
      refute File.read!("lib/letflow/api/authorization.ex") =~ ~s("/modules/hr/)
    end
  end

  describe "a wrong route line is refused" do
    test "a permission the file does not declare: the core's, another module's, a made-up one" do
      for permission <- ["AuditRead", "StockRead", "MadeUpRead", nil] do
        assert parse_route(%{@line | "permission" => permission}) ==
                 {:error, {:access_undeclared_route_permission, permission}}
      end
    end

    test "a method or a path that is not one" do
      assert parse_route(%{@line | "method" => "TRACE"}) ==
               {:error, {:access_invalid_route_method, "TRACE"}}

      for path <- ["things", "/things/", "/../stock", "/things\n", "", 7] do
        assert parse_route(%{@line | "path" => path}) ==
                 {:error, {:access_invalid_route_path, path}}
      end
    end

    test "another key, a missing key, a routes value that is no list" do
      assert parse_route(Map.put(@line, "roles", [])) == {:error, {:access_unknown_key, "roles"}}

      line = Map.delete(@line, "permission")
      assert parse_route(line) == {:error, {:access_invalid_route, line}}

      assert parse(%{"a" => 1}) == {:error, {:access_invalid_routes, %{"a" => 1}}}
    end

    test "the same route twice, in the file or in the file and the manifest" do
      assert parse([@line, @line]) == {:error, {:access_duplicate_route, {"GET", "/things/:id"}}}

      manifest = %{
        id: "made_up",
        permissions: [],
        route_policies: [{"GET", "/things/:id", :MadeUpRead}]
      }

      assert Catalog.validate_access(manifest, text([@line]), []) ==
               {:error, {:access_duplicate_route, {"GET", "/things/:id"}}}
    end

    test "a file without routes is a file with none" do
      text = Jason.encode!(%{"format" => 1, "permissions" => []})
      assert {:ok, %{routes: []}} = AccessFile.parse(text)
    end
  end

  defp text(routes) do
    Jason.encode!(%{
      "format" => 1,
      "permissions" => [%{"name" => "MadeUpOwn", "kind" => "ordinary"}],
      "routes" => routes
    })
  end

  defp parse(routes), do: AccessFile.parse(text(routes))
  defp parse_route(line), do: parse([line])

  describe "an unlisted route is refused" do
    for {method, path} <- [
          {"GET", "/made-up"},
          {"DELETE", "/employees"},
          {"PUT", "/employees/:id"},
          {"GET", "/employees/:id/made-up"},
          {"get", "/employees"},
          {"GET", "/employees/"}
        ] do
      test "#{method} #{path}" do
        key = Authorization.endpoint_policy_key(unquote(method), "/modules/hr" <> unquote(path))
        assert key == :Unknown

        for role <- Authorization.roles() do
          ctx = %AccessContext{
            user_id: Ecto.UUID.generate(),
            roles: [role],
            platform_tenant?: true
          }

          assert Authorization.evaluate_access(ctx, key).kind == :Deny403
        end
      end
    end
  end
end
