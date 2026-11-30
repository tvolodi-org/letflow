defmodule Letflow.Definitions.ModuleCallForeignSourceDoorsTest do
  @moduledoc """
  T-3460 (the missing tests of the G2-A fence of T-3449): decision 0094's amendment of
  2026-11-30 narrows the MODULE fence -- a SUB_PROCESS whose interface declares NO outputs is
  not a foreign source beside a write-like `module_call`, because such a child merges nothing
  back and cannot overwrite a value the call reads.

  The narrowing was proved at ACTIVATION only (`test/letflow/definitions/module_calls_test.exs`,
  G2A-1..9). This file proves it holds through EVERY other switch-on door of the same rule:

    * the REACTIVATE door (`Letflow.Definitions.reactivate/2`),
    * the VERSION ROLLBACK door (`Letflow.Definitions.rollback_definition_version/4`),
    * the PROMOTION door (`Letflow.Definitions.Promotion.promote_active_definition/5`),

  for the two forbidden shapes (a child whose interface is MISSING -- it merges EVERYTHING back
  -- and a child whose interface DECLARES AN OUTPUT) and for the allowed one (a child whose
  interface declares no outputs), which must pass all three doors.

  The forbidden graphs are written straight into the table as ACTIVE rows: a version switched on
  before the rule existed is active all the same, and that is what the doors must refuse.

  `async: false`: the tenant provisioning switches the sandbox to `:auto`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.Promotion
  alias Letflow.Definitions.Reactivation
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Identity.User
  alias Letflow.Modules.Installs
  alias Letflow.Repo
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @function "fixture_ledger_post.post_alpha"

  # ── helpers ───────────────────────────────────────────────────────────────────────────────

  defp unique(prefix), do: "#{prefix}-#{System.unique_integer([:positive])}"

  defp tenant!(slug_prefix) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: slug_prefix)

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^tenant.tenant_id))

      Repo.delete_all(
        from(b in SolutionPackArtefactBase, where: b.tenant_id == ^tenant.tenant_id)
      )

      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^tenant.tenant_id))
    end)

    {:ok, _tenant_module} =
      Installs.install("fixture_ledger_post", Ecto.UUID.generate(),
        prefix: tenant.schema_name,
        rationale: "T-3460 module_call fence doors"
      )

    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "t3460-#{Ecto.UUID.generate()}",
        display_name: "T-3460 Test User",
        email: "t3460-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: tenant.schema_name)

    Map.merge(tenant, %{schema: tenant.schema_name, user: user})
  end

  # An activator the way `Letflow.Definitions.Activator.from_auth_context/2` builds it, holding
  # the entry's permission (no role of the fixture module grants `:FxlpPost`).
  defp activator(user),
    do: %{
      user_id: user.id,
      roles: ["TENANT_ADMIN"],
      entities_records_write?: false,
      permissions: [],
      catalogue_permissions: ["FxlpPost"],
      credential: "none"
    }

  defp call, do: %{"function" => @function, "args" => %{"note" => %{"var" => "note"}}}

  # The child of the graph: a SUB_PROCESS with the given attributes.
  defp child(attributes),
    do: %{"id" => "sub", "node_type" => "SUB_PROCESS", "attributes" => attributes}

  # A child whose interface declares NO outputs: the shape G2-A allows.
  defp allowed_child,
    do:
      child(%{
        "definition_name" => "t3460-child",
        "interface" => %{"inputs" => [], "outputs" => []}
      })

  # A child whose interface is MISSING: it merges EVERYTHING back.
  defp bare_child, do: child(%{"definition_name" => "t3460-child"})

  # A child whose interface DECLARES AN OUTPUT: it merges a value back.
  defp merging_child,
    do:
      child(%{
        "definition_name" => "t3460-child",
        "interface" => %{
          "inputs" => [],
          "outputs" => [
            %{"name" => "x", "json_schema" => %{"type" => "string"}, "required" => false}
          ]
        }
      })

  # START -> approval -> the write-like call -> the child -> END.
  defp graph(child_node) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "approval",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "R", "required_permission" => "FxlpPost"}
        },
        %{
          "id" => "call",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"module_call" => call()}
        },
        child_node,
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "approval"},
        %{"id" => "e2", "source" => "approval", "target" => "call"},
        %{"id" => "e3", "source" => "call", "target" => "sub"},
        %{"id" => "e4", "source" => "sub", "target" => "end"}
      ]
    }
  end

  defp draft!(ctx, graph_map, name, version \\ "1") do
    {:ok, definition} =
      Definitions.create(
        %{
          name: name,
          version: version,
          graph: graph_map,
          created_by: ctx.user.id
        },
        prefix: ctx.schema
      )

    definition
  end

  # An ACTIVE definition row written straight into the table: a version switched on before the
  # rule existed is active all the same, and the doors must refuse it.
  defp active_row!(ctx, graph_map, name, version \\ "1") do
    {:ok, row} =
      %ProcessDefinition{}
      |> ProcessDefinition.create_changeset(%{
        name: name,
        version: version,
        graph: graph_map,
        created_by: ctx.user.id
      })
      |> Repo.insert(prefix: ctx.schema)

    {1, _} =
      Repo.update_all(
        from(d in ProcessDefinition, where: d.id == ^row.id),
        [set: [status: :active]],
        prefix: ctx.schema
      )

    Repo.get!(ProcessDefinition, row.id, prefix: ctx.schema)
  end

  defp event_appender, do: fn _attrs, _prefix -> {:ok, %{event_id: Ecto.UUID.generate()}} end

  # ── the doors ─────────────────────────────────────────────────────────────────────────────

  describe "the narrowing through every switch-on door" do
    setup do
      %{ctx: tenant!("t3460-doors")}
    end

    test "G2A-D1 the activation door refuses a child whose interface is missing", %{ctx: ctx} do
      draft = draft!(ctx, graph(bare_child()), unique("t3460-act-bare"))

      assert {:error, {:platform_calls_invalid, violations}} =
               Definitions.activate(draft.id, prefix: ctx.schema, activator: activator(ctx.user))

      assert %{node_id: "call", index: 0, code: :module_call_foreign_source_refused} in violations
      assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.schema).status == :draft
    end

    test "G2A-D2 the activation door refuses a child that declares an output", %{ctx: ctx} do
      draft = draft!(ctx, graph(merging_child()), unique("t3460-act-merge"))

      assert {:error, {:platform_calls_invalid, violations}} =
               Definitions.activate(draft.id, prefix: ctx.schema, activator: activator(ctx.user))

      assert %{node_id: "call", index: 0, code: :module_call_foreign_source_refused} in violations
      assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.schema).status == :draft
    end

    test "G2A-D3 the reactivate door refuses both forbidden shapes", %{ctx: ctx} do
      for {label, child_node} <- [{"bare", bare_child()}, {"merging", merging_child()}] do
        definition = active_row!(ctx, graph(child_node), unique("t3460-reac-#{label}"))

        assert {:ok, [_]} =
                 Reactivation.mark_definition(definition.id, :activator_absent, ctx.schema)

        assert {:error, {:platform_calls_invalid, violations}} =
                 Definitions.reactivate(definition.id,
                   prefix: ctx.schema,
                   activator: activator(ctx.user)
                 ),
               label

        assert %{node_id: "call", index: 0, code: :module_call_foreign_source_refused} in violations,
               label

        # The row keeps its flag: the door refused it, it did not switch it on.
        assert Repo.get!(ProcessDefinition, definition.id, prefix: ctx.schema).needs_reactivation_at
      end
    end

    test "G2A-D4 the version rollback door refuses both forbidden shapes", %{ctx: ctx} do
      for {label, child_node} <- [{"bare", bare_child()}, {"merging", merging_child()}] do
        key = unique("t3460-rb-#{label}")

        # The forbidden version was switched on before the rule existed: it is active.
        forbidden = active_row!(ctx, graph(child_node), key, "1")

        # A clean second version, switched on the ordinary way (it retires the first one).
        clean = draft!(ctx, graph(allowed_child()), key, "2")

        assert {:ok, _} =
                 Definitions.activate(clean.id,
                   prefix: ctx.schema,
                   activator: activator(ctx.user)
                 )

        assert {:error, {:platform_calls_invalid, violations}} =
                 Definitions.rollback_definition_version(key, "1", ctx.user.id,
                   prefix: ctx.schema,
                   activator: activator(ctx.user),
                   permission_checker: fn _actor, _tenant -> true end,
                   event_appender: event_appender()
                 ),
               label

        assert %{node_id: "call", index: 0, code: :module_call_foreign_source_refused} in violations,
               label

        # The pointer did not move: the refused version is not the active one.
        assert Repo.get!(ProcessDefinition, forbidden.id, prefix: ctx.schema).status != :active
        assert Repo.get!(ProcessDefinition, clean.id, prefix: ctx.schema).status == :active
      end
    end

    test "G2A-D5 the promotion door refuses both forbidden shapes", %{ctx: ctx} do
      source = tenant!("t3460-promo-src")

      for {label, child_node} <- [{"bare", bare_child()}, {"merging", merging_child()}] do
        key = unique("t3460-promo-#{label}")

        # The forbidden version is ACTIVE in the SOURCE tenant; the promotion copies its graph
        # into the TARGET tenant, where the fence runs again.
        active_row!(source, graph(child_node), key)

        assert {:error, {:platform_calls_invalid, violations}} =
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
               label

        assert %{node_id: "call", index: 0, code: :module_call_foreign_source_refused} in violations,
               label

        # Nothing was activated in the target tenant.
        assert Repo.get_by(ProcessDefinition, [name: key], prefix: ctx.schema) == nil
      end
    end

    test "G2A-D6 a child that declares no outputs passes every door", %{ctx: ctx} do
      # reactivate
      definition =
        draft!(ctx, graph(allowed_child()), unique("t3460-ok-reac"))
        |> then(fn draft ->
          {:ok, _} =
            Definitions.activate(draft.id, prefix: ctx.schema, activator: activator(ctx.user))

          Repo.get!(ProcessDefinition, draft.id, prefix: ctx.schema)
        end)

      assert {:ok, [_]} =
               Reactivation.mark_definition(definition.id, :activator_absent, ctx.schema)

      assert {:ok, _reactivated} =
               Definitions.reactivate(definition.id,
                 prefix: ctx.schema,
                 activator: activator(ctx.user)
               )

      assert Repo.get!(ProcessDefinition, definition.id, prefix: ctx.schema).needs_reactivation_at ==
               nil

      # version rollback
      key = unique("t3460-ok-rb")
      first = draft!(ctx, graph(allowed_child()), key, "1")

      assert {:ok, _} =
               Definitions.activate(first.id, prefix: ctx.schema, activator: activator(ctx.user))

      second = draft!(ctx, graph(allowed_child()), key, "2")

      assert {:ok, _} =
               Definitions.activate(second.id, prefix: ctx.schema, activator: activator(ctx.user))

      assert {:ok, _rolled_back} =
               Definitions.rollback_definition_version(key, "1", ctx.user.id,
                 prefix: ctx.schema,
                 activator: activator(ctx.user),
                 permission_checker: fn _actor, _tenant -> true end,
                 event_appender: event_appender()
               )

      assert Repo.get!(ProcessDefinition, first.id, prefix: ctx.schema).status == :active

      # promotion
      source = tenant!("t3460-ok-promo-src")
      promoted = draft!(source, graph(allowed_child()), unique("t3460-ok-promo"))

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
  end
end
