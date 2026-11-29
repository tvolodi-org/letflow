defmodule Letflow.Plugs.AuthOutageTest do
  @moduledoc """
  T-3204: a database outage (or a signing-key cache that cannot be filled) is an
  infrastructure failure, answered 503 with `Retry-After`, never the 401 that makes the web
  app sign the user out. 401 stays for a token that is really invalid. The outage is faked
  with `Letflow.Test.DeadRepo`: the real connection error from a real repo.

  `async: false`: swaps `:oidc` application config and empties the node-global limiter table.
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureLog
  import Plug.Conn
  import Plug.Test

  alias Letflow.Identity.Tenant
  alias Letflow.Oidc.ProviderRegistry
  alias Letflow.Oidc.TokenVerifier.Oidcc
  alias Letflow.Plugs.AuthAttemptLimit, as: Limiter
  alias Letflow.Plugs.AuthAttemptLimit.Bucket
  alias Letflow.Plugs.AuthPipeline
  alias Letflow.Plugs.TenantStatus
  alias Letflow.Test.DeadRepo
  alias Letflow.TenantSlugFixture

  @route "/api/v1/identity/tokens"

  setup do
    original_oidc = Application.fetch_env!(:letflow, :oidc)
    original_limit = Application.fetch_env(:letflow, Limiter)
    Bucket.reset()

    Application.put_env(:letflow, Limiter,
      failure_capacity: 2,
      failure_refill_per_sec: 0.0001,
      request_capacity: 3,
      request_refill_per_sec: 0.0001,
      max_keys: 100_000,
      sweep_interval_ms: 30_000
    )

    on_exit(fn ->
      Application.put_env(:letflow, :oidc, original_oidc)
      Bucket.reset()

      case original_limit do
        {:ok, v} -> Application.put_env(:letflow, Limiter, v)
        :error -> Application.delete_env(:letflow, Limiter)
      end
    end)

    :ok
  end

  defp use_real_verifier do
    # Port 1: no identity provider answers, so a realm's key cache can never be filled.
    config = Application.fetch_env!(:letflow, :oidc)

    Application.put_env(
      :letflow,
      :oidc,
      Keyword.merge(config,
        token_verifier: Oidcc,
        keycloak_base_url: "http://127.0.0.1:1",
        allow_unsafe_http: true
      )
    )
  end

  defp jwt_for(realm) do
    jwk = JOSE.JWK.generate_key({:rsa, 2048})
    now = System.system_time(:second)

    claims = %{
      "iss" => "http://127.0.0.1:1/realms/#{realm}",
      "sub" => "outage-subject",
      "aud" => "letflow-web",
      "exp" => now + 300,
      "iat" => now
    }

    {_, token} =
      jwk
      |> JOSE.JWT.sign(%{"alg" => "RS256"}, JOSE.JWT.from_map(claims))
      |> JOSE.JWS.compact()

    token
  end

  defp insert_tenant!(realm) do
    %Tenant{}
    |> Tenant.create_changeset(
      %{
        slug: TenantSlugFixture.unique_slug("t3204"),
        display_name: "T-3204 outage tenant",
        idp_realm_id: realm
      },
      :enabled
    )
    |> Repo.insert!()
  end

  defp bearer_conn(token, headers \\ []) do
    Enum.reduce([{"authorization", "Bearer " <> token} | headers], conn(:get, "/x"), fn
      {k, v}, acc -> put_req_header(acc, k, v)
    end)
  end

  defp pipeline(conn), do: AuthPipeline.call(conn, AuthPipeline.init([]))

  defp router_get(token) do
    conn(:get, @route)
    |> put_req_header("authorization", "Bearer " <> token)
    |> Map.put(:remote_ip, {203, 0, 113, 77})
    |> Letflow.Router.call(Letflow.Router.init([]))
  end

  defp assert_retryable_503(conn) do
    assert conn.status == 503
    assert conn.halted
    assert [retry_after] = get_resp_header(conn, "retry-after")
    assert String.to_integer(retry_after) > 0

    body = Jason.decode!(conn.resp_body)
    assert body["status"] == 503
    assert body["type"] =~ "service-unavailable"
    refute conn.resp_body =~ "invalid or expired"
    refute conn.resp_body =~ "ConnectionError"
    body
  end

  describe "real token verifier" do
    test "a database outage during the trust lookup is :unavailable, not a verify failure" do
      use_real_verifier()
      token = jwt_for(TenantSlugFixture.unique_realm("t3204-db"))

      capture_log(fn ->
        assert {:error, {:unavailable, DBConnection.ConnectionError}} =
                 DeadRepo.with_outage(fn -> Oidcc.verify_bearer_token(token) end)
      end)
    end

    test "a trusted realm whose signing keys cannot be loaded is :unavailable" do
      use_real_verifier()
      realm = TenantSlugFixture.unique_realm("t3204-nokeys")
      insert_tenant!(realm)
      on_exit(fn -> ProviderRegistry.stop(realm) end)

      capture_log(fn ->
        assert {:error, {:unavailable, :provider_not_ready}} =
                 Oidcc.verify_bearer_token(jwt_for(realm))
      end)
    end

    test "the router answers 503 with Retry-After and a trace id during an outage" do
      use_real_verifier()
      token = jwt_for(TenantSlugFixture.unique_realm("t3204-router"))

      capture_log(fn ->
        body = assert_retryable_503(DeadRepo.with_outage(fn -> router_get(token) end))
        assert byte_size(body["trace_id"]) > 0
      end)
    end

    test "outage answers spend nothing from the failed-credential limit (no 429)" do
      use_real_verifier()
      token = jwt_for(TenantSlugFixture.unique_realm("t3204-limit"))

      capture_log(fn ->
        statuses =
          DeadRepo.with_outage(fn -> for _ <- 1..4, do: router_get(token).status end)

        assert statuses == [503, 503, 503, 503]
      end)
    end

    test "a missing keys answer is a 503 through the pipeline" do
      use_real_verifier()
      realm = TenantSlugFixture.unique_realm("t3204-nokeys-pipe")
      insert_tenant!(realm)
      on_exit(fn -> ProviderRegistry.stop(realm) end)

      capture_log(fn -> assert_retryable_503(pipeline(bearer_conn(jwt_for(realm)))) end)
    end

    test "a really invalid token stays 401: unknown realm, and not a JWT at all" do
      use_real_verifier()

      capture_log(fn ->
        for token <- [jwt_for(TenantSlugFixture.unique_realm("t3204-unknown")), "garbage"] do
          conn = pipeline(bearer_conn(token))
          assert conn.status == 401
          assert Jason.decode!(conn.resp_body)["detail"] == "invalid or expired bearer token"
        end
      end)
    end
  end

  describe "database outage after verification" do
    test "OIDC branch: the tenant lookup failing is a 503, not a crash or a 401" do
      capture_log(fn ->
        assert_retryable_503(
          DeadRepo.with_outage(fn -> pipeline(bearer_conn("valid-test-token")) end)
        )
      end)
    end

    test "API-token branch: the tenant lookup failing is a 503" do
      capture_log(fn ->
        conn = bearer_conn("lf_tok_whatever", [{"x-tenant-slug", "any-tenant"}])
        assert_retryable_503(DeadRepo.with_outage(fn -> pipeline(conn) end))
      end)
    end

    test "TenantStatus: the status lookup failing is a 503 (still fail-closed)" do
      conn =
        conn(:get, "/x")
        |> assign(:auth_context, %{tenant_id: Ecto.UUID.generate(), roles: []})

      capture_log(fn ->
        assert_retryable_503(
          DeadRepo.with_outage(fn -> TenantStatus.call(conn, TenantStatus.init([])) end)
        )
      end)
    end

    test "the log line names only the step and the failure class, never the token" do
      log =
        capture_log(fn ->
          DeadRepo.with_outage(fn ->
            pipeline(bearer_conn("lf_tok_secretcanary", [{"x-tenant-slug", "any-tenant"}]))
          end)
        end)

      assert log =~ "auth_dependency_unavailable"
      refute log =~ "secretcanary"
    end
  end
end
