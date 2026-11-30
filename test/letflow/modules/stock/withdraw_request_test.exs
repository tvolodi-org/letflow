Code.require_file("opening_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.WithdrawRequestTest do
  @moduledoc """
  T-3459 (stage 1 of D-224): the AUTHOR of a pending posting request withdraws it through
  `POST /documents/:id/withdraw` (permission `StockWithdraw`): the pending instance and the issued
  document are cancelled, nothing is posted, one `task.withdrawn` audit row. Nobody else may.
  Committed tenants, real OIDC tokens, Sandbox `:auto`, `async: false`. Test ids WR-1..WR-10.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.User
  alias Letflow.Modules.Stock.Documents
  alias Letflow.Modules.Stock.Documents.Posting
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockOpeningFixture, as: O
  alias Letflow.StockPostingFixture, as: P

  @moduletag timeout: 240_000

  setup do
    ctx = P.setup!([:a, :b])
    ctx = Map.merge(ctx, P.tenant_b!(ctx))

    ctx =
      Map.merge(ctx, %{
        tok_u2: S.token(ctx, :a, ["TENANT_ADMIN"], sub: "second-admin"),
        tok_sk: S.token(ctx, :a, ["STOREKEEPER"], sub: "keeper-1"),
        tok_sk2: S.token(ctx, :a, ["STOREKEEPER"], sub: "keeper-2")
      })

    # the first quick count of the tenant is a TENANT_ADMIN's: it activates the process definition
    first = D.masters!(ctx.schema)
    assert quick(ctx.tok_a, first, "0").status == 201

    ctx
  end

  # -- helpers ------------------------------------------------------------------------------------

  defp quick(token, m, quantity) do
    D.request(:post, "/quick-counts", token, %{
      "org_unit_id" => m.unit,
      "location_id" => m.location,
      "responsible_id" => m.employee,
      "catalog_item_id" => m.item,
      "catalog_uom_id" => m.uom,
      "counted_quantity" => quantity,
      "reason_code" => "recount"
    })
  end

  # A storekeeper's own quick count of 7: issued, waiting at `approve`.
  defp pending_count!(ctx), do: quick(ctx.tok_sk, ctx.ma, "7") |> P.status!(201)

  defp withdraw(token, id, body \\ %{"reason" => "counted the wrong shelf"}),
    do: D.request(:post, "/documents/#{id}/withdraw", token, body)

  defp reason(conn, status) do
    json = P.status!(conn, status)
    get_in(json, ["extensions", "reason"]) || json["reason"]
  end

  defp balance(ctx) do
    rows = S.get("/balances", ctx.tok_a) |> P.status!(200) |> Map.fetch!("rows")

    rows
    |> Enum.filter(&(&1["sku"] == ctx.ma.item))
    |> Enum.reduce(Decimal.new(0), &Decimal.add(Decimal.new(&1["quantity"]), &2))
  end

  defp instances(ctx, id) do
    Repo.all(
      from(p in InstanceProjection,
        where: fragment("?->>'document_id' = ?", p.variables, ^id)
      ),
      prefix: ctx.schema
    )
  end

  defp tasks(ctx, id) do
    Repo.all(
      from(t in Task,
        join: p in InstanceProjection,
        on: p.instance_id == t.instance_id,
        where: fragment("?->>'document_id' = ?", p.variables, ^id),
        select: {t.node_id, t.status}
      ),
      prefix: ctx.schema
    )
    |> Enum.sort()
  end

  defp audit(ctx, action),
    do: Repo.all(from(e in Entry, where: e.action == ^action), prefix: ctx.schema)

  defp pending_ids(token) do
    conn =
      Plug.Test.conn(:get, "/api/v1/tasks/inbox?page_size=100")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    P.status!(conn, 200)
    |> Map.fetch!("items")
    |> Enum.filter(&(&1["status"] == "PENDING"))
    |> Enum.map(& &1["id"])
  end

  defp user!(ctx, username),
    do: Repo.one!(from(u in User, where: u.username == ^username), prefix: ctx.schema)

  # Nothing of the request changed: still issued, still waiting, no audit row.
  defp untouched!(ctx, id) do
    assert P.get!(ctx, id)["state"] == "issued"
    assert [%{status: :active}] = instances(ctx, id)
    assert {"approve", :pending} in tasks(ctx, id)
    assert audit(ctx, "task.withdrawn") == []
    assert audit(ctx, "document.cancelled") == []
  end

  # -- the author ---------------------------------------------------------------------------------

  test "WR-1 the author withdraws: instance and document cancelled, balance unchanged, task gone",
       ctx do
    doc = pending_count!(ctx)
    id = doc["id"]
    assert doc["state"] == "issued"
    task = O.task(ctx, id, "approve", :pending)
    assert task.id in pending_ids(ctx.tok_u2)
    before = balance(ctx)

    json = withdraw(ctx.tok_sk, id) |> P.status!(200)

    assert json["state"] == "cancelled"
    assert [%{status: :cancelled} = instance] = instances(ctx, id)
    assert tasks(ctx, id) == [{"approve", :cancelled}, {"submit", :completed}]
    refute task.id in pending_ids(ctx.tok_u2)
    assert Decimal.equal?(balance(ctx), before)
    assert P.counts(ctx, id) == %{entries: %{}, marks: 0}

    # one audit row of the withdrawal, read back: actor, instance, document, reason
    author = user!(ctx, "keeper-1")
    assert instance.started_by == author.id
    assert [row] = audit(ctx, "task.withdrawn")
    assert row.actor_id == author.id
    assert row.actor_kind == "user"
    assert row.resource_type == "task"
    assert row.resource_id == task.id
    assert row.after_state["instance_id"] == instance.instance_id
    assert row.after_state["document_id"] == id
    assert row.after_state["reason"] == "counted the wrong shelf"

    # the existing rows of the two cancellations name the same person
    assert [cancelled] = audit(ctx, "document.cancelled")
    assert cancelled.actor_id == author.id
    assert [instance_row] = audit(ctx, "instance.cancel")
    assert instance_row.actor_id == author.id

    # the approver cannot complete the withdrawn task
    conn =
      Plug.Test.conn(:post, "/api/v1/tasks/#{task.id}/complete", "{}")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_u2)
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert conn.status == 409, conn.resp_body
  end

  test "WR-2 the author of a receipt waiting at its post task withdraws it (any posting kind)",
       ctx do
    doc = P.issue!(ctx)
    id = doc["id"]
    assert P.pending_task(ctx, id, "post")

    assert withdraw(ctx.tok_a, id) |> P.status!(200) |> Map.fetch!("state") == "cancelled"
    assert [%{status: :cancelled}] = instances(ctx, id)
    assert tasks(ctx, id) == [{"post", :cancelled}]
    assert P.counts(ctx, id) == %{entries: %{}, marks: 0}
    assert [_one] = audit(ctx, "task.withdrawn")
  end

  # -- refusals -----------------------------------------------------------------------------------

  test "WR-3 nobody but the author: another storekeeper and an administrator get 403", ctx do
    id = pending_count!(ctx)["id"]

    for token <- [ctx.tok_sk2, ctx.tok_u2] do
      assert reason(withdraw(token, id), 403) == "not_request_author"
    end

    # a body cannot name another author
    forged = %{"reason" => "x", "actor_id" => user!(ctx, "keeper-1").id, "started_by" => "x"}
    assert reason(withdraw(ctx.tok_sk2, id, forged), 403) == "not_request_author"

    untouched!(ctx, id)
  end

  test "WR-4 a service user, an API token and a role without StockWithdraw are refused", ctx do
    id = pending_count!(ctx)["id"]
    author = user!(ctx, "keeper-1")

    {:ok, %{plaintext: api_token}} =
      Letflow.Identity.create_token(author.id, %{roles: ["STOREKEEPER"], expires_at: nil},
        prefix: ctx.schema
      )

    # the token of the author themself: not an interactive person, the no-module 404
    slug = Repo.get!(Letflow.Identity.Tenant, ctx.a.tenant_id).slug

    conn =
      Plug.Test.conn(
        :post,
        S.base() <> "/documents/#{id}/withdraw",
        Jason.encode!(%{"reason" => "x"})
      )
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> api_token)
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> Plug.Conn.put_req_header("x-tenant-slug", slug)
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert conn.status == 404, conn.resp_body

    worker = S.token(ctx, :a, ["TASK_WORKER"], sub: "worker-1")
    assert withdraw(worker, id).status == 403

    {1, _} =
      Repo.update_all(
        from(u in User, where: u.id == ^author.id),
        [set: [admin_flagged_service_principal: true]],
        prefix: ctx.schema
      )

    # the author's own account marked as a service principal: refused over HTTP and in the context
    refute withdraw(ctx.tok_sk, id).status in 200..299

    assert Posting.withdraw(
             ctx.schema,
             id,
             %{"reason" => "x"},
             author.id,
             &Documents.fetch/2
           ) == {:error, :service_principal}

    untouched!(ctx, id)
  end

  test "WR-5 another tenant gets the unknown-document 404 and changes nothing", ctx do
    id = pending_count!(ctx)["id"]

    unknown = withdraw(ctx.tok_b, Ecto.UUID.generate()) |> P.status!(404)
    foreign = withdraw(ctx.tok_b, id) |> P.status!(404)

    assert Map.drop(foreign, ["instance", "trace_id"]) ==
             Map.drop(unknown, ["instance", "trace_id"])

    assert withdraw(ctx.tok_b, "not-a-uuid").status == 404

    untouched!(ctx, id)
  end

  test "WR-6 after the approval the request cannot be withdrawn: use a reversal", ctx do
    id = pending_count!(ctx)["id"]
    approver = O.second_admin!(ctx)
    assert {:ok, _} = O.approve(ctx, id, approver)
    assert P.get!(ctx, id)["state"] == "posted"
    posted = balance(ctx)

    conn = withdraw(ctx.tok_sk, id)
    assert reason(conn, 409) == "document_posted"
    assert Jason.decode!(conn.resp_body)["detail"] =~ "reversal"

    assert P.get!(ctx, id)["state"] == "posted"
    assert Decimal.equal?(balance(ctx), posted)
    assert audit(ctx, "task.withdrawn") == []
  end

  test "WR-7 a second withdrawal is refused cleanly and writes no second row", ctx do
    id = pending_count!(ctx)["id"]
    withdraw(ctx.tok_sk, id) |> P.status!(200)

    assert reason(withdraw(ctx.tok_sk, id), 409) == "document_not_issued"
    assert [_one] = audit(ctx, "task.withdrawn")
    assert [_one] = audit(ctx, "document.cancelled")
  end

  test "WR-8 the reason is required, at most 500 characters, bounded in bytes, no NUL", ctx do
    id = pending_count!(ctx)["id"]

    for {body, expected} <- [
          {%{}, "reason_required"},
          {%{"reason" => "   "}, "reason_required"},
          {%{"reason" => 7}, "reason_required"},
          {%{"reason" => String.duplicate("a", 501)}, "reason_too_long"},
          {%{"reason" => String.duplicate("a", 100_000)}, "reason_too_long"},
          {%{"reason" => "a" <> <<0>>}, "reason_invalid"},
          {[1], "reason_invalid"}
        ] do
      assert reason(withdraw(ctx.tok_sk, id, body), 422) == expected, inspect(expected)
    end

    untouched!(ctx, id)

    # the limit itself is accepted, in a two-byte script
    withdraw(ctx.tok_sk, id, %{"reason" => String.duplicate("ж", 500)}) |> P.status!(200)
  end

  test "WR-9 a draft is not issued; an issued document with no pending request is refused", ctx do
    draft = P.save!(ctx)
    assert reason(withdraw(ctx.tok_a, draft["id"]), 409) == "document_not_issued"

    id = pending_count!(ctx)["id"]
    [instance] = instances(ctx, id)

    {:ok, _} =
      Letflow.Engine.cancel_instance(
        instance.instance_id,
        %{actor_id: ctx.holder.id, idempotency_key: Ecto.UUID.generate()},
        prefix: ctx.schema
      )

    assert reason(withdraw(ctx.tok_sk, id), 409) == "request_not_pending"
    assert P.get!(ctx, id)["state"] == "issued"
    assert audit(ctx, "task.withdrawn") == []
  end

  test "WR-10 all or nothing: when the audit row cannot be written, nothing is withdrawn", ctx do
    id = pending_count!(ctx)["id"]
    author = user!(ctx, "keeper-1")

    Repo.query!(~s|CREATE FUNCTION "#{ctx.schema}".t3459_fail() RETURNS trigger LANGUAGE plpgsql
      AS 'BEGIN RAISE EXCEPTION ''t3459 forced audit failure''; END'|)

    Repo.query!(
      ~s|CREATE TRIGGER t3459_fail BEFORE INSERT ON "#{ctx.schema}".audit_entries
      FOR EACH ROW WHEN (NEW.action = 'task.withdrawn') EXECUTE FUNCTION "#{ctx.schema}".t3459_fail()|
    )

    assert_raise Postgrex.Error, ~r/t3459 forced audit failure/, fn ->
      Posting.withdraw(ctx.schema, id, %{"reason" => "x"}, author.id, &Documents.fetch/2)
    end

    untouched!(ctx, id)
    assert audit(ctx, "instance.cancel") == []
  end
end
