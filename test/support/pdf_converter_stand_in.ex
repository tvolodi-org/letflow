defmodule Letflow.PdfConverterStandIn do
  @moduledoc """
  T-5472: a stand-in for the Word-to-PDF converter service and the switch of its client, for tests
  of the print routes. `serve!/1` starts it on a free local port; `switch_on!/2` turns the client on
  for the test that calls it (the setting is application-wide, so the test must be `async: false`)
  and turns it off again on exit. Every request it gets is sent to the test as `{:converted, body}`.
  """
  @behaviour Plug

  import ExUnit.Callbacks, only: [start_supervised!: 1, on_exit: 1]
  import Plug.Conn

  alias Letflow.Documents.PdfConverter

  @pdf "%PDF-1.7 stand-in"

  def pdf, do: @pdf

  @doc "Starts the stand-in in `mode` (`:pdf`, `:refuses`, `:html`, `:slow`, `:held`)."
  def serve!(mode) do
    server =
      start_supervised!(
        Supervisor.child_spec(
          {Bandit,
           plug: {__MODULE__, {self(), mode}}, ip: {127, 0, 0, 1}, port: 0, startup_log: false},
          id: {__MODULE__, mode, System.unique_integer()}
        )
      )

    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    "http://127.0.0.1:#{port}"
  end

  @doc "Turns the client on, pointed at `url`, until the test ends."
  def switch_on!(url, extra \\ []) do
    before = Application.get_env(:letflow, PdfConverter, [])

    Application.put_env(
      :letflow,
      PdfConverter,
      Keyword.merge([enabled: true, url: url, timeout_ms: 10_000], extra)
    )

    on_exit(fn -> Application.put_env(:letflow, PdfConverter, before) end)
    :ok
  end

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, {test, mode}) do
    {:ok, body, conn} = read_body(conn, length: 10_000_000)
    send(test, {:converted, body})
    answer(conn, mode, test)
  end

  defp answer(conn, :pdf, _test), do: send_resp(conn, 200, @pdf)
  defp answer(conn, :refuses, _test), do: send_resp(conn, 503, "busy")
  defp answer(conn, :html, _test), do: send_resp(conn, 200, "<html></html>")

  defp answer(conn, :slow, _test) do
    Process.sleep(2_000)
    send_resp(conn, 200, @pdf)
  end

  defp answer(conn, :held, test) do
    send(test, {:held, self()})

    receive do
      :release -> send_resp(conn, 200, @pdf)
    end
  end
end
