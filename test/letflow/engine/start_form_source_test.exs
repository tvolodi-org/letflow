defmodule Letflow.Engine.StartFormSourceTest do
  @moduledoc """
  T-3301 (START-5a), the amendment of 2026-11-29 to decision 0094 (b): the ONE `start_form: true`
  HUMAN_TASK of a definition counts as a start-class source of a platform call, and completing it
  needs every platform permission the definition's calls need, held at that moment. Every other
  human task stays refused.

  `async: false`: the platform tenant pin is application configuration, which is VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query
  import Plug.Conn
  import Plug.Test

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Engine
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx

  @router_opts Letflow.Routers.Tasks.init([])

  setup do
    tenant = Fx.tenant!("t3301-source")
    PlatformFx.pin!(tenant.tenant_id)

    admin = Fx.user!(tenant.schema_name, "admin")
    Fx.platform_admin!(tenant.schema_name, admin)

    %{tenant: tenant, prefix: tenant.schema_name, admin: admin}
  end

  defp node(id, type, attributes \\ %{}),
    do: %{"id" => id, "node_type" => type, "attributes" => attributes}

  defp edge(source, target, extra \\ %{}),
    do:
      Map.merge(
        %{"id" => "#{source}-#{target}", "source" => source, "target" => target},
        extra
      )

  defp form(extra \\ %{}) do
    node(
      "form",
      "HUMAN_TASK",
      Map.merge(
        %{
          "role" => "PLATFORM_ADMIN",
          "assignee_type" => "STARTER",
          "start_form" => true,
          "completer_inputs" => ["slug"]
        },
        extra
      )
    )
  end

  defp call,
    do:
      node("call", "SERVICE_TASK", %{
        "platform_call" =>
          Fx.call("tenant.create", %{
            "slug" => %{"var" => "slug"},
            "name" => %{"const" => "Acme"}
          })
      })

  # START -> gate -[slug given]-> call; gate (default) -> form -> `after_form` -> call -> END.
  defp graph(form_node \\ form(), after_form \\ []) do
    path = ["form"] ++ Enum.map(after_form, & &1["id"]) ++ ["call"]

    %{
      "nodes" =>
        [node("start", "START"), node("gate", "EXCLUSIVE_GATEWAY"), form_node] ++
          after_form ++ [call(), node("end", "END")],
      "edges" =>
        [
          edge("start", "gate"),
          edge("gate", "call", %{"condition" => "variables.slug != null"}),
          edge("gate", "form", %{"is_default" => true})
        ] ++
          Enum.map(Enum.chunk_every(path, 2, 1, :discard), fn [a, b] -> edge(a, b) end) ++
          [edge("call", "end")]
    }
  end

  defp activator(user),
    do: Activator.from_auth_context(%{user_id: user.id, roles: ["PLATFORM_ADMIN"]}, true)

  defp activate(ctx, graph) do
    draft = Fx.definition!(ctx.prefix, graph, "sfs-#{System.unique_integer([:positive])}")

    {draft, Definitions.activate(draft.id, prefix: ctx.prefix, activator: activator(ctx.admin))}
  end

  defp started!(ctx, graph) do
    {draft, result} = activate(ctx, graph)
    assert {:ok, %{already_active: false}} = result

    {:ok, started} =
      Engine.create(
        %{
          definition_id: draft.id,
          initial_variables: %{},
          actor_id: ctx.admin.id,
          idempotency_key: Ecto.UUID.generate()
        },
        prefix: ctx.prefix,
        auth_context: %{
          user_id: ctx.admin.id,
          tenant_id: ctx.tenant.tenant_id,
          roles: ["PLATFORM_ADMIN"]
        }
      )

    task =
      Task
      |> where([t], t.instance_id == ^started.instance_id)
      |> Repo.one!(prefix: ctx.prefix)

    task
  end

  defp complete(ctx, task, user_id, body) do
    Engine.complete_task(
      task.id,
      %{output_variables: body, actor_id: user_id, idempotency_key: Ecto.UUID.generate()},
      prefix: ctx.prefix
    )
  end

  defp assert_untouched(ctx, task) do
    assert %{status: :pending} = Repo.get!(Task, task.id, prefix: ctx.prefix)

    projection = Repo.get!(InstanceProjection, task.instance_id, prefix: ctx.prefix)
    refute Map.has_key?(projection.variables, "slug")
  end

  defp post(ctx, user_id, roles, task_id, body) do
    conn(:post, "/#{task_id}/complete")
    |> Map.put(:body_params, body)
    |> Map.put(:params, body)
    |> assign(:trace_id, "t3301")
    |> assign(:tenant_schema, ctx.prefix)
    |> assign(:auth_context, %{
      user_id: user_id,
      tenant_id: ctx.tenant.tenant_id,
      roles: roles
    })
    |> then(&Letflow.Routers.Tasks.call(&1, @router_opts))
  end

  describe "activation: which human task is a start source" do
    test "the one start-form task behind the gateway is accepted", ctx do
      assert {_draft, {:ok, %{already_active: false}}} = activate(ctx, graph())
    end

    test "the start-form task right after START (no gateway) is accepted", ctx do
      direct = %{
        "nodes" => [node("start", "START"), form(), call(), node("end", "END")],
        "edges" => [edge("start", "form"), edge("form", "call"), edge("call", "end")]
      }

      assert {_draft, {:ok, %{already_active: false}}} = activate(ctx, direct)
    end

    test "a value typed in any OTHER human task is still refused", ctx do
      other = node("other", "HUMAN_TASK", %{"role" => "REVIEWER", "completer_inputs" => ["slug"]})

      # beside the start form (the same key), and instead of it (the form declares another key)
      for graph <- [
            graph(form(), [other]),
            graph(form(%{"completer_inputs" => ["note"]}), [other])
          ] do
        assert {_draft, {:error, {:platform_calls_invalid, [violation]}}} = activate(ctx, graph)
        assert violation.code == :platform_call_input_source_refused
      end
    end

    test "an unmarked first task is still refused", ctx do
      for marker <- [false, nil] do
        assert {_draft, {:error, {:platform_calls_invalid, [violation]}}} =
                 activate(ctx, graph(form(%{"start_form" => marker})))

        assert violation.code == :platform_call_input_source_refused
      end
    end

    test "a start form the process can come back to is not a start source", ctx do
      # form -> again -[retry]-> form
      into_form =
        graph(form(), [node("again", "EXCLUSIVE_GATEWAY")])
        |> Map.update!("edges", fn edges ->
          Enum.map(edges, fn
            %{"id" => "again-call"} = e -> Map.put(e, "is_default", true)
            e -> e
          end) ++ [edge("again", "form", %{"condition" => "variables.slug == \"again\""})]
        end)

      # form -> again -[retry]-> gate (the gate then is not entered from START only)
      into_gate =
        Map.update!(into_form, "edges", fn edges ->
          Enum.map(edges, fn
            %{"id" => "again-form"} = e -> %{e | "target" => "gate"}
            e -> e
          end)
        end)

      for graph <- [into_form, into_gate] do
        assert {_draft, {:error, {:platform_calls_invalid, [violation]}}} = activate(ctx, graph)
        assert violation.code == :platform_call_input_source_refused
      end
    end

    test "another human task may still not declare a key a step writes", ctx do
      other =
        node("other", "HUMAN_TASK", %{"role" => "REVIEWER", "completer_inputs" => ["tenant_id"]})

      assert {_draft, {:error, {:step_mappings_invalid, violations}}} =
               activate(ctx, graph(form(), [other]))

      assert Enum.any?(violations, &(&1.code == :step_mapping_write_refused))
    end
  end

  describe "completion: the completer needs the calls' platform permissions" do
    test "a platform admin completes the start form and the value is merged", ctx do
      task = started!(ctx, graph())

      assert {:ok, result} = complete(ctx, task, ctx.admin.id, %{"slug" => "acme"})
      assert result.variables["slug"] == "acme"
      assert result.current_nodes == ["call"]
    end

    test "a starter who has lost TenantsManage gets the missing-task answer", ctx do
      task = started!(ctx, graph())
      Fx.revoke_platform_roles!(ctx.prefix, ctx.admin)

      assert {:error, :task_not_found} =
               complete(ctx, task, ctx.admin.id, %{"slug" => "acme"})

      assert_untouched(ctx, task)
    end

    test "a role holder who never had TenantsManage is refused", ctx do
      task = started!(ctx, graph(form(%{"role" => "REVIEWER"})))
      reviewer = Fx.user!(ctx.prefix, "reviewer")

      assert {:error, :task_not_found} =
               complete(ctx, task, reviewer.id, %{"slug" => "acme"})

      assert_untouched(ctx, task)
    end

    test "a completion that names nobody is refused (fail closed)", ctx do
      task = started!(ctx, graph())

      assert {:error, :task_not_found} = complete(ctx, task, nil, %{"slug" => "acme"})
      assert_untouched(ctx, task)
    end

    test "a later human task still may not send the key", ctx do
      later = node("later", "HUMAN_TASK", %{"role" => "REVIEWER"})
      task = started!(ctx, graph(form(), [later]))
      assert {:ok, _result} = complete(ctx, task, ctx.admin.id, %{"slug" => "acme"})

      next =
        Task
        |> where([t], t.instance_id == ^task.instance_id and t.node_id == "later")
        |> Repo.one!(prefix: ctx.prefix)

      assert {:error, {:output_refused, %{rejected_keys: ["slug"]}}} =
               complete(ctx, next, ctx.admin.id, %{"slug" => "evil"})
    end

    test "route: the REQUEST's roles must hold the permission, with the missing-task answer",
         ctx do
      # The user is a platform admin in the database, but this credential carries a narrower role.
      task = started!(ctx, graph())
      body = %{"slug" => "acme"}

      refused = post(ctx, ctx.admin.id, ["TENANT_ADMIN"], task.id, body)
      missing = post(ctx, ctx.admin.id, ["TENANT_ADMIN"], Ecto.UUID.generate(), body)

      assert refused.status == 404
      assert missing.status == 404
      assert Jason.decode!(refused.resp_body) == Jason.decode!(missing.resp_body)
      assert_untouched(ctx, task)

      assert post(ctx, ctx.admin.id, ["PLATFORM_ADMIN"], task.id, body).status == 200
    end
  end
end
