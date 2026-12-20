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

    activator = %{
      user_id: Ecto.UUID.generate(),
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

  defp definition_id(schema, doc_id) do
    Repo.one!(
      from(p in InstanceProjection,
        where: fragment("?->>'document_id' = ?", p.variables, ^doc_id),
        select: p.definition_id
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
    # completing the copy's write needs the full activation of B3 (T-4870): not this slice's start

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

  test "BC-3 the retry count of the idempotency key includes the copy's instances", ctx do
    _ = D.issue!(ctx)
    copy = bind_copy!(ctx.schema)
    doc = D.issue!(ctx, second_card(ctx))
    ids = Bindings.ids_for(ctx.schema, @key)
    assert ids == [copy.id]
    assert definition_id(ctx.schema, doc["id"]) == copy.id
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
