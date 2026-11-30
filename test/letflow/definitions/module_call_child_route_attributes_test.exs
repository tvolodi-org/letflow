defmodule Letflow.Definitions.ModuleCallChildRouteAttributesTest do
  @moduledoc """
  T-3460 (the missing tests of the G2-A fence of T-3449): what the MODULE fence does with a
  SUB_PROCESS that carries a ROUTE beside its `interface`.

  G2-A (decision 0094, amendment of 2026-11-30) trusts a SUB_PROCESS whose interface declares
  no outputs: such a child merges nothing back, so it cannot overwrite a value the write-like
  call reads. The trust reads the `interface` attribute ONLY -- the node's other attributes are
  not read. This file pins what the fence does with a child that ALSO carries `notify`,
  `platform_call`, `endpoint` or `script_key`, and what the OTHER fences do with it.

  The independent read of T-3450 named this the unproven point of the merge. The behaviour
  pinned here:

    * the MODULE fence refuses NONE of the four shapes -- it reads the interface alone;
    * the NOTIFY fence refuses the `notify` shape (a notification is a SERVICE_TASK);
    * the PLATFORM fence refuses the `platform_call` shape (a catalogue call is a SERVICE_TASK);
    * the SUB_PROCESS ROUTE fence (T-3463, added after this file was written) refuses the
      `endpoint` and the `script_key` shape at SAVE -- a child is reached by its
      `definition_name` and carries no route of its own;
    * the OUTBOUND fence therefore no longer sees the `endpoint` shape: the route fence
      refuses the draft before the tenant's own allow-list is read.

  The second half is the FAIL SAFE of the interface parse: a child whose interface declares no
  outputs but whose `inputs` carry duplicate names or a malformed `json_schema` is NOT trusted
  (the parse reports a violation, so the trust does not hold).

  `async: false`: the tenant provisioning switches the sandbox to `:auto`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.ModuleCalls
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
        rationale: "T-3460 module_call fence child routes"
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

  # The write-like step beside the child.
  defp call_node,
    do: %Graph.Node{id: "call", node_type: :SERVICE_TASK, attributes: %{"module_call" => call()}}

  # A child that declares no outputs, carrying the given extra attributes.
  defp child(extra) do
    %Graph.Node{
      id: "sub",
      node_type: :SUB_PROCESS,
      attributes:
        Map.merge(
          %{
            "definition_name" => "t3460-child",
            "interface" => %{"inputs" => [], "outputs" => []}
          },
          extra
        )
    }
  end

  # The same child, with the given interface of its own.
  defp child_with_interface(interface) do
    %Graph.Node{
      id: "sub",
      node_type: :SUB_PROCESS,
      attributes: %{"definition_name" => "t3460-child", "interface" => interface}
    }
  end

  defp notify_declaration,
    do: %{
      "template_key" => "tenant_registered",
      "recipient" => %{"var" => "admin_email"},
      "values" => %{"tenant_name" => %{"var" => "tenant_name"}}
    }

  # The four routes a child may carry beside its interface.
  defp routes do
    [
      {"notify", %{"notify" => notify_declaration()}},
      {"platform_call", %{"platform_call" => %{"function" => "tenant.create", "args" => %{}}}},
      {"endpoint", %{"endpoint" => "https://example.test/x", "timeout_ms" => 1000}},
      {"script_key", %{"script_key" => "a_script", "script_version" => 1}}
    ]
  end

  defp input(name, schema \\ %{"type" => "string"}),
    do: %{"name" => name, "json_schema" => schema, "required" => false}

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

  defp child_node(extra),
    do: %{
      "id" => "sub",
      "node_type" => "SUB_PROCESS",
      "attributes" =>
        Map.merge(
          %{
            "definition_name" => "t3460-child",
            "interface" => %{"inputs" => [], "outputs" => []}
          },
          extra
        )
    }

  # ── the module fence ──────────────────────────────────────────────────────────────────────

  describe "the module fence and a child that carries a route" do
    test "G2A-12 the module fence trusts every one of them: it reads the interface alone" do
      for {label, extra} <- routes() do
        assert Enum.map(
                 ModuleCalls.source_violations(call_node(), [call_node(), child(extra)]),
                 & &1.code
               ) == [],
               label
      end
    end

    test "G2A-13 the trust needs the interface -- unless another exemption already holds" do
      # A child with NO interface is a foreign source again, unless it declares a well-formed
      # notification or a catalogue call: those two exemptions are the platform fence's, and
      # they do not read the interface.
      expected = %{
        "notify" => [],
        "platform_call" => [],
        "endpoint" => [:module_call_foreign_source_refused],
        "script_key" => [:module_call_foreign_source_refused]
      }

      for {label, extra} <- routes() do
        bare = %Graph.Node{
          id: "sub",
          node_type: :SUB_PROCESS,
          attributes: Map.merge(%{"definition_name" => "t3460-child"}, extra)
        }

        assert Enum.map(
                 ModuleCalls.source_violations(call_node(), [call_node(), bare]),
                 & &1.code
               ) == Map.fetch!(expected, label),
               label
      end
    end

    test "G2A-14 the interface parse is the fail safe: duplicate names and a bad schema refuse" do
      for {label, interface} <- [
            {"duplicate input names", %{"outputs" => [], "inputs" => [input("a"), input("a")]}},
            {"a malformed json_schema",
             %{"outputs" => [], "inputs" => [input("a", %{"type" => 7})]}}
          ] do
        assert Enum.map(
                 ModuleCalls.source_violations(
                   call_node(),
                   [call_node(), child_with_interface(interface)]
                 ),
                 & &1.code
               ) == [:module_call_foreign_source_refused],
               label
      end
    end
  end

  # ── the other fences ──────────────────────────────────────────────────────────────────────

  describe "the doors and a child that carries a route" do
    setup do
      %{ctx: tenant!("t3460-routes")}
    end

    test "G2A-15 the notify fence refuses the child: a notification is a SERVICE_TASK", %{
      ctx: ctx
    } do
      [notify] = Enum.filter(routes(), &match?({"notify", _}, &1))
      {_label, extra} = notify

      assert {:error, {:graph_validation_failed, violations}} =
               Definitions.create(
                 %{
                   name: unique("t3460-notify"),
                   version: "1",
                   graph: graph(child_node(extra)),
                   created_by: ctx.user.id
                 },
                 prefix: ctx.schema
               )

      assert Enum.map(violations, & &1.code) == [:notify_node_type_not_supported]
    end

    test "G2A-16 the platform fence refuses the child: a catalogue call is a SERVICE_TASK", %{
      ctx: ctx
    } do
      [platform] = Enum.filter(routes(), &match?({"platform_call", _}, &1))
      {_label, extra} = platform

      # A company tenant refuses every platform call with ONE code, so the draft does not even
      # reach the activation.
      assert {:error, {:platform_calls_invalid, violations}} =
               Definitions.create(
                 %{
                   name: unique("t3460-platform"),
                   version: "1",
                   graph: graph(child_node(extra)),
                   created_by: ctx.user.id
                 },
                 prefix: ctx.schema
               )

      assert Enum.map(violations, & &1.code) == [:platform_call_not_allowed]
      assert Enum.map(violations, & &1.node_id) == ["sub"]
    end

    test "G2A-17 the SUB_PROCESS route fence refuses the child that carries an endpoint", %{
      ctx: ctx
    } do
      [endpoint] = Enum.filter(routes(), &match?({"endpoint", _}, &1))
      {_label, extra} = endpoint

      # T-3463: a child is reached by its `definition_name` and routes nothing, so the DRAFT
      # never reaches the table -- the refusal comes before the tenant's own allow-list.
      assert {:error, {:graph_validation_failed, violations}} =
               Definitions.create(
                 %{
                   name: unique("t3460-endpoint"),
                   version: "1",
                   graph: graph(child_node(extra)),
                   created_by: ctx.user.id
                 },
                 prefix: ctx.schema
               )

      assert Enum.map(violations, & &1.code) == [:sub_process_route_not_supported]
    end

    test "G2A-18 the SUB_PROCESS route fence refuses the child that carries a script_key", %{
      ctx: ctx
    } do
      [script] = Enum.filter(routes(), &match?({"script_key", _}, &1))
      {_label, extra} = script

      # T-3463: the same refusal for the third route -- the child declares no outputs, so the
      # module fence trusts it, but it may not carry a route of its own.
      assert {:error, {:graph_validation_failed, violations}} =
               Definitions.create(
                 %{
                   name: unique("t3460-script"),
                   version: "1",
                   graph: graph(child_node(extra)),
                   created_by: ctx.user.id
                 },
                 prefix: ctx.schema
               )

      assert Enum.map(violations, & &1.code) == [:sub_process_route_not_supported]
    end
  end
end
