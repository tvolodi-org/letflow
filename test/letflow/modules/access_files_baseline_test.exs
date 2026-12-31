defmodule Letflow.Modules.AccessFilesBaselineTest do
  @moduledoc """
  T-4685 (owner D-286, follow-up 2): the permissions and the route policies of the assets,
  maintenance, stock, codes, locations, org and catalog_items modules are read from `priv/modules/<id>/access.json`. The lists below are
  the ones the manifests carried on the trunk before the move (origin/main 6529b731d); the set of
  permissions, their kind (`ordinary`, as listed in a manifest) and the route policies, in order,
  are equal. No role's access changed. Pure: it reads the compiled catalog, no database.

  A route a module adds later is appended to its list (the read route of the stored per-card
  exceptions of the maintenance module, T-5504), so the lists are the modules' own route sets and
  not only the state of the move.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Catalog

  @assets_permissions ~w(AssetsCardWrite AssetsPost AssetsReverse AssetsRead AssetsReconcile AssetsCountOrder AssetsCountRecord AssetsApprove AssetsWithdraw)a
  @assets_routes [
    {"POST", "/cards", :AssetsCardWrite},
    {"PATCH", "/cards/:id", :AssetsCardWrite},
    {"POST", "/cards/:id/retire", :AssetsCardWrite},
    {"GET", "/cards/:id/lock", :AssetsRead},
    {"GET", "/cards/:id/print", :AssetsRead},
    {"GET", "/cards/:id/photos", :AssetsRead},
    {"POST", "/cards/:id/photos", :AssetsRead},
    {"GET", "/cards/:id/photos/:photo_id/original", :AssetsRead},
    {"GET", "/cards/:id/photos/:photo_id/thumbnail", :AssetsRead},
    {"PATCH", "/cards/:id/photos/:photo_id", :AssetsRead},
    {"POST", "/cards/:id/photos/:photo_id/main", :AssetsRead},
    {"PUT", "/cards/:id/photos/order", :AssetsRead},
    {"DELETE", "/cards/:id/photos/:photo_id", :AssetsRead},
    {"GET", "/balances", :AssetsRead},
    {"GET", "/movements", :AssetsRead},
    {"GET", "/reconcile", :AssetsReconcile},
    {"GET", "/approval-access", :AssetsApprove},
    {"POST", "/documents", :AssetsPost},
    {"PUT", "/documents/:id", :AssetsPost},
    {"DELETE", "/documents/:id", :AssetsPost},
    {"POST", "/documents/:id/issue", :AssetsPost},
    {"POST", "/documents/:id/check", :AssetsPost},
    {"POST", "/documents/:id/reverse", :AssetsReverse},
    {"POST", "/documents/:id/post", :AssetsPost},
    {"POST", "/documents/:id/cancel", :AssetsReverse},
    {"POST", "/documents/:id/withdraw", :AssetsWithdraw},
    {"GET", "/documents", :AssetsRead},
    {"GET", "/documents/:id", :AssetsRead},
    {"GET", "/documents/:id/print", :AssetsRead},
    {"POST", "/counts", :AssetsCountOrder},
    {"PUT", "/counts/:id", :AssetsCountOrder},
    {"POST", "/counts/:id/issue", :AssetsCountOrder},
    {"POST", "/counts/:id/cancel", :AssetsCountOrder},
    {"GET", "/counts", :AssetsRead},
    {"GET", "/counts/:id", :AssetsRead},
    {"POST", "/counts/:id/open", :AssetsCountRecord},
    {"PUT", "/counts/:id/lines/:line_no", :AssetsCountRecord},
    {"POST", "/counts/:id/surplus-lines", :AssetsCountRecord},
    {"POST", "/counts/:id/close", :AssetsCountRecord},
    {"POST", "/counts/:id/sheet-signatures", :AssetsCountRecord},
    {"GET", "/counts/:id/lines", :AssetsRead},
    {"GET", "/counts/:id/entries", :AssetsRead},
    {"GET", "/counts/:id/sheet-document", :AssetsRead},
    {"POST", "/counts/:id/scan", :AssetsCountRecord},
    {"GET", "/counts/:id/result", :AssetsRead},
    {"PUT", "/counts/:id/result/lines/:line_no", :AssetsRead},
    {"POST", "/counts/:id/result/sign", :AssetsRead},
    {"GET", "/counts/:id/print/sheet", :AssetsRead}
  ]
  @maintenance_permissions ~w(MaintenanceRequestCreate MaintenanceRead MaintenanceOrderManage MaintenancePlanManage MaintenanceMeterReadingEnter)a
  @maintenance_routes [
    {"POST", "/requests", :MaintenanceRequestCreate},
    {"GET", "/requests", :MaintenanceRead},
    {"GET", "/requests/:id", :MaintenanceRead},
    {"POST", "/requests/:id/reject", :MaintenanceOrderManage},
    {"POST", "/requests/:id/photos", :MaintenanceRequestCreate},
    {"GET", "/requests/:id/photos", :MaintenanceRead},
    {"GET", "/requests/:id/photos/:photo_id/original", :MaintenanceRead},
    {"GET", "/requests/:id/photos/:photo_id/thumbnail", :MaintenanceRead},
    {"POST", "/orders", :MaintenanceOrderManage},
    {"GET", "/orders", :MaintenanceRead},
    {"GET", "/orders/:id", :MaintenanceRead},
    {"POST", "/orders/:id/assign", :MaintenanceOrderManage},
    {"POST", "/classes", :MaintenancePlanManage},
    {"GET", "/classes", :MaintenanceRead},
    {"GET", "/classes/:id", :MaintenanceRead},
    {"PUT", "/classes/:id", :MaintenancePlanManage},
    {"PUT", "/cards/:card_id/class", :MaintenancePlanManage},
    {"GET", "/cards/:card_id/plan", :MaintenanceRead},
    {"GET", "/settings", :MaintenanceRead},
    {"PUT", "/settings", :MaintenancePlanManage},
    {"PUT", "/classes/:id/plan", :MaintenancePlanManage},
    {"POST", "/plans/run", :MaintenancePlanManage},
    {"GET", "/plans/due", :MaintenanceRead},
    {"POST", "/cards/:card_id/plan/move", :MaintenancePlanManage},
    {"POST", "/meters", :MaintenancePlanManage},
    {"GET", "/cards/:card_id/meters", :MaintenanceRead},
    {"POST", "/meters/:id/readings", :MaintenanceMeterReadingEnter},
    {"GET", "/meters/:id/readings", :MaintenanceRead},
    {"GET", "/cards/:card_id/class", :MaintenanceRead}
  ]
  @stock_permissions ~w(StockPost StockReverse StockRead StockReconcile StockCountOrder StockCountRecord StockQuickCount StockWorkbookApply StockApprove StockWithdraw StockInspect)a
  @stock_routes [
    {"GET", "/balances", :StockRead},
    {"GET", "/posting-rules", :StockRead},
    {"GET", "/movements", :StockRead},
    {"GET", "/reconcile", :StockReconcile},
    {"POST", "/documents", :StockPost},
    {"PUT", "/documents/:id", :StockPost},
    {"DELETE", "/documents/:id", :StockPost},
    {"POST", "/documents/:id/issue", :StockPost},
    {"POST", "/documents/:id/check", :StockPost},
    {"GET", "/documents", :StockRead},
    {"GET", "/documents/:id", :StockRead},
    {"GET", "/documents/:id/print", :StockRead},
    {"GET", "/stock-card/print", :StockRead},
    {"GET", "/stock-sheet/print", :StockRead},
    {"GET", "/stock-workbook", :StockRead},
    {"POST", "/stock-workbook/check", :StockRead},
    {"POST", "/stock-workbook/apply", :StockWorkbookApply},
    {"GET", "/approval-access", :StockApprove},
    {"GET", "/stock-workbook/imports", :StockRead},
    {"POST", "/stock-workbook/imports/:id/cancel", :StockReverse},
    {"POST", "/documents/:id/post", :StockPost},
    {"POST", "/documents/:id/reverse", :StockReverse},
    {"POST", "/documents/:id/cancel", :StockReverse},
    {"POST", "/documents/:id/withdraw", :StockWithdraw},
    {"POST", "/quick-counts", :StockQuickCount},
    {"POST", "/inspections", :StockInspect},
    {"POST", "/counts", :StockCountOrder},
    {"PUT", "/counts/:id", :StockCountOrder},
    {"POST", "/counts/:id/issue", :StockCountOrder},
    {"POST", "/counts/:id/cancel", :StockCountOrder},
    {"GET", "/counts", :StockRead},
    {"GET", "/counts/:id", :StockRead},
    {"GET", "/frozen-locations", :StockRead},
    {"GET", "/counts/:id/document", :StockRead},
    {"GET", "/counts/:id/paperwork/:kind", :StockRead},
    {"GET", "/counts/:id/print/:kind", :StockRead},
    {"POST", "/counts/:id/open", :StockCountRecord},
    {"POST", "/counts/:id/scan", :StockCountRecord},
    {"GET", "/counts/:id/lines", :StockRead},
    {"PUT", "/counts/:id/lines/:line_no/count", :StockCountRecord},
    {"POST", "/counts/:id/surplus-lines", :StockCountRecord},
    {"GET", "/counts/:id/entries", :StockRead},
    {"POST", "/counts/:id/close", :StockCountRecord},
    {"GET", "/counts/:id/sheet-document", :StockRead},
    {"POST", "/counts/:id/sheet-signatures", :StockCountRecord},
    {"POST", "/counts/:id/differences", :StockCountRecord},
    {"POST", "/counts/:id/differences-signatures", :StockCountRecord},
    {"GET", "/counts/:id/differences", :StockRead},
    {"GET", "/counts/:id/signatures", :StockRead},
    {"POST", "/counts/:id/post", :StockPost},
    {"POST", "/counts/:id/reverse", :StockReverse},
    {"POST", "/counts/:id/posting-record", :StockCountRecord},
    {"GET", "/counts/:id/posting-document", :StockRead},
    {"POST", "/voice/draft", :StockPost},
    {"POST", "/voice/transcribe", :StockPost},
    {"POST", "/voice/draft-text", :StockPost},
    {"POST", "/voice/documents/:id/post-intent", :StockPost},
    {"POST", "/voice/documents/:id/post-direct", :StockPost},
    {"POST", "/voice/documents/:id/post-confirm", :StockPost},
    {"GET", "/minimums", :StockRead},
    {"PUT", "/minimums", :StockPost},
    {"DELETE", "/minimums/:id", :StockPost},
    {"GET", "/conclusions", :StockRead},
    {"GET", "/conclusions/:id", :StockRead},
    {"POST", "/conclusions", :StockPost},
    {"PUT", "/conclusions/:id", :StockPost},
    {"POST", "/conclusions/:id/register", :StockPost},
    {"POST", "/conclusions/:id/cancel", :StockReverse},
    {"DELETE", "/conclusions/:id", :StockPost},
    {"GET", "/conclusions/:id/attachments", :StockRead},
    {"POST", "/conclusions/:id/attachments", :StockPost},
    {"PUT", "/conclusions/:id/attachments/:attachment_id", :StockPost},
    {"DELETE", "/conclusions/:id/attachments/:attachment_id", :StockPost},
    {"GET", "/conclusions/:id/attachments/:attachment_id/content", :StockRead}
  ]

  @codes_permissions ~w(CodesWrite CodesRead)a
  @codes_routes [
    {"POST", "/receive", :CodesWrite},
    {"POST", "/:id/assign", :CodesWrite},
    {"POST", "/:id/release", :CodesWrite},
    {"POST", "/:id/retire", :CodesWrite},
    {"POST", "/:id/value", :CodesWrite},
    {"POST", "/resolve", :CodesRead},
    {"POST", "/labels", :CodesRead}
  ]
  @locations_permissions ~w(LocationsWrite)a
  @locations_routes [
    {"POST", "/nodes", :LocationsWrite},
    {"PATCH", "/nodes/:id", :LocationsWrite},
    {"POST", "/nodes/:id/move", :LocationsWrite},
    {"POST", "/nodes/:id/retire", :LocationsWrite},
    {"POST", "/links", :LocationsWrite},
    {"POST", "/links/retire", :LocationsWrite}
  ]
  @org_permissions ~w(OrgStructureWrite OrgEmployeesWrite)a
  @org_routes [
    {"POST", "/legal-entities", :OrgStructureWrite},
    {"PATCH", "/legal-entities/:id", :OrgStructureWrite},
    {"POST", "/legal-entities/:id/retire", :OrgStructureWrite},
    {"POST", "/sites", :OrgStructureWrite},
    {"PATCH", "/sites/:id", :OrgStructureWrite},
    {"POST", "/sites/:id/retire", :OrgStructureWrite},
    {"POST", "/units", :OrgStructureWrite},
    {"PATCH", "/units/:id", :OrgStructureWrite},
    {"POST", "/units/:id/move", :OrgStructureWrite},
    {"POST", "/units/:id/retire", :OrgStructureWrite},
    {"POST", "/positions", :OrgEmployeesWrite},
    {"PATCH", "/positions/:id", :OrgEmployeesWrite},
    {"POST", "/positions/:id/retire", :OrgEmployeesWrite},
    {"POST", "/employees", :OrgEmployeesWrite},
    {"PATCH", "/employees/:id", :OrgEmployeesWrite},
    {"POST", "/employees/:id/transfer", :OrgEmployeesWrite},
    {"POST", "/employees/:id/retire", :OrgEmployeesWrite}
  ]
  @catalog_items_permissions ~w(CatalogItemsWrite CatalogLotsWrite CatalogConversionRead CatalogLotQuality)a
  @catalog_items_routes [
    {"POST", "/items", :CatalogItemsWrite},
    {"POST", "/lots", :CatalogLotsWrite},
    {"PATCH", "/lots/:id", :CatalogLotsWrite},
    {"POST", "/lots/:id/retire", :CatalogLotsWrite},
    {"POST", "/lots/:id/quality", :CatalogLotQuality},
    {"GET", "/convert", :CatalogConversionRead}
  ]

  for {id, perms, routes} <- [
        {"assets", :assets_permissions, :assets_routes},
        {"maintenance", :maintenance_permissions, :maintenance_routes},
        {"stock", :stock_permissions, :stock_routes},
        {"codes", :codes_permissions, :codes_routes},
        {"locations", :locations_permissions, :locations_routes},
        {"org", :org_permissions, :org_routes},
        {"catalog_items", :catalog_items_permissions, :catalog_items_routes}
      ] do
    describe "#{id}" do
      setup do
        manifest =
          Enum.find(Enum.map(Catalog.entry_modules(), & &1.manifest()), &(&1.id == unquote(id)))

        {:ok, manifest: manifest}
      end

      test "the manifest lists no permission or route of its own", %{manifest: manifest} do
        assert manifest.permissions == []
        assert manifest.route_policies == []
      end

      test "the permission set and its order equal the trunk's list", %{manifest: manifest} do
        assert Catalog.permissions_of(manifest) ==
                 unquote(Macro.escape(Module.get_attribute(__MODULE__, perms)))
      end

      test "every permission is of kind ordinary", %{manifest: manifest} do
        kinds = Catalog.permission_kinds()

        for name <- Catalog.permissions_of(manifest) do
          assert Map.fetch!(kinds, name) == "ordinary"
        end
      end

      test "the route policies equal the trunk's list", %{manifest: manifest} do
        assert Catalog.route_policies_of(manifest) ==
                 unquote(Macro.escape(Module.get_attribute(__MODULE__, routes)))
      end
    end
  end
end
