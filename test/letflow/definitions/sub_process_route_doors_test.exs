defmodule Letflow.Definitions.SubProcessRouteDoorsTest do
  @moduledoc """
  T-3463: every switch-on door refuses a `:SUB_PROCESS` node that carries a route
  attribute (`endpoint`, `service_id`, `script_key`).

  A `:SUB_PROCESS` node is reached by its `definition_name` and has NO dispatch of its
  own, so such an attribute routes nothing: the rule is DEFENCE IN DEPTH beside the
  notify / platform_call / module_call node-type fences, and the doors are where it
  bites (a version switched on before the rule existed is active all the same).

  The doors proved here:

    * the SAVE path (the graph check beside CHK-18 -- the save-time twin),
    * the ACTIVATION door (`Letflow.Definitions.activate/2`),
    * the REACTIVATE door (`Letflow.Definitions.reactivate/2`),
    * the VERSION ROLLBACK door (`Letflow.Definitions.rollback_definition_version/4`),
    * the PROMOTION door (`Letflow.Definitions.Promotion.promote_active_definition/5`),

  and the two shapes that must NOT change: a clean child passes every door, and a
  `:SERVICE_TASK` that carries one of the same attributes is untouched by this rule.

  The forbidden graphs are written straight into the table: the save-time twin refuses
  them, so a row that has to reach a door is a row written the way a version switched
  on before the rule existed was written.

  `async: false`: the tenant provisioning switches the sandbox to `:auto`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.Promotion
  alias Letflow.Definitions.Reactivation
  alias Letflow.Identity.User
  alias Letflow.OutboundAllowFixture
  alias Letflow.Repo
  alias Letflow.TenantFixture

  # The three route attributes, with a value of the kind each one carries.
  @routes [
    {"endpoint", "https://example.test/x"},
    {"service_id", "svc.example"},
    {"script_key", "a_script"}
  ]

  # ── helpers ───────────────────────────────────────────────────────────────────────────────

  defp unique(prefix), do: "#{prefix}-#{System.unique_integer([:positive])}"

  defp tenant!(slug_prefix) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: slug_prefix)

    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "t3463-#{Ecto.UUID.generate()}",
        display_name: "T-3463 Test User",
        email: "t3463-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: tenant.schema_name)

    Map.merge(tenant, %{schema: tenant.schema_name, user: user})
  end

  # An activator the way `Letflow.Definitions.Activator.from_auth_context/2` builds it. The
  # graph of this file declares no write-like step, so no permission of the activator matters.
  defp activator(user),
    do: %{
      user_id: user.id,
      roles: ["TENANT_ADMIN"],
      entities_records_write?: false,
      permissions: [],
      catalogue_permissions: [],
      credential: "none"
    }

  # The child of the graph: a SUB_PROCESS node with the given attributes.
  defp child(attributes),
    do: %{"id" => "sub", "node_type" => "SUB_PROCESS", "attributes" => attributes}

  # A child that declares no outputs and carries no route: the shape that must pass.
  defp clean_child,
    do:
      child(%{
        "definition_name" => "t3463-child",
        "interface" => %{"inputs" => [], "outputs" => []}
      })

  # A child that carries the given route beside its interface.
  defp routed_child(attribute, value) do
    child(
      Map.merge(
        %{"definition_name" => "t3463-child", "interface" => %{"inputs" => [], "outputs" => []}},
        %{attribute => value}
      )
    )
  end

  # START -> the child -> END.
  defp graph(child_node) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        child_node,
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "sub"},
        %{"id" => "e2", "source" => "sub", "target" => "end"}
      ]
    }
  end

  # START -> a SERVICE_TASK that carries the given route -> END.
  defp service_graph(attribute, value, extra \\ %{}) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "call",
          "node_type" => "SERVICE_TASK",
          "attributes" =>
            Map.merge(
              Map.merge(%{"method" => "POST", "timeout_ms" => 1000}, %{attribute => value}),
              extra
            )
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "call"},
        %{"id" => "e2", "source" => "call", "target" => "end"}
      ]
    }
  end

  # A DRAFT row written straight into the table: the save-time twin refuses the graph, so
  # a version that has to reach the activation door is written the way a version stored
  # before the rule existed was written.
  defp draft_row!(ctx, graph_map, name, version \\ "1") do
    {:ok, row} =
      %ProcessDefinition{}
      |> ProcessDefinition.create_changeset(%{
        name: name,
        version: version,
        graph: graph_map,
        created_by: ctx.user.id
      })
      |> Repo.insert(prefix: ctx.schema)

    Repo.get!(ProcessDefinition, row.id, prefix: ctx.schema)
  end

  # An ACTIVE row written straight into the table: a version switched on before the rule
  # existed is active all the same, and that is what the doors must refuse.
  defp active_row!(ctx, graph_map, name, version \\ "1") do
    row = draft_row!(ctx, graph_map, name, version)

    {1, _} =
      Repo.update_all(
        from(d in ProcessDefinition, where: d.id == ^row.id),
        [set: [status: :active]],
        prefix: ctx.schema
      )

    Repo.get!(ProcessDefinition, row.id, prefix: ctx.schema)
  end

  defp event_appender, do: fn _attrs, _prefix -> {:ok, %{event_id: Ecto.UUID.generate()}} end

  defp route_violation(violations) do
    assert %{node_id: "sub", index: 0, code: :sub_process_route_not_supported} in violations
  end

  # ── the save-time twin ───────────────────────────────────────────────────────────────────

  describe "the save-time twin" do
    setup do
      %{ctx: tenant!("t3463-save")}
    end

    test "SPR-D1 the write path refuses a child that carries a route attribute", %{ctx: ctx} do
      for {attribute, value} <- @routes do
        assert {:error, {:graph_validation_failed, violations}} =
                 Definitions.create(
                   %{
                     name: unique("t3463-save"),
                     version: "1",
                     graph: graph(routed_child(attribute, value)),
                     created_by: ctx.user.id
                   },
                   prefix: ctx.schema
                 ),
               attribute

        assert Enum.map(violations, & &1.code) == [:sub_process_route_not_supported], attribute
      end
    end

    test "SPR-D2 the write path accepts a clean child", %{ctx: ctx} do
      assert {:ok, _definition} =
               Definitions.create(
                 %{
                   name: unique("t3463-clean"),
                   version: "1",
                   graph: graph(clean_child()),
                   created_by: ctx.user.id
                 },
                 prefix: ctx.schema
               )
    end
  end

  # ── the doors ────────────────────────────────────────────────────────────────────────────

  describe "the switch-on doors" do
    setup do
      %{ctx: tenant!("t3463-doors")}
    end

    test "SPR-D3 the activation door refuses every route", %{ctx: ctx} do
      for {attribute, value} <- @routes do
        draft = draft_row!(ctx, graph(routed_child(attribute, value)), unique("t3463-act"))

        assert {:error, {:sub_process_routes_invalid, violations}} =
                 Definitions.activate(draft.id,
                   prefix: ctx.schema,
                   activator: activator(ctx.user)
                 ),
               attribute

        route_violation(violations)

        # The row keeps its status: the door refused it, it did not switch it on.
        assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.schema).status == :draft
      end
    end

    test "SPR-D4 the reactivate door refuses every route", %{ctx: ctx} do
      for {attribute, value} <- @routes do
        definition =
          active_row!(ctx, graph(routed_child(attribute, value)), unique("t3463-reac"))

        assert {:ok, [_]} =
                 Reactivation.mark_definition(definition.id, :activator_absent, ctx.schema)

        assert {:error, {:sub_process_routes_invalid, violations}} =
                 Definitions.reactivate(definition.id,
                   prefix: ctx.schema,
                   activator: activator(ctx.user)
                 ),
               attribute

        route_violation(violations)

        # The row keeps its flag: the door refused it, it did not switch it on.
        assert Repo.get!(ProcessDefinition, definition.id, prefix: ctx.schema).needs_reactivation_at
      end
    end

    test "SPR-D5 the version rollback door refuses every route", %{ctx: ctx} do
      for {attribute, value} <- @routes do
        key = unique("t3463-rb")

        # The forbidden version was switched on before the rule existed: it is active.
        active_row!(ctx, graph(routed_child(attribute, value)), key, "1")

        # A clean second version, switched on the ordinary way (it retires the first one).
        {:ok, clean} =
          Definitions.create(
            %{name: key, version: "2", graph: graph(clean_child()), created_by: ctx.user.id},
            prefix: ctx.schema
          )

        assert {:ok, _} =
                 Definitions.activate(clean.id,
                   prefix: ctx.schema,
                   activator: activator(ctx.user)
                 )

        assert {:error, {:sub_process_routes_invalid, violations}} =
                 Definitions.rollback_definition_version(key, "1", ctx.user.id,
                   prefix: ctx.schema,
                   activator: activator(ctx.user),
                   permission_checker: fn _actor, _tenant -> true end,
                   event_appender: event_appender()
                 ),
               attribute

        route_violation(violations)
      end
    end

    test "SPR-D6 the promotion door refuses every route", %{ctx: ctx} do
      source = tenant!("t3463-promo-src")

      for {attribute, value} <- @routes do
        key = unique("t3463-promo")

        # The forbidden version is ACTIVE in the SOURCE tenant; the promotion copies its
        # graph into the TARGET tenant, where the fence runs again.
        active_row!(source, graph(routed_child(attribute, value)), key)

        assert {:error, {:sub_process_routes_invalid, violations}} =
                 Promotion.promote_active_definition(
                   ctx.user.id,
                   source.tenant_id,
                   ctx.tenant_id,
                   key,
                   permission_checker: fn _actor, _tenant -> true end,
                   tenant_classifier: fn _tenant -> :test end,
                   event_appender: event_appender(),
                   activator: activator(ctx.user)
                 ),
               attribute

        route_violation(violations)

        # Nothing was activated in the target tenant.
        assert Repo.get_by(ProcessDefinition, [name: key], prefix: ctx.schema) == nil
      end
    end

    test "SPR-D7 a clean child passes every door", %{ctx: ctx} do
      # activation
      {:ok, draft} =
        Definitions.create(
          %{
            name: unique("t3463-ok-act"),
            version: "1",
            graph: graph(clean_child()),
            created_by: ctx.user.id
          },
          prefix: ctx.schema
        )

      assert {:ok, _} =
               Definitions.activate(draft.id, prefix: ctx.schema, activator: activator(ctx.user))

      # reactivate
      active = Repo.get!(ProcessDefinition, draft.id, prefix: ctx.schema)

      assert {:ok, [_]} =
               Reactivation.mark_definition(active.id, :activator_absent, ctx.schema)

      assert {:ok, _} =
               Definitions.reactivate(active.id,
                 prefix: ctx.schema,
                 activator: activator(ctx.user)
               )

      # version rollback
      key = unique("t3463-ok-rb")

      {:ok, first} =
        Definitions.create(
          %{name: key, version: "1", graph: graph(clean_child()), created_by: ctx.user.id},
          prefix: ctx.schema
        )

      assert {:ok, _} =
               Definitions.activate(first.id, prefix: ctx.schema, activator: activator(ctx.user))

      {:ok, second} =
        Definitions.create(
          %{name: key, version: "2", graph: graph(clean_child()), created_by: ctx.user.id},
          prefix: ctx.schema
        )

      assert {:ok, _} =
               Definitions.activate(second.id, prefix: ctx.schema, activator: activator(ctx.user))

      assert {:ok, _} =
               Definitions.rollback_definition_version(key, "1", ctx.user.id,
                 prefix: ctx.schema,
                 activator: activator(ctx.user),
                 permission_checker: fn _actor, _tenant -> true end,
                 event_appender: event_appender()
               )

      # promotion
      source = tenant!("t3463-ok-promo-src")

      {:ok, promoted} =
        Definitions.create(
          %{
            name: unique("t3463-ok-promo"),
            version: "1",
            graph: graph(clean_child()),
            created_by: source.user.id
          },
          prefix: source.schema
        )

      assert {:ok, _} =
               Definitions.activate(promoted.id,
                 prefix: source.schema,
                 activator: activator(source.user)
               )

      assert {:ok, %{status: :active}} =
               Promotion.promote_active_definition(
                 ctx.user.id,
                 source.tenant_id,
                 ctx.tenant_id,
                 promoted.name,
                 permission_checker: fn _actor, _tenant -> true end,
                 tenant_classifier: fn _tenant -> :test end,
                 event_appender: event_appender(),
                 activator: activator(ctx.user)
               )
    end

    test "SPR-D8 a SERVICE_TASK that carries a route attribute is untouched", %{ctx: ctx} do
      # An inline HTTP step and a catalogue service step: the version is switched on, so
      # the fence of this task does not fire on a node of the SERVICE_TASK type.
      for {attribute, value} <- [
            {"endpoint", "https://example.test/x"},
            {"service_id", "svc.example"}
          ] do
        service_graph = service_graph(attribute, value)

        assert {:ok, definition} =
                 Definitions.create(
                   %{
                     name: unique("t3463-service"),
                     version: "1",
                     graph: service_graph,
                     created_by: ctx.user.id
                   },
                   prefix: ctx.schema
                 ),
               attribute

        # The tenant's own allow-list opens what the graph reaches (the outbound fence
        # is a different rule and this file is not about it).
        OutboundAllowFixture.allow_graph!(ctx.schema, service_graph)

        assert {:ok, _} =
                 Definitions.activate(definition.id,
                   prefix: ctx.schema,
                   activator: activator(ctx.user)
                 ),
               attribute
      end

      # A script-bound step: the DRAFT is accepted (this rule does not refuse it), and the
      # activation refuses it with the SCRIPT fence of the product -- a bound script must
      # be a published version -- not with the fence of this task.
      script_graph = service_graph("script_key", "a_script", %{"script_version" => 1})

      assert {:ok, definition} =
               Definitions.create(
                 %{
                   name: unique("t3463-service"),
                   version: "1",
                   graph: script_graph,
                   created_by: ctx.user.id
                 },
                 prefix: ctx.schema
               )

      assert {:error, {:script_binding_invalid, _node_id, _reason}} =
               Definitions.activate(definition.id,
                 prefix: ctx.schema,
                 activator: activator(ctx.user)
               )
    end
  end
end
