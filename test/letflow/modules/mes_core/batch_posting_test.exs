Code.require_file("../stock/posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.BatchPostingTest do
  @moduledoc """
  REQ-928 (MES M4a, decision 0087 D1a/D7, decision 0082): the `mes_core` batch event register, its
  posting handler `post_batch_event` and the permission `MesBatchPost`. A `mes_core`-stamped
  definition carries the `mes_core` line and the `stock` batch line on one node; completion posts
  both ledgers or neither. Committed tenants, Sandbox `:auto`, `async: false`.

  Test names start with the acceptance criterion (AC1..AC7) they prove. AC1 (manifest half) is in
  `registration_test.exs`, AC6 (upgrade and rollback) in `previous_pack_test.exs`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.LedgerPostFixture, as: LPF
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Installs
  alias Letflow.Modules.MesCore
  alias Letflow.Modules.MesCore.LedgerPolicy
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.TokenMintFixture

  @moduletag timeout: 180_000

  # -- the policy (pure) ----------------------------------------------------------------------

  defp command(cause, batch),
    do: %{cause: cause, batch_record_id: batch, document_type: "mes.batch", document_id: "d"}

  describe "AC1 the policy accepts only the batch-event causes" do
    test "AC1 consumed and produced give one event leg; every other cause is refused" do
      batch = Ecto.UUID.generate()

      for {cause, event} <- [{"consumed", "consume"}, {"produced", "produce"}] do
        assert {:ok, %{ledger_id: "mes_core:batch", legs: [leg]}} =
                 LedgerPolicy.declare(command(cause, batch), %{})

        assert leg.k == [batch, event]
        assert Decimal.equal?(leg.quantity, 1) and leg.unit_ref == "event"
      end

      for cause <- ~w(receipt issue transfer reversal count_set batch_consume) do
        assert {:error, {:invalid_posting, %{leg_no: 1}}} =
                 LedgerPolicy.declare(command(cause, batch), %{})
      end
    end

    test "AC4 a command cannot put a stock quantity, sku or unit into a leg" do
      command = %{
        cause: "consumed",
        batch_record_id: Ecto.UUID.generate(),
        document_type: "mes.batch",
        document_id: "d",
        legs: [%{k: ["sku"], quantity: "500", unit_ref: "kg"}],
        quantity: "500",
        sku: "flour"
      }

      assert {:ok, %{legs: [leg]}} = LedgerPolicy.declare(command, %{})
      assert Decimal.equal?(leg.quantity, 1) and leg.unit_ref == "event"
    end

    test "AC4 no copy of the stock document code is in lib/letflow/modules/mes_core/" do
      for path <- Path.wildcard("lib/letflow/modules/mes_core/**/*.ex") do
        source = File.read!(path)

        refute source =~ ~r/Modules\.Stock\.|StockDocument|Stock\.Documents\b.*(alias|import)/,
               path

        refute source =~ ~r/^\s*(alias|import|use) Letflow\.Modules\.Stock/m, path
      end
    end

    test "AC7 mes_core adds no setting and no application or system environment read" do
      assert MesCore.manifest().settings_schema == nil

      for path <- Path.wildcard("lib/letflow/modules/mes_core/**/*.ex") do
        refute File.read!(path) =~ ~r/Application\.(get|fetch)_env|System\.(get|fetch)_env/, path
      end
    end
  end

  # -- the tenants ------------------------------------------------------------------------------

  defp install_mes!(schema) do
    {:ok, _} =
      Installs.install("mes_core", Ecto.UUID.generate(), prefix: schema, rationale: "REQ-928")
  end

  defp world!(_) do
    ctx = P.setup!([:a, :b])
    ctx = Map.merge(ctx, P.tenant_b!(ctx))
    install_mes!(ctx.schema)
    install_mes!(ctx.b.schema_name)

    %{
      ctx: ctx,
      batch: batch!(ctx.schema, ctx.ma),
      batch_b: batch!(ctx.b.schema_name, ctx.mb)
    }
  end

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  # A batch record of an in_progress order of an approved recipe, through the module's writers.
  defp batch!(schema, m, product \\ nil) do
    {:ok, recipe} =
      MesCore.create_recipe(
        schema,
        %{"code" => Fx.unique("R"), "name" => "Mix", "product_item_id" => product || m.item},
        opts()
      )

    {:ok, v} = MesCore.create_version(schema, recipe["record_id"], opts())

    {:ok, _} =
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

    batch["record_id"]
  end

  # -- definitions ------------------------------------------------------------------------------

  @stock_args ~w(document_id document_type version_no org_unit_id mark posting)

  defp mes_line,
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

  defp stock_line(handler),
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
  defp activate(schema, lines) do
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

  defp activate!(schema, lines) do
    {:ok, %{definition: definition}} = activate(schema, lines)
    definition
  end

  defp refused_codes(result) do
    assert {:error, {:entity_writes_invalid, violations}} = result
    violations |> Enum.map(&{&1.index, &1.code}) |> Enum.sort()
  end

  # -- instances --------------------------------------------------------------------------------

  defp start!(schema, definition, vars) do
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

  defp complete(schema, task, user) do
    Engine.complete_task(
      task.id,
      %{output_variables: %{}, actor_id: user.id, idempotency_key: Ecto.UUID.generate()},
      prefix: schema,
      credential: :oidc
    )
  end

  defp mes_vars(batch, event),
    do: %{
      "batch_record_id" => batch,
      "batch_event" => event,
      "document_type" => "mes.batch",
      "document_id" => "mes-" <> batch <> "-" <> event
    }

  defp stock_vars(m, batch, event, quantity) do
    cause = "batch_" <> event
    side = %{"org_unit" => m.unit, "location" => m.location}
    side_key = if event == "consume", do: "from", else: "to"
    document_id = mes_vars(batch, event)["document_id"]

    Map.merge(mes_vars(batch, event), %{
      "version_no" => 1,
      "org_unit_id" => m.unit,
      "mark" => "posted",
      "posting" => %{
        "cause" => cause,
        "document_type" => "mes.batch",
        "document_id" => document_id,
        "related_document_id" => batch,
        "client_op_id" => Ecto.UUID.generate(),
        "lines" => [
          %{
            "line_id" => Ecto.UUID.generate(),
            "sku" => m.item,
            "unit" => m.uom,
            "quantity" => quantity,
            side_key => side
          }
        ]
      }
    })
  end

  defp role!(schema, role), do: TokenMintFixture.role_holder!(schema, [role])

  defp entries(schema) do
    %{rows: rows} =
      Repo.query!(
        ~s|SELECT ledger_id, cause FROM "#{schema}".ledger_entry ORDER BY ledger_id, cause|
      )

    rows
  end

  defp stock_on_hand(schema) do
    %{rows: [[sum]]} =
      Repo.query!(
        ~s|SELECT COALESCE(sum(on_hand), 0) FROM "#{schema}".ledger_balance WHERE ledger_id = 'stock'|
      )

    sum
  end

  defp mes_leg_sum(schema) do
    %{rows: [[sum]]} =
      Repo.query!(
        ~s|SELECT COALESCE(sum(quantity), 0) FROM "#{schema}".ledger_leg WHERE ledger_id = 'mes_core:batch'|
      )

    sum
  end

  describe "AC2 the cross-module posting line (decision 0082)" do
    setup :world!

    test "AC2 the mes_core line with the stock batch line activates", %{ctx: ctx} do
      for handler <- ["post_batch_consume", "post_batch_produce"] do
        assert {:ok, %{definition: %{status: :active}}} =
                 activate(ctx.schema, [mes_line(), stock_line(handler)])
      end
    end

    test "AC2 the four refusals of 0087 D1a answer their codes", %{ctx: ctx} do
      s = ctx.schema
      lines = [mes_line(), stock_line("post_batch_consume")]

      # (c) no own posting line
      assert [{0, :module_write_stamp_mismatch}] ==
               refused_codes(activate(s, [stock_line("post_batch_consume")]))

      # (a) a module outside mes_core's depends_on (stock IS in it, so another module stands in)
      assert "stock" in MesCore.manifest().depends_on
      refute "assets" in MesCore.manifest().depends_on

      other = %{stock_line("post_document") | "module" => "assets"}

      assert [{1, :module_write_stamp_mismatch}] ==
               refused_codes(activate(s, [mes_line(), other]))

      # (d) stock at another hash, then not installed
      {1, _} =
        Repo.update_all(
          from(t in TenantModule, where: t.module_id == "stock"),
          [set: [manifest_hash: String.duplicate("d", 64)]],
          prefix: s
        )

      assert [{1, :module_write_hash_mismatch}] == refused_codes(activate(s, lines))

      {1, _} =
        Repo.delete_all(from(t in TenantModule, where: t.module_id == "stock"), prefix: s)

      assert [{1, :module_write_module_not_installed}] == refused_codes(activate(s, lines))
    end
  end

  describe "AC3 AC4 AC5 completion" do
    setup :world!

    test "AC3 produce then consume post both ledgers for a holder of both post permissions",
         %{ctx: ctx, batch: batch} do
      s = ctx.schema
      produce = activate!(s, [mes_line(), stock_line("post_batch_produce")])
      consume = activate!(s, [mes_line(), stock_line("post_batch_consume")])

      task = start!(s, produce, stock_vars(ctx.ma, batch, "produce", "10"))
      assert {:ok, _} = complete(s, task, ctx.holder)
      task = start!(s, consume, stock_vars(ctx.ma, batch, "consume", "4"))
      assert {:ok, _} = complete(s, task, ctx.holder)

      assert entries(s) == [
               ["mes_core:batch", "consumed"],
               ["mes_core:batch", "produced"],
               ["stock", "batch_consume"],
               ["stock", "batch_produce"]
             ]

      assert Decimal.equal?(stock_on_hand(s), 6)
      assert Decimal.equal?(mes_leg_sum(s), 2)
    end

    test "AC3 a principal without MesBatchPost is refused 403 and nothing is written to either ledger",
         %{ctx: ctx, batch: batch} do
      s = ctx.schema
      produce = activate!(s, [mes_line(), stock_line("post_batch_produce")])

      # STOREKEEPER holds StockPost, not MesBatchPost; TASK_WORKER holds neither.
      for role <- ["STOREKEEPER", "TASK_WORKER"] do
        task = start!(s, produce, stock_vars(ctx.ma, batch, "produce", "10"))
        result = complete(s, task, role!(s, role))
        assert {:error, {:entity_write_refused, 0, :write_not_permitted}} = result, role

        conn =
          Letflow.Api.Response.entity_write_refused(
            Plug.Test.conn(:post, "/"),
            :write_not_permitted,
            0
          )

        assert conn.status == 403
      end

      assert LPF.ledger_counts(s) == {0, 0, 0, 0}
    end

    test "AC4 a mes_core-only posting adds its event and leaves stock balances unchanged",
         %{ctx: ctx, batch: batch} do
      s = ctx.schema
      produce = activate!(s, [mes_line(), stock_line("post_batch_produce")])
      task = start!(s, produce, stock_vars(ctx.ma, batch, "produce", "10"))
      assert {:ok, _} = complete(s, task, ctx.holder)
      before = stock_on_hand(s)

      only = activate!(s, [mes_line()])
      task = start!(s, only, mes_vars(batch, "consume"))
      assert {:ok, _} = complete(s, task, ctx.holder)

      assert Decimal.equal?(stock_on_hand(s), before)
      assert Decimal.equal?(mes_leg_sum(s), 2)

      assert entries(s) |> Enum.count(&match?(["stock", _], &1)) == 1
    end

    test "AC5 a batch of company A is never affected by a posting of company B",
         %{ctx: ctx, batch: batch, batch_b: batch_b} do
      a = ctx.schema
      b = ctx.b.schema_name
      only_a = activate!(a, [mes_line()])
      only_b = activate!(b, [mes_line()])
      holder_b = role!(b, "TENANT_ADMIN")

      # A's batch id named in B's instance: unknown there, refused like a random id.
      for id <- [batch, Ecto.UUID.generate()] do
        task = start!(b, only_b, mes_vars(id, "consume"))
        assert {:error, _} = complete(b, task, holder_b)
      end

      assert LPF.ledger_counts(b) == {0, 0, 0, 0}
      assert LPF.ledger_counts(a) == {0, 0, 0, 0}

      # B's principal cannot complete A's task.
      task_a = start!(a, only_a, mes_vars(batch, "consume"))
      refute match?({:ok, _}, complete(b, task_a, holder_b))
      assert LPF.ledger_counts(a) == {0, 0, 0, 0}

      # B's own posting lands in B only.
      task = start!(b, only_b, mes_vars(batch_b, "produce"))
      assert {:ok, _} = complete(b, task, holder_b)
      assert entries(b) == [["mes_core:batch", "produced"]]
      assert entries(a) == []
    end

    test "AC5 the completer cannot redirect the event to another batch or another event",
         %{ctx: ctx, batch: batch} do
      s = ctx.schema
      product = Letflow.CatalogItemsFixture.item!(s, Fx.unique("P"), ctx.ma.uom).record_id
      other = batch!(s, ctx.ma, product)
      only = activate!(s, [mes_line()])

      for forged <- [%{"batch_record_id" => other}, %{"batch_event" => "produce"}] do
        task = start!(s, only, mes_vars(batch, "consume"))
        projection = Repo.get!(InstanceProjection, task.instance_id, prefix: s)

        {1, _} =
          Repo.update_all(
            from(p in InstanceProjection, where: p.instance_id == ^task.instance_id),
            [set: [variables: Map.merge(projection.variables, forged)]],
            prefix: s
          )

        assert {:error, _} = complete(s, task, ctx.holder)
      end

      assert LPF.ledger_counts(s) == {0, 0, 0, 0}
    end
  end
end
