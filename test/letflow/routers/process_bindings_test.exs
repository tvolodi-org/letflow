defmodule Letflow.Routers.ProcessBindingsTest do
  @moduledoc """
  T-4861 (process binding B2) -- `Letflow.Routers.ProcessBindings` through its own `call/2`.
  P-1 bind, list and unbind, P-2 uniform 403 (no permission, non-interactive credential), P-3 the
  body must be an object (INV-8), P-4 unknown key and unknown copy answer 404 (INV-5), P-5 fixed 422
  codes, P-6 cross-tenant (INV-10), P-7 bind and unbind each write the row and one audit entry.
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.Api.Scope.Grants
  alias Letflow.Audit.Entry
  alias Letflow.Definitions.{ProcessDefinition, ProcessDefinitionBinding}
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S

  @opts Letflow.Routers.ProcessBindings.init([])
  @key "process_bindings_router_standard"
  @writes [%{"module" => "stock", "handler" => "post", "args" => %{}}]

  defp wide(uid, role),
    do: %Grants{
      user_id: uid,
      rows_by_role: %{role => [%{principal_type: :group, tenant_wide: true, scope_node_id: nil}]}
    }

  defp call(method, path, t, opts \\ []) do
    uid = Ecto.UUID.generate()
    role = Keyword.get(opts, :role, "TENANT_ADMIN")

    auth = %{
      user_id: uid,
      tenant_id: t.tenant_id,
      roles: [role],
      credential: Keyword.get(opts, :credential, :oidc),
      scope_grants: wide(uid, role)
    }

    conn(method, path)
    |> Map.put(:body_params, Keyword.get(opts, :body, %{}))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, auth)
    |> assign(:trace_id, "t4861")
    |> Letflow.Routers.ProcessBindings.call(@opts)
  end

  defp graph(writes) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "post",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"module_writes" => writes}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => []
    }
  end

  defp insert_def!(prefix, name, graph, attrs \\ %{}) do
    base = %{
      name: name,
      version: "1",
      status: :active,
      graph: graph,
      created_by: Ecto.UUID.generate()
    }

    %ProcessDefinition{}
    |> Ecto.Changeset.change(Map.merge(base, attrs))
    |> Repo.insert!(prefix: prefix)
  end

  defp setup_tenant!(copy_writes \\ @writes) do
    t = S.tenant!()

    insert_def!(t.schema_name, @key, graph(@writes), %{
      owner_module: "stock",
      owner_module_version: "1.0.0",
      owner_manifest_hash: String.duplicate("a", 64),
      owner_body_hash: String.duplicate("b", 64)
    })

    copy = insert_def!(t.schema_name, "my-copy", graph(copy_writes))
    Map.put(t, :copy, copy)
  end

  defp put_body(t, extra \\ %{}),
    do:
      Map.merge(
        %{"definition_id" => t.copy.id, "based_on_version" => 1, "reason" => "own approver"},
        extra
      )

  defp items(t), do: Jason.decode!(call(:get, "/", t).resp_body)["items"]
  defp rows(t), do: Repo.all(ProcessDefinitionBinding, prefix: t.schema_name)

  defp audits(t),
    do:
      Entry
      |> Repo.all(prefix: t.schema_name)
      |> Enum.filter(&(&1.action == "process_binding_changed"))

  test "P-1 bind, list and unbind; the item carries exactly the contract keys" do
    t = setup_tenant!()
    assert items(t) == []

    conn = call(:put, "/#{@key}", t, body: put_body(t))
    assert conn.status == 200
    saved = Jason.decode!(conn.resp_body)

    assert saved |> Map.keys() |> Enum.sort() ==
             ~w(based_on_key based_on_version changed_at changed_by definition_id reason standard_key)

    assert %{"standard_key" => @key, "definition_id" => id} = saved
    assert id == t.copy.id
    assert [%{"standard_key" => @key}] = items(t)

    conn = call(:delete, "/#{@key}", t)
    assert conn.status == 200
    assert items(t) == []
    assert rows(t) == []
  end

  test "P-2 a caller without the permission, or a non-interactive credential, gets the uniform 403" do
    t = setup_tenant!()

    for role <- ["TENANT_AUDITOR", "STOREKEEPER", "PROCESS_DESIGNER"],
        {m, p} <- [{:get, "/"}, {:put, "/#{@key}"}, {:delete, "/#{@key}"}] do
      conn = call(m, p, t, role: role, body: put_body(t))
      assert conn.status == 403, "#{role} #{m}"
    end

    assert call(:get, "/", t, credential: :api_key).status == 403
    assert call(:put, "/#{@key}", t, credential: :api_key, body: put_body(t)).status == 403
    assert rows(t) == []
  end

  test "P-3 a body that is not an object is refused 422 and writes nothing (INV-8)" do
    t = setup_tenant!()

    for bad <- [[1], "x", nil, 5] do
      conn = call(:put, "/#{@key}", t, body: bad)
      assert conn.status == 422
      assert %{"detail" => "invalid_body"} = Jason.decode!(conn.resp_body)
    end

    conn = call(:put, "/#{@key}", t, body: %{"_json" => [1]})
    assert conn.status == 422
    assert rows(t) == []
  end

  test "P-4 an unknown key, an unknown copy and an unbound key answer 404" do
    t = setup_tenant!()
    assert call(:put, "/no_such_key", t, body: put_body(t)).status == 404

    unknown_copy = put_body(t, %{"definition_id" => Ecto.UUID.generate()})
    assert call(:put, "/#{@key}", t, body: unknown_copy).status == 404

    assert call(:put, "/#{@key}", t, body: put_body(t, %{"definition_id" => "not-a-uuid"})).status ==
             404

    assert call(:delete, "/#{@key}", t).status == 404
    assert call(:delete, "/no_such_key", t).status == 404
    assert rows(t) == []
  end

  test "P-5 fixed 422 codes: invalid_reason, locked_node_changed, copy_not_of_this_key" do
    t = setup_tenant!()

    for reason <- ["", nil, String.duplicate("x", 2001)] do
      conn = call(:put, "/#{@key}", t, body: put_body(t, %{"reason" => reason}))
      assert conn.status == 422
      assert %{"detail" => "invalid_reason"} = Jason.decode!(conn.resp_body)
    end

    changed = setup_tenant!([%{"module" => "stock", "handler" => "other", "args" => %{}}])
    conn = call(:put, "/#{@key}", changed, body: put_body(changed))
    assert conn.status == 422
    assert %{"detail" => "locked_node_changed"} = Jason.decode!(conn.resp_body)

    standard = Repo.get_by!(ProcessDefinition, [name: @key], prefix: t.schema_name)
    conn = call(:put, "/#{@key}", t, body: put_body(t, %{"definition_id" => standard.id}))
    assert conn.status == 422
    assert %{"detail" => "copy_not_of_this_key"} = Jason.decode!(conn.resp_body)

    assert rows(t) == [] and rows(changed) == []
  end

  test "P-6 cross-tenant: a copy of another tenant is unknown here, and a bind stays in its own schema" do
    t = setup_tenant!()
    other = setup_tenant!()

    foreign = put_body(t, %{"definition_id" => other.copy.id})
    assert call(:put, "/#{@key}", t, body: foreign).status == 404
    assert call(:get, "/#{other.tenant_id}", t).status in [404, 403]

    assert call(:put, "/#{@key}", other, body: put_body(other)).status == 200
    assert items(t) == []
    assert [%{"definition_id" => id}] = items(other)
    assert id == other.copy.id
  end

  test "P-7 bind and unbind each write the row and exactly one audit entry; a refused bind writes none" do
    t = setup_tenant!()
    assert call(:put, "/#{@key}", t, body: put_body(t, %{"reason" => ""})).status == 422
    assert rows(t) == [] and audits(t) == []

    assert call(:put, "/#{@key}", t, body: put_body(t)).status == 200
    assert length(rows(t)) == 1 and length(audits(t)) == 1

    assert call(:delete, "/#{@key}", t).status == 200
    assert rows(t) == [] and length(audits(t)) == 2
  end
end
