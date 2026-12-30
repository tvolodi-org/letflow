defmodule Letflow.Routers.PublicReadAbuseTest do
  @moduledoc """
  T-5450 (audit T-5436, findings 19 and 20): the attacker's requests against
  `Letflow.Routers.PublicReadHandles` and `/api/public`.

  `async: false`: the rate-limit buckets and the application config are shared.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  import Plug.Test
  import Plug.Conn

  alias Letflow.PublicReadFixtureSupport, as: Fixture
  alias Letflow.PublicRead.Handle
  alias Letflow.Repo

  @proxy {10, 1, 2, 3}

  defp issue_call(tenant_id, path, body) do
    conn(:post, path, body)
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t5450")
    |> Letflow.Routers.PublicReadHandles.call(Letflow.Routers.PublicReadHandles.init([]))
  end

  defp public(path, visitor) do
    conn(:get, path)
    |> Map.put(:remote_ip, @proxy)
    |> put_req_header("x-real-ip", visitor)
    |> Letflow.Router.call(Letflow.Router.init([]))
  end

  describe "19: a malformed expiry and revocation" do
    setup do
      %{tenant_id: tenant_id, schema_name: schema} = Fixture.provision_tenant!()
      resource = Fixture.insert_resource!(schema, %{publishable: true})
      {:ok, tenant_id: tenant_id, resource_id: resource.id}
    end

    test "a malformed expires_at is 422 and makes no handle", ctx do
      for bad <- ["2026-13-45", "next week", "2030-01-01T00:00:00", 1_900_000_000, %{}] do
        conn =
          issue_call(ctx.tenant_id, "/", %{
            "kind" => Fixture.kind(),
            "resource_id" => ctx.resource_id,
            "expires_at" => bad
          })

        assert conn.status == 422, "accepted #{inspect(bad)}"
      end

      assert Repo.all(from(h in Handle, where: h.tenant_id == ^ctx.tenant_id)) == []
    end

    test "a revoked link stops resolving; another tenant cannot revoke it", ctx do
      handle = Fixture.issue_handle!(ctx.tenant_id, ctx.resource_id)
      path = "/api/public/#{Fixture.kind()}/#{handle}"
      other = Fixture.provision_tenant!()

      assert public(path, "198.51.100.1").status == 200
      assert issue_call(other.tenant_id, "/revoke", %{"handle" => handle}).status == 404
      assert public(path, "198.51.100.1").status == 200

      assert issue_call(ctx.tenant_id, "/revoke", %{"handle" => handle}).status == 204
      assert public(path, "198.51.100.1").status == 404
      assert issue_call(ctx.tenant_id, "/revoke", %{"handle" => handle}).status == 204
      assert issue_call(ctx.tenant_id, "/revoke", %{}).status == 422
    end
  end

  describe "20: one client cannot use up everybody's limit" do
    setup do
      for {key, value} <- [
            {Letflow.Plugs.ClientIp, [trusted_proxies: [{{10, 0, 0, 0}, 8}]]},
            {Letflow.Plugs.PublicReadRateLimit,
             [
               global_capacity: 8,
               global_refill_per_sec: 0,
               ip_capacity: 3,
               ip_refill_per_sec: 0
             ]}
          ] do
        previous = Application.get_env(:letflow, key)
        Application.put_env(:letflow, key, value)

        on_exit(fn ->
          if previous,
            do: Application.put_env(:letflow, key, previous),
            else: Application.delete_env(:letflow, key)
        end)
      end

      :ets.delete_all_objects(:letflow_public_read_rate_limit)
      on_exit(fn -> :ets.delete_all_objects(:letflow_public_read_rate_limit) end)
      :ok
    end

    test "behind the proxy the flooding visitor is limited and the next visitor is not" do
      path = "/api/public/no-such-kind/x"

      statuses = for _ <- 1..30, do: public(path, "203.0.113.5").status
      assert Enum.count(statuses, &(&1 == 404)) == 3
      assert Enum.count(statuses, &(&1 == 429)) == 27

      assert public(path, "203.0.113.6").status == 404
    end
  end
end
