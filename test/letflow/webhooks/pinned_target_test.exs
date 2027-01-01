defmodule Letflow.Webhooks.PinnedTargetTest do
  @moduledoc """
  T-5450 (audit T-5436, finding 18, DNS rebinding): `Letflow.Webhooks.PinnedTarget` makes `:httpc`
  connect to the checked address while TLS still verifies the certificate of the NAME. Proven
  against a real local TLS server; no DNS answer exists for the name used here.
  """

  use ExUnit.Case, async: false

  alias Letflow.Webhooks.PinnedTarget

  @name "hooks.t5450.invalid"

  setup_all do
    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, _} = Application.ensure_all_started(:ssl)

    san = {:Extension, {2, 5, 29, 17}, false, [dNSName: String.to_charlist(@name)]}
    key = [key: {:namedCurve, :secp256r1}, digest: :sha256]

    %{server_config: server, client_config: client} =
      :public_key.pkix_test_data(%{
        server_chain: %{root: key, intermediates: [], peer: [extensions: [san]] ++ key},
        client_chain: %{root: key, intermediates: [], peer: key}
      })

    {:ok, server: server, cacerts: client[:cacerts]}
  end

  defp serve(server) do
    {:ok, listen} =
      :ssl.listen(
        0,
        server ++ [active: false, mode: :binary, reuseaddr: true, ip: {127, 0, 0, 1}]
      )

    {:ok, {_, port}} = :ssl.sockname(listen)
    test = self()

    spawn_link(fn ->
      with {:ok, socket} <- :ssl.transport_accept(listen, 5_000),
           {:ok, socket} <- :ssl.handshake(socket, 5_000),
           {:ok, request} <- :ssl.recv(socket, 0, 5_000) do
        send(test, {:request, request})
        :ssl.send(socket, "HTTP/1.1 200 OK\r\ncontent-length: 0\r\nconnection: close\r\n\r\n")
        :ssl.close(socket)
      end

      :ssl.close(listen)
    end)

    port
  end

  defp post(url, cacerts) do
    {pinned, headers, [ssl: ssl]} = PinnedTarget.build(url, {127, 0, 0, 1})
    ssl = Keyword.put(ssl, :cacerts, cacerts)

    :httpc.request(
      :post,
      {pinned, headers, ~c"application/json", "{}"},
      [timeout: 5_000, autoredirect: false, ssl: ssl],
      body_format: :binary
    )
  end

  test "connects to the pinned address, sends the name as Host and verifies it", ctx do
    port = serve(ctx.server)

    assert {:ok, {{_, 200, _}, _, _}} = post("https://#{@name}:#{port}/p?a=1", ctx.cacerts)

    assert_receive {:request, request}, 5_000
    assert request =~ "POST /p?a=1 HTTP/1.1"
    assert String.downcase(request) =~ "host: #{@name}:#{port}"
  end

  @tag :capture_log
  test "a certificate of another name is refused", ctx do
    port = serve(ctx.server)

    assert {:error, {:failed_connect, _}} =
             post("https://other.t5450.invalid:#{port}/p", ctx.cacerts)
  end

  test "the verification options and the URL" do
    {url, _headers, [ssl: ssl]} = PinnedTarget.build("https://#{@name}/p", {203, 0, 113, 9})
    assert url == ~c"https://203.0.113.9/p"
    assert ssl[:verify] == :verify_peer
    assert ssl[:server_name_indication] == String.to_charlist(@name)

    assert PinnedTarget.build("https://203.0.113.9/p", {203, 0, 113, 9}) ==
             {~c"https://203.0.113.9/p", [], []}
  end
end
