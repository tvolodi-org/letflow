defmodule Letflow.Definitions.EntryWritePathsTest do
  @moduledoc """
  The definition attribute `entry` is checked on every write path (create, PUT, PATCH, import)
  and on every activation path (activate, reactivate, version rollback, promotion apply)
  (T-3297, START-2a; the whole-class rule of SF-04).

  `async: false`: the platform tenant pin of the promotion path is VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn, only: [assign: 3, put_req_header: 3]
  import Plug.Test, only: [conn: 2]

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.ExportImport
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.PromotionAssertionRun
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx

  @definitions_opts Letflow.Routers.Definitions.init([])
  @promotions_opts Letflow.Routers.Promotions.init([])

  @good %{
    "label" => %{"en" => "Order", "ru" => "Заказ", "kk" => "Тапсырыс"},
    "group" => "sales"
  }
  @bad %{"label" => %{"en" => "CANARY-only-english"}, "group" => "sales"}

  setup do
    tenant = Fx.tenant!("t3297-entry")
    admin = Fx.user!(tenant.schema_name, "admin")
    %{tenant: tenant, admin: admin, prefix: tenant.schema_name}
  end

  defp activator(ctx),
    do: Activator.from_auth_context(%{user_id: ctx.admin.id, roles: ["PLATFORM_ADMIN"]}, true)

  defp unique(prefix), do: "#{prefix}-#{System.unique_integer([:positive])}"

  defp graph(entry) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "task", "node_type" => "HUMAN_TASK", "attributes" => %{"role" => "approver"}},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "task"},
        %{"id" => "e2", "source" => "task", "target" => "end"}
      ],
      "entry" => entry
    }
  end

  defp attrs(name, entry),
    do: %{name: name, version: "1.0.0", graph: graph(entry), created_by: Ecto.UUID.generate()}

  # A row stored without the write-path check (what a row older than the rule looks like).
  defp insert_raw!(prefix, key, version, entry) do
    %ProcessDefinition{}
    |> ProcessDefinition.create_changeset(%{attrs(key, entry) | version: version})
    |> Repo.insert!(prefix: prefix)
  end

  defp set!(prefix, id, fields) do
    {1, _} =
      Repo.update_all(from(d in ProcessDefinition, where: d.id == ^id), [set: fields],
        prefix: prefix
      )
  end

  defp build_conn(method, path, tenant, body, role \\ "TENANT_ADMIN") do
    conn = conn(method, path)

    conn =
      if body,
        do: put_req_header(%{conn | body_params: body}, "content-type", "application/json"),
        else: conn

    conn
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant.tenant_id,
      roles: [role]
    })
    |> assign(:trace_id, "t3297-paths")
  end

  defp definitions(conn), do: Letflow.Routers.Definitions.call(conn, @definitions_opts)

  defp assert_graph_422(resp) do
    assert resp.status == 422, resp.resp_body
    body = Jason.decode!(resp.resp_body)
    assert Enum.any?(body["errors"], &(&1["code"] == "definition_entry_invalid"))
    refute resp.resp_body =~ "CANARY"
  end

  defp assert_activation_422(resp) do
    assert resp.status == 422, resp.resp_body
    body = Jason.decode!(resp.resp_body)
    assert body["error"] == "definition_entry_invalid"
    assert [%{"code" => "definition_entry_invalid"} | _] = body["violations"]
    refute resp.resp_body =~ "CANARY"
  end

  defp count(prefix, key),
    do:
      Repo.aggregate(from(d in ProcessDefinition, where: d.name == ^key), :count, prefix: prefix)

  describe "write paths" do
    test "create stores a well-formed entry and the read answers it", ctx do
      assert {:ok, definition} =
               Definitions.create(attrs(unique("ok"), @good), prefix: ctx.prefix)

      resp = definitions(build_conn(:get, "/#{definition.id}", ctx.tenant, nil))
      assert Jason.decode!(resp.resp_body)["graph"]["entry"] == @good
    end

    test "create refuses a malformed entry and writes nothing (POST 422)", ctx do
      key = unique("bad")

      resp =
        definitions(
          build_conn(:post, "/", ctx.tenant, %{
            "name" => key,
            "version" => "1.0.0",
            "graph" => graph(@bad)
          })
        )

      assert_graph_422(resp)
      assert count(ctx.prefix, key) == 0
    end

    test "PUT and PATCH refuse a malformed entry and keep the stored draft", ctx do
      {:ok, draft} = Definitions.create(attrs(unique("draft"), @good), prefix: ctx.prefix)

      put =
        definitions(
          build_conn(:put, "/#{draft.id}", ctx.tenant, %{
            "name" => draft.name,
            "version" => draft.version,
            "graph" => graph(@bad)
          })
        )

      assert_graph_422(put)

      patch =
        definitions(
          build_conn(:patch, "/#{draft.id}", ctx.tenant, %{"graph" => graph("CANARY-text")})
        )

      assert_graph_422(patch)

      assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.prefix).graph["entry"] == @good
    end

    test "import refuses a malformed entry; export and import carry a good one", ctx do
      {:ok, source} = Definitions.create(attrs(unique("exp"), @good), prefix: ctx.prefix)
      {:ok, document} = ExportImport.export(source.id, prefix: ctx.prefix)

      good = %{document | name: unique("imp")}

      assert {:ok, imported} =
               ExportImport.import(good, Ecto.UUID.generate(), prefix: ctx.prefix)

      assert imported.graph["entry"] == @good

      bad = %{document | name: unique("imp-bad"), graph: graph(@bad)}

      assert {:error, {:graph_validation_failed, violations}} =
               ExportImport.import(bad, Ecto.UUID.generate(), prefix: ctx.prefix)

      assert Enum.any?(violations, &(&1.code == :definition_entry_invalid))
      assert count(ctx.prefix, bad.name) == 0
    end

    test "the designer's live check reports the malformed entry", ctx do
      {:ok, draft} = Definitions.create(attrs(unique("pre"), @good), prefix: ctx.prefix)

      assert {:ok, result} =
               Definitions.validate_graph_preview(draft.id, graph(@bad), prefix: ctx.prefix)

      refute result.valid
      assert Enum.any?(result.violations, &(&1.code == :definition_entry_invalid))
    end
  end

  describe "activation paths" do
    test "activate refuses a stored malformed entry (422) and the row stays a draft", ctx do
      row = insert_raw!(ctx.prefix, unique("act"), "1.0.0", @bad)

      resp = definitions(build_conn(:post, "/#{row.id}/activate", ctx.tenant, nil))

      assert_activation_422(resp)
      assert Repo.get!(ProcessDefinition, row.id, prefix: ctx.prefix).status == :draft
    end

    test "reactivate refuses a stored malformed entry", ctx do
      row = insert_raw!(ctx.prefix, unique("re"), "1.0.0", @good)

      assert {:ok, _} =
               Definitions.activate(row.id, prefix: ctx.prefix, activator: activator(ctx))

      set!(ctx.prefix, row.id,
        graph: graph(@bad),
        needs_reactivation_at: DateTime.utc_now(),
        needs_reactivation_reason: "test"
      )

      assert {:error, {:definition_entry_invalid, _}} =
               Definitions.reactivate(row.id, prefix: ctx.prefix, activator: activator(ctx))
    end

    test "version rollback refuses a stored malformed entry (422)", ctx do
      key = unique("rb")
      v1 = insert_raw!(ctx.prefix, key, "1.0.0", @bad)
      set!(ctx.prefix, v1.id, status: :deprecated)
      v2 = insert_raw!(ctx.prefix, key, "2.0.0", nil)

      assert {:ok, _} =
               Definitions.activate(v2.id, prefix: ctx.prefix, activator: activator(ctx))

      resp =
        definitions(
          build_conn(:post, "/#{key}/rollback", ctx.tenant, %{"target_version" => "1.0.0"})
        )

      assert_activation_422(resp)
    end

    test "promotion apply refuses a malformed entry (422) and writes nothing" do
      source = Fx.tenant!("t3297-src")
      target = Fx.tenant!("t3297-tgt")
      PlatformFx.pin!(target.tenant_id)

      key = unique("promo")
      row = insert_raw!(source.schema_name, key, "2.0.0", @bad)
      set!(source.schema_name, row.id, status: :active)

      assert_activation_422(promote(source, target, key))
      assert count(target.schema_name, key) == 0
    end
  end

  defp promotions(conn), do: Letflow.Routers.Promotions.call(conn, @promotions_opts)

  defp platform_conn(path, tenant, body),
    do: build_conn(:post, path, tenant, body, "PLATFORM_ADMIN")

  defp promote(source, target, key) do
    submit =
      platform_conn("/", target, %{
        "source_tenant_id" => source.tenant_id,
        "target_tenant_id" => target.tenant_id,
        "process_key" => key,
        "base_version" => "1.0.0"
      })
      |> promotions()

    assert submit.status == 201, submit.resp_body
    %{"review_id" => review_id, "plan_digest" => digest} = Jason.decode!(submit.resp_body)

    approve =
      platform_conn("/#{review_id}/approve", target, %{"plan_digest" => digest})
      |> promotions()

    assert approve.status == 200, approve.resp_body

    %PromotionAssertionRun{
      review_id: review_id,
      idempotency_key: unique("t3297-run"),
      plan_digest: digest,
      status: :passed,
      assertions_total: 1,
      assertions_passed: 1,
      assertions_failed: 0,
      completed_at: DateTime.utc_now()
    }
    |> Repo.insert!(prefix: target.schema_name)

    platform_conn("/#{review_id}/apply", target, %{"plan_digest" => digest})
    |> promotions()
  end
end
