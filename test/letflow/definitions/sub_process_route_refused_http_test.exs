defmodule Letflow.Definitions.SubProcessRouteRefusedHttpTest do
  @moduledoc """
  T-3463: the HTTP SURFACE of the SUB_PROCESS ROUTE fence.

  A `:SUB_PROCESS` node is reached by its `definition_name` and has NO dispatch of its
  own, so a route attribute (`endpoint`, `service_id`, `script_key`) on it routes
  nothing. The fence refuses such a graph at every switch-on door, and over HTTP the
  refusal is a TYPED 422 -- `sub_process_routes_invalid`, the node, the index and a
  fixed code, never a value -- and NEVER a 500 (INV-8).

  One test per switch-on surface: activate (H1), reactivate (H2), version rollback
  (H3), promotion apply (H4), the review-free promotion (H5) and the solution-pack
  override activation (H6). Each asserts the body shape AND that nothing was activated
  or promoted.

  The rows are inserted DIRECTLY (as the sibling
  `outbound_destinations_refused_http_test.exs` does): the save-time twin refuses such
  a graph through the write path, and the surfaces under test are the ones that switch
  it on.

  The ids: H1..H6.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.PromotionAssertionRun
  alias Letflow.Definitions.Reactivation
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.Repo
  alias Letflow.Support.PlatformTenantFixture
  alias Letflow.TenantFixture

  @definitions_opts Letflow.Routers.Definitions.init([])
  @promotions_opts Letflow.Routers.Promotions.init([])
  @tenants_opts Letflow.Routers.Tenants.init([])

  setup do
    %{
      source: TenantFixture.provisioned_tenant!(slug_prefix: "t3463-http-src"),
      target: TenantFixture.provisioned_tenant!(slug_prefix: "t3463-http-tgt"),
      pack: TenantFixture.provisioned_tenant!(slug_prefix: "t3463-http-pack")
    }
  end

  defp unique(prefix), do: "#{prefix}-#{System.unique_integer([:positive])}"

  # ── the graph ────────────────────────────────────────────────────────────────────────

  # START -> the child -> END. The child carries the route attribute of a SERVICE_TASK.
  defp routed_graph do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "sub",
          "node_type" => "SUB_PROCESS",
          "attributes" => %{
            "definition_name" => "t3463-child",
            "interface" => %{"inputs" => [], "outputs" => []},
            "endpoint" => "https://api.example.com/hook"
          }
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "sub"},
        %{"id" => "e2", "source" => "sub", "target" => "end"}
      ]
    }
  end

  defp good_graph do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [%{"id" => "e1", "source" => "start", "target" => "end"}]
    }
  end

  # ── rows ──────────────────────────────────────────────────────────────────────────────

  # A row stored WITHOUT the save-time checks (the shape a promotion writes, and the
  # shape a row written before the rule existed has).
  defp raw_definition!(schema, name, version, graph, status) do
    row =
      %ProcessDefinition{}
      |> ProcessDefinition.create_changeset(%{
        name: name,
        version: version,
        graph: graph,
        created_by: Ecto.UUID.generate()
      })
      |> Repo.insert!(prefix: schema)

    {1, _} =
      from(d in ProcessDefinition, where: d.id == ^row.id)
      |> Repo.update_all([set: [status: status]], prefix: schema)

    row
  end

  defp status(schema, id), do: Repo.get!(ProcessDefinition, id, prefix: schema).status

  defp rows_named(schema, name),
    do: Repo.all(from(d in ProcessDefinition, where: d.name == ^name), prefix: schema)

  # ── the request surface ──────────────────────────────────────────────────────────────

  defp build_conn(method, path, tenant, body) do
    conn = conn(method, path)

    conn =
      if body,
        do: put_req_header(%{conn | body_params: body}, "content-type", "application/json"),
        else: conn

    PlatformTenantFixture.pin!(tenant.tenant_id)

    conn
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant.tenant_id,
      roles: ["PLATFORM_ADMIN"]
    })
    |> assign(:trace_id, "t3463-route-refused")
  end

  defp definitions(conn), do: Letflow.Routers.Definitions.call(conn, @definitions_opts)
  defp promotions(conn), do: Letflow.Routers.Promotions.call(conn, @promotions_opts)
  defp tenants(conn), do: Letflow.Routers.Tenants.call(conn, @tenants_opts)

  # The typed answer of the fence: 422, the fixed error name, the node, the index and a
  # fixed code. Nothing else -- no value, no host.
  defp assert_route_422(resp) do
    assert resp.status == 422, resp.resp_body

    assert %{"error" => "sub_process_routes_invalid", "violations" => [violation]} =
             Jason.decode!(resp.resp_body)

    assert %{"node_id" => "sub", "index" => 0, "code" => "sub_process_route_not_supported"} =
             violation

    refute resp.resp_body =~ "api.example.com"
  end

  describe "a refused SUB_PROCESS route over HTTP" do
    test "H1 the ACTIVATION path answers 422 with the fixed code; the version stays DRAFT", %{
      target: t
    } do
      draft = raw_definition!(t.schema_name, unique("t3463-act"), "1.0.0", routed_graph(), :draft)

      resp = build_conn(:post, "/#{draft.id}/activate", t, nil) |> definitions()

      assert_route_422(resp)

      assert status(t.schema_name, draft.id) == :draft
    end

    test "H2 the REACTIVATION path answers 422 with the fixed code; the row stays ACTIVE", %{
      target: t
    } do
      row =
        raw_definition!(t.schema_name, unique("t3463-react"), "1.0.0", routed_graph(), :active)

      # The flag the reactivation path looks for, written by the product's own writer.
      assert {:ok, [_id]} =
               Reactivation.mark_definition(row.id, :activator_absent, t.schema_name)

      resp = build_conn(:post, "/#{row.id}/reactivate", t, nil) |> definitions()

      assert_route_422(resp)

      assert status(t.schema_name, row.id) == :active
    end

    test "H3 the VERSION ROLLBACK path answers 422 with the fixed code; the active stays", %{
      target: t
    } do
      key = unique("t3463-rb")
      raw_definition!(t.schema_name, key, "1.0.0", routed_graph(), :deprecated)
      v2 = raw_definition!(t.schema_name, key, "2.0.0", good_graph(), :active)

      resp =
        build_conn(:post, "/#{key}/rollback", t, %{"target_version" => "1.0.0"}) |> definitions()

      assert_route_422(resp)

      assert status(t.schema_name, v2.id) == :active
    end

    test "H4 the PROMOTION APPLY path answers 422 with the fixed code; the target holds nothing",
         %{source: source, target: target} do
      key = unique("t3463-promo")
      raw_definition!(source.schema_name, key, "2.0.0", routed_graph(), :active)

      {review_id, digest} = submit_and_approve!(target, source, key)

      resp =
        build_conn(:post, "/#{review_id}/apply", target, %{"plan_digest" => digest})
        |> promotions()

      assert_route_422(resp)

      assert rows_named(target.schema_name, key) == []
    end

    test "H5 the REVIEW-FREE PROMOTION path answers 422 with the fixed code; the target holds nothing",
         %{source: source, target: target} do
      key = unique("t3463-tpromo")
      raw_definition!(source.schema_name, key, "1.0.0", routed_graph(), :active)

      resp = build_conn(:post, "/#{source.tenant_id}/promote/#{key}", target, nil) |> tenants()

      assert_route_422(resp)

      assert rows_named(target.schema_name, key) == []
    end

    test "H6 the OVERRIDE ACTIVATION path answers a typed 422, never a 500", %{pack: pack} do
      {token, _user} = pack_token!(pack)

      # The installed definition of the pack: a DRAFT whose graph carries the route
      # attribute on the child. It is written RAW -- the save-time twin refuses such a
      # graph through the write path, and this surface switches a graph on.
      installed =
        raw_definition!(
          pack.schema_name,
          unique("t3463-ovr-def"),
          "1.0.0",
          routed_graph(),
          :draft
        )

      pack_id = "t3463-pack-#{System.unique_integer([:positive])}"
      now = DateTime.truncate(DateTime.utc_now(), :microsecond)

      %SolutionPackInstall{}
      |> SolutionPackInstall.insert_changeset(%{
        tenant_id: pack.tenant_id,
        pack_id: pack_id,
        installed_version: "1.0.0",
        installed_at: now
      })
      |> Repo.insert!()

      %SolutionPackArtefactBase{}
      |> SolutionPackArtefactBase.upsert_changeset(%{
        tenant_id: pack.tenant_id,
        pack_id: pack_id,
        artefact_type: "process_definition",
        artefact_id: installed.id,
        base_version: "1.0.0",
        base_content: "base",
        captured_at: now
      })
      |> Repo.insert!()

      # The rows reference the tenant: delete them before the fixture drops it.
      on_exit(fn ->
        Repo.delete_all(from(b in SolutionPackArtefactBase, where: b.pack_id == ^pack_id))
        Repo.delete_all(from(i in SolutionPackInstall, where: i.pack_id == ^pack_id))
      end)

      base = "/api/v1/solution-packs/#{pack_id}/overrides"

      created =
        call(:post, base, token, pack, %{
          "artefact_type" => "process_definition",
          "artefact_id" => installed.id,
          "patch" => %{"nodes.sub.label" => "Child"},
          "reason" => "local wording"
        })

      assert created.status == 201, created.resp_body
      override_id = Jason.decode!(created.resp_body)["override_id"]

      activated =
        call(:post, "#{base}/#{override_id}/activate", token, pack, %{"reason" => "go live"})

      assert activated.status == 422,
             "expected a typed 422, got #{activated.status}: #{activated.resp_body}"

      refute activated.status >= 500

      # Nothing was activated by the refused switch-on: the installed draft stays a
      # draft and no active version of that name was written.
      assert Enum.all?(rows_named(pack.schema_name, installed.name), &(&1.status == :draft))
    end
  end

  # A token of the pack's own TENANT_ADMIN: the override routes need a real principal.
  defp pack_token!(pack) do
    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "t3463-#{Ecto.UUID.generate()}",
        display_name: "T-3463 Pack Caller",
        email: "t3463-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: pack.schema_name)

    {:ok, %{plaintext: token}} =
      Identity.create_token(user.id, %{roles: ["TENANT_ADMIN"], expires_at: nil},
        prefix: pack.schema_name
      )

    {token, user}
  end

  defp call(method, path, token, tenant, body) do
    method
    |> PlatformTenantFixture.api_conn(path, token, tenant.tenant.slug, body)
    |> PlatformTenantFixture.dispatch_api()
  end

  # The promotion under review: submit, approve, rehearse. The apply is the step that
  # copies the source's graph into the target -- and the step the fence refuses.
  defp submit_and_approve!(target, source, key) do
    submit =
      build_conn(:post, "/", target, %{
        "source_tenant_id" => source.tenant_id,
        "target_tenant_id" => target.tenant_id,
        "process_key" => key,
        "base_version" => "1.0.0"
      })
      |> promotions()

    assert submit.status == 201, submit.resp_body
    %{"review_id" => review_id, "plan_digest" => digest} = Jason.decode!(submit.resp_body)

    approve =
      build_conn(:post, "/#{review_id}/approve", target, %{"plan_digest" => digest})
      |> promotions()

    assert approve.status == 200, approve.resp_body

    %PromotionAssertionRun{
      review_id: review_id,
      idempotency_key: unique("t3463-run"),
      plan_digest: digest,
      status: :passed,
      assertions_total: 1,
      assertions_passed: 1,
      assertions_failed: 0,
      completed_at: DateTime.utc_now()
    }
    |> Repo.insert!(prefix: target.schema_name)

    {review_id, digest}
  end

  # The write path refuses such a graph before it reaches a door: the save-time twin.
  test "the SAVE path refuses the graph before any door sees it", %{target: t} do
    assert {:error, {:graph_validation_failed, violations}} =
             Definitions.create(
               %{
                 name: unique("t3463-save"),
                 version: "1.0.0",
                 graph: routed_graph(),
                 created_by: Ecto.UUID.generate()
               },
               prefix: t.schema_name
             )

    assert Enum.any?(violations, &(&1.code == :sub_process_route_not_supported))
  end
end
