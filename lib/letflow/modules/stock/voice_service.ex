defmodule Letflow.Modules.Stock.VoiceService do
  @moduledoc """
  REQ-741 / GH #3879: the flow behind `POST /voice/draft` (audio) and `POST /voice/draft-text` of
  module `stock`. Validate the request, transcribe (audio only), read the caller's own active item and
  location lists, ask the language model, check the answer on the server (`VoiceDraft.check/3`).

  Read only: nothing is stored and this module never logs request data (transcript, typed text,
  prompt, catalog names). The tenant is the `prefix` the router takes from the token. Results:
  `{:ok, body}` or `{:error, {:refuse, status, reason, extras}}`, or `{:error, :not_found}` when the
  tenant schema cannot be read.

  The provider clients come from the app env `:voice_clients` (`:speech`, `:model`); only a test sets
  it. A client that raises is counted as `:provider_error`; its message is never kept (INV-4, INV-8).
  """

  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Locations
  alias Letflow.Modules.ReadApi
  alias Letflow.Modules.Stock.VoiceCommand
  alias Letflow.Modules.Stock.VoiceMatch
  alias Letflow.Modules.Stock.VoiceDraft
  alias Letflow.Modules.Stock.VoiceLines
  alias Letflow.Modules.Stock.VoicePrompt
  alias Letflow.Voice.Settings

  @max_audio_bytes 10_485_760
  @langs ~w(ru kk)
  @targets ~w(location item org_unit responsible supplier note)

  @doc "The audio route. `params` is the parsed multipart form."
  @spec draft_audio(String.t(), term()) :: {:ok, map()} | {:error, term()}
  def draft_audio(prefix, params) do
    with :ok <- allowed_keys(params, ["audio", "lang", "kind"]),
         {:ok, form_kind} <- form_kind(params),
         {:ok, path} <- upload(params),
         {:ok, lang} <- lang(params, true),
         :ok <- size(path),
         {:ok, audio} <- read(path),
         {:ok, content_type} <- content_type(audio),
         {:ok, settings} <- speech_settings(),
         {:ok, transcript} <- transcribe(settings, audio, content_type, lang) do
      run(prefix, transcript, form_kind, lang)
    end
  end

  @doc """
  T-3580: one transcription for the voice-post routes. `params` is the parsed multipart form;
  `keys` are the keys the route accepts (`audio` and `lang` are required). `{:ok, transcript, lang}`.
  Nothing is stored here and no audio is kept.
  """
  @spec hear(term(), [String.t()]) :: {:ok, String.t(), String.t()} | {:error, term()}
  def hear(params, keys) do
    with :ok <- allowed_keys(params, keys),
         {:ok, path} <- upload(params),
         {:ok, lang} <- lang(params, true),
         :ok <- size(path),
         {:ok, audio} <- read(path),
         {:ok, content_type} <- content_type(audio),
         {:ok, settings} <- speech_settings(),
         {:ok, transcript} <- transcribe(settings, audio, content_type, lang) do
      {:ok, transcript, lang}
    end
  end

  @doc """
  T-3657 / SR-8 A10: `POST /voice/transcribe`. Same limits and refusals as `draft_audio/2`, no model
  call, nothing kept. `scope` is the caller's access scope (`:all` or `{:nodes, ids}`): the candidates
  come only from records that caller may list for `target` (a scoped caller sees only its own org
  units and no employees; locations, items and suppliers are tenant-wide masters).
  """
  @spec transcribe_audio(String.t(), term(), term()) :: {:ok, map()} | {:error, term()}
  def transcribe_audio(prefix, params, scope \\ :all) do
    with :ok <- allowed_keys(params, ["audio", "lang", "target"]),
         {:ok, target} <- target(params),
         {:ok, path} <- upload(params),
         {:ok, lang} <- lang(params, true),
         :ok <- size(path),
         {:ok, audio} <- read(path),
         {:ok, content_type} <- content_type(audio),
         {:ok, settings} <- speech_settings(),
         {:ok, transcript} <- transcribe(settings, audio, content_type, lang),
         {:ok, records} <- target_records(prefix, target, scope) do
      {:ok, Map.put(VoiceMatch.match(target, transcript, records), :transcript, transcript)}
    end
  end

  defp target(%{"target" => target}) when target in @targets, do: {:ok, target}
  defp target(_), do: refuse(422, "field_invalid", %{"field" => "target"})

  defp target_records(_prefix, "note", _scope), do: {:ok, []}

  defp target_records(prefix, "item", _scope) do
    with {:ok, records} <- CatalogItems.list_active(prefix), do: {:ok, plain(records)}
  end

  defp target_records(prefix, "location", _scope) do
    with {:ok, records} <- Locations.list_active(prefix), do: {:ok, plain(records)}
  end

  defp target_records(prefix, "supplier", _scope), do: listed(prefix, "catalog_counterparty", nil)

  defp target_records(prefix, "org_unit", :all), do: listed(prefix, "org_unit", nil)

  defp target_records(prefix, "org_unit", {:nodes, ids}) when is_list(ids),
    do: listed(prefix, "org_unit", ids)

  defp target_records(prefix, "responsible", :all) do
    with {:ok, records} <- ReadApi.list_active(prefix, "org_employee") do
      {:ok, Enum.map(records, &%{id: &1["record_id"], code: &1["code"], name: &1["full_name"]})}
    end
  end

  # A scoped caller or an unknown scope shape lists no employees (fail closed, INV-2).
  defp target_records(_prefix, _target, _scope), do: {:ok, []}

  defp listed(prefix, type, only_ids) do
    with {:ok, records} <- ReadApi.list_active(prefix, type) do
      records =
        if only_ids, do: Enum.filter(records, &(&1["record_id"] in only_ids)), else: records

      {:ok, plain(records)}
    end
  end

  defp plain(records),
    do: Enum.map(records, &%{id: &1["record_id"], code: &1["code"], name: &1["name"]})

  @doc "The typed route. `params` is the parsed JSON body."
  @spec draft_text(String.t(), term()) :: {:ok, map()} | {:error, term()}
  def draft_text(prefix, params) do
    with :ok <- allowed_keys(params, ["text", "lang", "kind"]),
         {:ok, form_kind} <- form_kind(params),
         {:ok, text} <- text(params),
         {:ok, lang} <- lang(params, false) do
      run(prefix, text, form_kind, lang)
    end
  end

  # -- validation ----------------------------------------------------------------------------------

  defp allowed_keys(params, allowed) when is_map(params) and not is_struct(params) do
    case params |> Map.keys() |> Enum.reject(&(&1 in allowed)) |> Enum.sort() do
      [] -> :ok
      [key | _] -> refuse(422, "field_not_allowed", %{"field" => to_string(key)})
    end
  end

  defp allowed_keys(_params, allowed) do
    field = if "text" in allowed, do: "text", else: "audio"
    refuse(422, "field_invalid", %{"field" => field})
  end

  defp text(%{"text" => text}) when is_binary(text) do
    if String.valid?(text) and String.trim(text) != "",
      do: {:ok, text},
      else: refuse(422, "field_invalid", %{"field" => "text"})
  end

  defp text(_), do: refuse(422, "field_invalid", %{"field" => "text"})

  defp upload(%{"audio" => %Plug.Upload{path: path}}) when is_binary(path), do: {:ok, path}
  defp upload(_), do: refuse(422, "field_invalid", %{"field" => "audio"})

  defp form_kind(%{"kind" => kind}) when kind in ~w(receipt issue transfer count), do: {:ok, kind}
  defp form_kind(%{"kind" => _}), do: refuse(422, "field_invalid", %{"field" => "kind"})
  defp form_kind(_), do: {:ok, nil}

  defp lang(%{"lang" => lang}, _required) when lang in @langs, do: {:ok, lang}
  defp lang(%{"lang" => _}, _required), do: refuse(422, "bad_language")
  defp lang(_params, true), do: refuse(422, "bad_language")
  defp lang(_params, false), do: {:ok, nil}

  # The part is on disk already; the size is read from the file system before any byte is read.
  defp size(path) do
    case File.stat(path) do
      {:ok, %File.Stat{size: size}} when size > @max_audio_bytes ->
        refuse(413, "audio_too_large", %{"source" => "speech"})

      {:ok, %File.Stat{}} ->
        :ok

      _ ->
        refuse(422, "field_invalid", %{"field" => "audio"})
    end
  end

  defp read(path) do
    case File.read(path) do
      {:ok, audio} -> {:ok, audio}
      _ -> refuse(422, "field_invalid", %{"field" => "audio"})
    end
  end

  # The format comes from the bytes, never from the part's declared content type.
  defp content_type(<<_::binary-size(4), "ftyp", _::binary>>), do: {:ok, "audio/mp4"}
  defp content_type(<<0x1A, 0x45, 0xDF, 0xA3, _::binary>>), do: {:ok, "audio/webm"}
  defp content_type(_), do: refuse(415, "audio_format", %{"source" => "speech"})

  # -- providers -----------------------------------------------------------------------------------

  defp speech_settings do
    case Settings.speech() do
      {:ok, settings} -> {:ok, settings}
      _ -> refuse(503, "speech_off", %{"source" => "speech"})
    end
  end

  defp transcribe(settings, audio, content_type, lang) do
    case guarded(fn -> speech_client().transcribe(settings, audio, content_type, lang) end) do
      {:ok, text} when is_binary(text) -> {:ok, text}
      {:error, reason} -> provider_refusal(reason, "speech")
    end
  end

  # T-3580: the exact post command is recognised BEFORE the model (no model call, no list read).
  # T-3629: «Добавь позицию ...» is answered by the matcher alone (no model call): one new line.
  # `lang` is the language of the phrase (`"ru"`, `"kk"` or `nil`); it is named in the prompt when known.
  defp run(prefix, transcript, form_kind, lang) do
    cond do
      VoiceCommand.classify(transcript) == :post ->
        {:ok, transcript |> model_off() |> Map.delete(:notice) |> Map.put(:command, "post")}

      VoiceCommand.classify(transcript) == :save ->
        {:ok, transcript |> model_off() |> Map.delete(:notice) |> Map.put(:command, "save")}

      VoiceLines.add_line?(transcript) ->
        with {:ok, items} <- items(prefix),
             do: {:ok, VoiceLines.draft(transcript, items, form_kind)}

      true ->
        run_model(prefix, transcript, form_kind, lang)
    end
  end

  defp run_model(prefix, transcript, form_kind, lang) do
    case Settings.model() do
      {:ok, model} -> with_model(prefix, model, transcript, form_kind, lang)
      _ -> {:ok, model_off(transcript)}
    end
  end

  defp with_model(prefix, model, transcript, form_kind, lang) do
    with {:ok, items} <- items(prefix),
         {:ok, locations} <- locations(prefix),
         prompt = VoicePrompt.build(lang, items, locations),
         {:ok, answer} <- complete(model, prompt, transcript),
         {:ok, parsed} <- parse(answer) do
      {:ok,
       VoiceDraft.check(
         parsed,
         transcript,
         %{items: items, locations: locations},
         form_kind
       )}
    end
  end

  defp complete(model, prompt, transcript) do
    case guarded(fn -> model_client().complete(model, prompt, transcript) end) do
      {:ok, text} when is_binary(text) -> {:ok, text}
      {:error, reason} -> provider_refusal(reason, "llm")
    end
  end

  defp parse(answer) do
    case VoiceDraft.parse_answer(answer) do
      {:ok, parsed} -> {:ok, parsed}
      {:error, :bad_answer} -> refuse(502, "bad_answer", %{"source" => "llm"})
    end
  end

  # A raising or misbehaving client is a provider error; nothing of it is inspected or logged.
  defp guarded(fun) do
    case fun.() do
      {:ok, _} = ok -> ok
      {:error, _} = error -> error
      _ -> {:error, :provider_error}
    end
  rescue
    _ -> {:error, :provider_error}
  catch
    _, _ -> {:error, :provider_error}
  end

  defp provider_refusal(:provider_timeout, source),
    do: refuse(504, "provider_timeout", %{"source" => source})

  defp provider_refusal(:refused, source), do: refuse(502, "refused", %{"source" => source})
  defp provider_refusal(:truncated, source), do: refuse(502, "truncated", %{"source" => source})

  defp provider_refusal(_other, source),
    do: refuse(502, "provider_error", %{"source" => source})

  defp model_off(transcript) do
    %{
      kind: "unknown",
      items: [],
      location: nil,
      to_location: nil,
      quantity: nil,
      transcript: transcript,
      dropped: [],
      notice: "llm_off"
    }
  end

  # -- the tenant's lists (INV-6) ------------------------------------------------------------------

  defp items(prefix) do
    with {:ok, records} <- CatalogItems.list_active(prefix) do
      units = unit_codes(prefix, records)

      {:ok,
       Enum.map(records, fn r ->
         %{
           id: r["record_id"],
           code: r["code"],
           name: r["name"],
           base_unit: Map.get(units, r["base_uom_id"], "")
         }
       end)}
    end
  end

  defp unit_codes(prefix, records) do
    records
    |> Enum.map(& &1["base_uom_id"])
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Map.new(fn id ->
      case CatalogItems.lookup(prefix, id) do
        {:ok, %{"entity_type" => "catalog_uom", "code" => code}} when is_binary(code) ->
          {id, code}

        _ ->
          {id, ""}
      end
    end)
  end

  defp locations(prefix) do
    with {:ok, records} <- Locations.list_active(prefix) do
      {:ok, Enum.map(records, &%{id: &1["record_id"], code: &1["code"], name: &1["name"]})}
    end
  end

  # -- seams ---------------------------------------------------------------------------------------

  defp speech_client, do: client(:speech, Letflow.Voice.SpeechClient)
  defp model_client, do: client(:model, Letflow.Voice.ModelClient)

  defp client(key, default) do
    :letflow |> Application.get_env(:voice_clients, []) |> Keyword.get(key, default)
  end

  defp refuse(status, reason, extras \\ %{}), do: {:error, {:refuse, status, reason, extras}}
end
