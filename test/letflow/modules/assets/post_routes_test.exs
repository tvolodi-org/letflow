Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.PostRoutesTest do
  @moduledoc """
  REQ-752 criterion 4 and the REQ-756 gap (BP-ASSETS-09): `POST documents/:id/post` (`AssetsPost`, the
  retry of a lost posting start) and `POST documents/:id/cancel` (`AssetsReverse`), both served by
  `Letflow.Modules.Assets.Documents.PostRoutes`. Neither writes a ledger row. Ids PR-1..PR-9.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.AssetsRegisterFixture, as: S
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Assets.Documents.PostRoutes
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  setup do
    ctx = D.setup!([:a, :b])
    Map.merge(ctx, D.tenant_b!(ctx))
  end

  defp post(token, id), do: D.request(:post, "/documents/#{id}/post", token, %{})

  defp cancel(token, id, body \\ %{}),
    do: D.request(:post, "/documents/#{id}/cancel", token, body)

  defp reason(conn, status), do: conn |> D.status!(status) |> Map.fetch!("reason")

  # An issued document whose posting start was lost: no instance and no task of it exists.
  defp issue_card!(ctx, card) do
    D.issue!(ctx, D.body(ctx.ma, %{"lines" => [%{"asset_id" => card, "quantity" => "1"}]}))["id"]
  end

  defp lost_start!(ctx) do
    id = issue_card!(ctx, ctx.ma.fixed2)

    rows =
      Repo.all(
        from(p in InstanceProjection,
          where: fragment("?->>'document_id' = ?", p.variables, ^id),
          select: {p.instance_id, p.started_by}
        ),
        prefix: ctx.schema
      )

    for {iid, actor} <- rows do
      {:ok, _} =
        Letflow.Engine.cancel_instance(iid, %{actor_id: actor, idempotency_key: "lost:" <> iid},
          prefix: ctx.schema
        )
    end

    assert D.get!(ctx, id)["state"] == "issued"
    id
  end

  defp grant_overlay!(ctx, grants) do
    row = Repo.get_by!(TenantModule, [module_id: "assets"], prefix: ctx.schema)

    row
    |> TenantModule.settings_changeset(%{
      settings: Map.put(row.settings, "storekeeper_grants", grants)
    })
    |> Repo.update!(prefix: ctx.schema)
  end

  test "PR-1 post restarts a lost posting start: a pending task, no ledger row", ctx do
    id = lost_start!(ctx)
    assert D.pending_task(ctx, id, "post") == nil

    json = post(ctx.tok_a, id) |> D.status!(200)
    assert json["state"] == "issued"
    assert D.pending_task(ctx, id, "post")
    assert D.counts(ctx, id) == %{entries: %{}, marks: 0}
  end

  test "PR-2 post refuses: pending 409 posting_pending, posted, cancelled, draft", ctx do
    id = D.issue!(ctx)["id"]
    assert reason(post(ctx.tok_a, id), 409) == "posting_pending"

    posted = D.run_task!(ctx, id)
    assert reason(post(ctx.tok_a, posted["id"]), 409) == "document_posted"
    assert D.counts(ctx, id).entries == %{"commission" => 1}

    lost = lost_start!(ctx)
    cancel(ctx.tok_a, lost) |> D.status!(200)
    assert reason(post(ctx.tok_a, lost), 409) == "document_cancelled"

    draft = D.save!(ctx)["id"]
    assert reason(post(ctx.tok_a, draft), 409) == "document_not_issued"
  end

  test "PR-3 cancel: an issued document with no posting becomes cancelled, no ledger row", ctx do
    id = lost_start!(ctx)
    json = cancel(ctx.tok_a, id, %{"reason" => "never posted"}) |> D.status!(200)
    assert json["state"] == "cancelled"
    assert D.counts(ctx, id) == %{entries: %{}, marks: 0}
    # idempotent on a cancelled document
    assert cancel(ctx.tok_a, id) |> D.status!(200) |> Map.fetch!("state") == "cancelled"
  end

  test "PR-4 cancel refuses: pending posting, posted not reversed, draft, bad reason", ctx do
    pending = issue_card!(ctx, ctx.ma.low)
    assert reason(cancel(ctx.tok_a, pending), 409) == "posting_pending"

    posted = D.run_task!(ctx, D.issue!(ctx)["id"])
    assert reason(cancel(ctx.tok_a, posted["id"]), 409) == "document_posted"
    assert D.counts(ctx, posted["id"]).entries == %{"commission" => 1}

    draft = D.save!(ctx)["id"]
    assert reason(cancel(ctx.tok_a, draft), 409) == "document_not_issued"

    lost = lost_start!(ctx)
    assert cancel(ctx.tok_a, lost, %{"reason" => "   "}).status == 422
    assert cancel(ctx.tok_a, lost, %{"reason" => 5}).status == 422
    assert D.get!(ctx, lost)["state"] == "issued"
  end

  test "PR-5 cancel of a REVERSED document answers cancelled", ctx do
    posted = D.run_task!(ctx, D.issue!(ctx)["id"])
    id = posted["id"]
    ledger_before = D.counts(ctx, id)
    D.mark_reversed!(ctx, id, "assets_commission", ctx.ma.unit)
    assert D.get!(ctx, id)["state"] == "reversed"

    assert cancel(ctx.tok_a, id) |> D.status!(200) |> Map.fetch!("state") == "cancelled"
    assert D.counts(ctx, id).entries == ledger_before.entries
  end

  test "PR-6 roles: post by TENANT_ADMIN, overlay-only STOREKEEPER; cancel never for a storekeeper",
       ctx do
    id = lost_start!(ctx)
    # the tenant starts with the default overlay: switch it off first
    grant_overlay!(ctx, [])

    for roles <- [
          ["TASK_WORKER"],
          ["CANDIDATE"],
          ["PROCESS_DESIGNER"],
          ["PROCESS_OPERATOR"],
          ["AGENT_RUNNER"],
          ["STOREKEEPER"]
        ] do
      token = S.token(ctx, :a, roles, sub: "r-#{hd(roles)}")
      assert D.status!(post(token, id), 403)["title"] == "Forbidden", "post #{inspect(roles)}"
      assert D.status!(cancel(token, id), 403)["title"] == "Forbidden", "cancel #{inspect(roles)}"
    end

    grant_overlay!(ctx, ["AssetsRead", "AssetsPost"])
    sk = S.token(ctx, :a, ["STOREKEEPER"], sub: "sk-overlay")
    assert D.status!(cancel(sk, id), 403)["title"] == "Forbidden"
    assert D.pending_task(ctx, id, "post") == nil
    assert post(sk, id) |> D.status!(200) |> Map.fetch!("state") == "issued"
    assert D.pending_task(ctx, id, "post") != nil
  end

  test "PR-7 tenant B gets 404 on A's document and A is unchanged", ctx do
    id = lost_start!(ctx)
    post(ctx.tok_b, id) |> D.status!(404)
    cancel(ctx.tok_b, id) |> D.status!(404)
    assert D.get!(ctx, id)["state"] == "issued"
    assert D.pending_task(ctx, id, "post") == nil
  end

  test "PR-8 the context refuses a body that is not an object and an unknown view" do
    fetch = fn _p, id -> {:ok, %{id: id, state: "issued", kind: "commission"}} end

    assert PostRoutes.cancel("x", "id", :not_an_object, "actor", fetch) ==
             {:error, :reason_invalid}

    assert PostRoutes.cancel("x", "id", %{}, "actor", fn _, _ -> {:error, :not_found} end) ==
             {:error, :not_found}
  end

  # PR-9: the fact the screen reads (REQ-756 criterion 4): the retry route would accept the document.
  test "PR-9 the read carries posting_missing: true only where the retry route would accept the document",
       ctx do
    lost = lost_start!(ctx)
    assert D.get!(ctx, lost)["posting_missing"] == true

    # a posting waits: the retry route refuses it
    pending = issue_card!(ctx, ctx.ma.fixed)
    assert D.get!(ctx, pending)["posting_missing"] == false

    # a draft: the retry route refuses it
    draft = D.save!(ctx)["id"]
    assert D.get!(ctx, draft)["posting_missing"] == false

    # a posted document: the retry route refuses it
    posted = D.run_task!(ctx, pending)
    assert D.get!(ctx, posted["id"])["posting_missing"] == false

    # a reversed document: the retry route refuses it
    reversed = issue_card!(ctx, ctx.ma.low)
    D.run_task!(ctx, reversed)
    D.mark_reversed!(ctx, reversed, "assets_commission", ctx.ma.unit)
    assert D.get!(ctx, reversed)["posting_missing"] == false

    # a cancelled document: the retry route refuses it
    cancel(ctx.tok_a, lost) |> D.status!(200)
    assert D.get!(ctx, lost)["posting_missing"] == false
  end
end
