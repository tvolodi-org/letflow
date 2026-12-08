Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.WithdrawRequestTest do
  @moduledoc """
  T-3663 (the assets half of stage 1 of D-224): the AUTHOR of a pending asset-document posting request
  withdraws it through `POST /documents/:id/withdraw` (permission `AssetsWithdraw`): the pending
  instance and the issued document are cancelled, nothing is posted, one `task.withdrawn` audit row.
  Nobody else may. Committed tenants, real OIDC tokens, Sandbox `:auto`, `async: false`. Ids WT-1..WT-7.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.AssetsRegisterFixture, as: S
  alias Letflow.Audit.Entry
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.User
  alias Letflow.Modules.Assets.Documents.Withdraw
  alias Letflow.Repo

  setup do
    ctx = D.setup!([:a, :b])
    ctx = Map.merge(ctx, D.tenant_b!(ctx))
    Map.put(ctx, :tok_u2, S.token(ctx, :a, ["TENANT_ADMIN"], sub: "second-admin"))
  end

  defp withdraw(token, id, body \\ %{"reason" => "wrong card"}),
    do: D.request(:post, "/documents/#{id}/withdraw", token, body)

  defp reason(conn, status), do: conn |> D.status!(status) |> Map.fetch!("reason")

  defp instances(ctx, id) do
    Repo.all(
      from(p in InstanceProjection, where: fragment("?->>'document_id' = ?", p.variables, ^id)),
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

  # Nothing of the request changed: still issued, still waiting, no audit row.
  defp untouched!(ctx, id) do
    assert D.get!(ctx, id)["state"] == "issued"
    assert [%{status: :active}] = instances(ctx, id)
    assert {"post", :pending} in tasks(ctx, id)
    assert audit(ctx, "task.withdrawn") == []
    assert audit(ctx, "document.cancelled") == []
  end

  test "WT-1 the author withdraws: instance and document cancelled, nothing posted, one audit row",
       ctx do
    id = D.issue!(ctx)["id"]
    task = D.pending_task(ctx, id, "post")
    assert task

    json = withdraw(ctx.tok_a, id) |> D.status!(200)

    assert json["state"] == "cancelled"
    assert [%{status: :cancelled} = instance] = instances(ctx, id)
    assert tasks(ctx, id) == [{"post", :cancelled}]
    assert D.counts(ctx, id) == %{entries: %{}, marks: 0}

    author = Repo.one!(from(u in User, where: u.id == ^instance.started_by), prefix: ctx.schema)
    assert [row] = audit(ctx, "task.withdrawn")
    assert row.actor_id == author.id
    assert row.resource_type == "task"
    assert row.resource_id == task.id
    assert row.after_state["instance_id"] == instance.instance_id
    assert row.after_state["document_id"] == id
    assert row.after_state["reason"] == "wrong card"
    assert [%{actor_id: actor}] = audit(ctx, "document.cancelled")
    assert actor == author.id

    # the approver cannot complete the withdrawn task
    conn = D.task_route(task, ctx.tok_u2, "complete", ~s({"output_variables":{}}))
    assert conn.status == 409, conn.resp_body

    # a second withdrawal finds nothing pending
    assert reason(withdraw(ctx.tok_a, id), 409) == "document_not_issued"
    assert length(audit(ctx, "task.withdrawn")) == 1
  end

  test "WT-2 nobody but the author: another administrator gets 403, a body cannot name an author",
       ctx do
    id = D.issue!(ctx)["id"]

    assert reason(withdraw(ctx.tok_u2, id), 403) == "not_request_author"

    forged = %{"reason" => "x", "actor_id" => Ecto.UUID.generate(), "started_by" => "x"}
    assert reason(withdraw(ctx.tok_u2, id, forged), 403) == "not_request_author"

    untouched!(ctx, id)
  end

  test "WT-3 a role without AssetsWithdraw is refused, a service user is refused", ctx do
    id = D.issue!(ctx)["id"]

    for roles <- [["TASK_WORKER"], ["STOREKEEPER"], ["TENANT_AUDITOR"]] do
      token = S.token(ctx, :a, roles, sub: "plain-#{hd(roles)}")
      assert withdraw(token, id).status == 403
    end

    [%{started_by: author}] = instances(ctx, id)

    {1, _} =
      Repo.update_all(
        from(u in User, where: u.id == ^author),
        [set: [admin_flagged_service_principal: true]],
        prefix: ctx.schema
      )

    assert Withdraw.run(ctx.schema, id, %{"reason" => "x"}, author, &fetch/2) ==
             {:error, :service_principal}

    refute withdraw(ctx.tok_a, id).status in 200..299
    untouched!(ctx, id)
  end

  # the context only reads `id` and `state` of the view
  defp fetch(_prefix, id), do: {:ok, %{id: id, state: "issued"}}

  test "WT-4 another tenant gets the unknown-document 404 and changes nothing", ctx do
    id = D.issue!(ctx)["id"]

    withdraw(ctx.tok_b, Ecto.UUID.generate()) |> D.status!(404)
    withdraw(ctx.tok_b, id) |> D.status!(404)

    untouched!(ctx, id)
  end

  test "WT-5 states: a draft and a cancelled document, a posted and a reversed one", ctx do
    draft = D.save!(ctx)["id"]
    assert reason(withdraw(ctx.tok_a, draft), 409) == "document_not_issued"

    posted = D.run_task!(ctx, D.issue!(ctx)["id"])
    assert reason(withdraw(ctx.tok_a, posted["id"]), 409) == "document_posted"
    assert D.counts(ctx, posted["id"]).entries == %{"commission" => 1}

    # a pending reversal request is not withdrawable here: the document is posted
    D.request(:post, "/documents/#{posted["id"]}/reverse", ctx.tok_a, %{
      "reason_code" => "wrong_document"
    })
    |> D.status!(200)

    assert reason(withdraw(ctx.tok_a, posted["id"]), 409) == "document_posted"
    assert D.pending_task(ctx, posted["id"], "reverse")
  end

  test "WT-6 the reason: required, bounded, valid text; a refusal changes nothing", ctx do
    id = D.issue!(ctx)["id"]

    for {body, want} <- [
          {%{}, "reason_required"},
          {%{"reason" => "   "}, "reason_required"},
          {%{"reason" => String.duplicate("x", 501)}, "reason_too_long"},
          {%{"reason" => String.duplicate("x", 2_001)}, "reason_too_long"},
          {%{"reason" => "a" <> <<0>>}, "reason_invalid"},
          {%{"reason" => 5}, nil}
        ] do
      conn = withdraw(ctx.tok_a, id, body)
      assert conn.status == 422, "#{inspect(body)}: #{conn.resp_body}"
      if want, do: assert(Jason.decode!(conn.resp_body)["reason"] == want, inspect(body))
    end

    untouched!(ctx, id)
  end

  test "WT-7 the withdrawn document can be issued again as a new document", ctx do
    id = D.issue!(ctx)["id"]
    withdraw(ctx.tok_a, id) |> D.status!(200)

    again = D.issue!(ctx, D.body(ctx.ma))
    assert again["state"] == "issued"
    assert again["id"] != id
  end
end
