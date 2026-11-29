defmodule Letflow.Definitions.StartPermissionTest do
  @moduledoc """
  The start gate's PLATFORM SCOPE rule (T-3021, BP-PLATFORM-14 PROMOTE-1; the
  rework after the security gate of 29 Nov 2026, class SF-05).

  A definition that calls a PLATFORM-ONLY catalogue entry whose permission is a
  TENANT-scope permission (`:PromotionsManage`, the definition family) may be
  started only by a CREDENTIAL that carries platform scope. The permission alone
  does not say it: the platform tenant's own `TENANT_ADMIN` holds
  `:PromotionsManage`, so a company administrator of the platform tenant passed
  the start gate and could promote a definition into another company.

  The rule is DERIVED from the entry (`Letflow.Definitions.PlatformCalls`), so
  the tenant and registration families (whose permission `:TenantsManage` is
  platform scope) keep exactly the rule they had: the permission check already
  refuses everybody but `:PLATFORM_ADMIN`.

  `async: false`: the platform tenant pin is application configuration, which is
  VM-global.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Definitions.StartPermission
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx

  setup do
    platform_id = Ecto.UUID.generate()
    PlatformFx.pin!(platform_id)

    %{platform_id: platform_id}
  end

  # ---------------------------------------------------------------------
  # The rule, on the gate itself
  # ---------------------------------------------------------------------

  test "a platform-only entry with a tenant-scope permission needs PLATFORM_ADMIN on the credential",
       ctx do
    definition = %{graph: definition_family_graph(), start_permission: nil}

    # The company administrator of the PLATFORM tenant: the permission without
    # the platform scope. The credential that starts is the credential that runs.
    tenant_admin = credential(ctx, ["TENANT_ADMIN"])
    platform_admin = credential(ctx, ["PLATFORM_ADMIN"])

    assert {:error, :not_found} = StartPermission.check(definition, tenant_admin)
    assert :ok = StartPermission.check(definition, platform_admin)
  end

  test "a company tenant may not start it at all", _ctx do
    definition = %{graph: definition_family_graph(), start_permission: nil}

    # Outside the platform tenant `:PLATFORM_ADMIN` does not count at all.
    company = %{
      user_id: Ecto.UUID.generate(),
      tenant_id: Ecto.UUID.generate(),
      roles: ["PLATFORM_ADMIN"]
    }

    assert {:error, :not_found} = StartPermission.check(definition, company)
  end

  test "the tenant family's platform-scope permission keeps the rule it had", ctx do
    definition = %{graph: tenant_family_graph(), start_permission: nil}

    tenant_admin = credential(ctx, ["TENANT_ADMIN"])
    platform_admin = credential(ctx, ["PLATFORM_ADMIN"])

    # `:TenantsManage` is platform scope: the permission already refuses
    # everybody but `:PLATFORM_ADMIN`.
    assert {:error, :not_found} = StartPermission.check(definition, tenant_admin)
    assert :ok = StartPermission.check(definition, platform_admin)
  end

  test "a definition with no platform call starts exactly as it always did", _ctx do
    definition = %{graph: plain_graph(), start_permission: nil}

    worker = %{
      user_id: Ecto.UUID.generate(),
      tenant_id: Ecto.UUID.generate(),
      roles: ["TASK_WORKER"]
    }

    assert :ok = StartPermission.check(definition, worker)
  end

  test "a SUB_PROCESS child counts with its parent", ctx do
    parent = %{graph: sub_process_graph(), start_permission: nil}
    child = %{graph: definition_family_graph(), start_permission: nil}

    tenant_admin = credential(ctx, ["TENANT_ADMIN"])
    platform_admin = credential(ctx, ["PLATFORM_ADMIN"])

    # The child inherits the parent's start variables, so it needs the same
    # authority as a direct start (the SF-04 rule, carried over).
    assert {:error, :not_found} = StartPermission.check(parent, tenant_admin, [child])
    assert :ok = StartPermission.check(parent, platform_admin, [child])
  end

  # ---------------------------------------------------------------------
  # The rule, on the derivation it is read from
  # ---------------------------------------------------------------------

  test "the scope is required by the ENTRY, not by the family it belongs to" do
    assert PlatformCalls.platform_scope_required?(nodes(definition_family_graph()))
    refute PlatformCalls.platform_scope_required?(nodes(tenant_family_graph()))
    refute PlatformCalls.platform_scope_required?(nodes(plain_graph()))
  end

  # The parsed nodes of a graph map: the shape the catalogue rule reads.
  defp nodes(graph) do
    {:ok, parsed} = Graph.from_map(graph)
    parsed.nodes
  end

  # ---------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------

  defp credential(ctx, roles) do
    %{user_id: Ecto.UUID.generate(), tenant_id: ctx.platform_id, roles: roles}
  end

  # START -> definition.promote_check -> END. The definition family: a
  # platform-only entry whose permission is a tenant-scope one.
  defp definition_family_graph do
    call_graph(
      "definition.promote_check",
      %{
        "source_tenant_id" => %{"var" => "source_tenant_id"},
        "target_tenant_id" => %{"var" => "target_tenant_id"},
        "process_key" => %{"var" => "process_key"}
      }
    )
  end

  # START -> tenant.create -> END. The tenant family: a platform-only entry
  # whose permission is a platform-scope one.
  defp tenant_family_graph do
    call_graph("tenant.create", %{"slug" => %{"var" => "slug"}})
  end

  defp call_graph(function, args) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "call",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"platform_call" => Fx.call(function, args)}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "call"},
        %{"id" => "e2", "source" => "call", "target" => "end"}
      ]
    }
  end

  # START -> END: a definition with no platform call at all.
  defp plain_graph do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [%{"id" => "e1", "source" => "start", "target" => "end"}]
    }
  end

  # START -> SUB_PROCESS(child) -> END.
  defp sub_process_graph do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "sp",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{"definition_name" => "t3021-child"}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "sp"},
        %{"id" => "e2", "source" => "sp", "target" => "end"}
      ]
    }
  end
end
