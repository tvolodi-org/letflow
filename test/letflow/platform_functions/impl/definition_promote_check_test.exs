defmodule Letflow.PlatformFunctions.Impl.DefinitionPromoteCheckTest do
  @moduledoc """
  The body of `definition.promote_check` (T-3021, BP-PLATFORM-14 PROMOTE-1; the
  design record `docs/design-bp-platform-14.md` sections 3 and 6).

  What the tests prove:

    * the read answers the promotion plan -- the source's version, the plan's digest
      and its size, the target's current active version -- and writes NOTHING;
    * every guard of the design's section 3 refuses, each with its own negative
      test, and each refusal is one of the codes of section 6;
    * no malformed input raises (INV-8).

  `async: false`: the platform-tenant pin is VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Audit.Entry, as: AuditEntry
  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Identity.Tenant
  alias Letflow.PlatformFunctions.Impl.DefinitionPromoteCheck, as: Body
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.PromotionScopeFixture, as: Scope
  alias Letflow.TenantProvisioner.Lifecycle

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)

    admin = Fx.user!(tenants.p.schema_name, "check-admin")
    Fx.platform_admin!(tenants.p.schema_name, admin)

    instance_id = start_instance!(tenants.p.schema_name, admin.id)
    key = Scope.unique_key("t3021")
    source_def = Scope.insert_active_definition!(tenants.a, key, "1.0.0")

    {:ok,
     Map.merge(tenants, %{
       admin: admin,
       instance_id: instance_id,
       key: key,
       source_def: source_def
     })}
  end

  # A real instance in the platform tenant, started by `starter`: the body reads the
  # starter from the engine's own INSTANCE_STARTED event.
  defp start_instance!(schema, starter) do
    n = System.unique_integer([:positive])

    {:ok, definition} =
      Definitions.create(
        %{
          name: "t3021-check-def-#{n}",
          version: "1.0.0",
          graph: %{
            "nodes" => [
              %{"id" => "start", "node_type" => "START"},
              %{"id" => "end", "node_type" => "END"}
            ],
            "edges" => [%{"id" => "e1", "source" => "start", "target" => "end"}]
          },
          created_by: Ecto.UUID.generate()
        },
        prefix: schema
      )

    {:ok, %{definition: active}} = Definitions.activate(definition.id, prefix: schema)

    {:ok, result} =
      Engine.create(
        %{
          definition_id: active.id,
          initial_variables: %{},
          actor_id: starter,
          idempotency_key: "t3021-check-start-#{n}"
        },
        prefix: schema
      )

    result.instance_id
  end

  defp call(ctx, source, target, overrides \\ %{}, instance_id \\ nil) do
    inputs =
      Map.merge(
        %{
          "source_tenant_id" => source.tenant_id,
          "target_tenant_id" => target.tenant_id,
          "process_key" => ctx.key
        },
        overrides
      )

    Body.run(%{
      inputs: inputs,
      dispatch: %{instance_id: instance_id || ctx.instance_id, tenant_id: ctx.p.tenant_id}
    })
  end

  describe "the read" do
    test "G1 it answers the plan and writes nothing", ctx do
      assert {:ok, outputs} = call(ctx, ctx.a, ctx.b)

      assert outputs["source_version"] == "1.0.0"
      assert is_binary(outputs["plan_digest"]) and outputs["plan_digest"] != ""
      assert outputs["plan_entry_count"] > 0
      assert outputs["target_active_version"] == ""

      # A READ writes nothing: no definition row, no audit row.
      assert Repo.all(from(d in ProcessDefinition, where: d.name == ^ctx.key),
               prefix: ctx.b.schema_name
             ) == []

      assert Repo.all(AuditEntry, prefix: ctx.b.schema_name) == []
    end

    test "G2 the target's current active version is part of the answer", ctx do
      # A target that already carries a DIFFERENT version of the key: the plan is
      # not empty, and the target's current active version is part of the answer.
      insert_active_definition!(ctx.b, ctx.key, "0.9.0", other_graph())

      assert {:ok, outputs} = call(ctx, ctx.a, ctx.b)
      assert outputs["target_active_version"] == "0.9.0"
    end
  end

  describe "the guard of the design's section 3, one negative test each" do
    test "G3 (b) a malformed tenant id is refused", ctx do
      assert {:error, :platform_call_promotion_tenant_refused} =
               call(ctx, ctx.a, ctx.b, %{"source_tenant_id" => "not-a-uuid"})

      assert {:error, :platform_call_promotion_tenant_refused} =
               call(ctx, ctx.a, ctx.b, %{"target_tenant_id" => "not-a-uuid"})

      assert {:error, :platform_call_promotion_tenant_refused} =
               call(ctx, ctx.a, ctx.b, %{"source_tenant_id" => nil})
    end

    test "G4 (c) the source may not be the target", ctx do
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, ctx.a)
    end

    test "G5 (d) an unknown tenant, an inactive one and a purged one answer the same code", ctx do
      unknown = %{tenant_id: Ecto.UUID.generate(), schema_name: "tenant_unknown"}

      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, unknown)
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, unknown, ctx.b)

      deactivate!(ctx.b)
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, ctx.b)

      purge!(ctx.b)
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, ctx.b)
    end

    test "G6 (e) a production source is refused, and so is the platform tenant as the target",
         ctx do
      set_type!(ctx.a, "production")
      assert {:error, :platform_call_promotion_source_invalid} = call(ctx, ctx.a, ctx.b)

      set_type!(ctx.a, "test")
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, ctx.p)
    end

    test "G7 (f) a starter without the authority is refused", ctx do
      # An instance with no recorded starter.
      assert {:error, :platform_call_promotion_forbidden} =
               call(ctx, ctx.a, ctx.b, %{}, Ecto.UUID.generate())

      # A starter who holds the permission but no platform scope.
      admin = Fx.user!(ctx.p.schema_name, "check-tenant-admin")
      tenant_admin!(ctx.p.schema_name, admin)
      instance_id = start_instance!(ctx.p.schema_name, admin.id)

      assert {:error, :platform_call_promotion_forbidden} =
               call(ctx, ctx.a, ctx.b, %{}, instance_id)
    end

    test "G8 (a) without a platform tenant there is no authority to run under", ctx do
      Fixture.unpin!()

      assert {:error, :platform_call_promotion_forbidden} = call(ctx, ctx.a, ctx.b)
    end
  end

  describe "the failure vocabulary of the design's section 6" do
    test "G9 a malformed argument is refused", ctx do
      for overrides <- [
            %{"process_key" => ""},
            %{"process_key" => 7},
            %{"process_key" => String.duplicate("k", 300)}
          ] do
        assert {:error, :platform_call_arg_invalid} = call(ctx, ctx.a, ctx.b, overrides)
      end
    end

    test "G10 a source without an active definition is refused", ctx do
      Repo.delete_all(from(d in ProcessDefinition, where: d.name == ^ctx.key),
        prefix: ctx.a.schema_name
      )

      assert {:error, :platform_call_source_definition_missing} = call(ctx, ctx.a, ctx.b)
    end

    test "G11 a target that already carries the definition is a conflict", ctx do
      Scope.insert_active_definition!(ctx.b, ctx.key, "1.0.0")

      assert {:error, :platform_call_promotion_conflict} = call(ctx, ctx.a, ctx.b)
    end
  end

  describe "INV-8" do
    test "G12 a malformed context never raises", ctx do
      assert {:error, :platform_call_arg_invalid} = Body.run(nil)
      assert {:error, :platform_call_arg_invalid} = Body.run(%{inputs: %{}})
      assert {:error, :platform_call_arg_invalid} = Body.run(%{inputs: 5, dispatch: %{}})
      assert {:error, :platform_call_arg_invalid} = Body.run(%{inputs: %{}, dispatch: %{}})

      assert {:error, :platform_call_arg_invalid} =
               call(ctx, ctx.a, ctx.b, %{
                 "source_tenant_id" => nil,
                 "target_tenant_id" => 42,
                 "process_key" => nil
               })
    end
  end

  # An ACTIVE definition with a graph of its own: the plan against the source is
  # then not empty.
  defp insert_active_definition!(tenant, name, version, graph) do
    definition =
      %ProcessDefinition{}
      |> ProcessDefinition.create_changeset(%{
        name: name,
        version: version,
        graph: graph,
        created_by: Ecto.UUID.generate()
      })
      |> Repo.insert!(prefix: tenant.schema_name)

    Repo.query!(
      ~s(UPDATE "#{tenant.schema_name}"."process_definitions" SET status = 'active' ) <>
        "WHERE id = $1 AND status = 'draft'",
      [Ecto.UUID.dump!(definition.id)]
    )

    definition
  end

  # A graph that differs from the source's, so the diff between the two sides is
  # not empty.
  defp other_graph do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "mid", "node_type" => "END"},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "mid"},
        %{"id" => "e2", "source" => "mid", "target" => "end"}
      ]
    }
  end

  # The tenant's own row: the type the promotion code classifies on.
  defp set_type!(tenant, type) do
    Repo.update_all(from(t in Tenant, where: t.id == ^tenant.tenant_id), set: [tenant_type: type])
  end

  defp deactivate!(tenant) do
    Repo.update_all(from(t in Tenant, where: t.id == ^tenant.tenant_id), set: [status: :inactive])
  end

  defp purge!(tenant) do
    %Lifecycle{}
    |> Ecto.Changeset.change(%{
      tenant_id: tenant.tenant_id,
      lifecycle: "deleted",
      tier: "demo",
      language: "en",
      purged_at: DateTime.utc_now() |> DateTime.truncate(:microsecond)
    })
    |> Repo.insert!()

    # The lifecycle row references the tenant with a non-cascading FK: it must be
    # gone before the fixture's teardown drops the tenant row. The callback is
    # registered AFTER the fixture's own, so it runs FIRST.
    on_exit(fn ->
      Repo.delete_all(from(l in Lifecycle, where: l.tenant_id == ^tenant.tenant_id))
    end)
  end

  # A user of the platform tenant holding the platform tenant's own TENANT_ADMIN
  # role: the permission without the platform scope.
  defp tenant_admin!(schema, user) do
    group =
      %Letflow.Identity.Group{}
      |> Ecto.Changeset.change(%{
        name: "t3021-check-tenant-admin-#{Ecto.UUID.generate()}",
        display_name: "T3021 Check Tenant Admin"
      })
      |> Repo.insert!(prefix: schema)

    %Letflow.Identity.TenantRole{}
    |> Ecto.Changeset.change(%{name: "TENANT_ADMIN", kind: :platform_role, group_id: group.id})
    |> Repo.insert!(prefix: schema)

    %Letflow.Identity.GroupMember{}
    |> Ecto.Changeset.change(%{group_id: group.id, user_id: user.id})
    |> Repo.insert!(prefix: schema)

    :ok
  end
end
