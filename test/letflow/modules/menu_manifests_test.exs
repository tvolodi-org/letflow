defmodule Letflow.Modules.MenuManifestsTest do
  @moduledoc """
  T-4634 (slice 5 of `docs/bp/platform-side-menu.md`): the menu records of the nine modules moved
  after stock. Each record has the address and the permission its item had in the web module's
  own list, words in three languages, and the group the design names.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Menu

  # Address and permission of every item as the web modules listed them before the move, in order
  # (T-4711: the same table is `web/src/test-utils/menuBaseline.ts`).
  @today %{
    "assets" => [
      {"/admin/assets/cards", :AssetsCardWrite},
      {"/admin/assets/documents", :AssetsRead},
      {"/admin/assets/balances", :AssetsRead},
      {"/admin/assets/movements", :AssetsRead},
      {"/admin/assets/counts", :AssetsRead},
      {"/admin/assets/settings", :ModulesManage}
    ],
    "hr" => [
      {"/admin/hr/employees", :HrAccess},
      # T-4830 (HR slice H9, build row H9-3): the working calendar of a year is a page of the
      # module and is in the side menu (the owner checklist 6 and 22).
      {"/admin/hr/calendar", :HrAccess},
      {"/admin/hr/orders", :HrAccess},
      {"/admin/hr/orders?filter=signature", :HrOrdersSignRead},
      {"/admin/hr/series", :HrAccess},
      {"/hr/timesheets", :HrAccess},
      {"/admin/hr/hirings", :HrAccess},
      {"/admin/hr/registers/contracts", :HrAccess}
    ],
    "org" => [
      {"/admin/org/legal-entities", :OrgStructureWrite},
      {"/admin/org/sites", :OrgStructureWrite},
      {"/admin/org/units", :OrgStructureWrite},
      {"/admin/org/positions", :OrgEmployeesWrite},
      {"/admin/org/employees", :OrgEmployeesWrite}
    ],
    "maintenance" => [
      {"/admin/maintenance/requests", :MaintenanceRead},
      {"/admin/maintenance/orders", :MaintenanceRead},
      {"/admin/maintenance/calendar", :MaintenanceRead},
      {"/maintenance/my-orders", :TasksRead},
      # T-4953: the equipment classes and the settings of the module reach the side menu.
      {"/admin/maintenance/classes", :MaintenanceRead},
      # T-4957: the plans of the classes reach the side menu too (order 60).
      {"/admin/maintenance/plans", :MaintenanceRead},
      {"/admin/maintenance/settings", :MaintenanceRead}
    ],
    "exam" => [
      {"/exam", :ExamSessionStart},
      {"/admin/questions", :EntitiesRecordsWrite},
      {"/exam/grading", :ExamGradingRead},
      {"/admin/bilimbaga/exam-builder", :ExamAuthoringWrite}
    ],
    "catalog_items" => [
      {"/admin/catalog/items", :StockRead},
      {"/admin/catalog/lots", :CatalogLotsWrite}
    ],
    "locations" => [
      {"/admin/locations", :LocationsWrite},
      {"/admin/locations/links", :LocationsWrite}
    ],
    "codes" => [{"/admin/codes", :CodesRead}],
    "procurement" => [{"/admin/procurement/requests", :ProcurementRequestRead}],
    # T-4711: stock joins the baseline, so every module with a menu is checked here (the web lists are deleted).
    "stock" => [
      {"/admin/stock/documents", :StockRead},
      {"/admin/stock/balances", :StockRead},
      {"/admin/stock/movements", :StockRead},
      {"/admin/stock/counts", :StockRead},
      {"/admin/stock/low-stock", :StockRead},
      {"/admin/stock/conclusions", :StockRead},
      {"/admin/stock/quick-count", :StockQuickCount}
    ]
  }

  defp manifest(id), do: Enum.find(Catalog.all_manifests(), &(&1.id == id))
  defp records(id), do: Map.get(manifest(id), :menu, [])
  defp items(id), do: records(id) |> Enum.filter(&Map.has_key?(&1, :route))
  defp groups(id), do: records(id) |> Enum.reject(&Map.has_key?(&1, :route))

  for {id, expected} <- @today do
    test "#{id}: the records have the address and permission of today's items" do
      items = unquote(id) |> items() |> Enum.sort_by(& &1.order)
      assert Enum.map(items, &{&1.route, &1.permission}) == unquote(Macro.escape(expected))
    end

    test "#{id}: the manifest passes the catalog check" do
      assert Catalog.validate(manifest(unquote(id))) == :ok
    end

    test "#{id}: every record has words in en, ru and kk" do
      for record <- records(unquote(id)) do
        assert Enum.sort(Map.keys(record.label)) == ["en", "kk", "ru"], record.key
        assert Enum.all?(Map.values(record.label), &(String.trim(&1) != "")), record.key
      end
    end
  end

  test "one group per module with several items; the one-item modules stay flat" do
    roots =
      for id <- Map.keys(@today), into: %{} do
        {id, for(g <- groups(id), not Map.has_key?(g, :parent), do: g.label["en"])}
      end

    assert roots == %{
             "assets" => ["Assets"],
             "hr" => ["HR"],
             "org" => ["Organization"],
             "maintenance" => ["Maintenance"],
             "exam" => ["Exams"],
             "catalog_items" => ["Catalog"],
             "locations" => ["Locations"],
             "codes" => [],
             "procurement" => [],
             "stock" => ["Warehouse"]
           }
  end

  test "HR has the owner's three sub-groups" do
    subs = for g <- groups("hr"), Map.has_key?(g, :parent), do: {g.order, g.label["en"]}
    assert Enum.sort(subs) == [{10, "Hiring"}, {20, "Staff records"}, {30, "Time and payroll"}]

    parents = Map.new(items("hr"), &{&1.route, &1.parent})

    assert parents == %{
             "/admin/hr/hirings" => "hr.hiring",
             "/admin/hr/employees" => "hr.staff_records",
             "/admin/hr/orders" => "hr.staff_records",
             "/admin/hr/orders?filter=signature" => "hr.staff_records",
             "/admin/hr/series" => "hr.staff_records",
             "/admin/hr/registers/contracts" => "hr.staff_records",
             "/admin/hr/calendar" => "hr.time_and_payroll",
             "/hr/timesheets" => "hr.time_and_payroll"
           }
  end

  test "assets has Operations and Reports; the settings sit directly under Assets" do
    parents = Map.new(items("assets"), &{&1.route, &1.parent})

    assert parents == %{
             "/admin/assets/cards" => "assets.operations",
             "/admin/assets/documents" => "assets.operations",
             "/admin/assets/counts" => "assets.operations",
             "/admin/assets/balances" => "assets.analytics",
             "/admin/assets/movements" => "assets.analytics",
             "/admin/assets/settings" => "assets.assets"
           }
  end

  test "Exam builder has its ru and kk words" do
    builder = Enum.find(items("exam"), &(&1.route == "/admin/bilimbaga/exam-builder"))

    assert builder.label == %{
             "en" => "Exam builder",
             "ru" => "Конструктор экзаменов",
             "kk" => "Емтихан құрастырушы"
           }
  end

  describe "rule 20: the permission of a record" do
    defp with_permission(id, permission) do
      Map.put(manifest(id), :menu, [
        %{
          key: "#{id}.probe",
          order: 10,
          label: %{"en" => "Probe", "ru" => "Проба", "kk" => "Сынама"},
          route: "/probe",
          permission: permission
        }
      ])
    end

    test "a core permission is accepted" do
      assert Catalog.validate(with_permission("org", :TasksRead)) == :ok
    end

    test "a permission of a module that depends on this one is accepted" do
      assert Catalog.validate(with_permission("catalog_items", :StockRead)) == :ok
    end

    test "a permission of a module this one depends on is accepted" do
      assert Catalog.validate(with_permission("locations", :OrgStructureWrite)) == :ok
    end

    test "a permission of an unrelated module is refused" do
      assert Catalog.validate(with_permission("exam", :StockRead)) ==
               {:error, {:undeclared_menu_permission, :StockRead}}
    end

    test "a permission nobody declares is refused" do
      assert Catalog.validate(with_permission("org", :NoSuchPermission)) ==
               {:error, {:undeclared_menu_permission, :NoSuchPermission}}
    end
  end

  describe "the answer" do
    for {id, expected} <- @today do
      test "#{id}: a person holding every permission of the module sees today's items, in order" do
        permissions = unquote(Macro.escape(expected)) |> Enum.map(&Atom.to_string(elem(&1, 1)))
        answer = Menu.for_caller([unquote(id)], permissions)

        routes = answer["items"] |> Enum.sort_by(& &1["order"]) |> Enum.map(& &1["route"])
        assert routes == unquote(Macro.escape(expected)) |> Enum.map(&elem(&1, 0))
      end

      test "#{id}: a person holding one permission sees exactly the items of it" do
        for {permission, entries} <- Enum.group_by(unquote(Macro.escape(expected)), &elem(&1, 1)) do
          answer = Menu.for_caller([unquote(id)], [Atom.to_string(permission)])

          assert Enum.sort(Enum.map(answer["items"], & &1["route"])) ==
                   Enum.sort(Enum.map(entries, &elem(&1, 0)))
        end
      end
    end

    test "a person with HrAccess gets the HR groups and the seven items" do
      answer = Menu.for_caller(["org", "hr"], ["HrAccess"])

      assert answer["modules"] == ["org", "hr"]

      assert Enum.sort(Enum.map(answer["groups"], & &1["key"])) ==
               ["hr.hiring", "hr.hr", "hr.staff_records", "hr.time_and_payroll"]

      assert length(answer["items"]) == 7
    end

    test "a person without the permission gets the module's name and nothing of it" do
      assert Menu.for_caller(["hr"], []) == %{"modules" => ["hr"], "groups" => [], "items" => []}
    end
  end

  describe "the words of the locations items" do
    # T-5672: `Letflow.Modules.Locations` kept the words T-5435 renamed in the web. The baseline
    # below compares en only, so ru and kk are pinned here (the words of the web module's labels).
    test "en, ru and kk say storage place, one name per place" do
      assert Map.new(items("locations"), &{&1.route, &1.label}) == %{
               "/admin/locations" => %{
                 "en" => "Storage places",
                 "ru" => "Места хранения",
                 "kk" => "Сақтау орындары"
               },
               "/admin/locations/links" => %{
                 "en" => "Storage place links",
                 "ru" => "Связи мест хранения",
                 "kk" => "Сақтау орындарының байланыстары"
               }
             }
    end
  end

  describe "the web baseline" do
    test "web/src/test-utils/menuBaseline.ts holds the same routes, permissions and English labels as @today, per module" do
      web =
        "web/src/test-utils/menuBaseline.ts"
        |> File.read!()
        |> String.split("\n")
        |> Enum.reduce({nil, %{}}, fn line, {current, acc} ->
          module = Regex.run(~r/^  (\w+): \[/, line)
          entry = Regex.run(~r/to: '([^']+)', label: '([^']+)', permission: '(\w+)'/, line)
          current = if module, do: Enum.at(module, 1), else: current

          case entry do
            [_, route, label, permission] when current != nil ->
              {current,
               Map.update(
                 acc,
                 current,
                 [{route, label, String.to_atom(permission)}],
                 &[{route, label, String.to_atom(permission)} | &1]
               )}

            _ ->
              {current, acc}
          end
        end)
        |> elem(1)

      assert Map.keys(web) |> Enum.sort() == Map.keys(@today) |> Enum.sort()

      for {id, expected} <- @today do
        assert Enum.sort(Enum.map(web[id], fn {route, _label, perm} -> {route, perm} end)) ==
                 Enum.sort(expected),
               id

        # the English label of every manifest item equals the baseline's (the deleted web list's)
        labels = Map.new(items(id), &{&1.route, &1.label["en"]})

        for {route, label, _perm} <- web[id] do
          assert labels[route] == label, "#{id} #{route}"
        end
      end
    end
  end
end
