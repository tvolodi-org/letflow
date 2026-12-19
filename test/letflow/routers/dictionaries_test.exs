defmodule Letflow.Routers.DictionariesTest do
  @moduledoc """
  T-4745 -- `Letflow.Routers.Dictionaries` through its own `call/2`.
  R-1 list and read, R-2 create/update/hide, R-3 system read-only (409), R-4 refusals, R-5 no permission
  (403) and `all` needs the permission, R-6 cross-tenant (404 for the other tenant's value).
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.Api.Scope.Grants
  alias Letflow.SodSupport, as: S

  @opts Letflow.Routers.Dictionaries.init([])
  @keys ~w(active code dictionary names origin sort version)
  @names %{"kk" => "Қ", "ru" => "Р", "en" => "E"}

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
    |> assign(:trace_id, "t4745")
    |> Letflow.Routers.Dictionaries.call(@opts)
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)

  test "R-1 list answers exactly the contract keys; a value is read by code" do
    t = S.tenant!()
    conn = call(:get, "/countries", t, role: "STOREKEEPER")
    assert conn.status == 200
    %{"items" => [first | _] = items} = json(conn)
    assert Enum.sort(Map.keys(first)) == @keys
    assert %{"code" => "KZ", "origin" => "system", "version" => 1} = first
    assert length(items) > 50

    one = call(:get, "/legal_document_types/passport", t, role: "STOREKEEPER")
    assert one.status == 200
    assert %{"names" => %{"en" => "Passport of a citizen"}} = json(one)
    assert call(:get, "/countries/NOPE", t).status == 404
    assert call(:get, "/nope", t).status == 404
  end

  test "R-2 create, update and hide a tenant value; the list and the read follow" do
    t = S.tenant!()
    c = call(:post, "/countries", t, body: %{"code" => "ZZ", "names" => @names, "sort" => 7})
    assert c.status == 201
    assert %{"code" => "ZZ", "origin" => "tenant", "version" => nil} = json(c)

    u = call(:put, "/countries/ZZ", t, body: %{"active" => false})
    assert u.status == 200

    %{"items" => active} = json(call(:get, "/countries", t))
    refute Enum.any?(active, &(&1["code"] == "ZZ"))
    %{"items" => all} = json(call(:get, "/countries?all=true", t))
    assert Enum.any?(all, &(&1["code"] == "ZZ"))
    assert %{"active" => false} = json(call(:get, "/countries/ZZ", t, role: "STOREKEEPER"))
  end

  test "R-3 a system value is never writable: 409 with a clear code" do
    t = S.tenant!()
    conn = call(:put, "/countries/KZ", t, body: %{"active" => false})
    assert conn.status == 409
    assert conn.resp_body =~ "system_value_read_only"
    assert %{"active" => true} = json(call(:get, "/countries/KZ", t))
  end

  test "R-4 refusals: 422 names the field, unknown dictionary or code is 404" do
    t = S.tenant!()
    bad = call(:post, "/countries", t, body: %{"code" => "a b", "names" => @names})
    assert bad.status == 422
    assert %{"detail" => "value_code_invalid", "field" => "code"} = json(bad)
    assert call(:post, "/countries", t, body: %{"code" => "KZ", "names" => @names}).status == 422
    assert call(:post, "/nope", t, body: %{"code" => "a", "names" => @names}).status == 404
    assert call(:put, "/countries/NOPE", t, body: %{"sort" => 1}).status == 404
  end

  test "R-5 no permission is the uniform 403; all needs the permission" do
    t = S.tenant!()

    for role <- ["TENANT_AUDITOR", "STOREKEEPER", "PROCESS_DESIGNER"] do
      assert call(:post, "/countries", t, role: role, body: %{"code" => "q1", "names" => @names}).status ==
               403

      assert call(:put, "/countries/q1", t, role: role, body: %{"sort" => 1}).status == 403
      assert call(:get, "/countries?all=true", t, role: role).status == 403
      assert call(:get, "/countries", t, role: role).status == 200
    end

    assert call(:get, "/countries/q1", t).status == 404
  end

  test "R-6 cross-tenant: a value of tenant A answers 404 for tenant B and is not listed" do
    a = S.tenant!()
    b = S.tenant!()

    assert call(:post, "/countries", a, body: %{"code" => "onlya", "names" => @names}).status ==
             201

    assert call(:get, "/countries/onlya", a).status == 200
    assert call(:get, "/countries/onlya", b).status == 404
    assert call(:put, "/countries/onlya", b, body: %{"sort" => 1}).status == 404
    %{"items" => items} = json(call(:get, "/countries?all=true", b))
    refute Enum.any?(items, &(&1["code"] == "onlya"))
  end

  test "R-7 usage: the shape, the countries of the system values, 404 and 403" do
    t = S.tenant!()
    conn = call(:get, "/usage/countries", t)
    assert conn.status == 200
    assert %{"fields" => fields, "countries" => countries} = json(conn)
    assert is_list(fields)
    assert "KZ" in countries

    assert %{"fields" => _, "countries" => []} =
             json(call(:get, "/usage/legal_document_types", t))

    assert call(:get, "/usage/nope", t).status == 404
    assert call(:get, "/usage/countries", t, role: "STOREKEEPER").status == 403
  end
end
