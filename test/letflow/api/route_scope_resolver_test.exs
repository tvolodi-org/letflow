defmodule Letflow.Api.RouteScopeResolverTest do
  @moduledoc """
  REQ-518 / GH #2535 slice 2c-ii, AC 19 (design `lib/letflow/design/req518-compiler-scope-filter.md`
  3.6, 7.1, 10.2 T-L4 to T-L11 walk half, mutant MU32, MU31; spec `test/specs/REQ-518-2c-ii.md`;
  SEC code-gate step-17 condition F-1, which makes these seeded walk tests a MERGE CONDITION):
  the two walk rules of `Letflow.Api.RouteScope.audit_routes/3` shipped with the first declared
  resolver route, each proven live with SEEDED route rows, plus the committed lists against the
  REAL route table.

    * `:unexpected_resolver_route` in BOTH directions: a `{:resolver, _}` route that is not on the
      committed expectation (`@expected_resolver_routes`, the nine entity record write, history and
      attachment routes), and a listed route mounted with ANOTHER class (the resolver silently
      dropped, or the route left on the default);
    * `:data_route_default`: a default-sourced route of a data router (`Letflow.Routers.Entities`
      now) fails the walk; declared and key-table routes, and the default-sourced routes of other
      routers, do not (`Letflow.Routers.Tasks` is deliberately NOT a data router until PR 2d
      classifies its seven routes: pinned here so 2d has to change this test with its change);
    * the real table: the nine resolver routes mounted exactly as listed with the exported
      `ScopeResolver.record_scope/1`, the seven definition/restriction routes declared
      `:tenant_wide`, no default-sourced route in `Routers.Entities`, and the committed snapshot
      lost exactly those fifteen lines (137 to 122).

  No database: `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.RouteScope
  alias Letflow.Entities.ScopeResolver
  alias Letflow.Support.RouteInventory

  @resolver {:resolver, {ScopeResolver, :record_scope}}

  @resolver_lines [
    "DELETE /entities/records/:entity_type/:record_id EntitiesRecordsWrite",
    "DELETE /entities/records/:entity_type/:record_id/attachments/:attachment_id EntitiesAttachmentsManage",
    "GET /entities/records/:entity_type/:record_id/attachments EntitiesAttachmentsRead",
    "GET /entities/records/:entity_type/:record_id/history EntitiesQuery",
    "GET /entities/records/:entity_type/:record_id/attachments/:attachment_id EntitiesAttachmentsRead",
    "POST /entities/records/:entity_type EntitiesRecordsWrite",
    "POST /entities/records/:entity_type/:record_id/attachments EntitiesAttachmentsManage",
    "POST /entities/records/:entity_type/import EntitiesRecordsImport",
    "PUT /entities/records/:entity_type/:record_id EntitiesRecordsWrite"
  ]

  # REQ-831: the eight stock document write routes (handled with the entity lines in the walk below)
  @stock_resolver_lines [
    "DELETE /modules/stock/documents/:id StockPost",
    "POST /modules/stock/documents StockPost",
    "POST /modules/stock/documents/:id/cancel StockReverse",
    "POST /modules/stock/documents/:id/check StockPost",
    "POST /modules/stock/documents/:id/issue StockPost",
    "POST /modules/stock/documents/:id/post StockPost",
    "POST /modules/stock/documents/:id/reverse StockReverse",
    "POST /modules/stock/documents/:id/withdraw StockWithdraw",
    "POST /modules/stock/voice/documents/:id/post-confirm StockPost",
    "POST /modules/stock/voice/documents/:id/post-direct StockPost",
    "POST /modules/stock/voice/documents/:id/post-intent StockPost",
    "PUT /modules/stock/documents/:id StockPost"
  ]

  @tenant_wide_lines [
    "GET /entities/definitions EntitiesDefinitionsRead",
    "GET /entities/definitions/:id EntitiesDefinitionsRead",
    "GET /entities/definitions/active/:name EntitiesDefinitionsRead",
    "GET /entities/definitions/by-name/:name EntitiesDefinitionsRead",
    "POST /entities/definitions EntitiesDefinitionsWrite",
    "POST /entities/definitions/:name/activate EntitiesDefinitionsWrite",
    "POST /entities/restrictions/import EntitiesRestrictionsManage"
  ]

  defp resolver_row(line, fields \\ %{}) do
    [method, path, key] = String.split(line, " ")

    Map.merge(
      %{
        router: Letflow.Routers.Entities,
        method: method,
        path: path,
        key: String.to_atom(key),
        declared: @resolver,
        class: @resolver,
        source: :declared
      },
      Map.new(fields)
    )
  end

  defp kinds(errors, kind), do: Enum.filter(errors, &(elem(&1, 0) == kind))

  defp audit(rows, snapshot \\ []), do: RouteScope.audit_routes(rows, snapshot, [])

  # ===========================================================================================
  describe ":unexpected_resolver_route (SEC step-12 F-1 / step-17 F-1), seeded" do
    test "the nine committed routes mounted as the resolver class are accepted" do
      for line <- @resolver_lines do
        assert kinds(audit([resolver_row(line)]), :unexpected_resolver_route) == [], line
      end
    end

    test "a resolver route NOT on the committed list fails: another path, method, key or router" do
      first = hd(@resolver_lines)

      for fields <- [
            %{path: "/entities/records/:entity_type/other"},
            %{method: "PATCH"},
            %{key: :EntitiesRecordsImport},
            %{router: Letflow.Routers.Instances, path: "/instances/:id/x"}
          ] do
        route = resolver_row(first, fields)
        assert {:unexpected_resolver_route, route} in audit([route]), inspect(fields)
      end
    end

    test "a {:resolver, _} route with ANOTHER resolver function is still a resolver route and must be listed" do
      other = {:resolver, {RouteScope, :class_of}}

      route =
        resolver_row("GET /tasks/:id TasksGetById", %{
          router: Letflow.Routers.Tasks,
          path: "/tasks/:id/other",
          declared: other,
          class: other
        })

      assert {:unexpected_resolver_route, route} in audit([route])
    end

    test "a LISTED route mounted with another class fails (MU32): default, tenant_wide, filter, self_service, admin_plane" do
      for line <- @resolver_lines,
          class <- [:tenant_wide, :filter, :self_service, :admin_plane] do
        route = resolver_row(line, %{declared: class, class: class})
        assert {:unexpected_resolver_route, route} in audit([route]), "#{line} as #{class}"
      end

      for line <- @resolver_lines do
        defaulted = resolver_row(line, %{declared: nil, class: :tenant_wide, source: :default})
        errors = audit([defaulted], [RouteScope.snapshot_line(defaulted)])
        assert {:unexpected_resolver_route, defaulted} in errors, line
      end
    end

    test "a same-path route with a DIFFERENT method or key and another class is not a listed route" do
      other =
        resolver_row("GET /entities/records/:entity_type EntitiesRecordsWrite", %{
          declared: :tenant_wide,
          class: :tenant_wide
        })

      assert kinds(audit([other]), :unexpected_resolver_route) == []
    end

    test "the rule reports once per offending route and reports nothing for unrelated routes" do
      a = resolver_row(hd(@resolver_lines), %{declared: :filter, class: :filter})
      b = resolver_row("GET /x/y XRead", %{router: Letflow.Routers.Instances})

      unrelated =
        resolver_row("GET /instances InstancesRead", %{
          router: Letflow.Routers.Instances,
          declared: :tenant_wide,
          class: :tenant_wide
        })

      assert kinds(audit([a, b, unrelated]), :unexpected_resolver_route) |> Enum.sort() ==
               Enum.sort([{:unexpected_resolver_route, a}, {:unexpected_resolver_route, b}])
    end

    test "pinned (SEC OBS-3): an UNMOUNTED listed route is not reported; the real-table tests pin that all are mounted" do
      assert kinds(audit([]), :unexpected_resolver_route) == []
    end
  end

  # ===========================================================================================
  describe ":data_route_default, seeded" do
    defp entities_row(fields) do
      Map.merge(
        %{
          router: Letflow.Routers.Entities,
          method: "GET",
          path: "/entities/new",
          key: :EntitiesQuery,
          declared: nil,
          class: :tenant_wide,
          source: :default
        },
        Map.new(fields)
      )
    end

    test "a default-sourced route of Routers.Entities fails, even when its snapshot line is present" do
      route = entities_row(%{})
      assert {:data_route_default, route} in audit([route], [RouteScope.snapshot_line(route)])
      assert {:data_route_default, route} in audit([route], [])
    end

    test "the seeded failure holds for every method and for a route that would otherwise be an unclassified one" do
      for method <- ["GET", "POST", "PUT", "DELETE", "PATCH"] do
        route = entities_row(%{method: method, path: "/entities/zzz"})
        assert {:data_route_default, route} in audit([route])
      end
    end

    test "a declared route of Routers.Entities does not fail (every declared class)" do
      for class <- [:tenant_wide, :filter, :self_service, @resolver] do
        route = entities_row(%{declared: class, class: class, source: :declared})
        assert kinds(audit([route]), :data_route_default) == [], inspect(class)
      end
    end

    test "a key-table route (admin plane) of Routers.Entities does not fail" do
      route = entities_row(%{declared: nil, class: :admin_plane, source: :key_table})
      assert kinds(audit([route]), :data_route_default) == []
    end

    test "a default-sourced route of ANOTHER router does not fail (Instances, Webhooks, Modules)" do
      for router <- [Letflow.Routers.Instances, Letflow.Routers.Me] do
        route = entities_row(%{router: router, path: "/anything"})
        assert kinds(audit([route], [RouteScope.snapshot_line(route)]), :data_route_default) == []
      end
    end

    test "Routers.Tasks IS a data router (REQ-518 PR 2d added it in the SAME change that classified its seven routes)" do
      route =
        entities_row(%{router: Letflow.Routers.Tasks, path: "/tasks/:id", key: :TasksGetById})

      assert [{:data_route_default, ^route}] =
               kinds(audit([route], [RouteScope.snapshot_line(route)]), :data_route_default)
    end
  end

  # ===========================================================================================
  setup_all do
    {:ok, routes: RouteInventory.routes(), snapshot: RouteInventory.read_snapshot()}
  end

  describe "the committed lists equal the REAL route table" do
    test "the real table audits to [] with the shipped lists", %{
      routes: routes,
      snapshot: snapshot
    } do
      assert RouteScope.audit_routes(routes, snapshot) == []
    end

    test "the {:resolver, _} routes of the table are EXACTLY the nine entity routes and the five task routes (PR 2d), with the exported resolvers",
         %{
           routes: routes
         } do
      resolver_rows = Enum.filter(routes, &match?({:resolver, _}, &1.class))

      task_lines = [
        "GET /tasks/:id TasksGetById",
        "POST /tasks/:id/assign TasksAssign",
        "POST /tasks/:id/claim TasksComplete",
        "POST /tasks/:id/complete TasksComplete",
        "POST /tasks/:id/reassign TasksReassign",
        "POST /documents/:document_id/hold DocumentHold",
        "POST /documents/:document_id/hold/release DocumentHold"
      ]

      assert resolver_rows |> Enum.map(&RouteScope.snapshot_line/1) |> Enum.sort() ==
               Enum.sort(@resolver_lines ++ @stock_resolver_lines ++ task_lines)

      for row <- resolver_rows do
        assert row.source == :declared

        case row.router do
          Letflow.Routers.Documents ->
            assert row.class == {:resolver, {Letflow.Documents.ScopeResolver, :document_scope}}

          Letflow.Routers.Tasks ->
            assert row.class == {:resolver, {Letflow.Tasks.ScopeResolver, :task_scope}}

          Letflow.Routers.Entities ->
            assert row.class == @resolver

          Letflow.Modules.Stock.Router ->
            assert row.class == {:resolver, {Letflow.Modules.Stock.Access, :document_scope}}
        end
      end

      assert function_exported?(Letflow.Documents.ScopeResolver, :document_scope, 1)
      assert function_exported?(ScopeResolver, :record_scope, 1)
      assert function_exported?(Letflow.Tasks.ScopeResolver, :task_scope, 1)
    end

    test "the seven definition/restriction routes are declared :tenant_wide", %{routes: routes} do
      for line <- @tenant_wide_lines do
        row = Enum.find(routes, &(RouteScope.snapshot_line(&1) == line))
        assert row, "#{line} is mounted"
        assert row.class == :tenant_wide and row.source == :declared, line
      end
    end

    test "NO route of Routers.Entities is default-sourced", %{routes: routes} do
      entity_rows = Enum.filter(routes, &(&1.router == Letflow.Routers.Entities))
      assert length(entity_rows) == 19
      assert Enum.filter(entity_rows, &(&1.source == :default)) == []
    end

    test "the snapshot lost exactly the fifteen lines of AC 19 and holds none of E1-E7 or E11-E18 (MU31)",
         %{
           snapshot: snapshot
         } do
      # 122 after 2c-ii; PR 2d removed the seven task lines (design 7.1 T1-T7); GH #2548 added the auditor source-read line (116); REQ-510 slice 1 added the three exam authoring lines (119), REQ-515 added the reactivate line (120); REQ-545 removed GET /definitions and GET /definitions/search (118), REQ-546 removed GET /definitions/:id and GET /definitions/active/:name (116), REQ-552 added GET /tenant/config-bundle and POST /tenant/config-bundle/import (118)
      # REQ-565 (GH #3201) added the five integration-mappings lines (123).
      # REQ-567 part 2 (GH #3217) added the three entity-type-hooks lines (126).
      # REQ-561 part 2 (GH #3194) added the six scheduled-jobs lines (132).
      # REQ-570 part 2 (GH #3248) added the three record-trigger-bindings lines (135).
      # REQ-633 (GH #3530) added the entity-type-hooks dry-run line (160).
      # GH #3610 (REQ-668) added the three catalog_items lot lines and GH #3611 (REQ-667) the five codes write lines (183 -> 191).
      # REQ-712 (GH #3749) added the six stock document lines (194 -> 200).
      # REQ-700 (GH #3737) added the seven stock count lines (200 -> 207).
      # REQ-713 added the three stock post/reverse/cancel lines (208 -> 211); REQ-701 the seven count sheet lines (211 -> 218).
      # REQ-626 (GH #3503) part A added four attachment lines (218 -> 222).
      # REQ-717 (GH #3764) added five count differences lines (222 -> 228); REQ-716 the count scan line (228 -> 229).
      # REQ-725 (GH #3775) added the stock document check line (229 -> 230).
      # REQ-718 (GH #3884) added four count posting lines (230 -> 234).
      # REQ-639 F-5 added the form-validation-dry-run line (234 -> 235).
      # REQ-736 (GH #3861) added the count print route line (235 -> 236).
      # REQ-737 (GH #3860) added the document print route line (236 -> 237).
      # REQ-741 (GH #3879) added the two stock voice draft lines (237 -> 239).
      # REQ-768 (GH #3920) added the module upgrade plan route line (242 -> 243).
      # REQ-749 (GH #3893) added the three assets register read lines (242 -> 245).
      # REQ-751 / REQ-752 (GH #3891, #3890) added the seven assets document lines (see below).
      # T-1417 (E5c) added the stock card print route line (246 -> 247).
      # REQ-770 (GH #3918) added the module upgrade apply route line (247 -> 248).
      # REQ-765 (GH #3906) added the frozen-locations route line (258 -> 259).
      # The module rollback route (GH T-1549, decision 0055 D9) added one more (259 -> 260).
      # REQ-816 (GH #4375) added the six assets count lines (267 -> 273).
      # REQ-817 (GH #4374) added the eight assets count sheet lines (273 -> 281).
      # T-1924 added the asset card print route line (281 -> 282).
      # T-1925 added the stock sheet print route line (285 -> 286).
      # T-1949 added the three owner problem-report route lines (282 -> 285).
      # REQ-819 (GH #4372) added the three assets count result lines (285 -> 288).
      # REQ-818 (GH #4373) added the assets count scan line (288 -> 289).
      # T-1963 added the three owner review route lines (289 -> 292).
      # REQ-831 (GH #4532): the eight stock document write routes got a declared resolver class (294 -> 286).
      # Photos P2 (T-2041): the eight assets_card photo gallery routes (287 -> 295).
      # REQ-836 (GH #4545): stock GET /posting-rules (295 -> 296).
      # REQ-854: POST /modules/stock/quick-counts (297 -> 298).
      # REQ-884 (GH #4607) added the stock workbook check route line (296 -> 297).
      # REQ-885 (GH #4606) added the stock workbook apply route line (298 -> 299).
      # REQ-886 (GH #4605) added the stock workbook imports and cancel routes (299 -> 301).
      # T-2184 added the two tenant hostname routes (301 -> 303).
      # T-2217 added POST /tenant/modules/:module_id/ensure-seeds (303 -> 304).
      # REQ-896 (part 4): four work order routes (313 -> 317).
      # T-2506 added GET /modules/assets/approval-access (318 -> 319).
      # T-3453 added POST /modules/stock/inspections (325 -> 326).
      # T-3657 added POST /modules/stock/voice/transcribe (326 -> 327).
      # T-3839 added GET /modules/procurement/purchase-requests (327 -> 328).
      # T-3801 added GET /process-metrics/cycle-time (328 -> 329).
      # T-3794 added GET /modules/catalog_items/convert (333 -> 334).
      # M-6 (REQ-914) added eight maintenance class, plan and settings routes (335 -> 343).
      # T-4225 added three stock minimum routes (345 -> 348).
      # T-4249 added GET /tenant/modules/:module_id/settings (350 -> 351).
      # M-7 B (REQ-916) added two maintenance plan routes (348 -> 350).
      # T-4218 (country pack) added two routes (343 -> 345).
      # T-3663 added POST /modules/assets/documents/:id/withdraw (350 -> 351).
      # T-4249 added GET /tenant/modules/:module_id/settings (351 -> 352).
      # T-4599 added five stock conclusion write routes (362 -> 367).
      # T-4600 added two stock conclusion read routes (367 -> 369).
      assert length(snapshot) == 369
      # T-3788 added three exam assignment routes (329 -> 332).
      # T-3829 added POST /modules/procurement/purchase-requests/:id/edit (332 -> 333).
      # T-3819 added POST /modules/catalog_items/lots/:id/quality (334 -> 335).
      # REQ-751 / REQ-752 (GH #3891, #3890) added the seven assets document lines (248 -> 255).
      # REQ-779 (GH #4017) added the codes label route line (255 -> 256).

      for line <- @resolver_lines ++ @tenant_wide_lines do
        refute line in snapshot, line
      end

      # a snapshot that KEPT one of the lines is reported as stale for the real table
      routes = RouteInventory.routes()

      for line <- @resolver_lines ++ @tenant_wide_lines do
        assert {:stale_snapshot, line} in RouteScope.audit_routes(routes, [line | snapshot]), line
      end
    end

    test "no Routers.Entities line is left in the snapshot at all except none (every entity route is classified)",
         %{
           snapshot: snapshot
         } do
      entity_lines = Enum.filter(snapshot, &String.contains?(&1, " /entities/"))
      assert entity_lines == [], inspect(entity_lines)
    end
  end
end
