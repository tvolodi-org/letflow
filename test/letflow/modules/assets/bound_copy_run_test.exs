Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.BoundCopyRunTest do
  @moduledoc """
  T-4872 (B5): a tenant with a bound copy of `assets_commission` starts the copy (by id), the instance
  keeps the copy's id after an unbind, a running instance of the standard keeps its own row, a retried
  start counts the copy's instances (the idempotency key moves on), and another tenant runs the
  module's own row. A bound copy that is no longer active is refused, never a silent fall back.
  Committed tenants, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.Definitions.{Bindings, ProcessDefinition}
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Assets.Documents.Posting
  alias Letflow.Repo

  @key "assets_commission"

  setup do
    ctx = D.setup!([:a, :b])
    {:ok, Map.merge(ctx, D.tenant_b!(ctx))}
  end

  defp standard!(schema),
    do:
      Repo.one!(
        from(d in ProcessDefinition,
          where: d.name == ^@key and d.status == :active and d.owner_module == "assets"
        ),
        prefix: schema
      )

  defp bind_copy!(schema) do
    standard = standard!(schema)

    copy =
      %ProcessDefinition{}
      |> Ecto.Changeset.change(%{
        name: "my-commission-#{System.unique_integer([:positive])}",
        version: "1",
        status: :active,
        graph: standard.graph,
        created_by: standard.created_by
      })
      |> Repo.insert!(prefix: schema)

    # the activator must be an ACTIVE user of the tenant (the run-time check); the admin of the token is one
    admin =
      Repo.one!(from(u in Letflow.Identity.User, where: u.status == :active, limit: 1),
        prefix: schema
      )

    activator = %{
      user_id: admin.id,
      roles: ["TENANT_ADMIN"],
      entities_records_write?: true,
      permissions: ["DefinitionsActivate", "EntitiesRecordsWrite"]
    }

    {:ok, activated_by} =
      Letflow.Definitions.entity_writes_activated_by(copy, activator, DateTime.utc_now(), schema)

    copy =
      copy |> Ecto.Changeset.change(%{activated_by: activated_by}) |> Repo.update!(prefix: schema)

    {:ok, _row} =
      Bindings.bind(
        schema,
        @key,
        %{"definition_id" => copy.id, "based_on_version" => 1, "reason" => "our own approver"},
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )

    copy
  end

  defp second_card(ctx),
    do: D.body(ctx.ma, %{"lines" => [%{"asset_id" => ctx.ma.fixed2, "quantity" => "1"}]})

  defp definition_id(schema, doc_id, instance_id \\ nil) do
    base =
      from(p in InstanceProjection,
        where: fragment("?->>'document_id' = ?", p.variables, ^doc_id)
      )

    base = if instance_id, do: from(p in base, where: p.instance_id == ^instance_id), else: base
    Repo.one!(from(p in base, select: p.definition_id), prefix: schema)
  end

  defp definition_instance(schema, doc_id) do
    Repo.one!(
      from(p in InstanceProjection,
        where: fragment("?->>'document_id' = ?", p.variables, ^doc_id),
        select: p.instance_id
      ),
      prefix: schema
    )
  end

  test "BC-1 a bound copy starts; a running standard instance keeps its row", ctx do
    running = D.issue!(ctx)
    standard = standard!(ctx.schema)
    assert definition_id(ctx.schema, running["id"]) == standard.id

    copy = bind_copy!(ctx.schema)
    doc = D.issue!(ctx, second_card(ctx))
    assert definition_id(ctx.schema, doc["id"]) == copy.id

    # the copy's own post task is claimed and completed (B3, on the trunk): the ledger entry is written
    assert D.run_task!(ctx, doc["id"])["state"] == "posted"
    assert D.counts(ctx, doc["id"]).entries |> Map.values() |> Enum.sum() == 1

    # the running instance of the standard still completes on its own row
    assert definition_id(ctx.schema, running["id"]) == standard.id
    assert D.run_task!(ctx, running["id"])["state"] == "posted"

    {:ok, _row} = Bindings.unbind(ctx.schema, @key, %{user_id: Ecto.UUID.generate()})
    assert definition_id(ctx.schema, doc["id"]) == copy.id
  end

  test "BC-2 another tenant runs the module's own row", ctx do
    _copy = bind_copy_after_activation!(ctx)
    doc_b = D.issue!(%{ctx | schema: ctx.b.schema_name, ma: ctx.mb, tok_a: ctx.tok_b})
    assert definition_id(ctx.b.schema_name, doc_b["id"]) == standard!(ctx.b.schema_name).id
  end

  test "BC-3 the pending task of a bound document is found; a retried start moves the key", ctx do
    _ = D.issue!(ctx)
    copy = bind_copy!(ctx.schema)
    doc = D.issue!(ctx, second_card(ctx))
    assert definition_id(ctx.schema, doc["id"]) == copy.id
    assert Bindings.ids_for(ctx.schema, @key) == [copy.id]

    # pending/2 and the withdraw route read the copy's instance through definition_ids
    assert %{post: true} = Posting.pending(ctx.schema, doc["id"])
    assert D.run_task!(ctx, doc["id"])["state"] == "posted"
    assert %{post: false} = Posting.pending(ctx.schema, doc["id"])

    # a second start of the same issued version counts the copy's first instance: n = 2, a new key
    {:ok, view} = Letflow.Modules.Assets.Documents.fetch(ctx.schema, doc["id"])
    issued = Posting.issued(ctx.schema, doc["id"])
    first = definition_instance(ctx.schema, doc["id"])
    assert {:ok, second} = Posting.start_post(ctx.schema, view, issued, Ecto.UUID.generate())
    assert second != first
    assert definition_id(ctx.schema, doc["id"], second) == copy.id
  end

  test "BC-4 a bound copy that is not active is refused", ctx do
    _ = D.issue!(ctx)
    copy = bind_copy!(ctx.schema)
    copy |> Ecto.Changeset.change(%{status: :archived}) |> Repo.update!(prefix: ctx.schema)

    assert :error = Posting.ensure_active(ctx.schema, @key, nil)
  end

  defp bind_copy_after_activation!(ctx) do
    _ = D.issue!(ctx)
    bind_copy!(ctx.schema)
  end
end
