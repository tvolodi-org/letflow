defmodule Letflow.PlatformFunctions.Impl.DefinitionPromoteTest do
  @moduledoc """
  The body of `definition.promote` (T-3021, BP-PLATFORM-14 PROMOTE-1; the design
  record `docs/design-bp-platform-14.md` sections 3 and 6).

  What the tests prove:

    * the entry is declared, platform-only, keyed by the target, the key and the
      version, and has a body;
    * the write copies the source's active definition into the target tenant and
      writes nothing else;
    * a REPEAT of the same call returns the FIRST result and writes nothing again;
    * every guard of the design's section 3 refuses, each with its own negative
      test, and each refusal is one of the codes of section 6;
    * no malformed input raises (INV-8);
    * the SF-03 rule: a completer of a human task may not set the target
      (`Letflow.Engine.complete_task/3` refuses the key).

  `async: false`: the platform-tenant pin is VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Audit.Entry, as: AuditEntry
  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.Engine.Task
  alias Letflow.EventStore.Registry.EventType
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.PlatformFunctions.Dispatcher
  alias Letflow.PlatformFunctions.Impl.DefinitionPromote, as: Body
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.PromotionScopeFixture, as: Scope
  alias Letflow.TenantProvisioner.Lifecycle

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)

    admin = Fx.user!(tenants.p.schema_name, "promote-admin")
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
          name: "t3021-promote-def-#{n}",
          version: "1.0.0",
          graph: %{
            "nodes" => [
              %{"id" => "start", "node_type" => "START"},
              %{
                "id" => "task",
                "node_type" => "HUMAN_TASK",
                "attributes" => %{"role" => "approver"}
              },
              %{"id" => "end", "node_type" => "END"}
            ],
            "edges" => [
              %{"id" => "e1", "source" => "start", "target" => "task"},
              %{"id" => "e2", "source" => "task", "target" => "end"}
            ]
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
          idempotency_key: "t3021-promote-start-#{n}"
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
          "process_key" => ctx.key,
          "source_version" => "1.0.0"
        },
        overrides
      )

    Body.run(%{
      inputs: inputs,
      dispatch: %{instance_id: instance_id || ctx.instance_id, tenant_id: ctx.p.tenant_id}
    })
  end

  defp definitions_in(schema, name) do
    Repo.all(from(d in ProcessDefinition, where: d.name == ^name), prefix: schema)
  end

  describe "the catalogue entry" do
    test "G1 it is declared, platform-only, keyed by target, key and version, with a body" do
      assert {:ok, entry} = Letflow.PlatformFunctions.Catalog.fetch("definition.promote")
      assert entry.platform_tenant_only
      assert entry.permission == :PromotionsManage
      assert entry.idempotency_key == ["target_tenant_id", "process_key", "source_version"]
      assert Enum.all?(entry.inputs, &(&1.source_class != :person))

      assert {:ok, {Body, :run, 1}} =
               Letflow.PlatformFunctions.Registry.fetch("definition.promote")
    end
  end

  describe "the write" do
    test "G2 the source's active definition becomes the target's active version", ctx do
      assert {:ok, %{"promoted_definition_id" => id, "promoted_version" => "1.0.0"}} =
               call(ctx, ctx.a, ctx.b)

      row = Repo.get!(ProcessDefinition, id, prefix: ctx.b.schema_name)

      assert row.name == ctx.key
      assert row.version == "1.0.0"
      assert row.status == :active
      assert row.created_by == ctx.admin.id

      # The source's own definition is untouched.
      source = Repo.get!(ProcessDefinition, ctx.source_def.id, prefix: ctx.a.schema_name)
      assert source.status == :active
      assert source.version == "1.0.0"

      # The promotion wrote its audit row in the TARGET tenant.
      assert [audit] = Repo.all(AuditEntry, prefix: ctx.b.schema_name)
      assert audit.action == "definition.promote"
      assert audit.actor_id == ctx.admin.id
      assert audit.resource_id == id
    end

    test "G3 a repeat of the same call returns the first result and writes nothing again", ctx do
      assert {:ok, first} = call(ctx, ctx.a, ctx.b)
      assert {:ok, ^first} = call(ctx, ctx.a, ctx.b)

      assert [_only] = definitions_in(ctx.b.schema_name, ctx.key)
      assert [_only] = Repo.all(AuditEntry, prefix: ctx.b.schema_name)
    end

    test "G3b a row the starter wrote without a promotion is not this call's result", ctx do
      {:ok, _draft} =
        Definitions.create(
          %{
            name: ctx.key,
            version: "1.0.0",
            graph: Scope.valid_graph(),
            created_by: ctx.admin.id
          },
          prefix: ctx.b.schema_name
        )

      assert {:error, :platform_call_promotion_duplicate_version} = call(ctx, ctx.a, ctx.b)
      assert [%{status: :draft}] = definitions_in(ctx.b.schema_name, ctx.key)
    end

    test "G3c a row promoted from another source tenant is not this call's result", ctx do
      assert {:ok, _first} = call(ctx, ctx.a, ctx.b)

      # A third tenant holds the same key and version.
      third = Fx.tenant!("t3021-third")
      Scope.insert_active_definition!(third, ctx.key, "1.0.0")

      assert {:error, :platform_call_promotion_duplicate_version} = call(ctx, third, ctx.b)
      assert [_only] = definitions_in(ctx.b.schema_name, ctx.key)
    end

    test "G4 the source's own version is the one that is promoted", ctx do
      # The source moves on: the approved version is no longer its active one.
      advance_source!(ctx)

      assert {:error, :platform_call_promotion_conflict} = call(ctx, ctx.a, ctx.b)
      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end
  end

  describe "the guard of the design's section 3, one negative test each" do
    test "G5 (b) a malformed tenant id is refused", ctx do
      assert {:error, :platform_call_promotion_tenant_refused} =
               call(ctx, ctx.a, ctx.b, %{"source_tenant_id" => "not-a-uuid"})

      assert {:error, :platform_call_promotion_tenant_refused} =
               call(ctx, ctx.a, ctx.b, %{"target_tenant_id" => "not-a-uuid"})

      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end

    test "G6 (c) the source may not be the target", ctx do
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, ctx.a)

      # Nothing was written: the source's own definition is the one row of that key.
      assert [only] = definitions_in(ctx.a.schema_name, ctx.key)
      assert only.id == ctx.source_def.id
      assert only.status == :active
    end

    test "G7 (d) an unknown tenant, an inactive one and a purged one answer the same code", ctx do
      unknown = %{tenant_id: Ecto.UUID.generate(), schema_name: "tenant_unknown"}

      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, unknown)
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, unknown, ctx.b)

      deactivate!(ctx.b)
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, ctx.b)

      purge!(ctx.b)
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, ctx.b)

      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end

    test "G8 (e) a production source is refused, and so is the platform tenant as the target",
         ctx do
      set_type!(ctx.a, "production")
      assert {:error, :platform_call_promotion_source_invalid} = call(ctx, ctx.a, ctx.b)

      set_type!(ctx.a, "test")
      assert {:error, :platform_call_promotion_tenant_refused} = call(ctx, ctx.a, ctx.p)

      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end

    test "G9 (f) a starter without the authority is refused", ctx do
      # An instance with no recorded starter.
      assert {:error, :platform_call_promotion_forbidden} =
               call(ctx, ctx.a, ctx.b, %{}, Ecto.UUID.generate())

      # A starter who holds the permission but no platform scope: the platform
      # tenant's own TENANT_ADMIN holds :PromotionsManage and may not promote
      # across tenants.
      admin = Fx.user!(ctx.p.schema_name, "promote-tenant-admin")
      tenant_admin!(ctx.p.schema_name, admin)
      instance_id = start_instance!(ctx.p.schema_name, admin.id)

      assert {:error, :platform_call_promotion_forbidden} =
               call(ctx, ctx.a, ctx.b, %{}, instance_id)

      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end

    test "G10 (a) without a platform tenant there is no authority to run under", ctx do
      Fixture.unpin!()

      assert {:error, :platform_call_promotion_forbidden} = call(ctx, ctx.a, ctx.b)
      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end
  end

  describe "the failure vocabulary of the design's section 6" do
    test "G11 a malformed argument is refused", ctx do
      for overrides <- [
            %{"process_key" => ""},
            %{"process_key" => 7},
            %{"source_version" => ""},
            %{"source_version" => nil},
            %{"source_version" => String.duplicate("v", 300)}
          ] do
        assert {:error, :platform_call_arg_invalid} = call(ctx, ctx.a, ctx.b, overrides)
      end

      # A key of blanks passes the family's length rule (the byte bound runs first,
      # and a blank is short enough); the domain rule then finds no definition with
      # that name, and says so.
      assert {:error, :platform_call_source_definition_missing} =
               call(ctx, ctx.a, ctx.b, %{"process_key" => "   "})

      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end

    test "G12 a source without an active definition is refused", ctx do
      Repo.delete_all(from(d in ProcessDefinition, where: d.name == ^ctx.key),
        prefix: ctx.a.schema_name
      )

      assert {:error, :platform_call_source_definition_missing} = call(ctx, ctx.a, ctx.b)
      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end

    test "G13 a version another author already wrote into the target is a duplicate", ctx do
      Scope.insert_active_definition!(ctx.b, ctx.key, "1.0.0")

      assert {:error, :platform_call_promotion_duplicate_version} = call(ctx, ctx.a, ctx.b)

      # The other author's row is untouched.
      assert [_theirs] = definitions_in(ctx.b.schema_name, ctx.key)
    end

    test "G14 a failed event append after the commit is a typed failure, and the version stays moved",
         ctx do
      # The target's own event-type registry loses DEFINITION_PROMOTED: the promotion
      # commits, and the event append that follows it fails.
      Repo.delete_all(
        from(e in EventType, where: e.name == "DEFINITION_PROMOTED"),
        prefix: ctx.b.schema_name
      )

      assert {:error, :platform_call_promotion_failed} = call(ctx, ctx.a, ctx.b)

      # The known gap of the promotion code, stated: the version pointer stays moved.
      assert [_moved] = definitions_in(ctx.b.schema_name, ctx.key)
    end
  end

  describe "INV-8" do
    test "G15 a malformed context never raises", ctx do
      assert {:error, :platform_call_arg_invalid} = Body.run(nil)
      assert {:error, :platform_call_arg_invalid} = Body.run(%{inputs: %{}})
      assert {:error, :platform_call_arg_invalid} = Body.run(%{inputs: 5, dispatch: %{}})
      assert {:error, :platform_call_arg_invalid} = Body.run(%{inputs: %{}, dispatch: %{}})

      assert {:error, :platform_call_arg_invalid} =
               call(ctx, ctx.a, ctx.b, %{
                 "source_tenant_id" => nil,
                 "target_tenant_id" => 42,
                 "process_key" => nil,
                 "source_version" => []
               })
    end
  end

  describe "SF-05: the CREDENTIAL that starts the instance" do
    test "G17 a narrow token of a platform administrator may not start the definition", ctx do
      definition = promote_definition!(ctx)
      token = token_for!(ctx.p.schema_name, ctx.admin, ["TENANT_ADMIN"])

      conn = start_over_http(ctx, definition, token)

      # The answer for an unknown definition (INV-5): nothing is armed, and the
      # caller may not tell the refusal from a definition that does not exist.
      assert conn.status == 404
      assert definitions_in(ctx.b.schema_name, ctx.key) == []
    end

    test "G18 the same user with a PLATFORM_ADMIN credential starts it, and the promotion runs",
         ctx do
      definition = promote_definition!(ctx)
      token = token_for!(ctx.p.schema_name, ctx.admin, ["PLATFORM_ADMIN"])

      conn = start_over_http(ctx, definition, token)

      assert conn.status == 201

      for _ <- 1..3, do: PlatformStepRunner.run_due(ctx.p.schema_name)

      assert [%{status: :active, version: "1.0.0"}] =
               definitions_in(ctx.b.schema_name, ctx.key)
    end

    test "G19 a deactivated starter may not promote at dispatch time", ctx do
      # The start is fine: the credential is a platform administrator's.
      definition = promote_definition!(ctx)
      token = token_for!(ctx.p.schema_name, ctx.admin, ["PLATFORM_ADMIN"])

      conn = start_over_http(ctx, definition, token)
      assert conn.status == 201

      # The starter is deactivated before the step runs: the group membership
      # stays, so only the USER ROW says that the authority is gone.
      Repo.update_all(
        from(u in Letflow.Identity.User, where: u.id == ^ctx.admin.id),
        [set: [status: :inactive]],
        prefix: ctx.p.schema_name
      )

      for _ <- 1..3, do: PlatformStepRunner.run_due(ctx.p.schema_name)

      assert definitions_in(ctx.b.schema_name, ctx.key) == []

      # The step log says WHY: the guard refused the deactivated starter.
      instance_id = Jason.decode!(conn.resp_body)["instance_id"]

      assert [row] =
               Repo.all(
                 from(d in Dispatcher.StepDispatch, where: d.instance_id == ^instance_id),
                 prefix: ctx.p.schema_name
               )

      assert row.last_failure_kind == "platform_call_promotion_forbidden"
    end
  end

  describe "SF-03: a completer may not set the target" do
    test "G16 a task completion carrying the target is refused by the engine", ctx do
      prefix = ctx.p.schema_name
      draft = Fx.definition!(prefix, sf03_graph(), "t3021-sf03")
      activator = Activator.from_auth_context(auth_context(ctx), true)

      assert {:ok, %{already_active: false}} =
               Definitions.activate(draft.id, prefix: prefix, activator: activator)

      assert {:ok, started} =
               Engine.create(
                 %{
                   definition_id: draft.id,
                   initial_variables: %{
                     "source_tenant_id" => ctx.a.tenant_id,
                     "target_tenant_id" => ctx.b.tenant_id,
                     "process_key" => ctx.key
                   },
                   actor_id: ctx.admin.id,
                   idempotency_key: "t3021-sf03-start"
                 },
                 prefix: prefix,
                 auth_context: auth_context(ctx)
               )

      task =
        Task
        |> where([t], t.instance_id == ^started.instance_id)
        |> Repo.one!(prefix: prefix)

      forged = %{
        "source_tenant_id" => ctx.b.tenant_id,
        "target_tenant_id" => ctx.a.tenant_id,
        "process_key" => "another-key",
        "source_version" => "9.9.9"
      }

      assert {:error, {:output_refused, %{rejected_keys: rejected}}} =
               Engine.complete_task(
                 task.id,
                 %{
                   output_variables: forged,
                   actor_id: ctx.admin.id,
                   idempotency_key: "t3021-sf03-forged"
                 },
                 prefix: prefix
               )

      assert Enum.sort(rejected) == Enum.sort(Map.keys(forged))
      # Nothing was written: the task still waits.
      assert %{status: :pending} = Repo.get!(Task, task.id, prefix: prefix)

      # Control: a key no call reads is accepted, and the process moves on.
      assert {:ok, completed} =
               Engine.complete_task(
                 task.id,
                 %{
                   output_variables: %{"note" => "free text"},
                   actor_id: ctx.admin.id,
                   idempotency_key: "t3021-sf03-note"
                 },
                 prefix: prefix
               )

      assert completed.current_nodes == ["check"]
    end
  end

  # The source moves on: its active version is deprecated and a newer one is active.
  defp auth_context(ctx) do
    %{user_id: ctx.admin.id, tenant_id: ctx.p.tenant_id, roles: ["PLATFORM_ADMIN"]}
  end

  # START -> definition.promote_check -> definition.promote -> END: the process of
  # the design record, without the approval task (PROMOTE-2 builds that one).
  defp promote_graph do
    targets = %{
      "source_tenant_id" => %{"var" => "source_tenant_id"},
      "target_tenant_id" => %{"var" => "target_tenant_id"},
      "process_key" => %{"var" => "process_key"}
    }

    check = Fx.call("definition.promote_check", targets)

    promote =
      Fx.call(
        "definition.promote",
        Map.put(targets, "source_version", %{"var" => "source_version"})
      )

    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "check",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"platform_call" => check}
        },
        %{
          "id" => "promote",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"platform_call" => promote}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "check"},
        %{"id" => "e2", "source" => "check", "target" => "promote"},
        %{"id" => "e3", "source" => "promote", "target" => "end"}
      ]
    }
  end

  # The ACTIVE definition of the promotion process, switched on by a platform
  # administrator (the signed activator the dispatch re-checks).
  defp promote_definition!(ctx) do
    draft =
      Fx.definition!(ctx.p.schema_name, promote_graph(), "t3021-promote-#{Ecto.UUID.generate()}")

    activator = Activator.from_auth_context(auth_context(ctx), true)

    {:ok, _} =
      Definitions.activate(draft.id, prefix: ctx.p.schema_name, activator: activator)

    draft
  end

  # A token with EXACTLY these roles, owned by `user`: the narrow credential a
  # platform administrator holds for automation.
  defp token_for!(schema, user, roles) do
    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: roles, expires_at: nil}, prefix: schema)

    plaintext
  end

  # The start over HTTP: the real route, with the real credential.
  defp start_over_http(ctx, definition, token) do
    slug = Repo.get!(Tenant, ctx.p.tenant_id).slug

    body = %{
      "definition_id" => definition.id,
      "initial_variables" => %{
        "source_tenant_id" => ctx.a.tenant_id,
        "target_tenant_id" => ctx.b.tenant_id,
        "process_key" => ctx.key
      }
    }

    Fixture.api_conn(:post, "/api/v1/instances", token, slug, body)
    |> Plug.Conn.put_req_header("idempotency-key", Ecto.UUID.generate())
    |> Fixture.dispatch_api()
  end

  # START -> HUMAN_TASK -> definition.promote_check -> definition.promote -> END.
  defp sf03_graph do
    targets = %{
      "source_tenant_id" => %{"var" => "source_tenant_id"},
      "target_tenant_id" => %{"var" => "target_tenant_id"},
      "process_key" => %{"var" => "process_key"}
    }

    check = Fx.call("definition.promote_check", targets)

    promote =
      Fx.call(
        "definition.promote",
        Map.put(targets, "source_version", %{"var" => "source_version"})
      )

    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "human", "node_type" => "HUMAN_TASK", "attributes" => %{"role" => "REVIEWER"}},
        %{
          "id" => "check",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"platform_call" => check}
        },
        %{
          "id" => "promote",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"platform_call" => promote}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "human"},
        %{"id" => "e2", "source" => "human", "target" => "check"},
        %{"id" => "e3", "source" => "check", "target" => "promote"},
        %{"id" => "e4", "source" => "promote", "target" => "end"}
      ]
    }
  end

  defp advance_source!(ctx) do
    Repo.query!(
      ~s(UPDATE "#{ctx.a.schema_name}"."process_definitions" SET status = 'deprecated' ) <>
        "WHERE name = $1 AND status = 'active'",
      [ctx.key]
    )

    Scope.insert_active_definition!(ctx.a, ctx.key, "2.0.0")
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
        name: "t3021-tenant-admin-#{Ecto.UUID.generate()}",
        display_name: "T3021 Tenant Admin"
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
