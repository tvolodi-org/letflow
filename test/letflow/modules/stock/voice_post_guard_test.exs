Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.VoicePostGuardTest do
  @moduledoc """
  T-3581 (POST BY VOICE part B): the server's own checks before a voice-confirmed `post` task is
  completed (`Letflow.Modules.Stock.VoicePostGuard`), on a real issued document with its real pending
  task and frozen graph (committed tenant, Sandbox `:auto`, `async: false`; no microphone, no network).
  Tests: VG-1 own instance posts-ready, VG-2 another person refused, VG-3 no approval right refused,
  VG-4 a node that names `distinct_from` (second person, four-eyes) is never approved by voice, also in
  an older pinned graph, VG-5 wrong document / completed task refused, VG-6 the engine still decides.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Modules.Stock.VoicePostGuard
  alias Letflow.StockPostingFixture, as: P

  setup do
    ctx = P.setup!([:a])
    doc = P.issue!(ctx)
    task = P.pending_task(ctx, doc["id"], "post") || flunk("no pending post task")

    started_by =
      Letflow.Repo.one!(
        from(p in Letflow.EventStore.InstanceProjection,
          where: p.instance_id == ^task.instance_id,
          select: p.started_by
        ),
        prefix: ctx.schema
      )

    Map.merge(ctx, %{doc: doc, task: task, owner: started_by})
  end

  defp who(actor, can_approve \\ true), do: %{actor_id: actor, can_approve: can_approve}

  defp set_distinct_from!(ctx, node_id, list) do
    snapshot =
      Letflow.Repo.get!(Letflow.Definitions.InstanceDefinitionSnapshot, ctx.task.instance_id,
        prefix: ctx.schema
      )

    nodes =
      Enum.map(snapshot.graph["nodes"], fn node ->
        if node["id"] == node_id,
          do:
            Map.put(node, "attributes", Map.put(node["attributes"] || %{}, "distinct_from", list)),
          else: node
      end)

    {1, _} =
      Letflow.Repo.update_all(
        from(s in Letflow.Definitions.InstanceDefinitionSnapshot,
          where: s.instance_id == ^ctx.task.instance_id
        ),
        [set: [graph: Map.put(snapshot.graph, "nodes", nodes)]],
        prefix: ctx.schema
      )
  end

  test "VG-1 the user's own instance, the right, no second person: ok", ctx do
    assert :ok = VoicePostGuard.check(ctx.schema, ctx.doc["id"], ctx.task.id, who(ctx.owner))
  end

  test "VG-2 another person's instance is refused", ctx do
    assert {:error, "not_own_instance"} =
             VoicePostGuard.check(
               ctx.schema,
               ctx.doc["id"],
               ctx.task.id,
               who(Ecto.UUID.generate())
             )

    assert {:error, "not_own_instance"} =
             VoicePostGuard.check(ctx.schema, ctx.doc["id"], ctx.task.id, who(nil))
  end

  test "VG-3 no approval right is refused", ctx do
    assert {:error, "post_not_permitted"} =
             VoicePostGuard.check(ctx.schema, ctx.doc["id"], ctx.task.id, who(ctx.owner, false))
  end

  test "VG-4 a post node that needs a second person is never approved by voice", ctx do
    set_distinct_from!(ctx, "post", ["submit"])

    assert {:error, "waits_for_approval"} =
             VoicePostGuard.check(ctx.schema, ctx.doc["id"], ctx.task.id, who(ctx.owner))
  end

  test "VG-5 another document, an unknown task and a completed task are refused", ctx do
    other = Ecto.UUID.generate()

    assert {:error, "task_not_postable"} =
             VoicePostGuard.check(ctx.schema, other, ctx.task.id, who(ctx.owner))

    assert {:error, "task_not_postable"} =
             VoicePostGuard.check(ctx.schema, ctx.doc["id"], Ecto.UUID.generate(), who(ctx.owner))

    assert {:ok, _} = P.complete(ctx, ctx.task)

    assert {:error, "task_not_postable"} =
             VoicePostGuard.check(ctx.schema, ctx.doc["id"], ctx.task.id, who(ctx.owner))
  end

  test "VG-6 an unreadable frozen graph fails closed", ctx do
    {1, _} =
      Letflow.Repo.update_all(
        from(s in Letflow.Definitions.InstanceDefinitionSnapshot,
          where: s.instance_id == ^ctx.task.instance_id
        ),
        [set: [graph: %{"nodes" => "x"}]],
        prefix: ctx.schema
      )

    assert {:error, "waits_for_approval"} =
             VoicePostGuard.check(ctx.schema, ctx.doc["id"], ctx.task.id, who(ctx.owner))
  end
end
