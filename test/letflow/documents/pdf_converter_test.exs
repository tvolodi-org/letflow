defmodule Letflow.Documents.PdfConverterTest do
  @moduledoc """
  The client of the separate Word-to-PDF converter (T-5384, decision 0096) against a STAND-IN
  server: it proves the client, not the converter. No database.
  """
  use ExUnit.Case, async: true

  alias Letflow.Documents.{FormTemplate, PdfConverter}

  defmodule StandIn do
    @behaviour Plug
    import Plug.Conn

    def init(opts), do: opts

    def call(conn, {test, mode}) do
      {:ok, body, conn} = read_body(conn, length: 10_000_000)

      send(
        test,
        {:received, conn.method, conn.request_path, get_req_header(conn, "content-type"), body}
      )

      answer(put_private(conn, :test, test), mode)
    end

    defp answer(conn, :pdf), do: send_resp(conn, 200, "%PDF-1.7 stand-in")
    defp answer(conn, :big), do: send_resp(conn, 200, "%PDF-" <> String.duplicate("x", 5_000))
    defp answer(conn, :html), do: send_resp(conn, 200, "<html></html>")
    defp answer(conn, :busy), do: send_resp(conn, 503, "busy")

    defp answer(conn, :redirect),
      do: conn |> put_resp_header("location", "/elsewhere") |> send_resp(302, "")

    # Says which request it holds and answers when told to.
    defp answer(%{private: %{test: test}} = conn, :held) do
      send(test, {:held, self()})

      receive do
        :release -> send_resp(conn, 200, "%PDF-held")
      end
    end

    defp answer(conn, :slow) do
      Process.sleep(2_000)
      send_resp(conn, 200, "%PDF-late")
    end
  end

  setup_all do
    {:ok, template} = FormTemplate.starter("z2")
    %{template: template}
  end

  defp serve(mode), do: serve_as(mode, mode)

  defp serve_as(id, mode) do
    spec =
      {Bandit, plug: {StandIn, {self(), mode}}, ip: {127, 0, 0, 1}, port: 0, startup_log: false}

    {:ok, server} = start_supervised(Supervisor.child_spec(spec, id: id))

    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    "http://127.0.0.1:#{port}"
  end

  defp convert(template, url, config \\ []) do
    PdfConverter.convert_filled("z2", template, %{"number" => "INVENTED-77"}, "ru",
      config: Keyword.merge([enabled: true, url: url, timeout_ms: 5_000], config),
      tenant: unique_tenant()
    )
  end

  defp unique_tenant, do: "tenant-#{System.unique_integer([:positive])}"

  defp convert_for(tenant, template, url) do
    PdfConverter.convert_filled("z2", template, %{}, "ru",
      config: [enabled: true, url: url, timeout_ms: 10_000, max_per_tenant: 1],
      tenant: tenant
    )
  end

  test "a call that names no tenant sends nothing", %{template: template} do
    url = serve(:pdf)

    for opts <- [[], [tenant: nil], [tenant: ""]] do
      assert {:error, :tenant_required} =
               PdfConverter.convert_filled(
                 "z2",
                 template,
                 %{},
                 "ru",
                 [config: [enabled: true, url: url]] ++ opts
               )
    end

    refute_received {:received, _, _, _, _}
  end

  test "one tenant cannot run more than its bound; another tenant still can", %{
    template: template
  } do
    url = serve(:held)
    one = unique_tenant()
    first = Task.async(fn -> convert_for(one, template, url) end)
    assert_receive {:held, first_request}, 5_000

    assert {:error, :busy} = convert_for(one, template, url)

    other = Task.async(fn -> convert_for(unique_tenant(), template, url) end)
    assert_receive {:held, other_request}, 5_000

    send(first_request, :release)
    send(other_request, :release)
    assert {:ok, _} = Task.await(first, 15_000)
    assert {:ok, _} = Task.await(other, 15_000)
  end

  test "a slot is freed after success, after a failure and when the caller dies", %{
    template: template
  } do
    one = unique_tenant()
    assert {:error, {:converter_status, 503}} = convert_for(one, template, serve_as(:a, :busy))

    ok = serve_as(:b, :pdf)
    assert {:ok, _} = convert_for(one, template, ok)
    assert {:ok, _} = convert_for(one, template, ok)

    held = serve_as(:c, :held)
    {caller, monitor} = spawn_monitor(fn -> convert_for(one, template, held) end)
    assert_receive {:held, request}, 5_000
    Process.exit(caller, :kill)
    assert_receive {:DOWN, ^monitor, :process, ^caller, :killed}
    send(request, :release)
    # :global drops the name of a dead process asynchronously.
    assert eventually(fn -> match?({:ok, _}, convert_for(one, template, ok)) end)
  end

  defp eventually(fun, tries \\ 100) do
    fun.() or
      (tries > 0 and
         receive do
         after
           20 -> eventually(fun, tries - 1)
         end)
  end

  test "it is off by default and then sends nothing", %{template: template} do
    refute PdfConverter.enabled?()
    url = serve(:pdf)

    assert {:error, :converter_disabled} =
             PdfConverter.convert_filled("z2", template, %{}, "ru", config: [url: url])

    refute_received {:received, _, _, _, _}
  end

  test "what is sent is the file the fill engine wrote, not the template", %{template: template} do
    url = serve(:pdf)
    assert {:ok, %{docx: docx, pdf: "%PDF-1.7 stand-in"}} = convert(template, url)

    assert_received {:received, "POST", "/forms/libreoffice/convert", [type], body}
    "multipart/form-data; boundary=" <> boundary = type
    assert body =~ ~s(name="files"; filename="document.docx")

    [_, part] = String.split(body, "\r\n\r\n", parts: 2)
    [sent, _] = String.split(part, "\r\n--" <> boundary <> "--", parts: 2)
    assert sent == docx
    refute sent == template

    {:ok, entries} = :zip.unzip(sent, [:memory])
    xml = :proplists.get_value(~c"word/document.xml", entries)
    assert xml =~ "INVENTED-77"
    refute xml =~ "{{"
  end

  test "bytes the fill engine refuses are never sent" do
    url = serve(:pdf)
    assert {:error, [%{code: _} | _]} = convert("not a docx at all", url)
    refute_received {:received, _, _, _, _}
  end

  test "a document over the input limit is not sent", %{template: template} do
    url = serve(:pdf)
    assert {:error, :input_too_large} = convert(template, url, max_input_bytes: 100)
    refute_received {:received, _, _, _, _}
  end

  test "an answer over the output limit is refused", %{template: template} do
    assert {:error, :output_too_large} =
             convert(template, serve(:big), max_output_bytes: 1_000)
  end

  test "a converter that does not answer in time", %{template: template} do
    assert {:error, :timeout} = convert(template, serve(:slow), timeout_ms: 200)
  end

  test "a refusal status of the converter is reported", %{template: template} do
    assert {:error, {:converter_status, 503}} = convert(template, serve(:busy))
  end

  test "a redirect is not followed", %{template: template} do
    assert {:error, {:converter_status, 302}} = convert(template, serve(:redirect))
    assert_received {:received, _, "/forms/libreoffice/convert", _, _}
    refute_received {:received, _, _, _, _}
  end

  test "an answer that is not a PDF is refused", %{template: template} do
    assert {:error, :not_pdf} = convert(template, serve(:html))
  end

  test "no converter listening", %{template: template} do
    {:ok, socket} = :gen_tcp.listen(0, ip: {127, 0, 0, 1})
    {:ok, port} = :inet.port(socket)
    :ok = :gen_tcp.close(socket)
    assert {:error, :unavailable} = convert(template, "http://127.0.0.1:#{port}")
  end

  test "the default address is the one-way relay, not the converter itself" do
    assert PdfConverter.config()[:url] == "http://converter-relay:3000"
  end

  test "an address that is not a plain http(s) base address", %{template: template} do
    for url <- ["ftp://converter", "http://user:pw@converter", "converter:3000", nil] do
      assert {:error, :bad_url} = convert(template, url), inspect(url)
    end
  end
end
