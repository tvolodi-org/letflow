defmodule Letflow.Webhooks.PinnedTarget do
  @moduledoc """
  Turns a checked `target_url` and the address the SSRF check judged into the pieces of an
  `:httpc` request that connects to THAT address (no second DNS lookup, so no rebinding):

  * the URL carries the IP address in place of the host name;
  * the `Host` header carries the original name;
  * for https the TLS client asks for and verifies the certificate of the original name.

  `connection: close` keeps `:httpc` from reusing a connection that was verified for another
  name on the same address. With no address (`nil`) or an IP-literal URL nothing is rewritten.
  """

  @spec build(String.t(), :inet.ip_address() | nil) ::
          {charlist(), [{charlist(), charlist()}], keyword()}
  def build(url, address) do
    uri = URI.parse(url)

    if address == nil or ip_literal?(uri.host) do
      {String.to_charlist(url), [], []}
    else
      pinned = %{uri | host: to_string(:inet.ntoa(address)), authority: nil}

      {pinned |> URI.to_string() |> String.to_charlist(),
       [{~c"host", String.to_charlist(host_header(uri))}, {~c"connection", ~c"close"}],
       tls_options(uri)}
    end
  end

  @doc false
  @spec tls_options(URI.t()) :: keyword()
  def tls_options(%URI{scheme: "https", host: host}) do
    [
      ssl:
        :httpc.ssl_verify_host_options(true) ++
          [server_name_indication: String.to_charlist(host)]
    ]
  end

  def tls_options(_uri), do: []

  defp ip_literal?(host) when is_binary(host),
    do: match?({:ok, _}, :inet.parse_address(String.to_charlist(host)))

  defp ip_literal?(_host), do: false

  defp host_header(%URI{host: host, port: port, scheme: scheme}) do
    if port == URI.default_port(scheme), do: host, else: "#{host}:#{port}"
  end
end
