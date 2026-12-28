defmodule Letflow.Documents.PdfConverter do
  @moduledoc """
  Client of the separate Word-to-PDF converter service (decision 0096, step 2 of the document
  templates design). OFF by default: nothing in the application calls it yet and no screen
  changes.

  **Only engine-written files leave the application.** The one public conversion,
  `convert_filled/5`, takes a TEMPLATE and the data and runs `FormTemplate.fill/5` itself: the
  bytes sent are what the engine wrote (re-verified, sanitized and re-serialized), never a file as
  it was uploaded. There is deliberately no public function that sends caller-supplied bytes.

  The converter is platform configuration (never a tenant value), reached over an internal network
  with no outside route. The request is bounded in time, the document that is sent and the PDF that
  comes back are bounded in size, redirects are not followed, and no document content is logged.
  """
  alias Letflow.Documents.FormTemplate

  require Logger

  @route "/forms/libreoffice/convert"
  @docx_type "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
  @defaults [
    enabled: false,
    url: "http://converter:3000",
    timeout_ms: 70_000,
    max_input_bytes: 5_242_880,
    max_output_bytes: 20_971_520
  ]

  @type reason ::
          :converter_disabled
          | :bad_url
          | :input_too_large
          | :output_too_large
          | :timeout
          | :unavailable
          | :not_pdf
          | {:converter_status, non_neg_integer()}

  @doc "The effective settings: the defaults, the application environment, then `overrides`."
  @spec config(keyword()) :: keyword()
  def config(overrides \\ []) do
    @defaults
    |> Keyword.merge(Application.get_env(:letflow, __MODULE__, []))
    |> Keyword.merge(overrides)
  end

  @spec enabled?(keyword()) :: boolean()
  def enabled?(overrides \\ []), do: config(overrides)[:enabled] == true

  @doc """
  Fills `template` of `form` with `data` in `lang` and converts the result to PDF.

  `opts[:fill]` are the options of `FormTemplate.fill/5`; `opts[:config]` overrides the settings
  (tests and the proof script). Returns the filled Word file and the PDF made from exactly those
  bytes. A fill refusal is returned as the engine gives it.
  """
  @spec convert_filled(String.t(), binary(), map(), String.t(), keyword()) ::
          {:ok, %{docx: binary(), pdf: binary()}} | {:error, reason() | term()}
  def convert_filled(form, template, data, lang, opts \\ []) do
    settings = config(Keyword.get(opts, :config, []))

    with :ok <- check_enabled(settings),
         {:ok, url} <- endpoint(settings[:url]),
         {:ok, docx} <-
           FormTemplate.fill(form, template, data, lang, Keyword.get(opts, :fill, [])),
         :ok <- check_input(docx, settings),
         {:ok, pdf} <- request(url, docx, settings) do
      {:ok, %{docx: docx, pdf: pdf}}
    end
  end

  defp check_enabled(settings),
    do: if(settings[:enabled] == true, do: :ok, else: {:error, :converter_disabled})

  defp check_input(docx, settings),
    do:
      if(byte_size(docx) <= settings[:max_input_bytes],
        do: :ok,
        else: {:error, :input_too_large}
      )

  defp endpoint(url) when is_binary(url) do
    case URI.new(url) do
      {:ok, %URI{scheme: scheme, host: host, userinfo: nil, query: nil, fragment: nil} = uri}
      when scheme in ["http", "https"] and is_binary(host) and host != "" ->
        {:ok, String.trim_trailing(URI.to_string(uri), "/") <> @route}

      _ ->
        {:error, :bad_url}
    end
  end

  defp endpoint(_), do: {:error, :bad_url}

  # The request runs in its own process: whatever :httpc still sends after a cancel dies with it.
  defp request(url, docx, settings) do
    timeout = settings[:timeout_ms]

    result =
      fn -> send_and_collect(url, docx, timeout, settings[:max_output_bytes]) end
      |> Task.async()
      |> Task.await(timeout + 5_000)

    with {:error, reason} <- result do
      Logger.warning("pdf converter failed: #{inspect(reason)} (sent #{byte_size(docx)} bytes)")
      {:error, reason}
    end
  end

  defp send_and_collect(url, docx, timeout, max_output) do
    boundary = "letflow" <> Base.encode16(:crypto.strong_rand_bytes(16), case: :lower)

    body =
      IO.iodata_to_binary([
        "--",
        boundary,
        "\r\ncontent-disposition: form-data; name=\"files\"; filename=\"document.docx\"",
        "\r\ncontent-type: ",
        @docx_type,
        "\r\n\r\n",
        docx,
        "\r\n--",
        boundary,
        "--\r\n"
      ])

    content_type = String.to_charlist("multipart/form-data; boundary=" <> boundary)
    deadline = System.monotonic_time(:millisecond) + timeout

    case :httpc.request(
           :post,
           {String.to_charlist(url), [], content_type, body},
           [{:timeout, timeout}, {:connect_timeout, min(timeout, 5_000)}, {:autoredirect, false}],
           [{:sync, false}, {:stream, :self}]
         ) do
      {:ok, ref} -> collect(ref, deadline, max_output, [], 0)
      {:error, _} -> {:error, :unavailable}
    end
  end

  defp collect(ref, deadline, max, acc, size) do
    receive do
      {:http, {^ref, :stream_start, _headers}} ->
        collect(ref, deadline, max, acc, size)

      {:http, {^ref, :stream, chunk}} ->
        size = size + byte_size(chunk)

        if size > max do
          :ok = :httpc.cancel_request(ref)
          {:error, :output_too_large}
        else
          collect(ref, deadline, max, [acc, chunk], size)
        end

      {:http, {^ref, :stream_end, _headers}} ->
        pdf(IO.iodata_to_binary(acc))

      {:http, {^ref, {{_version, status, _phrase}, _headers, _body}}} ->
        {:error, {:converter_status, status}}

      {:http, {^ref, {:error, :timeout}}} ->
        {:error, :timeout}

      {:http, {^ref, {:error, _}}} ->
        {:error, :unavailable}
    after
      max(deadline - System.monotonic_time(:millisecond), 0) ->
        :ok = :httpc.cancel_request(ref)
        {:error, :timeout}
    end
  end

  defp pdf("%PDF-" <> _ = bytes), do: {:ok, bytes}
  defp pdf(_), do: {:error, :not_pdf}
end
