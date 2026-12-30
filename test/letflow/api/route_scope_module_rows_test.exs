defmodule Letflow.Api.RouteScopeModuleRowsTest do
  @moduledoc """
  T-4680 (owner D-286): the route rows of the stock and exam modules left
  `Letflow.Api.RouteScope` for the modules' own `priv/modules/<id>/access.json`.

  The first describe block is the no-access-change proof: the permission and the scope class of
  every moved route, as literals taken from the trunk before the move (it passed unchanged on
  that code). The rest proves where the rows live now and that the core walk still applies them.
  No database.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.Authorization
  alias Letflow.Api.RouteScope
  alias Letflow.Modules.AccessFile
  alias Letflow.Modules.Catalog
  alias Letflow.Support.RouteInventory

  @stock {:resolver, {Letflow.Modules.Stock.Access, :document_scope}}

  # {method, full path, policy key}: the twelve rows that stood in route_scope.ex.
  @stock_rows [
    {"DELETE", "/modules/stock/documents/:id", :StockPost},
    {"POST", "/modules/stock/documents", :StockPost},
    {"POST", "/modules/stock/documents/:id/cancel", :StockReverse},
    {"POST", "/modules/stock/documents/:id/check", :StockPost},
    {"POST", "/modules/stock/documents/:id/issue", :StockPost},
    {"POST", "/modules/stock/documents/:id/post", :StockPost},
    {"POST", "/modules/stock/documents/:id/reverse", :StockReverse},
    {"POST", "/modules/stock/documents/:id/withdraw", :StockWithdraw},
    {"POST", "/modules/stock/voice/documents/:id/post-confirm", :StockPost},
    {"POST", "/modules/stock/voice/documents/:id/post-direct", :StockPost},
    {"POST", "/modules/stock/voice/documents/:id/post-intent", :StockPost},
    {"PUT", "/modules/stock/documents/:id", :StockPost}
  ]

  # The exam rule of route_scope.ex was one for all routes under /modules/exam: :tenant_wide.
  @exam_rows [
    {"POST", "/modules/exam/exam-sessions", :ExamSessionStart},
    {"GET", "/modules/exam/exam-sessions/available", :ExamSessionStart},
    {"GET", "/modules/exam/exam-sessions/mine", :ExamSessionRead},
    {"GET", "/modules/exam/exam-sessions/:id", :ExamSessionRead},
    {"PUT", "/modules/exam/exam-sessions/:id/answers/:question_id", :ExamSessionSave},
    {"POST", "/modules/exam/exam-sessions/:id/submit", :ExamSessionSubmit},
    {"POST", "/modules/exam/exam-sessions/:id/events", :ExamSessionReportEvent},
    {"POST", "/modules/exam/exam-sessions/:id/certificate", :ExamCertificateIssue},
    {"GET", "/modules/exam/exam-sessions/:id/certificate/download", :ExamCertificateIssue},
    {"POST", "/modules/exam/authoring/:entity_type", :ExamAuthoringWrite},
    {"PUT", "/modules/exam/authoring/:entity_type/:record_id", :ExamAuthoringWrite},
    {"DELETE", "/modules/exam/authoring/:entity_type/:record_id", :ExamAuthoringWrite},
    {"POST", "/modules/exam/assignments", :ExamAuthoringWrite},
    {"GET", "/modules/exam/assignments", :ExamAuthoringWrite},
    {"DELETE", "/modules/exam/assignments/:record_id", :ExamAuthoringWrite},
    {"GET", "/modules/exam/grading-queue", :ExamGradingRead},
    {"GET", "/modules/exam/grading-queue/:session_id/:question_id", :ExamGradingRead},
    {"POST", "/modules/exam/grading-queue/:session_id/:question_id/grade", :ExamGradingWrite}
  ]

  setup_all do
    {:ok, routes: RouteInventory.routes(), snapshot: RouteInventory.read_snapshot()}
  end

  defp mounted(routes, method, path),
    do: Enum.filter(routes, &(&1.method == method and &1.path == path))

  describe "no access change: each route answers to the same permission and scope as on the trunk" do
    test "the twelve stock document routes: policy key and resolver", %{routes: routes} do
      for {method, path, key} <- @stock_rows do
        assert [row] = mounted(routes, method, path), "#{method} #{path}"
        assert {row.key, row.class, row.source} == {key, @stock, :declared}, "#{method} #{path}"
        assert Authorization.endpoint_policy_key(method, path) == key, "#{method} #{path}"
      end
    end

    test "no other stock route has a resolver", %{routes: routes} do
      resolver =
        for %{class: {:resolver, _}, path: "/modules/stock/" <> _} = row <- routes,
            do: {row.method, row.path, row.key}

      assert Enum.sort(resolver) == Enum.sort(@stock_rows)
    end

    test "every exam route: policy key, and the class :tenant_wide", %{routes: routes} do
      for {method, path, key} <- @exam_rows do
        assert [row] = mounted(routes, method, path), "#{method} #{path}"
        assert {row.key, row.class} == {key, :tenant_wide}, "#{method} #{path}"
        assert Authorization.endpoint_policy_key(method, path) == key, "#{method} #{path}"
      end

      exam = Enum.filter(routes, &String.starts_with?(&1.path, "/modules/exam/"))

      assert Enum.sort(Enum.map(exam, &{&1.method, &1.path, &1.key})) == Enum.sort(@exam_rows)
    end

    test "the walk of the real table is clean", %{routes: routes, snapshot: snapshot} do
      assert RouteScope.audit_routes(routes, snapshot) == []
    end
  end

  describe "where the rows live" do
    test "route_scope.ex names no route of the stock or the exam module" do
      source = File.read!("lib/letflow/api/route_scope.ex")

      refute source =~ ~r{"[A-Z]+ /modules/(stock|exam)/}
      refute source =~ ~s("/modules/exam)
      refute source =~ "Letflow.Modules.Stock"
    end

    test "stock's access.json lists the twelve rows as resolver routes" do
      {:ok, access} = AccessFile.parse(File.read!("priv/modules/stock/access.json"))

      declared =
        for %{scope: :resolver} = r <- access.routes,
            do: {r.method, "/modules/stock" <> r.path, String.to_existing_atom(r.permission)}

      assert Enum.sort(declared) == Enum.sort(@stock_rows)
      # T-4685: the file also holds the module's own routes and permissions (see
      # access_files_baseline_test.exs). T-5422: a rule, not a count.
      Letflow.Test.ModuleRouteRule.assert_policies_match_router(Letflow.Modules.Stock)

      used = for r <- access.routes, uniq: true, do: r.permission
      assert used -- Enum.map(access.permissions, & &1.name) == []
    end

    test "exam's access.json says that all its routes are tenant wide" do
      assert {:ok, %{tenant_wide: true, permissions: [], routes: []}} =
               AccessFile.parse(File.read!("priv/modules/exam/access.json"))

      assert "exam" in Catalog.tenant_wide_module_ids()
    end

    test "the catalog gives the walk the twelve lines" do
      expected =
        for {method, path, key} <- @stock_rows, do: "#{method} #{path} #{key}"

      assert Enum.sort(Catalog.resolver_route_lines()) == Enum.sort(expected)
    end

    test "exam's file adds nothing to its manifest, and each file validates against its module" do
      # T-4685: stock's file is the module's own list now; only exam's adds nothing.
      for id <- ["stock", "exam"] do
        {:ok, entry} = Catalog.fetch(id)
        manifest = entry.manifest()

        if id == "exam" do
          assert Catalog.permissions_of(manifest) == manifest.permissions
          assert Catalog.route_policies_of(manifest) == manifest.route_policies
        end

        assert Catalog.validate_access(
                 manifest,
                 File.read!("priv/modules/#{id}/access.json"),
                 Catalog.all_manifests()
               ) == :ok
      end
    end
  end

  describe "the core walk applies the declared rows" do
    test "a declared resolver route mounted with another class fails the walk", %{
      routes: routes,
      snapshot: snapshot
    } do
      for {method, path, _key} <- @stock_rows do
        [target] = mounted(routes, method, path)
        changed = %{target | class: :tenant_wide, declared: :tenant_wide}
        swapped = Enum.map(routes, &if(&1 == target, do: changed, else: &1))

        assert {:unexpected_resolver_route, changed} in RouteScope.audit_routes(swapped, snapshot)
      end
    end

    test "a module route with a resolver that no file declares fails the walk", %{
      routes: routes,
      snapshot: snapshot
    } do
      [target] = mounted(routes, "POST", "/modules/stock/documents")
      extra = %{target | path: "/modules/stock/undeclared"}

      assert {:unexpected_resolver_route, extra} in RouteScope.audit_routes(
               routes ++ [extra],
               snapshot
             )
    end
  end

  describe "the two optional keys of the file format" do
    defp text(extra),
      do: Jason.encode!(Map.merge(%{"format" => 1, "permissions" => []}, extra))

    defp route(extra),
      do: Map.merge(%{"method" => "POST", "path" => "/things", "permission" => "Xyz"}, extra)

    test "a resolver route may name a permission the manifest owns" do
      assert {:ok, %{routes: [%{scope: :resolver, permission: "Xyz"}], tenant_wide: false}} =
               AccessFile.parse(text(%{"routes" => [route(%{"scope" => "resolver"})]}))
    end

    test "without the scope key the permission must still be declared in the file" do
      assert {:error, {:access_undeclared_route_permission, "Xyz"}} =
               AccessFile.parse(text(%{"routes" => [route(%{})]}))
    end

    test "the permission name of a resolver route is format-checked" do
      for bad <- ["not a name", "lower", nil, 1] do
        assert {:error, {:access_invalid_permission_name, ^bad}} =
                 AccessFile.parse(
                   text(%{"routes" => [route(%{"scope" => "resolver", "permission" => bad})]})
                 )
      end
    end

    test "a value outside the closed lists is refused, on a route and on the file" do
      for bad <- ["filter", "self_service", "tenant_wide", nil, true] do
        assert {:error, {:access_invalid_route_scope, ^bad}} =
                 AccessFile.parse(text(%{"routes" => [route(%{"scope" => bad})]}))
      end

      for bad <- ["resolver", "self_service", nil, false] do
        assert {:error, {:access_invalid_scope, ^bad}} = AccessFile.parse(text(%{"scope" => bad}))
      end
    end

    test "a resolver route that is not exactly a route of the manifest is refused" do
      {:ok, entry} = Catalog.fetch("stock")
      manifest = entry.manifest()

      for {path, permission} <- [{"/no-such-route", "StockPost"}, {"/documents", "StockRead"}] do
        file =
          text(%{
            "routes" => [
              route(%{"scope" => "resolver", "path" => path, "permission" => permission})
            ]
          })

        assert {:error, {:access_resolver_route_not_declared, {"POST", ^path}}} =
                 Catalog.validate_access(manifest, file, Catalog.all_manifests())
      end
    end
  end
end
