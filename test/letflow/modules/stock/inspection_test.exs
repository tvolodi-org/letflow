Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.InspectionTest do
  @moduledoc """
  T-3453 (D-222 option B, D-228): the stock inspection document, through the real routes. It names an
  issued receipt, records one damaged quantity per receipt line and posts NOTHING. Committed tenants,
  real OIDC tokens, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Documents.Document
  alias Letflow.Documents.DocumentType
  alias Letflow.Engine.Task
  alias Letflow.Entities.Record.Latest
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Stock.Documents.Kinds
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P

  @moduletag timeout: 240_000

  setup do
    P.setup!([:a, :b])
  end

  # -- helpers ------------------------------------------------------------------------------------

  # The receipt of `D.body/1`: line 1 receives 10.5 of the lot item, line 2 receives 2 of the item.
  defp body(receipt_id, first \\ "1.5", second \\ "0") do
    %{
      "receipt_document_id" => receipt_id,
      "note" => "two boxes wet",
      "lines" => [line(1, first), line(2, second)]
    }
  end

  defp line(no, damaged), do: %{"line_no" => no, "damaged_quantity" => damaged}

  defp create(ctx, body, token \\ nil),
    do: D.request(:post, "/inspections", token || ctx.tok_a, body)

  defp create!(ctx, body), do: create(ctx, body) |> P.status!(201)

  defp refused(ctx, body) do
    answer = create(ctx, body) |> P.status!(422)
    {answer["reason"] || answer["extensions"]["reason"], answer["line_no"]}
  end

  # Every inspection record and document of `schema`: what a refusal must not change.
  defp stored(schema) do
    records =
      Repo.aggregate(
        from(r in Latest,
          where: r.entity_type in ["stock_inspection", "stock_inspection_line"] and not r.deleted
        ),
        :count,
        prefix: schema
      )

    documents =
      Repo.aggregate(
        from(d in Document, where: d.type_key == "stock_inspection"),
        :count,
        :id,
        prefix: schema
      )

    {records, documents}
  end

  # Process instances (rows of a process definition, not the record event streams) and tasks.
  defp process_counts(schema) do
    instances =
      from(p in InstanceProjection,
        join: d in ProcessDefinition,
        on: d.id == p.definition_id
      )

    {Repo.aggregate(instances, :count, :instance_id, prefix: schema),
     Repo.aggregate(Task, :count, :id, prefix: schema)}
  end

  # -- save, issue, read back ---------------------------------------------------------------------

  test "IN-1 one call saves and issues the document; it reads back with the receipt's lines",
       ctx do
    receipt = P.issue!(ctx)
    created = create!(ctx, body(receipt["id"]))

    assert %{"kind" => "inspection", "state" => "issued"} = created
    assert created["number"] =~ ~r/\AINS-[0-9]{4}-000001\z/
    assert created["org_unit_id"] == ctx.ma.unit
    assert created["receipt_document_id"] == receipt["id"]
    assert created["receipt_version_no"] == 1
    assert created["note"] == "two boxes wet"

    assert [first, second] = created["lines"]

    assert %{"line_no" => 1, "received_quantity" => "10.500000000"} = first
    assert first["damaged_quantity"] == "1.500000000"
    assert first["catalog_item_id"] == ctx.ma.lot_item
    assert first["catalog_uom_id"] == ctx.ma.uom
    assert first["catalog_lot_id"] == ctx.ma.lot

    assert %{"line_no" => 2, "received_quantity" => "2.000000000"} = second
    assert second["damaged_quantity"] == "0.000000000"
    assert second["catalog_item_id"] == ctx.ma.item
    assert second["catalog_lot_id"] == nil

    read = P.get!(ctx, created["id"])
    keys = ~w(id kind state number lines receipt_document_id receipt_version_no org_unit_id)
    assert Map.take(read, keys) == Map.take(created, keys)

    rows = D.request(:get, "/documents?kind=inspection", ctx.tok_a) |> P.status!(200)
    assert [%{"id" => id, "state" => "issued", "kind" => "inspection"}] = rows["rows"]
    assert id == created["id"]

    # The saved, frozen content carries the receipt and the numbers (what the composite will read).
    content = Letflow.Modules.Stock.Documents.Posting.issued(ctx.schema, id).content
    assert content["header"]["receipt_document_id"] == receipt["id"]

    assert Enum.map(content["lines"], & &1["damaged_quantity"]) ==
             ["1.500000000", "0.000000000"]
  end

  test "IN-2 nothing is posted: no instance, no task, no ledger entry, no mark", ctx do
    receipt = P.issue!(ctx)
    P.post_and_complete!(ctx, receipt["id"])
    before_ledger = D.request(:get, "/balances", ctx.tok_a) |> P.status!(200)
    before_processes = process_counts(ctx.schema)

    # a posted receipt is still an issued receipt
    created = create!(ctx, body(receipt["id"], "10.5", "2"))

    assert process_counts(ctx.schema) == before_processes
    assert P.counts(ctx, created["id"]) == %{entries: %{}, marks: 0}
    after_ledger = D.request(:get, "/balances", ctx.tok_a) |> P.status!(200)
    assert after_ledger["rows"] == before_ledger["rows"]
    assert after_ledger["ledger_seq"] == before_ledger["ledger_seq"]

    read = P.get!(ctx, created["id"])
    assert %{"state" => "issued", "posted_at" => nil, "entry_id" => nil} = read
    assert read["posting_check"] == nil

    # T-3096: the inspection now names the composite `stock_receive_inspect` (it posts nothing
    # itself); a receipt that is ALREADY posted starts no composite (it would post it twice).
    assert %{cause: nil, definition: "stock_receive_inspect"} = spec = Kinds.get("inspection")
    assert Kinds.causes(spec) == []
    refute nil in Kinds.definition_names()
  end

  # -- the receipt --------------------------------------------------------------------------------

  test "IN-3 a draft, cancelled or reversed receipt is refused receipt_not_issued", ctx do
    draft = P.save!(ctx)
    assert {"receipt_not_issued", _} = refused(ctx, body(draft["id"]))

    # issued without a posting instance, so it can be cancelled
    Application.put_env(:letflow, :stock_post_start_fail?, true)
    cancelled = P.issue!(ctx)
    Application.delete_env(:letflow, :stock_post_start_fail?)

    P.req(ctx, :post, cancelled["id"], "cancel", %{"reason" => "wrong delivery"})
    |> P.status!(200)

    assert {"receipt_not_issued", _} = refused(ctx, body(cancelled["id"]))

    reversed = P.issue!(ctx)
    P.post_and_complete!(ctx, reversed["id"])

    P.req(ctx, :post, reversed["id"], "reverse", %{"reason_code" => "wrong_document"})
    |> P.status!(200)

    task = P.pending_task(ctx, reversed["id"], "reverse")
    assert {:ok, _} = P.complete(ctx, task)
    assert P.get!(ctx, reversed["id"])["state"] == "reversed"
    assert {"receipt_not_issued", _} = refused(ctx, body(reversed["id"]))

    assert stored(ctx.schema) == {0, 0}
  end

  test "IN-4 an unknown id, another kind and another tenant's receipt are one answer (INV-1)",
       ctx do
    extra = P.tenant_b!(ctx)
    theirs = D.request(:post, "/documents", extra.tok_b, D.body(extra.mb)) |> P.status!(201)

    theirs =
      D.request(:post, "/documents/#{theirs["id"]}/issue", extra.tok_b) |> P.status!(200)

    receipt = P.issue!(ctx)
    own_inspection = create!(ctx, body(receipt["id"]))
    before = stored(ctx.schema)

    answers =
      for id <- [Ecto.UUID.generate(), theirs["id"], own_inspection["id"]] do
        conn = create(ctx, body(id))
        assert conn.status == 422
        conn.resp_body |> Jason.decode!() |> Map.drop(["trace_id", "instance"])
      end

    assert [one] = Enum.uniq(answers)
    assert (one["reason"] || one["extensions"]["reason"]) == "receipt_not_found"
    assert stored(ctx.schema) == before
    assert stored(extra.b.schema_name) == {0, 0}
  end

  # -- the numbers --------------------------------------------------------------------------------

  test "IN-5 damaged must be 0..received for each receipt line, each line exactly once", ctx do
    receipt = P.issue!(ctx)
    id = receipt["id"]

    assert refused(ctx, body(id, "10.500000001", "0")) == {"damaged_exceeds_received", 1}
    assert refused(ctx, body(id, "0", "2.1")) == {"damaged_exceeds_received", 2}
    assert {"quantity_invalid", 1} = refused(ctx, body(id, "-1", "0"))

    only_first = %{body(id) | "lines" => [line(1, "1")]}
    assert refused(ctx, only_first) == {"lines_incomplete", 2}

    foreign = %{body(id) | "lines" => [line(1, "1"), line(2, "0"), line(3, "0")]}
    assert refused(ctx, foreign) == {"line_not_in_receipt", 3}

    twice = %{body(id) | "lines" => [line(1, "10"), line(1, "10"), line(2, "0")]}
    assert refused(ctx, twice) == {"line_duplicate", 1}

    assert stored(ctx.schema) == {0, 0}

    # the bound itself and 0 are accepted, in any order of the lines
    created =
      create!(ctx, %{"receipt_document_id" => id, "lines" => [line(2, "2"), line(1, "10.5")]})

    assert Enum.map(created["lines"], & &1["line_no"]) == [1, 2]
  end

  test "IN-6 one live inspection per receipt; a cancelled one frees the receipt", ctx do
    receipt = P.issue!(ctx)
    first = create!(ctx, body(receipt["id"]))
    assert {"receipt_already_inspected", _} = refused(ctx, body(receipt["id"]))
    assert {3, 1} = stored(ctx.schema)

    P.req(ctx, :post, first["id"], "cancel", %{"reason" => "wrong count"}) |> P.status!(200)
    second = create!(ctx, body(receipt["id"], "2", "0"))
    assert second["id"] != first["id"]
  end

  # -- the other routes ---------------------------------------------------------------------------

  test "IN-7 the generic routes cannot create, change, post or print an inspection", ctx do
    receipt = P.issue!(ctx)

    generic = %{"kind" => "inspection", "org_unit_id" => ctx.ma.unit, "lines" => []}
    answer = D.request(:post, "/documents", ctx.tok_a, generic) |> P.status!(422)
    assert (answer["reason"] || answer["extensions"]["reason"]) == "unknown_kind"

    assert {:error, {"unknown_kind", %{}}} = Kinds.parse(generic, :create)
    assert {:error, {"unknown_kind", %{}}} = Kinds.parse(generic, {:replace, "inspection"})
    assert stored(ctx.schema) == {0, 0}

    created = create!(ctx, body(receipt["id"]))
    id = created["id"]
    before = process_counts(ctx.schema)

    D.request(:put, "/documents/#{id}", ctx.tok_a, generic) |> P.status!(409)
    P.req(ctx, :post, id, "issue") |> P.status!(409)
    D.request(:delete, "/documents/#{id}", ctx.tok_a) |> P.status!(409)

    post = P.req(ctx, :post, id, "post") |> P.status!(409)
    assert (post["reason"] || post["extensions"]["reason"]) == "document_not_postable"

    P.req(ctx, :post, id, "reverse", %{"reason_code" => "wrong_document"}) |> P.status!(409)
    P.req(ctx, :post, id, "withdraw", %{"reason" => "no request"}) |> P.status!(409)
    assert D.request(:get, "/documents/#{id}/print", ctx.tok_a).status == 422

    assert process_counts(ctx.schema) == before
    assert P.get!(ctx, id)["state"] == "issued"
  end

  test "IN-8 only a holder of StockInspect; a tenant without the document type is refused",
       ctx do
    receipt = P.issue!(ctx)
    keeper = S.token(ctx, :a, ["STOREKEEPER"], sub: "keeper-1")
    create(ctx, body(receipt["id"]), keeper) |> P.status!(403)

    # a tenant installed before the type existed (document types are immutable by trigger)
    Repo.query!(~s|ALTER TABLE "#{ctx.schema}".document_types DISABLE TRIGGER USER|)

    {1, _} =
      Repo.delete_all(from(t in DocumentType, where: t.key == "stock_inspection"),
        prefix: ctx.schema
      )

    Repo.query!(~s|ALTER TABLE "#{ctx.schema}".document_types ENABLE TRIGGER USER|)

    answer = create(ctx, body(receipt["id"])) |> P.status!(409)
    assert (answer["reason"] || answer["extensions"]["reason"]) == "definition_not_active"
    assert stored(ctx.schema) == {0, 0}
  end
end
