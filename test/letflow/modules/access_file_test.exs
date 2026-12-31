defmodule Letflow.Modules.AccessFileTest do
  @moduledoc """
  T-4645 (owner D-286, `docs/bp/platform-module-independence.md` slice 1): a module's permissions
  are read from `priv/modules/<id>/access.json`, and what each kind means is decided by the core.

  A-1 the HR permissions come from HR's file and from nowhere in core; A-2 the kind `restricted`;
  A-3 `concealed`; A-4 where a company's grants are stored; A-5 a wrong file is refused (made-up
  kind, a role, a core permission, another module's permission); A-6 the matrix prints the kind.

  Pure: compiled code and in-memory text only. The same rules with a real request through the HR
  router are `Letflow.Modules.Hr.AccessFileRoutesTest`.

  The route count of the file is a hand number on purpose (T-5244): a new route of the module must
  be SEEN by a review. When the pin is red, the failure message names the route lines the file holds
  and the pin does not have, the count the file holds and what a reviewer has to check first, so the
  writer does not have to hunt for the number to change. Both lists of the message read "(none)"
  when the router and the file already hold the same routes: only the count is stale then.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Api.Authorization
  alias Letflow.Api.PermissionMatrix
  alias Letflow.Api.TenantGrants
  alias Letflow.Modules.AccessFile
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Hr.Router

  @hr [:HrAccess, :HrOrdersSignRead]
  @grantable_roles [
    :TENANT_ADMIN,
    :TENANT_AUDITOR,
    :STOREKEEPER,
    :PROCESS_DESIGNER,
    :PROCESS_OPERATOR,
    :TASK_WORKER
  ]

  # A made-up module: the manifest a file is validated against.
  @manifest %{id: "made_up", permissions: []}

  defp file(permissions, extra \\ %{}) do
    Jason.encode!(
      Map.merge(
        %{"format" => 1, "grants_key" => "role_grants", "permissions" => permissions},
        extra
      )
    )
  end

  defp validate(text), do: Catalog.validate_access(@manifest, text, Catalog.all_manifests())

  describe "A-1 declared by the module" do
    test "the two HR permissions are HR's, from its access.json" do
      {:ok, hr} = Catalog.fetch("hr")

      assert hr.manifest().permissions == []
      assert Catalog.permissions_of(hr.manifest()) == @hr

      for permission <- @hr do
        refute permission in Authorization.core_permissions()
        assert permission in Authorization.permissions()
        assert Authorization.permission_scope(permission) == :tenant
        assert Authorization.required_permission(permission) == permission
      end
    end

    test "the committed file parses to exactly this" do
      # The routes are pinned row by row in `Letflow.Modules.Hr.AccessTest`; the rest of the
      # parsed map is pinned whole here, so no other key can appear unnoticed.
      assert {:ok, parsed} = AccessFile.parse(File.read!("priv/modules/hr/access.json"))
      # T-4750 + T-4776: the merged register of the routes of the hr module holds the 64 routes of
      # the trunk and the route of the kinds of the register (T-4750) on top of them.
      # T-4826 adds the route of the history of one order (P-02) on top of them.
      # T-4832 adds the two print routes of the working calendar (P-06) on top of them.
      # T-4836 adds the approval of a contract (P-12) on top of them.
      # T-5146 adds the two routes of the contract form of an employee (REQ-941 part 2) on top of them.
      # T-5311 adds the route that corrects a Company signer period (REQ-948) on top of them.
      # T-5312 adds the route of the change log of a day of the working calendar (REQ-956) on top
      # of them.
      # T-5464 adds the route of the print languages of the documents of a card (the follow-up of
      # T-5358) on top of them.
      # The pin is a hand number and it stands in two places on purpose: the assert below and the
      # message beside it. Change both when a route of the module is added.
      assert length(parsed.routes) == 74,
             routes_pin_message(parsed.routes, 74, pinned_routes())

      assert Map.delete(parsed, :routes) == %{
               grants_key: "role_grants",
               tenant_wide: false,
               permissions: [
                 %{name: "HrAccess", kind: :restricted, concealed: false},
                 %{name: "HrOrdersSignRead", kind: :restricted, concealed: true}
               ]
             }
    end

    test "every production manifest still validates, the file's names included" do
      for manifest <- Catalog.all_manifests(), manifest.id == "hr" do
        assert Catalog.validate(manifest) == :ok
      end

      assert Catalog.validate_access(
               Enum.find(Catalog.all_manifests(), &(&1.id == "hr")),
               File.read!("priv/modules/hr/access.json"),
               Catalog.all_manifests()
             ) == :ok
    end

    test "a menu record may name a permission of the module's file, and no other module's" do
      hr = Enum.find(Catalog.all_manifests(), &(&1.id == "hr"))

      with_menu = fn permission ->
        Map.put(hr, :menu, [
          %{
            key: "hr.orders",
            order: 10,
            label: %{"en" => "Orders", "ru" => "Приказы", "kk" => "Бұйрықтар"},
            route: "/hr/orders",
            permission: permission
          }
        ])
      end

      for permission <- @hr, do: assert(Catalog.validate(with_menu.(permission)) == :ok)

      assert Catalog.validate(with_menu.(:AssetsRead)) ==
               {:error, {:undeclared_menu_permission, :AssetsRead}}
    end
  end

  describe "A-2 the kind restricted" do
    test "no role holds a restricted permission at the start, the administrators included" do
      for permission <- @hr, role <- Authorization.roles() do
        refute Authorization.role_allows?(role, permission), "#{role} #{permission}"
      end
    end

    test "it can be given to every company role and to no other role" do
      assert Enum.sort(Map.keys(Authorization.grantable())) == Enum.sort(@grantable_roles)

      assert Authorization.grantable() == %{
               TENANT_ADMIN: @hr,
               TENANT_AUDITOR: @hr,
               STOREKEEPER: [:AssetsRead, :AssetsPost] ++ @hr,
               PROCESS_DESIGNER: @hr,
               PROCESS_OPERATOR: @hr,
               TASK_WORKER: @hr
             }
    end

    test "with the grant the role holds it, and only that role" do
      for role <- @grantable_roles, permission <- @hr do
        overlay = %{role => [permission]}
        assert Authorization.has_permission_in_scope?([role], permission, false, overlay)

        for other <- @grantable_roles -- [role] do
          refute Authorization.has_permission_in_scope?([other], permission, false, overlay)
        end
      end
    end

    test "an ordinary module permission is unaffected: the company administrator has it" do
      refute Catalog.restricted_permission?(:StockRead)
      assert Authorization.role_allows?(:TENANT_ADMIN, :StockRead)
      assert Catalog.permission_kinds()[:StockRead] == "ordinary"
    end
  end

  describe "A-3 and A-4" do
    test "concealed is read from the file" do
      assert Catalog.concealed_permission?(:HrOrdersSignRead)
      refute Catalog.concealed_permission?(:HrAccess)
      refute Catalog.concealed_permission?(:StockRead)
      refute Catalog.concealed_permission?(:Unknown)
    end

    test "the grants store and the owner module of each permission are read from the file" do
      assert TenantGrants.stores() == [
               {"assets", "storekeeper_grants", :list, [:AssetsRead, :AssetsPost]},
               {"hr", "role_grants", :map, @hr}
             ]

      assert TenantGrants.permission_module(:HrAccess) == "hr"
      assert TenantGrants.permission_module(:HrOrdersSignRead) == "hr"
      assert TenantGrants.permission_module(:AssetsRead) == "assets"
      assert TenantGrants.permission_module(:AuditRead) == nil
    end
  end

  describe "A-5 a wrong file is refused" do
    test "a made-up kind" do
      text = file([%{"name" => "MadeUpRead", "kind" => "everybody"}])
      assert validate(text) == {:error, {:access_unknown_kind, "everybody"}}
    end

    test "a role, on a permission or on the file" do
      text =
        file([%{"name" => "MadeUpRead", "kind" => "ordinary", "roles" => ["STOREKEEPER"]}])

      assert validate(text) == {:error, {:access_unknown_key, "roles"}}

      text = file([], %{"role_grants" => %{"STOREKEEPER" => ["MadeUpRead"]}})
      assert validate(text) == {:error, {:access_unknown_key, "role_grants"}}
    end

    test "a permission of the core" do
      text = file([%{"name" => "AuditRead", "kind" => "restricted"}])
      assert validate(text) == {:error, {:core_permission_collision, :AuditRead}}
    end

    test "another module's permission, from its manifest or from its file" do
      text = file([%{"name" => "StockRead", "kind" => "restricted"}])

      assert validate(text) ==
               {:error, {:permission_declared_by_other_module, :StockRead, "stock"}}

      text = file([%{"name" => "HrAccess", "kind" => "ordinary"}])
      assert validate(text) == {:error, {:permission_declared_by_other_module, :HrAccess, "hr"}}
    end

    test "a name the manifest already lists" do
      manifest = %{id: "made_up", permissions: [:MadeUpRead]}
      text = file([%{"name" => "MadeUpRead", "kind" => "restricted"}])

      assert Catalog.validate_access(manifest, text, []) ==
               {:error, {:access_duplicate_permission, :MadeUpRead}}
    end

    test "a name twice, a malformed name, a malformed concealed, a missing grants key" do
      entry = %{"name" => "MadeUpRead", "kind" => "ordinary"}

      assert validate(file([entry, entry])) ==
               {:error, {:access_duplicate_permission, "MadeUpRead"}}

      assert validate(file([%{entry | "name" => "made up"}])) ==
               {:error, {:access_invalid_permission_name, "made up"}}

      assert validate(file([Map.put(entry, "concealed", "yes")])) ==
               {:error, {:access_invalid_concealed, "yes"}}

      text =
        Jason.encode!(%{
          "format" => 1,
          "permissions" => [%{"name" => "MadeUpRead", "kind" => "restricted"}]
        })

      assert validate(text) == {:error, {:access_invalid_grants_key, nil}}
    end

    test "not JSON, not an object, another format" do
      assert validate("nonsense") == {:error, {:access_not_an_object, nil}}
      assert validate("[]") == {:error, {:access_not_an_object, nil}}

      assert validate(file([], %{"format" => 2})) == {:error, {:access_unsupported_format, 2}}
    end

    test "a wrong route line" do
      declared = [%{"name" => "MadeUpRead", "kind" => "ordinary"}]
      ok = %{"method" => "GET", "path" => "/things/:id", "permission" => "MadeUpRead"}
      routes = &validate(file(declared, %{"routes" => &1}))

      assert routes.([ok]) == :ok

      assert routes.([%{ok | "method" => "TRACE"}]) ==
               {:error, {:access_invalid_route_method, "TRACE"}}

      assert routes.([%{ok | "path" => "things"}]) ==
               {:error, {:access_invalid_route_path, "things"}}

      # a path is relative to the module's mount: the full address would never match
      assert routes.([%{ok | "path" => "/modules/made_up/things"}]) ==
               {:error, {:access_invalid_route_path, "/modules/made_up/things"}}

      assert routes.([%{ok | "permission" => "AuditRead"}]) ==
               {:error, {:access_undeclared_route_permission, "AuditRead"}}

      assert routes.([ok, ok]) == {:error, {:access_duplicate_route, {"GET", "/things/:id"}}}
    end

    test "reading a file's text creates no atom (G-12 unsafe_atom)" do
      name = "NoAtom" <> Integer.to_string(System.unique_integer([:positive]))
      text = file([%{"name" => name, "kind" => "ordinary"}])

      assert {:ok, %{permissions: [%{name: ^name}]}} = AccessFile.parse(text)
      assert validate(text) == :ok
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end

    test "a correct file of the made-up module is accepted" do
      text =
        file([
          %{"name" => "MadeUpRead", "kind" => "ordinary"},
          %{"name" => "MadeUpSecret", "kind" => "restricted", "concealed" => true}
        ])

      assert validate(text) == :ok
    end
  end

  describe "A-6 the permission matrix prints the kind" do
    setup do
      {:ok, matrix} =
        PermissionMatrix.build([:TENANT_ADMIN], @hr, %{
          allows?: &Authorization.role_allows?/2,
          core_allows?: &Authorization.role_allows_without_module_grants?/2,
          module_permissions: [{"hr", @hr}],
          modules: %{"hr" => "0.9.0"},
          kinds: Map.take(Catalog.permission_kinds(), @hr)
        })

      {:ok, matrix: matrix, text: PermissionMatrix.render(matrix)}
    end

    test "one line per module permission, after the rows, and it parses back", ctx do
      assert String.ends_with?(
               ctx.text,
               "# kind HrAccess=restricted\n# kind HrOrdersSignRead=restricted,concealed\n"
             )

      assert PermissionMatrix.parse(ctx.text) == {:ok, ctx.matrix}
    end

    test "a permission that changes kind makes the golden stale, naming the line", ctx do
      changed = %{ctx.matrix | kinds: Map.put(ctx.matrix.kinds, "HrAccess", "ordinary")}

      assert {:error, {:golden_stale, %{added: added, removed: removed}}} =
               PermissionMatrix.freshness(ctx.matrix, changed)

      assert added == ["# kind HrAccess=ordinary"]
      assert removed == ["# kind HrAccess=restricted"]
    end

    test "a golden from before this slice (no kind lines) still parses", ctx do
      old = String.replace(ctx.text, ~r/# kind [^\n]*\n/, "")
      assert {:ok, %{kinds: kinds}} = PermissionMatrix.parse(old)
      assert kinds == %{}
    end

    test "a malformed kind line is refused", ctx do
      bad = String.replace(ctx.text, "# kind HrAccess=restricted", "# kind HrAccess=everybody")
      assert {:error, {:malformed_row, _line}} = PermissionMatrix.parse(bad)
    end

    test "the committed golden carries the kind of both HR permissions" do
      golden = Letflow.GoldenRows.text()
      assert golden =~ "\n# kind HrAccess=restricted\n"
      assert golden =~ "\n# kind HrOrdersSignRead=restricted,concealed\n"
    end
  end

  describe "the failure message of the route-count pin (T-5244)" do
    test "it names the route line to add, the count to write and what to check first" do
      routes = [
        %{method: "GET", path: "/employees", permission: "HrAccess"},
        %{method: "GET", path: "/order-kinds", permission: "HrAccess"}
      ]

      pinned = [{"GET", "/employees"}]

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert length(routes) == 1, routes_pin_message(routes, 1, pinned)
        end

      assert error.message =~ "expected 1, got 2"

      assert error.message =~
               ~s|{"method": "GET", "path": "/order-kinds", "permission": "HrAccess"}|

      assert error.message =~ "the count to write in this test: 2"
      assert error.message =~ "check before adding it"
    end

    test "it names the route line the file lost, too" do
      routes = [%{method: "GET", path: "/employees", permission: "HrAccess"}]
      pinned = [{"GET", "/employees"}, {"GET", "/order-kinds"}]

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert length(routes) == 2, routes_pin_message(routes, 2, pinned)
        end

      assert error.message =~ "expected 2, got 1"
      assert error.message =~ "the route lines the pin has and the file does not:"
      assert error.message =~ "GET /order-kinds"
    end

    test "it says that the count stands in two places in the file" do
      routes = [%{method: "GET", path: "/employees", permission: "HrAccess"}]
      pinned = [{"GET", "/employees"}]

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert length(routes) == 2, routes_pin_message(routes, 2, pinned)
        end

      assert error.message =~ "the count to write in this test: 1"
      assert error.message =~ "it stands in TWO places there"

      assert error.message =~
               "the number in the assert above and the number in the argument of this message"
    end

    test "it says that (none) on both lists means the router and the file agree" do
      routes = [%{method: "GET", path: "/employees", permission: "HrAccess"}]
      pinned = [{"GET", "/employees"}]

      error =
        assert_raise ExUnit.AssertionError, fn ->
          assert length(routes) == 2, routes_pin_message(routes, 2, pinned)
        end

      assert error.message =~ ~s|both lists above are "(none)"|
      assert error.message =~ "only the count is stale"
    end
  end

  # The routes the row-by-row pin of the module holds: `Letflow.Modules.Hr.AccessTest` asserts
  # that the router's own route list IS that pin, so the router's list is the pin the message
  # below diffs the file against.
  defp pinned_routes do
    for {method, path, _permission} <- Router.__authz_routes__(), do: {method, path}
  end

  # The failure message of the route-count pin (T-5244). The count is a hand number on purpose:
  # a new route of the module must be SEEN by a review. The message names the route lines the file
  # holds and the pin does not have, the count the file holds, and what a reviewer checks first.
  defp routes_pin_message(routes, pinned_count, pinned_routes) do
    file_routes = Enum.map(routes, &{&1.method, &1.path})
    by_route = Map.new(routes, &{{&1.method, &1.path}, &1})
    in_file = file_routes -- pinned_routes
    in_pin = pinned_routes -- file_routes

    """
    the route count of priv/modules/hr/access.json is red: expected #{pinned_count}, got #{length(routes)}
    the route lines of the file that the router (and with it the row-by-row pin of test/letflow/modules/hr/access_test.exs) does not have:
    #{route_lines(in_file, by_route)}
    the route lines the pin has and the file does not:
    #{route_lines(in_pin, by_route)}
    #{lists_agree_note(in_file, in_pin)}the count to write in this test: #{length(routes)} (the file to edit: test/letflow/modules/access_file_test.exs) - and it stands in TWO places there: the number in the assert above and the number in the argument of this message; change both.
    check before adding it: a new route of the hr module needs three things and a reviewer must see all of them: a line in priv/modules/hr/access.json, a row in test/letflow/modules/hr/access_test.exs (the row-by-row pin) and the scope the core's route walk expects (test/letflow/api/route_scope_walk_test.exs); the count pin of this test moves by one on purpose, so the new route is seen by a review.
    """
  end

  # "(none)" in both lists means the router and the file hold the same routes: only the count is
  # stale then, and the writer changes the count and nothing else.
  defp lists_agree_note([], []),
    do:
      ~s|both lists above are "(none)": the router and the file hold the same routes, so only the count is stale - change the count and nothing else\n|

  defp lists_agree_note(_in_file, _in_pin), do: ""

  # A route of the file as the line of `priv/modules/hr/access.json` that carries it; a route the
  # file no longer holds is named by its method and its path.
  defp route_lines([], _by_route), do: "  (none)"

  defp route_lines(routes, by_route) do
    Enum.map_join(routes, "\n", fn {method, path} ->
      case Map.fetch(by_route, {method, path}) do
        {:ok, route} ->
          ~s(  {"method": "#{method}", "path": "#{path}", "permission": "#{route.permission}"})

        :error ->
          ~s(  #{method} #{path})
      end
    end)
  end
end
