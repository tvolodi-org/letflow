defmodule Letflow.MesBatchFixture do
  @moduledoc """
  REQ-928 (MES M4a): the setup the batch posting tests share - mes_core records through the module's
  writers, a `mes_core`-stamped definition activated by the real path, and the instance start and
  completion. A `.exs` file loaded with `Code.require_file/2`; callers are `async: false` and run on
  committed tenants.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.MesCore
  alias Letflow.Repo

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  @doc """
  An approved recipe, an in_progress work order and one batch record, through the module's writers.
  `m` carries the `item` (product, unless `product` is given), `lot_item` and `uom` ids.
  """
  def records!(schema, m, product \\ nil) do
    {:ok, recipe} =
      MesCore.create_recipe(
        schema,
        %{"code" => Fx.unique("R"), "name" => "Mix", "product_item_id" => product || m.item},
        opts()
      )

    {:ok, v} = MesCore.create_version(schema, recipe["record_id"], opts())

    {:ok, line} =
      MesCore.add_line(
        schema,
        v["record_id"],
        %{"item_id" => m.lot_item, "uom_id" => m.uom, "quantity" => "1"},
        opts()
      )

    {:ok, _} = MesCore.approve_version(schema, v["record_id"], opts())

    {:ok, order} =
      MesCore.create_work_order(
        schema,
        %{"recipe_version_id" => v["record_id"], "quantity" => "10", "uom_id" => m.uom},
        opts()
      )

    {:ok, _} = MesCore.transition(schema, order["record_id"], "released", opts())
    {:ok, _} = MesCore.transition(schema, order["record_id"], "in_progress", opts())

    {:ok, batch} =
      MesCore.record_batch(
        schema,
        order["record_id"],
        %{"lot_code" => "L1", "quantity" => "10"},
        opts()
      )

    %{
      recipe: recipe["record_id"],
      version: v["record_id"],
      line: line["record_id"],
      order: order["record_id"],
      batch: batch["record_id"]
    }
  end

  def batch!(schema, m, product \\ nil), do: records!(schema, m, product).batch

  # -- definitions ------------------------------------------------------------------------------

  @stock_args ~w(document_id document_type version_no org_unit_id mark posting)

  def mes_line,
    do: %{
      "module" => "mes_core",
      "handler" => "post_batch_event",
      "args" => %{
        "batch_record_id" => %{"var" => "batch_record_id"},
        "event" => %{"var" => "batch_event"},
        "document_type" => %{"var" => "document_type"},
        "document_id" => %{"var" => "document_id"}
      }
    }

  def stock_line(handler),
    do: %{
      "module" => "stock",
      "handler" => handler,
      "args" => Map.new(@stock_args, &{&1, %{"var" => &1}})
    }

  defp graph(lines) do
    update_in(Fx.graph([]), ["nodes"], fn nodes ->
      Enum.map(nodes, fn
        %{"id" => "ht", "attributes" => attrs} = node ->
          %{
            node
            | "attributes" =>
                attrs |> Map.delete("entity_writes") |> Map.put("module_writes", lines)
          }

        node ->
          node
      end)
    end)
  end

  # A draft stamped by mes_core (the stamp an install writes), activated by the real path.
  def activate(schema, lines) do
    {:ok, user_id} = {:ok, Fx.user!(schema, "designer").id}

    {:ok, draft} =
      Definitions.create(
        %{name: Fx.unique("req928"), version: "1.0", graph: graph(lines), created_by: user_id},
        prefix: schema
      )

    {:ok, hash} = Catalog.manifest_hash(MesCore)

    Repo.query!(~s(ALTER TABLE "#{schema}"."process_definitions" DISABLE TRIGGER USER))

    {1, _} =
      Repo.update_all(
        from(d in ProcessDefinition, where: d.id == ^draft.id),
        [
          set: [
            owner_module: "mes_core",
            owner_module_version: MesCore.manifest().version,
            owner_manifest_hash: hash,
            owner_body_hash: OwnerStamp.graph_hash(draft.graph)
          ]
        ],
        prefix: schema
      )

    Repo.query!(~s(ALTER TABLE "#{schema}"."process_definitions" ENABLE TRIGGER USER))

    activator =
      Activator.from_auth_context(
        %{user_id: user_id, roles: ["TENANT_ADMIN"], credential: :oidc},
        false
      )

    Definitions.activate(draft.id, prefix: schema, activator: activator)
  end

  def activate!(schema, lines) do
    {:ok, %{definition: definition}} = activate(schema, lines)
    definition
  end

  # -- instances --------------------------------------------------------------------------------

  def start!(schema, definition, vars) do
    {:ok, created} =
      Engine.create(
        %{
          definition_id: definition.id,
          initial_variables: vars,
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Fx.unique("req928-start")
        },
        prefix: schema,
        module_start: true
      )

    Fx.pending_task!(schema, created.instance_id)
  end

  def complete(schema, task, user) do
    Engine.complete_task(
      task.id,
      %{output_variables: %{}, actor_id: user.id, idempotency_key: Ecto.UUID.generate()},
      prefix: schema,
      credential: :oidc
    )
  end

  def mes_vars(batch, event),
    do: %{
      "batch_record_id" => batch,
      "batch_event" => event,
      "document_type" => "mes.batch",
      "document_id" => "mes-" <> batch <> "-" <> event
    }
end
