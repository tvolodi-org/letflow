defmodule Letflow.Routers.MeMenuRoutesTest do
  @moduledoc """
  T-4630 (slice 1 of `docs/bp/platform-side-menu.md`): `GET /me/menu` on `Letflow.Routers.Me`, the
  side-menu records of the caller's installed modules, and rule 20 of `Catalog.validate/2`.

  The router is dispatched for real (`:match` -> `Letflow.Plugs.Authorize` -> `:dispatch`) with a
  hand-set `auth_context`, as in `me_access_test.exs`. The `tenant_modules` rows are written
  directly: the route reads only the row and its status.

  `async: false`: tenant provisioning and the platform-tenant pin are VM-global.
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Menu
  alias Letflow.Modules.Stock
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.Support.PlatformTenantFixture, as: Fixture

  @opts Letflow.Routers.Me.init([])

  @expected [
    {"/admin/stock/documents", "StockRead", "Складские документы", "Қойма құжаттары"},
    {"/admin/stock/balances", "StockRead", "Остатки", "Қалдықтар"},
    {"/admin/stock/movements", "StockRead", "Движения", "Қозғалыстар"},
    {"/admin/stock/counts", "StockRead", "Инвентаризации", "Түгендеулер"},
    {"/admin/stock/low-stock", "StockRead", "Ниже минимума", "Минимумнан төмен"},
    {"/admin/stock/conclusions", "StockRead", "Заключения", "Қорытындылар"},
    {"/admin/stock/quick-count", "StockQuickCount", "Быстрый пересчёт", "Жылдам санақ"}
  ]

  defp menu(ctx, path \\ "/menu", headers \\ []) do
    headers
    |> Enum.reduce(conn(:get, path), fn {k, v}, conn -> put_req_header(conn, k, v) end)
    |> assign(:auth_context, ctx)
    |> assign(:trace_id, "t4630-me-menu-test-trace-id")
    |> then(&Letflow.Routers.Me.call(&1, @opts))
  end

  defp body!(conn) do
    assert conn.status == 200
    Jason.decode!(conn.resp_body)
  end

  defp install!(tenant, id) do
    %TenantModule{}
    |> TenantModule.insert_changeset(%{
      module_id: id,
      version: "0.30.0",
      installed_at: DateTime.utc_now()
    })
    |> Repo.insert!(prefix: tenant.schema_name)
  end

  describe "GET /menu" do
    setup do
      Fixture.unpin!()
      %{a: a, b: b} = Fixture.two_tenants!()
      {:ok, a: a, b: b}
    end

    test "stock installed: the seven items in order, with route, permission and three languages",
         %{a: a} do
      install!(a, "stock")
      body = body!(menu(Fixture.auth_context(a, ["TENANT_ADMIN"])))

      assert body["modules"] == ["stock"]

      assert Enum.map(
               body["items"],
               &{&1["route"], &1["permission"], &1["label"]["ru"], &1["label"]["kk"]}
             ) ==
               @expected

      assert Enum.map(body["items"], & &1["order"]) == [10, 20, 30, 40, 50, 60, 70]
      assert Enum.all?(body["items"], &(&1["module"] == "stock"))

      assert hd(body["items"]) == %{
               "key" => "stock.documents",
               "module" => "stock",
               "order" => 10,
               "route" => "/admin/stock/documents",
               "permission" => "StockRead",
               "label" => %{
                 "en" => "Stock documents",
                 "ru" => "Складские документы",
                 "kk" => "Қойма құжаттары"
               }
             }
    end

    test "without stock: no items and no module named", %{a: a} do
      assert body!(menu(Fixture.auth_context(a, ["TENANT_ADMIN"]))) ==
               %{"modules" => [], "items" => []}
    end

    test "stock uninstalled: no items", %{a: a} do
      a
      |> install!("stock")
      |> TenantModule.status_changeset(:uninstalled)
      |> Repo.update!(prefix: a.schema_name)

      assert body!(menu(Fixture.auth_context(a, ["TENANT_ADMIN"]))) ==
               %{"modules" => [], "items" => []}
    end

    test "an installed module without menu records is not named", %{a: a} do
      install!(a, "org")

      assert body!(menu(Fixture.auth_context(a, ["TENANT_ADMIN"]))) ==
               %{"modules" => [], "items" => []}
    end

    test "a person without StockRead gets the module's name and none of its items", %{a: a} do
      install!(a, "stock")

      assert body!(menu(Fixture.auth_context(a, ["TENANT_AUDITOR"]))) ==
               %{"modules" => ["stock"], "items" => []}
    end

    test "another company's modules never appear, whatever the request carries", %{a: a, b: b} do
      install!(b, "stock")
      ctx = Fixture.auth_context(a, ["TENANT_ADMIN"])

      assert body!(menu(ctx)) == %{"modules" => [], "items" => []}

      spoofed =
        menu(ctx, "/menu?tenant_id=#{b.tenant_id}", [{"x-tenant-id", b.tenant_id}])

      assert body!(spoofed) == %{"modules" => [], "items" => []}
    end

    test "a request without a bearer token answers 401" do
      conn =
        conn(:get, "/api/v1/me/menu") |> Letflow.Router.call(Letflow.Router.init([]))

      assert conn.status == 401
    end
  end

  describe "Menu.for_caller/3" do
    test "an item is left out when its own permission is not held" do
      answer = Menu.for_caller(["stock"], ["StockRead"])

      assert Enum.map(answer["items"], & &1["route"]) ==
               for({route, "StockRead", _ru, _kk} <- @expected, do: route)

      assert [%{"route" => "/admin/stock/quick-count"}] =
               Menu.for_caller(["stock"], ["StockQuickCount"])["items"]
    end

    test "items follow the record's order, not the list's; modules follow the installed order" do
      record = fn id, name, order ->
        %{
          key: "#{id}.#{name}",
          order: order,
          route: "/#{id}/#{name}",
          permission: :P,
          label: %{"en" => name, "ru" => name, "kk" => name}
        }
      end

      manifests = [
        %{id: "one", menu: [record.("one", "late", 20), record.("one", "early", 10)]},
        %{id: "two", menu: [record.("two", "only", 10)]}
      ]

      answer = Menu.for_caller(["two", "gone", "one"], ["P"], manifests)

      assert answer["modules"] == ["two", "one"]
      assert Enum.map(answer["items"], & &1["key"]) == ["two.only", "one.early", "one.late"]
    end
  end

  describe "Catalog.validate/2, rule 20" do
    @record %{
      key: "stock.documents",
      order: 10,
      route: "/admin/stock/documents",
      permission: :StockRead,
      label: %{"en" => "Stock documents", "ru" => "Документы", "kk" => "Құжаттар"}
    }

    defp validate(menu) do
      manifest = Stock.manifest() |> Map.put(:menu, menu)
      known = Catalog.all_manifests() |> Enum.reject(&(&1.id == "stock"))
      Catalog.validate(manifest, known)
    end

    test "the registered stock manifest, an empty list and an absent key are accepted" do
      assert Catalog.validate(Stock.manifest()) == :ok
      assert validate([]) == :ok

      known = Catalog.all_manifests() |> Enum.reject(&(&1.id == "stock"))
      assert Catalog.validate(Map.delete(Stock.manifest(), :menu), known) == :ok
    end

    for language <- ~w(en ru kk) do
      test "a record without #{language} is refused, and one with a blank #{language}" do
        language = unquote(language)

        assert validate([%{@record | label: Map.delete(@record.label, language)}]) ==
                 {:error, {:invalid_menu_label, "stock.documents"}}

        assert validate([%{@record | label: Map.put(@record.label, language, "  ")}]) ==
                 {:error, {:invalid_menu_label, "stock.documents"}}
      end
    end

    test "a permission the module does not declare is refused" do
      assert validate([%{@record | permission: :NoSuchPermission}]) ==
               {:error, {:undeclared_menu_permission, :NoSuchPermission}}
    end

    test "an incomplete record, an unknown field and a value that is no list are refused" do
      incomplete = [Map.delete(@record, :route)]
      assert validate(incomplete) == {:error, {:invalid_menu, incomplete}}

      unknown = [Map.put(@record, :colour, "red")]
      assert validate(unknown) == {:error, {:invalid_menu, unknown}}

      assert validate(%{}) == {:error, {:invalid_menu, %{}}}
    end

    test "a key of another module, a bad order and a relative route are refused" do
      assert validate([%{@record | key: "hr.documents"}]) ==
               {:error, {:invalid_menu_key, "hr.documents"}}

      assert validate([%{@record | order: 0}]) ==
               {:error, {:invalid_menu_order, "stock.documents"}}

      assert validate([%{@record | route: "admin/stock"}]) ==
               {:error, {:invalid_menu_route, "stock.documents"}}
    end

    test "a repeated key and a repeated route are refused" do
      assert validate([@record, %{@record | route: "/admin/stock/other"}]) ==
               {:error, {:duplicate_menu_key, "stock.documents"}}

      assert validate([@record, %{@record | key: "stock.other"}]) ==
               {:error, {:duplicate_menu_route, "/admin/stock/documents"}}
    end
  end
end
