Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.PrepareWriteoffTest do
  @moduledoc """
  T-3095 (D-205 / D-228): the `stock.prepare_writeoff` module function, run by a real
  `module_call` step after a human task. It reads the SAVED inspection of the instance's own
  receipt, creates and issues ONE write-off of the damaged quantities, starts no posting, and
  returns the six names the `stock_writeoff` process starts with. Committed tenants, real routes,
  Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Documents.Document
  alias Letflow.Documents.DocumentVersion
  alias Letflow.Engine
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Stock.Documents.Posting
  alias Letflow.Modules.Stock.Documents.ReceiptDamage
  alias Letflow.Modules.Stock.FormZ6
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.TokenMintFixture

  @moduletag timeout: 240_000

  @six ~w(document_id document_type version_no org_unit_id mark posting)
  @args ~w(document_id version_no inspection_document_id inspection_version_no)

  setup do
    ctx = P.setup!([:a, :b])
    Map.put(ctx, :definition, composite!(ctx))
  end

  # START -> inspect (a human task that declares nothing) -> prepare (the module call) -> hold.
  defp composite!(ctx) do
    call = %{
      "function" => "stock.prepare_writeoff",
      "args" => Map.new(@args, &{&1, %{"var" => &1}}),
      "writes" => %{
        "document_id" => "string",
        "document_type" => "string",
        "version_no" => "integer",
        "org_unit_id" => "string",
        "mark" => "string",
        "posting" => "object"
      }
    }

    human = fn id ->
      %{
        "id" => id,
        "node_type" => "HUMAN_TASK",
        "attributes" => %{"role" => "TENANT_ADMIN", "required_permission" => "StockPost"}
      }
    end

    graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        human.("inspect"),
        %{
          "id" => "prepare",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"module_call" => call}
        },
        human.("hold"),
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "inspect"},
        %{"id" => "e2", "source" => "inspect", "target" => "prepare"},
        %{"id" => "e3", "source" => "prepare", "target" => "hold"},
        %{"id" => "e4", "source" => "hold", "target" => "end"}
      ]
    }

    {:ok, draft} =
      Definitions.create(
        %{name: Fx.unique("t3095"), version: "1.0", graph: graph, created_by: ctx.holder.id},
        prefix: ctx.schema
      )

    activator =
      Activator.from_auth_context(
        %{user_id: ctx.holder.id, roles: ["TENANT_ADMIN"], credential: :oidc},
        false
      )

    {:ok, %{definition: definition}} =
      Definitions.activate(draft.id, prefix: ctx.schema, activator: activator)

    definition
  end

  # An issued receipt (10.5 of the lot item, 2 of the item) and its inspection.
  defp inspected!(ctx, first, second) do
    receipt = P.issue!(ctx)

    inspection =
      D.request(:post, "/inspections", ctx.tok_a, %{
        "receipt_document_id" => receipt["id"],
        "lines" => [
          %{"line_no" => 1, "damaged_quantity" => first},
          %{"line_no" => 2, "damaged_quantity" => second}
        ]
      })
      |> P.status!(201)

    {receipt, inspection}
  end

  # An issued receipt with `n` lines of the plain item.
  defp receipt!(ctx, n) do
    line = %{
      "catalog_item_id" => ctx.ma.item,
      "catalog_uom_id" => ctx.ma.uom,
      "quantity" => "2"
    }

    P.issue!(ctx, Map.put(D.body(ctx.ma), "lines", List.duplicate(line, n)))
  end

  defp start_vars(receipt, inspection) do
    %{
      "document_id" => receipt["id"],
      "version_no" => 1,
      "inspection_document_id" => inspection["id"],
      "inspection_version_no" => 1
    }
  end

  defp start!(ctx, variables) do
    {:ok, %{instance_id: id}} =
      Engine.create(
        %{
          definition_id: ctx.definition.id,
          initial_variables: variables,
          actor_id: ctx.holder.id,
          idempotency_key: Ecto.UUID.generate()
        },
        prefix: ctx.schema,
        module_start: true
      )

    id
  end

  defp inspect_task(ctx, instance_id), do: Fx.pending_task!(ctx.schema, instance_id)

  defp variables(ctx, id),
    do: Repo.get_by!(InstanceProjection, [instance_id: id], prefix: ctx.schema).variables

  defp write_offs(ctx) do
    Repo.all(from(d in Document, where: d.type_key == "stock_writeoff"), prefix: ctx.schema)
  end

  defp write_off_records(ctx) do
    %{rows: [[n]]} =
      Repo.query!(
        ~s|SELECT count(*) FROM "#{ctx.schema}".entity_record_latest WHERE entity_type IN ('stock_writeoff', 'stock_writeoff_line') AND NOT deleted|
      )

    n
  end

  defp posting_instances(ctx) do
    from(p in InstanceProjection,
      join: d in ProcessDefinition,
      on: d.id == p.definition_id,
      where: d.name == "stock_writeoff"
    )
    |> Repo.aggregate(:count, :instance_id, prefix: ctx.schema)
  end

  defp refused!(ctx, instance_id, variables \\ nil) do
    task = inspect_task(ctx, instance_id)
    opts = if variables, do: [variables: variables], else: []

    assert {:error, {:entity_write_refused, 0, :validation_failed}} =
             P.complete(ctx, task, opts)

    assert write_offs(ctx) == []
    assert write_off_records(ctx) == 0
    assert inspect_task(ctx, instance_id).id == task.id
  end

  test "PW-1 one write-off of the damaged quantity is created and issued, nothing is posted",
       ctx do
    {receipt, inspection} = inspected!(ctx, "1.5", "0")
    id = start!(ctx, start_vars(receipt, inspection))

    inspector = TokenMintFixture.role_holder!(ctx.schema, ["TENANT_ADMIN"])
    refute inspector.id == ctx.holder.id

    assert {:ok, %{instance_status: :active}} =
             P.complete(ctx, inspect_task(ctx, id), user: inspector)

    assert [%Document{number: number} = document] = write_offs(ctx)
    assert is_integer(number)

    # who did it: the person who completed `inspect`, not the activator or the platform
    version = Repo.get_by!(DocumentVersion, [document_id: document.id], prefix: ctx.schema)
    assert version.issued_by == inspector.id

    audit =
      from(a in Entry,
        where: a.resource_id == ^document.id and like(a.action, "document.%"),
        select: {a.action, a.actor_id}
      )
      |> Repo.all(prefix: ctx.schema)

    assert {"document.issued", inspector.id} in audit
    assert Enum.all?(audit, fn {_action, actor} -> actor == inspector.id end)

    view = P.get!(ctx, document.id)
    assert %{"kind" => "write_off", "state" => "issued", "posted_at" => nil} = view
    assert view["reason_code"] == "damaged_on_receipt"
    assert view["org_unit_id"] == ctx.ma.unit
    assert view["location_id"] == ctx.ma.location
    assert view["responsible_id"] == ctx.ma.employee

    # only the damaged line, with the damaged quantity and the receipt's item, unit and lot
    assert [line] = view["lines"]
    assert line["quantity"] == "1.500000000"
    assert line["catalog_item_id"] == ctx.ma.lot_item
    assert line["catalog_lot_id"] == ctx.ma.lot
    assert line["catalog_uom_id"] == ctx.ma.uom

    # the six names overwrite the receipt's in the instance
    vars = variables(ctx, id)
    assert vars["document_id"] == document.id
    assert vars["document_type"] == "stock_writeoff"
    assert vars["version_no"] == 1
    assert vars["org_unit_id"] == ctx.ma.unit
    assert vars["mark"] == "posted"
    assert vars["posting"]["client_op_id"] == Posting.issued(ctx.schema, document.id).version_id
    assert [%{"line_id" => line_id}] = vars["posting"]["lines"]
    assert line_id == line["line_id"]

    for key <- ~w(device_id client_seq client_event_time),
        do: refute(Map.has_key?(vars["posting"], key))

    # posted ONCE, later: no posting instance, no ledger entry, no mark yet
    assert posting_instances(ctx) == 0
    assert P.counts(ctx, document.id) == %{entries: %{}, marks: 0}

    # the six outputs are what the stock_writeoff process posts (the composite's child start)
    activator =
      Activator.from_auth_context(
        %{user_id: ctx.holder.id, roles: ["TENANT_ADMIN"], credential: :oidc},
        false
      )

    P.post_and_complete!(ctx, receipt["id"])
    assert :ok = Posting.ensure_active(ctx.schema, "stock_writeoff", activator)

    {:ok, _child} =
      Posting.start(
        ctx.schema,
        "stock_writeoff",
        "t3095-child",
        vars["posting"]["client_op_id"],
        document.id,
        Map.take(vars, @six),
        ctx.holder.id,
        ctx.ma.unit
      )

    posted = P.post_and_complete!(ctx, document.id)
    assert %{"state" => "posted", "posting_check" => "ok"} = posted
    assert P.counts(ctx, document.id) == %{entries: %{"write_off" => 1}, marks: 1}
  end

  test "PW-2 the retry route refuses the prepared write-off: it posts only after its approval",
       ctx do
    {receipt, inspection} = inspected!(ctx, "2", "1")
    id = start!(ctx, start_vars(receipt, inspection))
    assert {:ok, _} = P.complete(ctx, inspect_task(ctx, id))
    assert [document] = write_offs(ctx)
    assert length(variables(ctx, id)["posting"]["lines"]) == 2
    P.post_and_complete!(ctx, receipt["id"])

    # the composite is still before its approval; the inspector (or anyone with StockPost) cannot
    # post around it through a plain `stock_writeoff` instance, with or without a request key
    answer = P.req(ctx, :post, document.id, "post") |> P.status!(409)
    assert (answer["reason"] || answer["extensions"]["reason"]) == "document_not_postable"

    assert posting_instances(ctx) == 0
    assert P.pending_task(ctx, document.id, "post") == nil
    assert P.counts(ctx, document.id) == %{entries: %{}, marks: 0}
    assert %{"state" => "issued"} = P.get!(ctx, document.id)
    assert inspect_task(ctx, id).node_id == "hold"
  end

  test "PW-7 47 damaged lines make one write-off; an inspection with 48 is refused when saved",
       ctx do
    limit = ReceiptDamage.max_damaged_lines()
    assert limit == 47
    receipt = receipt!(ctx, limit + 1)

    lines = fn damaged ->
      for no <- 1..(limit + 1),
          do: %{"line_no" => no, "damaged_quantity" => if(no <= damaged, do: "1", else: "0")}
    end

    inspect_body = fn damaged ->
      %{"receipt_document_id" => receipt["id"], "lines" => lines.(damaged)}
    end

    answer =
      D.request(:post, "/inspections", ctx.tok_a, inspect_body.(limit + 1)) |> P.status!(422)

    assert (answer["reason"] || answer["extensions"]["reason"]) == "field_invalid"
    assert (answer["line_no"] || answer["extensions"]["line_no"]) == limit + 1

    assert Repo.all(from(d in Document, where: d.type_key == "stock_inspection"),
             prefix: ctx.schema
           ) == []

    inspection =
      D.request(:post, "/inspections", ctx.tok_a, inspect_body.(limit)) |> P.status!(201)

    id = start!(ctx, start_vars(receipt, inspection))
    assert {:ok, %{instance_status: :active}} = P.complete(ctx, inspect_task(ctx, id))

    assert [document] = write_offs(ctx)
    assert length(P.get!(ctx, document.id)["lines"]) == limit
    assert length(variables(ctx, id)["posting"]["lines"]) == limit
    assert write_off_records(ctx) == limit + 1
  end

  test "PW-3 with no damaged quantity nothing is written and no output is set", ctx do
    {receipt, inspection} = inspected!(ctx, "0", "0")
    vars = start_vars(receipt, inspection)
    id = start!(ctx, vars)

    assert {:ok, %{instance_status: :active}} = P.complete(ctx, inspect_task(ctx, id))

    assert write_offs(ctx) == []
    assert write_off_records(ctx) == 0
    assert variables(ctx, id) == vars
    assert inspect_task(ctx, id).node_id == "hold"
  end

  test "PW-4 a forged document id (not what the instance was started with) is refused", ctx do
    {receipt, inspection} = inspected!(ctx, "1", "0")
    {other, other_inspection} = inspected!(ctx, "2", "0")
    id = start!(ctx, start_vars(receipt, inspection))

    refused!(ctx, id, %{"document_id" => other["id"]})

    refused!(ctx, id, %{
      "document_id" => receipt["id"],
      "inspection_document_id" => other_inspection["id"]
    })

    # a whole other, consistent pair is refused too: the binding is to THIS instance's start
    refused!(ctx, id, start_vars(other, other_inspection))
  end

  test "PW-5 an inspection of another receipt, an unknown id and a wrong kind are refused", ctx do
    {receipt, _inspection} = inspected!(ctx, "1", "0")
    {_other, other_inspection} = inspected!(ctx, "2", "0")

    for inspection_id <- [other_inspection["id"], Ecto.UUID.generate(), receipt["id"]] do
      id = start!(ctx, start_vars(receipt, %{"id" => inspection_id}))
      refused!(ctx, id)
    end
  end

  test "PW-6 a request body cannot name the system reason; Z-6 prints it in ru and kk", ctx do
    body =
      ctx.ma
      |> D.body()
      |> Map.drop(["counterparty_id", "lines"])
      |> Map.merge(%{
        "kind" => "write_off",
        "reason_code" => "damaged_on_receipt",
        "lines" => [
          %{"catalog_item_id" => ctx.ma.item, "catalog_uom_id" => ctx.ma.uom, "quantity" => "1"}
        ]
      })

    answer = D.request(:post, "/documents", ctx.tok_a, body) |> P.status!(422)
    assert (answer["reason"] || answer["extensions"]["reason"]) == "reason_invalid"

    issued = %{
      content: %{
        "header" => %{"reason_code" => "damaged_on_receipt"},
        "lines" => [%{"line_no" => 1, "quantity" => "1.000000000"}]
      }
    }

    assert inspect(FormZ6.data(issued, %{}, "ru")) =~ "Повреждено при приёмке"
    assert inspect(FormZ6.data(issued, %{}, "kk")) =~ "Қабылдау кезінде зақымдалған"
  end
end
