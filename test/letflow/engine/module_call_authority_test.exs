defmodule Letflow.Engine.ModuleCallAuthorityTest do
  @moduledoc """
  T-3046 (D-204 task P3, `docs/design-module-process-conversion.md` sections 1.4 and 6.1;
  decision record 0094, the amendment for module families): the AUTHORITY of a `module_call`.

  The run itself and the refusals of the signed activator are
  `test/letflow/engine/module_call_runtime_test.exs` (T-3192). This module holds what P3 adds and
  what it must not weaken:

    * AUTH-1 the authority needs no owner stamp and no body hash;
    * AUTH-2 the module-only start follows SUB_PROCESS children (transitive), on every start door;
    * AUTH-3 what stays refused for a tenant-made parent (the `:420` / `:448` fences);
    * AUTH-4 an activator who lost the entry's permission marks a tenant-owned definition
      `needs_reactivation`, and a person who holds it heals the waiting instances.

  The faked module entry is `fixture_ledger_post.post_alpha` (permission `:FxlpPost`).

  `async: false`: module installs, DDL and the platform tenant pin (VM-global config).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query
  import Plug.Conn
  import Plug.Test

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Engine.WriteTargets
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Repo
  alias Letflow.Support.PlatformTenantFixture
  alias Letflow.Support.TokenMintFixture

  @function "fixture_ledger_post.post_alpha"
  @route_opts Letflow.Routers.Instances.init([])

  # ── graphs ───────────────────────────────────────────────────────────────────────────────

  defp call_node(id, note_var) do
    %{
      "id" => id,
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "module_call" => %{
          "function" => @function,
          "args" => %{"note" => %{"var" => note_var}}
        }
      }
    }
  end

  # T-3048: a posting call needs an approval before it, so a step the START enters uses the
  # entry that posts no ledger.
  defp plain_node(id, note_var),
    do:
      put_in(
        call_node(id, note_var),
        ["attributes", "module_call", "function"],
        "fixture_ledger_post.plain"
      )

  defp human(id),
    do: %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "attributes" => %{"role" => "R", "required_permission" => "FxlpPost"}
    }

  defp sub(child_name),
    do: %{
      "id" => "sub",
      "node_type" => "SUB_PROCESS",
      "attributes" => %{"definition_name" => child_name}
    }

  defp chain(middle) do
    nodes =
      [%{"id" => "start", "node_type" => "START"}] ++
        middle ++ [%{"id" => "end", "node_type" => "END"}]

    edges =
      nodes
      |> Enum.map(& &1["id"])
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.with_index(1)
      |> Enum.map(fn {[a, b], i} -> %{"id" => "e#{i}", "source" => a, "target" => b} end)

    %{"nodes" => nodes, "edges" => edges}
  end

  # ── helpers ──────────────────────────────────────────────────────────────────────────────

  defp tenant!(slug), do: PFx.case!(slug, [])

  defp platform_tenant!(slug) do
    ctx = tenant!(slug)
    PlatformTenantFixture.pin!(ctx.tenant.tenant_id)
    ctx
  end

  defp activator(user) do
    Activator.from_auth_context(
      %{user_id: user.id, roles: ["TENANT_ADMIN"], credential: :oidc},
      false
    )
  end

  defp activate!(ctx, graph, opts \\ []) do
    {:ok, draft} =
      Definitions.create(
        %{
          name: Keyword.get_lazy(opts, :name, fn -> Fx.unique("t3046") end),
          version: Keyword.get(opts, :version, "1.0"),
          graph: graph,
          created_by: ctx.completer.id
        },
        prefix: ctx.schema
      )

    {:ok, %{definition: definition}} =
      Definitions.activate(draft.id, prefix: ctx.schema, activator: activator(ctx.completer))

    definition
  end

  defp start(ctx, definition, variables, opts) do
    Engine.create(
      %{
        definition_id: definition.id,
        initial_variables: variables,
        actor_id: ctx.completer.id,
        idempotency_key: Fx.unique("t3046-start")
      },
      Keyword.merge([prefix: ctx.schema], opts)
    )
  end

  # A caller who passes every OTHER start check: the platform tenant, with the entry's
  # permission through TENANT_ADMIN.
  defp platform_caller(ctx),
    do: %{
      user_id: ctx.completer.id,
      tenant_id: ctx.tenant.tenant_id,
      roles: ["PLATFORM_ADMIN", "TENANT_ADMIN"]
    }

  defp complete_task(ctx, task_id, output \\ %{}) do
    Engine.complete_task(
      task_id,
      %{
        output_variables: output,
        actor_id: ctx.user.id,
        idempotency_key: Fx.unique("t3046-complete")
      },
      prefix: ctx.schema,
      credential: :oidc
    )
  end

  defp notes(ctx) do
    %{rows: rows} =
      Repo.query!(
        ~s(SELECT field_values->>'note' FROM "#{ctx.schema}"."entity_record_latest" WHERE entity_type = 'fxlp_note' ORDER BY 1)
      )

    List.flatten(rows)
  end

  defp instances_of(ctx, definition) do
    InstanceProjection
    |> where([p], p.definition_id == ^definition.id)
    |> Repo.aggregate(:count, prefix: ctx.schema)
  end

  defp row(ctx, definition),
    do: Repo.get!(ProcessDefinition, definition.id, prefix: ctx.schema)

  defp graph_of(definition) do
    {:ok, graph} = Engine.build_graph(definition.graph)
    graph
  end

  # ── AUTH-1 ───────────────────────────────────────────────────────────────────────────────

  describe "AUTH-1 no owner stamp and no body hash" do
    test "a tenant-made definition with no stamp runs on the signed activator alone" do
      ctx = tenant!("t3046-nostamp")
      definition = activate!(ctx, chain([human("approve"), call_node("post", "n")]))

      assert %{
               owner_module: nil,
               owner_module_version: nil,
               owner_manifest_hash: nil,
               owner_body_hash: nil
             } = row(ctx, definition)

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "x"}, module_start: true)

      assert {:ok, %{instance_status: :completed}} =
               complete_task(ctx, Fx.pending_task!(ctx.schema, id).id)

      assert notes(ctx) == ["x"]
    end
  end

  # ── AUTH-2 ───────────────────────────────────────────────────────────────────────────────

  describe "AUTH-2 module-only start is transitive" do
    test "a parent whose child carries a module_call is unknown to every caller but module code" do
      ctx = platform_tenant!("t3046-transitive")
      child = activate!(ctx, chain([plain_node("post", "n")]))
      parent = activate!(ctx, chain([human("approve"), sub(child.name)]))
      opts = [auth_context: platform_caller(ctx)]

      assert {:error, :definition_not_found} = start(ctx, parent, %{"n" => "forged"}, opts)

      assert {:error, :definition_not_found} =
               Engine.check_startable(parent, [prefix: ctx.schema] ++ opts)

      assert instances_of(ctx, parent) == 0
      assert instances_of(ctx, child) == 0
      assert notes(ctx) == []
    end

    test "the route answers the 404 of an unknown definition and writes nothing" do
      ctx = platform_tenant!("t3046-route")
      child = activate!(ctx, chain([plain_node("post", "n")]))
      parent = activate!(ctx, chain([sub(child.name)]))

      conn =
        conn("POST", "/")
        |> put_req_header("content-type", "application/json")
        |> put_req_header("idempotency-key", Fx.unique("t3046-route"))
        |> assign(:auth_context, platform_caller(ctx))
        |> assign(:trace_id, "t3046-route")

      conn = %{
        conn
        | body_params: %{
            "definition_id" => parent.id,
            "initial_variables" => %{"n" => "forged"}
          }
      }

      conn = Letflow.Routers.Instances.call(conn, @route_opts)

      assert conn.status == 404, "body: #{inspect(conn.resp_body)}"
      assert instances_of(ctx, parent) == 0
      assert notes(ctx) == []
    end

    test "the module_call is found through a grandchild" do
      ctx = platform_tenant!("t3046-grandchild")
      child = activate!(ctx, chain([plain_node("post", "n")]))
      middle = activate!(ctx, chain([sub(child.name)]))
      parent = activate!(ctx, chain([sub(middle.name)]))

      assert WriteTargets.module_only?(graph_of(parent), ctx.schema)

      assert {:error, :definition_not_found} =
               start(ctx, parent, %{"n" => "forged"}, auth_context: platform_caller(ctx))

      assert instances_of(ctx, parent) == 0
    end

    test "a parent whose child writes no module data still starts publicly" do
      ctx = platform_tenant!("t3046-plain")
      child = activate!(ctx, chain([human("inside")]))
      parent = activate!(ctx, chain([sub(child.name)]))

      refute WriteTargets.module_only?(graph_of(parent), ctx.schema)

      assert {:ok, %{instance_id: _}} =
               start(ctx, parent, %{}, auth_context: platform_caller(ctx))
    end
  end

  # ── AUTH-3 ───────────────────────────────────────────────────────────────────────────────

  describe "AUTH-3 a tenant-made parent never runs a module_call child" do
    test "a child version that gains a module_call mid-run is refused, and its key is no input" do
      ctx = tenant!("t3046-late")
      child = activate!(ctx, chain([human("inside")]))
      parent = activate!(ctx, chain([human("approve"), sub(child.name)]))

      assert {:ok, %{instance_id: id}} = start(ctx, parent, %{"n" => "starter"}, [])
      task = Fx.pending_task!(ctx.schema, id)

      child_v2 =
        activate!(ctx, chain([plain_node("post", "n")]), name: child.name, version: "2.0")

      # The completer may not write what the child's call would read.
      assert {:error, {:output_refused, %{rejected_keys: ["n"]}}} =
               complete_task(ctx, task.id, %{"n" => "forged"})

      _result = complete_task(ctx, task.id)

      assert Repo.get!(InstanceProjection, id, prefix: ctx.schema).status == :error
      assert instances_of(ctx, child_v2) == 0
      assert notes(ctx) == []
    end
  end

  # ── AUTH-4 ───────────────────────────────────────────────────────────────────────────────

  describe "AUTH-4 a lost entry permission" do
    test "marks the definition after the rollback; another holder reactivates and it heals" do
      ctx = tenant!("t3046-lost")
      definition = activate!(ctx, chain([human("approve"), call_node("post", "n")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "x"}, module_start: true)
      task = Fx.pending_task!(ctx.schema, id)
      PFx.revoke_roles!(ctx)

      assert {:error, :entity_write_needs_reactivation} = complete_task(ctx, task.id)

      assert notes(ctx) == []
      assert Fx.pending_task!(ctx.schema, id).id == task.id

      assert %{
               needs_reactivation_at: %DateTime{},
               needs_reactivation_reason: "activator_lost_catalogue_permission"
             } = row(ctx, definition)

      assert [_mark] = Fx.audit_rows(ctx.schema, "definition.mark_needs_reactivation")

      assert {:error, :definition_needs_reactivation} =
               start(ctx, definition, %{"n" => "y"}, module_start: true)

      other = TokenMintFixture.role_holder!(ctx.schema, ["TENANT_ADMIN"])

      assert {:ok, _} =
               Definitions.reactivate(definition.id,
                 prefix: ctx.schema,
                 activator: activator(other)
               )

      assert {:ok, %{instance_status: :completed}} = complete_task(ctx, task.id)
      assert notes(ctx) == ["x"]
    end

    test "found by a start, it marks the definition and writes no instance" do
      ctx = tenant!("t3046-lost-start")
      definition = activate!(ctx, chain([plain_node("post", "n"), human("approve")]))
      PFx.revoke_roles!(ctx)

      assert {:error, :entity_write_needs_reactivation} =
               start(ctx, definition, %{"n" => "x"}, module_start: true)

      assert instances_of(ctx, definition) == 0
      assert notes(ctx) == []

      assert row(ctx, definition).needs_reactivation_reason ==
               "activator_lost_catalogue_permission"
    end

    test "a module-owned definition is refused but not marked: no path could clear the mark" do
      ctx = tenant!("t3046-owned")
      definition = activate!(ctx, chain([plain_node("post", "n")]))

      Repo.query!(~s(ALTER TABLE "#{ctx.schema}"."process_definitions" DISABLE TRIGGER USER))

      {1, _} =
        Repo.update_all(
          from(d in ProcessDefinition, where: d.id == ^definition.id),
          [
            set: [
              owner_module: "fixture_ledger_post",
              owner_module_version: "1.0.0",
              owner_manifest_hash: String.duplicate("0", 64),
              owner_body_hash: OwnerStamp.graph_hash(definition.graph)
            ]
          ],
          prefix: ctx.schema
        )

      Repo.query!(~s(ALTER TABLE "#{ctx.schema}"."process_definitions" ENABLE TRIGGER USER))
      PFx.revoke_roles!(ctx)

      assert {:error, :entity_write_needs_reactivation} =
               start(ctx, definition, %{"n" => "x"}, module_start: true)

      assert row(ctx, definition).needs_reactivation_at == nil
      assert notes(ctx) == []
    end

    test "another refusal marks nothing" do
      ctx = tenant!("t3046-other")
      definition = activate!(ctx, chain([plain_node("post", "n")]))

      Repo.query!(
        ~s(UPDATE "#{ctx.schema}"."tenant_modules" SET status = 'uninstalled' WHERE module_id = 'fixture_ledger_post')
      )

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} =
               start(ctx, definition, %{"n" => "x"}, module_start: true)

      assert row(ctx, definition).needs_reactivation_at == nil
    end
  end
end
