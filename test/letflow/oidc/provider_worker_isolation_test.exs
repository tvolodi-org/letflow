defmodule Letflow.Oidc.ProviderWorkerIsolationTest do
  @moduledoc """
  T-4559: the OIDC provider worker of a test must not outlive that test.

  A test that verifies a token against `Letflow.Support.MockOidcProvider` starts a
  REAL `Oidcc.ProviderConfiguration.Worker` for the token's realm (the trust gate
  `Letflow.Oidc.ProviderRegistry.ensure_started/1` every verification goes through).
  The worker keeps the issuer URL it was configured with and reloads the discovery
  document on a timer -- with a random 1-30 s backoff after a failure, and FOREVER:
  nothing stops it while the tenant lives.

  So a worker that outlives its test keeps asking a port that no longer serves, and
  the OS hands that port to the NEXT test's listener. The CI run of 14 Dec 2026
  (49324350790) saw exactly that: `service_task_dispatcher_test.exs:227` received
  `GET /realms/stk-a-.../.well-known/openid-configuration` on its own webhook test
  server -- a discovery request of a test that had ended minutes earlier.

  The test below is the regression proof. It is ONE test, because ExUnit shuffles
  the tests of a module -- a proof spread over two tests would depend on an order
  ExUnit does not keep. The check itself runs in an `on_exit/1` callback registered
  BEFORE the stub starts: ExUnit runs the `on_exit` callbacks in the reverse order
  of their registration, so the check runs AFTER the stub's own cleanup -- the stub
  is gone and its port is free, which is exactly the state the leaked loader was
  found in.

  The check forces the reload itself (a cast to the loader's registered name), so
  the proof does not depend on the backoff's random delay: a live loader answers the
  cast with a discovery request at once, a stopped one does not answer at all.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Oidc.ProviderRegistry
  alias Letflow.Support.MockOidcProvider

  @port_key :oidc_provider_worker_isolation_port

  test "the loader of a finished test does not reach the next server on the stub's port" do
    realm = "iso-#{Ecto.UUID.generate()}"

    # Registered FIRST, so it runs LAST (ExUnit runs the on_exit callbacks in
    # reverse order of registration): by then the stub's own cleanup has run.
    on_exit(fn -> assert_no_request_on_the_reused_port(realm) end)

    %{base_url: base_url} = MockOidcProvider.start([realm])

    original = Application.fetch_env!(:letflow, :oidc)
    Application.put_env(:letflow, :oidc, Keyword.merge(original, keycloak_base_url: base_url))

    on_exit(fn -> Application.put_env(:letflow, :oidc, original) end)

    Letflow.TenantFixture.provisioned_tenant!(
      slug_prefix: "oidc-iso",
      idp_realm_id: realm,
      oidc_mode: :enabled
    )

    # The trust gate every OIDC verification goes through: it starts the loader
    # for the realm (the issuer it is configured with is the stub's base URL).
    assert {:ok, provider_ref} = ProviderRegistry.ensure_started(realm)

    assert [{pid, _value}] = Registry.lookup(Letflow.Registry, {:oidc_provider, realm})
    assert Process.alive?(pid)

    # The loader has the stub's discovery document in hand, so the check below
    # finds an idle loader and not one that is still loading.
    assert wait_for_configuration(provider_ref)

    Application.put_env(:letflow, @port_key, port_of(base_url))
  end

  # Runs after the stub's cleanup: the stub is gone, its port is free, and the
  # loader of the finished test must be gone with it.
  defp assert_no_request_on_the_reused_port(realm) do
    port = Application.fetch_env!(:letflow, @port_key)
    Application.delete_env(:letflow, @port_key)

    listen_socket = listen_on(port)
    owner = self()

    # Unlinked on purpose: this callback runs in the ExUnit on_exit handler, and
    # a killed linked process would take that handler (and the test's verdict)
    # down with it.
    acceptor =
      spawn(fn ->
        case :gen_tcp.accept(listen_socket, 1_000) do
          {:ok, client_socket} ->
            send(owner, {:port_reuse_request, read_request_line(client_socket)})
            :gen_tcp.close(client_socket)

          _other ->
            :ok
        end
      end)

    try do
      # A cast to a name that is registered no more is a no-op; to a live loader
      # it makes it reload the discovery document NOW -- against this server,
      # which took the stub's port over.
      GenServer.cast(ProviderRegistry.via_name(realm), :refresh_configuration)

      refute_receive {:port_reuse_request, _request}, 300

      # And the loader itself is gone with the stub that served it.
      assert Registry.lookup(Letflow.Registry, {:oidc_provider, realm}) == []
    after
      Process.exit(acceptor, :kill)
      :gen_tcp.close(listen_socket)
    end
  end

  # The port of the stub is free once the stub is gone; a listener takes it over
  # with SO_REUSEADDR (the stub's own accepted connections leave TIME_WAIT
  # sockets on that port). The retry covers the one case the OS can still refuse:
  # another process took the port in between.
  defp port_of(base_url) do
    [port] = Regex.run(~r/:(\d+)$/, base_url, capture: :all_but_first)
    String.to_integer(port)
  end

  defp listen_on(port, attempts \\ 5) do
    case :gen_tcp.listen(port, [:binary, packet: :raw, active: false, reuseaddr: true]) do
      {:ok, listen_socket} ->
        listen_socket

      {:error, :eaddrinuse} when attempts > 0 ->
        Process.sleep(100)
        listen_on(port, attempts - 1)

      {:error, reason} ->
        raise "could not take the stub's port #{port} over: #{inspect(reason)}"
    end
  end

  defp wait_for_configuration(provider_ref, attempts \\ 100) do
    case Oidcc.ProviderConfiguration.Worker.get_provider_configuration(provider_ref) do
      nil when attempts > 0 ->
        Process.sleep(20)
        wait_for_configuration(provider_ref, attempts - 1)

      configuration ->
        configuration
    end
  end

  defp read_request_line(socket, acc \\ "") do
    if String.contains?(acc, "\r\n") do
      [request_line | _rest] = String.split(acc, "\r\n", parts: 2)
      request_line
    else
      case :gen_tcp.recv(socket, 0, 5_000) do
        {:ok, chunk} -> read_request_line(socket, acc <> chunk)
        {:error, _reason} -> acc
      end
    end
  end
end
