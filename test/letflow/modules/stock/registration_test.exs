defmodule Letflow.Modules.Stock.RegistrationTest do
  @moduledoc """
  REQ-687 / GH #3707 criteria 1 and 2 (T-RG-1..3, T-APP-1, T-R-RULE8): the stock manifest and its ledger
  registration, the config order, the hash coverage, the boot registry and the Rule 8 scan. Pure: no database.
  """

  use ExUnit.Case, async: false
  @moduletag :unit

  alias Letflow.Modules.Catalog
  alias Letflow.Modules.ManifestHash
  alias Letflow.Modules.Stock

  @registration %{
    ledger_ids: ["stock"],
    slots: [
      %{name: "sku", format: :uuid, required: true},
      %{name: "location", format: :uuid, required: true},
      %{name: "org_unit", format: :uuid, required: true},
      %{name: "responsible", format: :uuid, required: false},
      %{name: "lot", format: :uuid, required: false}
    ],
    causes: %{
      "receipt" => %{sign_rule: :positive, reason_required: false},
      "opening" => %{sign_rule: :positive, reason_required: false},
      "opening_negative" => %{sign_rule: :negative, reason_required: false},
      "issue" => %{sign_rule: :negative, reason_required: false},
      "write_off" => %{sign_rule: :negative, reason_required: true},
      "transfer" => %{sign_rule: :zero_sum_by_slot_1, reason_required: false},
      "hand_over" => %{sign_rule: :zero_sum_by_slot_1, reason_required: false},
      "return" => %{sign_rule: :zero_sum_by_slot_1, reason_required: false},
      "count_difference" => %{sign_rule: :any, reason_required: true},
      "count_set" => %{sign_rule: :any, reason_required: true},
      "kind_change_out" => %{sign_rule: :negative, reason_required: false},
      "batch_consume" => %{sign_rule: :negative, reason_required: false},
      "batch_produce" => %{sign_rule: :positive, reason_required: false}
    },
    key_bounds: [],
    # REQ-836 (decision 0090): the tenant's negative balance setting applies to stock.
    negative_balance: :tenant_setting,
    permissions: %{
      post: :StockPost,
      reverse: :StockReverse,
      read: :StockRead,
      reconcile: :StockReconcile
    },
    scope_slot: "org_unit",
    max_event_lateness_hours: 96,
    error_aliases: %{
      "insufficient_balance" => "insufficient_stock",
      "posting_held" => "location_frozen",
      "balance_changed" => "quick_count_stale"
    },
    posting_guard: %{module: Letflow.Modules.Stock.PostingGuard, function: :check},
    policy: %{module: Letflow.Modules.Stock.LedgerPolicy, function: :declare}
  }

  test "T-RG-1: the manifest, the catalog and the config order" do
    m = Stock.manifest()
    assert Catalog.validate(m) == :ok
    assert m.id == "stock"
    assert m.version == "0.35.0"
    assert m.depends_on == ["catalog_items", "codes", "locations", "org"]
    assert m.pack == "modules/stock/pack.json"

    assert m.manages_entity_types == [
             "stock_receipt",
             "stock_receipt_line",
             "stock_issue",
             "stock_issue_line",
             "stock_writeoff",
             "stock_writeoff_line",
             "stock_writeoff_commission_member",
             "stock_transfer",
             "stock_transfer_line",
             "stock_handover",
             "stock_handover_line",
             "stock_return",
             "stock_return_line",
             "count_order",
             "count_order_scope",
             "count_commission_member",
             "count_sheet_line",
             "count_entry",
             "count_signature",
             "count_freeze_location",
             "stock_posting_mark",
             "stock_opening",
             "stock_opening_line",
             "stock_quick_count",
             "stock_quick_count_line",
             "stock_inspection",
             "stock_inspection_line",
             "stock_conclusion",
             "stock_conclusion_item"
           ]

    assert Enum.map(m.write_handlers, & &1.name) == [
             "post_document",
             "reverse_document",
             "post_count",
             "post_kind_change_out",
             "post_batch_consume",
             "post_batch_produce",
             "prepare_writeoff"
           ]

    assert Letflow.Modules.Catalog.permissions_of(m) == [
             :StockPost,
             :StockReverse,
             :StockRead,
             :StockReconcile,
             :StockCountOrder,
             :StockCountRecord,
             :StockQuickCount,
             :StockWorkbookApply,
             :StockApprove,
             :StockWithdraw,
             :StockInspect
           ]

    assert m.role_grants == %{
             STOREKEEPER: [
               :StockRead,
               :StockPost,
               :StockReverse,
               :StockCountOrder,
               :StockCountRecord,
               :StockQuickCount,
               :StockWithdraw
             ],
             MES_OPERATOR: [:StockPost],
             MES_SHIFT_LEAD: [:StockRead],
             MES_QC_ANALYST: [:StockRead],
             MES_QA_RELEASER: [:StockRead]
           }

    assert m.scope_declarations == %{
             "stock_receipt" => {:column, "org_unit_id"},
             "stock_receipt_line" => {:column, "org_unit_id"},
             "stock_issue" => {:column, "org_unit_id"},
             "stock_issue_line" => {:column, "org_unit_id"},
             "stock_writeoff" => {:column, "org_unit_id"},
             "stock_writeoff_line" => {:column, "org_unit_id"},
             "stock_writeoff_commission_member" => {:column, "org_unit_id"},
             "stock_transfer" => {:column, "org_unit_id"},
             "stock_transfer_line" => {:column, "org_unit_id"},
             "stock_handover" => {:column, "org_unit_id"},
             "stock_handover_line" => {:column, "org_unit_id"},
             "stock_return" => {:column, "org_unit_id"},
             "stock_return_line" => {:column, "org_unit_id"},
             "count_order" => {:column, "org_unit_id"},
             "count_order_scope" => {:column, "org_unit_id"},
             "count_commission_member" => {:column, "org_unit_id"},
             "count_sheet_line" => {:column, "org_unit_id"},
             "count_entry" => {:column, "org_unit_id"},
             "count_signature" => {:column, "org_unit_id"},
             "count_freeze_location" => {:column, "org_unit_id"},
             "stock_posting_mark" => {:column, "org_unit_id"},
             "stock_opening" => {:column, "org_unit_id"},
             "stock_opening_line" => {:column, "org_unit_id"},
             "stock_quick_count" => {:column, "org_unit_id"},
             "stock_quick_count_line" => {:column, "org_unit_id"},
             "stock_inspection" => {:column, "org_unit_id"},
             "stock_inspection_line" => {:column, "org_unit_id"},
             "stock_conclusion" => :tenant_wide,
             "stock_conclusion_item" => :tenant_wide
           }

    assert Letflow.Modules.Catalog.route_policies_of(m) == [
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

    assert Stock.router() == Letflow.Modules.Stock.Router
    assert Catalog.fetch("stock") == {:ok, Stock}
    assert Catalog.fetch_ledger("stock", "stock") == {:ok, @registration}

    for file <- ["config/config.exs", "config/test.exs"] do
      source = File.read!(file)
      assert source =~ ~r/Letflow\.Modules\.Codes,\s*Letflow\.Modules\.Stock/
    end

    modules = Catalog.entry_modules()
    codes = Enum.find_index(modules, &(&1 == Letflow.Modules.Codes))
    assert Enum.at(modules, codes + 1) == Stock
  end

  test "T-RG-2: every registration value, one by one" do
    {:ok, r} = Catalog.fetch_ledger("stock", "stock")
    assert r.ledger_ids == ["stock"]
    assert Enum.map(r.slots, & &1.name) == ~w(sku location org_unit responsible lot)
    assert Enum.map(r.slots, & &1.required) == [true, true, true, false, false]
    assert Enum.all?(r.slots, &(&1.format == :uuid))

    assert Map.keys(r.causes) |> Enum.sort() ==
             ~w(batch_consume batch_produce count_difference count_set hand_over issue kind_change_out opening opening_negative receipt return transfer write_off)

    # REQ-718: one cause, sign rule any, a reason required
    assert r.causes["count_difference"] == %{sign_rule: :any, reason_required: true}

    # REQ-854: the quick count, sign rule any, a reason required
    assert r.causes["count_set"] == %{sign_rule: :any, reason_required: true}

    assert r.causes["write_off"] == %{sign_rule: :negative, reason_required: true}
    assert r.causes["receipt"].sign_rule == :positive
    assert r.key_bounds == []
    refute Map.has_key?(r, :units)
    assert r.permissions == @registration.permissions
    assert r.scope_slot == "org_unit"
    assert r.max_event_lateness_hours == 96

    assert r.error_aliases == %{
             "insufficient_balance" => "insufficient_stock",
             "posting_held" => "location_frozen",
             "balance_changed" => "quick_count_stale"
           }

    assert r.posting_guard == %{module: Letflow.Modules.Stock.PostingGuard, function: :check}
    assert r.policy == %{module: Letflow.Modules.Stock.LedgerPolicy, function: :declare}
  end

  test "T-RG-3: the manifest hash changes with each registration part" do
    base = Stock.manifest()
    hash = &ManifestHash.compute/1
    change = fn fun -> update_in(base.ledger["stock"], fun) end

    variants = [
      change.(
        &Map.update!(&1, :slots, fn [first | rest] -> [%{first | required: false} | rest] end)
      ),
      change.(&Map.update!(&1, :causes, fn c -> Map.delete(c, "return") end)),
      change.(&Map.update!(&1, :permissions, fn p -> %{p | read: :StockPost} end)),
      change.(&Map.put(&1, :scope_slot, "location")),
      change.(&Map.put(&1, :error_aliases, %{})),
      change.(&Map.put(&1, :policy, {Letflow.Modules.Stock.Views, :declare}))
    ]

    hashes = Enum.map(variants, hash)
    assert length(Enum.uniq([hash.(base) | hashes])) == 7
  end

  test "T-RG-4: the commission of the write-off, in the definitions of the module" do
    dir = Path.join([File.cwd!(), "priv", "modules", "stock", "entity_definitions"])

    field_names = fn name ->
      dir
      |> Path.join(name <> ".json")
      |> File.read!()
      |> Jason.decode!()
      |> Map.fetch!("fields")
      |> Enum.map(& &1["name"])
    end

    field_types = fn name ->
      dir
      |> Path.join(name <> ".json")
      |> File.read!()
      |> Jason.decode!()
      |> Map.fetch!("fields")
      |> Map.new(&{&1["name"], {&1["type"], &1["required"] == true}})
    end

    # REQ-776: the child type of the commission carries exactly three fields.
    assert field_types.("stock_writeoff_commission_member") == %{
             "header_id" => {"string", true},
             "employee_id" => {"string", true},
             "org_unit_id" => {"string", true}
           }

    # REQ-776: the header of the write-off gains exactly the three optional fields of the
    # commission, and keeps the fields it had.
    assert field_types.("stock_writeoff") == %{
             "document_id" => {"string", true},
             "event_time" => {"datetime", true},
             "org_unit_id" => {"string", true},
             "location_id" => {"string", true},
             "responsible_id" => {"string", true},
             "note" => {"string", false},
             "reason_code" => {"enum", true},
             "reason_text" => {"string", false},
             "commission_order_number" => {"string", false},
             "commission_order_date" => {"date", false},
             "commission_chair_id" => {"string", false}
           }

    # REQ-778: the issue line gains exactly the optional price and VAT rate.
    assert field_types.("stock_issue_line") == %{
             "header_id" => {"string", true},
             "org_unit_id" => {"string", true},
             "line_no" => {"integer", true},
             "catalog_item_id" => {"string", true},
             "catalog_uom_id" => {"string", true},
             "catalog_lot_id" => {"string", false},
             "quantity" => {"decimal", true},
             "unit_price" => {"decimal", false},
             "vat_rate" => {"enum", false}
           }

    vat_rate =
      dir
      |> Path.join("stock_issue_line.json")
      |> File.read!()
      |> Jason.decode!()
      |> Map.fetch!("fields")
      |> Enum.find(&(&1["name"] == "vat_rate"))

    assert vat_rate["enum_values"] == ["16", "10", "5", "0", "none"]

    # The field set of every other type of the module is unchanged: the exact list of the fields
    # of every definition of the module, one line per type.
    actual =
      dir
      |> Path.join("*.json")
      |> Path.wildcard()
      |> Enum.map(&Path.basename(&1, ".json"))
      |> Map.new(fn name -> {name, name |> field_names.() |> Enum.join(" ")} end)

    assert %{
             "count_commission_member" => "count_order_id employee_id org_unit_id",
             "count_entry" =>
               "count_order_id entry_no line_no org_unit_id method quantity_before quantity_after entered_by entered_by_employee_id entered_at scan_id code_id scanned_text location_id",
             "count_freeze_location" => "count_order_id location_id org_unit_id",
             "count_order" =>
               "org_unit_id kind planned_start planned_end chair_employee_id note status document_id number issued_at issued_by cancelled_at cancelled_by cut_off_at cutoff_seq sheet_document_id sheet_signed_at differences_document_id differences_number differences_issued_at differences_signed_at posting_document_id posting_number posting_issued_at freeze_locations freeze_state freeze_started_at freeze_until freeze_ended_at freeze_end_reason",
             "count_order_scope" => "count_order_id location_id org_unit_id",
             "count_sheet_line" =>
               "count_order_id line_no kind org_unit_id location_id responsible_employee_id catalog_item_id catalog_lot_id unit_ref book_quantity counted_quantity",
             "count_signature" =>
               "count_order_id document_kind document_id version_no employee_id signer_role org_unit_id marked_by marked_at",
             "stock_conclusion" =>
               "number conclusion_date name kind tnved_code valid_from valid_to state issued_by note cancelled_at cancel_reason",
             "stock_conclusion_item" => "conclusion_id catalog_item_id line_no",
             "stock_handover" =>
               "document_id event_time org_unit_id from_location_id from_responsible_id to_org_unit_id to_location_id to_responsible_id note",
             "stock_handover_line" =>
               "header_id org_unit_id line_no catalog_item_id catalog_uom_id catalog_lot_id quantity",
             "stock_inspection" =>
               "document_id org_unit_id receipt_document_id receipt_version_no note",
             "stock_inspection_line" =>
               "header_id org_unit_id line_no catalog_item_id catalog_uom_id catalog_lot_id received_quantity damaged_quantity",
             "stock_issue" =>
               "document_id event_time org_unit_id location_id responsible_id note reason_text",
             "stock_issue_line" =>
               "header_id org_unit_id line_no catalog_item_id catalog_uom_id catalog_lot_id quantity unit_price vat_rate",
             "stock_opening" =>
               "document_id org_unit_id note external_ref_system external_ref_id",
             "stock_opening_line" =>
               "header_id org_unit_id line_no location_id responsible_id catalog_item_id catalog_uom_id catalog_lot_id quantity received_on unit_price line_value external_ref_system external_ref_id",
             "stock_posting_mark" =>
               "document_id document_type version_no mark org_unit_id reason_code",
             "stock_quick_count" => "document_id org_unit_id reason_code reason_text",
             "stock_quick_count_line" =>
               "header_id org_unit_id line_no location_id responsible_id catalog_item_id catalog_uom_id catalog_lot_id counted_quantity book_quantity difference",
             "stock_receipt" =>
               "document_id event_time org_unit_id location_id responsible_id counterparty_id note supplier_document_ref received_on",
             "stock_receipt_line" =>
               "header_id org_unit_id line_no catalog_item_id catalog_uom_id catalog_lot_id quantity unit_price line_value",
             "stock_return" =>
               "document_id event_time org_unit_id from_org_unit_id from_location_id from_responsible_id to_location_id to_responsible_id note",
             "stock_return_line" =>
               "header_id org_unit_id line_no catalog_item_id catalog_uom_id catalog_lot_id quantity",
             "stock_transfer" =>
               "document_id event_time org_unit_id from_location_id from_responsible_id to_org_unit_id to_location_id to_responsible_id note",
             "stock_transfer_line" =>
               "header_id org_unit_id line_no catalog_item_id catalog_uom_id catalog_lot_id quantity",
             "stock_writeoff" =>
               "document_id event_time org_unit_id location_id responsible_id note reason_code reason_text commission_order_number commission_order_date commission_chair_id",
             "stock_writeoff_commission_member" => "header_id employee_id org_unit_id",
             "stock_writeoff_line" =>
               "header_id org_unit_id line_no catalog_item_id catalog_uom_id catalog_lot_id quantity"
           } == actual
  end

  test "T-APP-1: the boot registry carries stock with its permissions" do
    registry = Catalog.ledger_registry()

    assert %{name: "stock", read_permission: :StockRead, reconcile_permission: :StockReconcile} =
             registry["stock"]

    assert registry["stock"].registration.scope_slot == "org_unit"
  end

  test "T-R-RULE8: no Rule 8 violation and no SQL names in the module files" do
    files = Path.wildcard("lib/letflow/modules/stock/**/*.ex")
    # T-1416: form_z2.ex (pure Z-2 data map, no Repo) makes 31.
    # T-1418: form_count.ex, form_count_inv18.ex and form_count_inv10.ex (pure data maps, no Repo) make 34.
    # T-1417: form_z3.ex, form_z5.ex (pure) and stock_card_source.ex (reads through Ledger) make 37; REQ-765 freeze_guard.ex and freeze_state.ex make 39.
    # T-1905: count_worksheet.ex (pure, no Repo) makes 40.
    # T-1912: form_z1.ex (pure Z-1 data map, no Repo) makes 41.
    # T-1914: form_z6.ex (pure Z-6 data map, no Repo) makes 42.
    # T-1955: data_export.ex (reads through Ledger, no Repo) makes 43.
    # T-1925: form_z7.ex (pure Z-7 data map, no Repo) and stock_sheet_source.ex (reads through Ledger) make 45.
    # T-2082 (REQ-865): stock_workbook.ex (pure data builder, reads through Ledger) makes 46.
    # T-2076 (REQ-846): create_idempotency.ex (pure Ecto schema, no Repo writes inside; Repo.insert! is in documents.ex) makes 47.
    # REQ-836: posting_rules.ex (reads the setting through Ledger, no Repo) makes 48.
    # T-2083 (REQ-884): stock_workbook_import.ex (reads through Ledger and the master read APIs, no Repo) makes 49.
    # T-2077 (REQ-847): action_idempotency.ex (Repo.get/insert! on the CreateIdempotency binding, no ledger name) makes 50.
    # REQ-854: count_hold.ex (reads count orders), documents/quick_count_shape.ex and
    # documents/quick_count_posting.ex (pure) make 53.
    # REQ-859: old_app_reads.ex (reads through Ledger and the master read APIs, no Repo) makes 54.
    # REQ-860: old_app_writes.ex (the old app's movement post and reverse, through the document and ledger functions, no Repo) makes 55.
    # REQ-903: documents/legs.ex (pure, no Repo) makes 56.
    # REQ-911: old_app_voice.ex (the old app's voice Draft over VoiceService, no Repo) makes 57.
    # T-3453: documents/inspection_shape.ex (pure) makes 58.
    # T-3095: documents/receipt_damage.ex (pure) makes 59.
    # T-3567: voice_match.ex (the voice field matcher, reads through the master read APIs, no Repo) makes 60.
    # T-3629: voice_lines.ex (pure add-line recogniser over VoiceMatch, no Repo) makes 61.
    # T-3580: voice_command.ex (pure grammar), voice_confirmation.ex (Ecto schema) and voice_post.ex (the POST BY VOICE
    # context; its Repo calls are the ones the rule allows for the module's own tables) make 64.
    # T-3581: voice_post_guard.ex (the server re-check before a voice post; reads through Repo for its own lookups) makes 65.
    # T-4225: minimums.ex (the minimum per item and place; reads and writes stock_minimum through Repo) makes 66.
    # T-4250: posting_guard.ex (the composed posting guard, freeze first then the lot rule; reads the lot status through Repo) makes 67.
    # T-4599: conclusions.ex (the conclusion register writes; Repo for its advisory lock and own-type reads) makes 68.
    # T-4600: conclusion_reads.ex (the conclusion register reads; Repo for own-type and catalog record reads) makes 69.
    # T-4606: conclusion_reminders.ex (the conclusion expiry sweep; Repo for its own-type and delivery-log reads) makes 70.
    # T-4857: document_print.ex (the code-built plain act of the one-sided kinds, restored) makes 71.
    # T-4908: conclusion_attachments.ex (the files kept with a conclusion; the bytes live in the core attachment
    # service, so the module holds no Repo and no Ecto.Query of its own) makes 72.
    assert length(files) == 72

    sources = Enum.map(files, &{&1, File.read!(&1)})
    assert Mix.Tasks.Letflow.CheckBoundaries.rule_8_violations(sources) == []

    # REQ-712: the document context (documents.ex, documents/) reads and writes its own record and
    # document tables, so Repo and Ecto.Query are allowed there; the ledger names stay banned everywhere.
    # REQ-701: count_sheet.ex does the same for the sheet lines and the entry log.
    # REQ-717: count_differences.ex reads the order children and writes the signature rows.
    # REQ-719: count_paperwork_source.ex reads issued versions and one offset statement (own tables only).
    # REQ-736: count_print.ex is pure (no Repo, no query); it is only counted here.
    # REQ-700: counts.ex reads and writes the count record types (Repo, Ecto.Query), never a ledger table.
    # REQ-765: freeze_state.ex reads the count order and freeze rows and writes the freeze audit entries (own tables only);
    # freeze_guard.ex is pure over it (no Repo), both are counted here (36).
    # T-4250: posting_guard.ex reads the module setting and the lot quality rows (own tables, no ledger table).
    # GH 3735 R7: document_numbers.ex reads the core document and type rows (own tables) for the movement number.
    # T-4606: conclusion_reminders.ex (the expiry sweep of the conclusion register; Repo for its own-type
    # reads, for the tenant's module install and for the delivery-log guard against a second mail) is allowed
    # too -- the shape the asset expiry reminder has (lib/letflow/modules/assets/reminders.ex).
    own_tables = fn path ->
      path =~
        ~r{stock/(minimums\.ex|conclusions\.ex|conclusion_reads\.ex|conclusion_reminders\.ex|posting_guard\.ex|voice_post\.ex|voice_post_guard\.ex|voice_confirmation\.ex|documents(\.ex|/)|counts\.ex|count_sheet\.ex|count_differences\.ex|count_paperwork_source\.ex|document_numbers\.ex|freeze_state\.ex|count_hold\.ex)}
    end

    # T-4631: the menu group label "Reports" in stock.ex contains "Repo" as a substring. Only that
    # exact label literal is taken out before the scan; every other "Repo" is still refused.
    for {path, raw} <- sources,
        source = String.replace(raw, ~s("en" => "Reports"), ""),
        word <-
          [
            "Repo",
            "Ecto.Query",
            "Ecto.Adapters.SQL",
            "ledger_entry",
            "ledger_leg",
            "ledger_balance",
            "ledger_counter",
            "binary_to_term"
          ] do
      unless own_tables.(path) and word in ["Repo", "Ecto.Query"],
        do: refute(source =~ word, "#{path} names #{word}")
    end
  end
end
