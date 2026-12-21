Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.InspectionUnflaggedReceiptTest do
  @moduledoc """
  T-4944 probe: an issued receipt NOT flagged `inspection` has its own pending `post` task; the
  inspection route (`POST /inspections`) still starts the composite `stock_receive_inspect`, whose
  `receipt` child gets a second pending `post` task. UF-1 drives that case and asserts the outcome:
  the ledger's one-posted-mark-per-document rule posts the receipt once. UF-2 permission matrix,
  UF-3 uniform 404-class answer across tenants, UF-4 two concurrent starts.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P

  @moduletag timeout: 240_000

  setup do
    P.setup!([:a, :b])
  end

  defp body(receipt_id) do
    %{
      "receipt_document_id" => receipt_id,
      "lines" => [
        %{"line_no" => 1, "damaged_quantity" => "1.5"},
        %{"line_no" => 2, "damaged_quantity" => "0"}
      ]
    }
  end

  defp composites(schema) do
    Repo.aggregate(
      from(p in InstanceProjection,
        join: d in ProcessDefinition,
        on: d.id == p.definition_id,
        where: d.name == "stock_receive_inspect"
      ),
      :count,
      :instance_id,
      prefix: schema
    )
  end

  defp post_tasks(ctx, id) do
    Repo.all(
      from(t in Task,
        join: p in InstanceProjection,
        on: p.instance_id == t.instance_id,
        where:
          t.status == :pending and t.node_id == "post" and
            fragment("?->>'document_id' = ?", p.variables, ^id)
      ),
      prefix: ctx.schema
    )
  end

  test "UF-1 an unflagged receipt with its own post task: two post tasks, ONE posting", ctx do
    receipt = P.issue!(ctx)
    assert [own] = post_tasks(ctx, receipt["id"])

    D.request(:post, "/inspections", ctx.tok_a, body(receipt["id"])) |> P.status!(201)
    assert composites(ctx.schema) == 1

    # the composite's child waits for a second post task of the SAME receipt
    tasks = post_tasks(ctx, receipt["id"])
    assert length(tasks) == 2
    other = Enum.find(tasks, &(&1.id != own.id))

    assert {:ok, _} = P.complete(ctx, own)
    after_first = P.counts(ctx, receipt["id"])
    assert after_first.marks == 1

    second = P.complete(ctx, other)
    after_second = P.counts(ctx, receipt["id"])

    # refused downstream: the unique (document_id, mark) constraint of the mark type rolls the
    # second completion back before any ledger write (handlers.ex moduledoc, REQ-713 criterion 5)
    assert {:error, _} = second

    # whichever way the second completion answers, the ledger holds one posting and one mark
    assert after_second == after_first, "double posting: #{inspect(second)}"
  end

  test "UF-2 only a holder of StockInspect may start it", ctx do
    receipt = P.issue!(ctx)
    keeper = S.token(ctx, :a, ["STOREKEEPER"], sub: "keeper-uf")
    D.request(:post, "/inspections", keeper, body(receipt["id"])) |> P.status!(403)
    assert composites(ctx.schema) == 0
    D.request(:post, "/inspections", ctx.tok_a, body(receipt["id"])) |> P.status!(201)
  end

  test "UF-3 another tenant's receipt id answers exactly as an unknown id", ctx do
    extra = P.tenant_b!(ctx)
    theirs = D.request(:post, "/documents", extra.tok_b, D.body(extra.mb)) |> P.status!(201)
    theirs = D.request(:post, "/documents/#{theirs["id"]}/issue", extra.tok_b) |> P.status!(200)

    answers =
      for id <- [Ecto.UUID.generate(), theirs["id"]] do
        conn = D.request(:post, "/inspections", ctx.tok_a, body(id))
        assert conn.status == 422
        conn.resp_body |> Jason.decode!() |> Map.drop(["trace_id", "instance"])
      end

    assert [one] = Enum.uniq(answers)
    assert (one["reason"] || one["extensions"]["reason"]) == "receipt_not_found"
    assert composites(ctx.schema) == 0
  end

  test "UF-4 two concurrent starts for one receipt: one inspection, one composite", ctx do
    receipt = P.issue!(ctx)

    statuses =
      1..2
      |> Elixir.Task.async_stream(
        fn _ -> D.request(:post, "/inspections", ctx.tok_a, body(receipt["id"])).status end,
        timeout: 60_000
      )
      |> Enum.map(fn {:ok, s} -> s end)
      |> Enum.sort()

    assert statuses == [201, 422]
    assert composites(ctx.schema) == 1
  end
end
