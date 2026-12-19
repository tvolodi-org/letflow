Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.BoundCopyRunTest do
  @moduledoc """
  T-4690 (B4): a receipt of a tenant with a bound copy of `stock_receipt` STARTS from the copy, its
  `post` task completes (the run-time module-writes authorization accepts the copy's locked nodes under
  the standard's stamp), the instance and its snapshot keep the copy's id after an unbind, and a tenant
  without a row runs the module's own row. Committed tenant, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.{Bindings, InstanceDefinitionSnapshot, ProcessDefinition}
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Stock.Documents.Posting
  alias Letflow.Repo
  alias Letflow.StockPostingFixture, as: P

  @key "stock_receipt"

  setup do
    ctx = P.setup!()
    :ok = Posting.ensure_active(ctx.schema, @key, nil)
    ctx
  end

  defp standard!(ctx),
    do:
      Repo.one!(
        from(d in ProcessDefinition,
          where: d.name == ^@key and d.status == :active and not is_nil(d.owner_module)
        ),
        prefix: ctx.schema
      )

  defp bound_copy!(ctx) do
    standard = standard!(ctx)

    copy =
      %ProcessDefinition{}
      |> Ecto.Changeset.change(%{
        name: "my-receipt-#{System.unique_integer([:positive])}",
        version: "1",
        status: :active,
        graph: standard.graph,
        created_by: standard.created_by
      })
      |> Repo.insert!(prefix: ctx.schema)

    # the copy carries its OWN signed activator document (the signature is bound to its row id)
    activator = %{
      user_id: ctx.holder.id,
      roles: ["TENANT_ADMIN"],
      entities_records_write?: true,
      permissions: ["DefinitionsActivate", "EntitiesRecordsWrite"]
    }

    {:ok, activated_by} =
      Letflow.Definitions.entity_writes_activated_by(
        copy,
        activator,
        DateTime.utc_now(),
        ctx.schema
      )

    copy =
      copy
      |> Ecto.Changeset.change(%{activated_by: activated_by})
      |> Repo.update!(prefix: ctx.schema)

    {:ok, _row} =
      Bindings.bind(
        ctx.schema,
        @key,
        %{"definition_id" => copy.id, "based_on_version" => 1, "reason" => "our own approver"},
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )

    copy
  end

  defp instance_definition_id(ctx, doc_id) do
    Repo.one!(
      from(p in InstanceProjection,
        where: fragment("?->>'document_id' = ?", p.variables, ^doc_id),
        select: {p.instance_id, p.definition_id}
      ),
      prefix: ctx.schema
    )
  end

  test "RUN-1 a bound copy starts, posts, and keeps its id after an unbind", ctx do
    copy = bound_copy!(ctx)
    doc = P.issue!(ctx)
    {instance_id, definition_id} = instance_definition_id(ctx, doc["id"])
    assert definition_id == copy.id

    assert P.post_and_complete!(ctx, doc["id"])["state"] == "posted"

    {:ok, _row} = Bindings.unbind(ctx.schema, @key, %{user_id: Ecto.UUID.generate()})

    assert {^instance_id, ^definition_id} = instance_definition_id(ctx, doc["id"])

    assert Repo.one!(
             from(s in InstanceDefinitionSnapshot,
               where: s.instance_id == ^instance_id,
               select: s.definition_id
             ),
             prefix: ctx.schema
           ) == copy.id
  end

  test "RUN-2 without a row the module's own row runs", ctx do
    doc = P.issue!(ctx)
    {_instance_id, definition_id} = instance_definition_id(ctx, doc["id"])
    assert definition_id == standard!(ctx).id
    assert P.post_and_complete!(ctx, doc["id"])["state"] == "posted"
  end
end
