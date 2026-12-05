defmodule Letflow.Modules.Stock.VoicePost do
  @moduledoc """
  T-3580 (POST BY VOICE part A, owner D-232 / D-234; design `docs/voice-panel-first-use.md` section 12,
  `docs/sr8-web-form-voice.md` A13): the server half of "Проведи документ" -> "Подтверждаю".

  Two steps, both through the routes `POST /voice/documents/:id/post-intent` and
  `POST /voice/documents/:id/post-confirm` (the router calls this module; it reads the tenant only
  through the `prefix` of the token, INV-1). T-4084 adds a third, typed route,
  `POST /voice/documents/:id/post-direct` (no audio, no token, no company switch): the same action,
  the same guard and refusals, an audit entry with `command_transcript` "typed" and no confirmation
  transcript; `by_of/1` answers "typed" for it.

  1. `intent/4` saves NOTHING. It transcribes the command again (closed grammar,
     `Letflow.Modules.Stock.VoiceCommand`), requires the caller to hold `StockApprove`, reads the OPEN
     DRAFT from storage, runs the issue checks, and builds the summary FROM THE STORED DOCUMENT (kind,
     every line with item name, code, quantity and unit, the place or places) with its spoken text. It
     answers a one-time token (60 s). Only the SHA-256 of the token is stored (`stock_voice_confirmation`),
     bound to the user, the document, the hash of its stored content and the action. A new intent voids
     the user's older open one.
  2. `confirm/4` takes the token and either the confirmation word (audio) or `by: "button"`. The row is
     claimed with one conditional UPDATE, so the token works once; a repeated or concurrent request
     returns the stored first outcome. Another user, another document or an unknown token are the same
     `:not_found` (INV-5; existence is decided before the permission detail, so an unknown and a
     forbidden id answer alike). The claim, the content check under the document's row lock, the audit
     entry `issuing` and the issue are ONE transaction (a failed audit issues nothing); the final outcome
     and its audit entry are one more. A claim without outcome after 60 s is recovered from the stored
     document. Intents of one user are serialised by an advisory lock. An expired token acts on nothing. Any word but the confirmation word cancels.
     The action is the SAME code as the buttons: `Documents.issue/4` then completion of the pending
     `post` task through `Letflow.Engine.complete_task/3` with the user's own sign-in credential, so the
     engine's own checks (the four-eyes rule `distinct_from`, the ledger's interactive-sign-in rule) stay.
     Voice adds checks and removes none.

  D-234: a confirmed command POSTS DIRECTLY when the signed-in user holds `StockApprove`; there is no
  "send for approval" path here (a user without it is refused). Nothing here deletes, cancels,
  reverses or approves another person's work.

  The company switch is the single row of `stock_voice_setting` (`enabled?/1`, `put_enabled/2`); no row
  is OFF. The audit entry `stock.document.voice_post` carries actor, document, `by`, language, action,
  content hash, outcome and, for a posted or issued-not-posted outcome only, the transcripts (both
  equal a grammar phrase; the typed route has only the typed marker); no audio is kept anywhere. Kazakh texts are machine drafts (D-234).
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Audit
  alias Letflow.Engine
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Locations
  alias Letflow.Modules.Stock.Documents
  alias Letflow.Modules.Stock.Documents.Posting
  alias Letflow.Modules.Stock.VoiceCommand
  alias Letflow.Modules.Stock.VoiceConfirmation
  alias Letflow.Modules.Stock.VoicePostGuard
  alias Letflow.Modules.Stock.VoiceService
  alias Letflow.Repo

  @ttl_seconds 60
  @kinds ~w(receipt issue transfer)
  @max_lines 10
  @max_token_bytes 64
  @stall_seconds 60
  @place_keys [:location_id, :from_location_id, :to_location_id]

  @type ctx :: %{
          required(:actor_id) => String.t(),
          required(:activator) => term(),
          required(:authorized) => term(),
          required(:credential) => term(),
          required(:can_approve) => boolean()
        }

  # -- the company switch -------------------------------------------------------------------------

  @doc "Is voice posting ON for the tenant? No row (or an unreadable table) is OFF."
  @spec enabled?(String.t()) :: boolean()
  def enabled?(prefix) when is_binary(prefix) do
    query =
      from(s in "stock_voice_setting", where: s.post_enabled == true, select: true, limit: 1)

    Repo.one(query, prefix: prefix) == true
  rescue
    _ -> false
  end

  @doc "Turns voice posting on or off for the tenant (the operator's step; no route calls it)."
  @spec put_enabled(String.t(), boolean()) :: :ok
  def put_enabled(prefix, enabled) when is_binary(prefix) and is_boolean(enabled) do
    {_n, _} =
      Repo.insert_all(
        "stock_voice_setting",
        [%{id: Ecto.UUID.bingenerate(), post_enabled: enabled, changed_at: now()}],
        prefix: prefix,
        on_conflict: {:replace, [:post_enabled, :changed_at]},
        conflict_target: {:unsafe_fragment, "((true))"}
      )

    :ok
  end

  # -- step 1: the intent -------------------------------------------------------------------------

  @doc "The post intent of draft `id`. `params` is the parsed multipart form (`audio`, `lang`)."
  @spec intent(String.t(), term(), ctx(), term()) :: {:ok, map()} | {:error, term()}
  def intent(prefix, id, ctx, params) do
    with {:ok, id} <- cast(id),
         {:ok, _} <- fetch(prefix, id, ctx),
         :ok <- gate(prefix, ctx),
         {:ok, transcript, lang} <- VoiceService.hear(params, ["audio", "lang"]),
         :ok <- require_command(transcript),
         {:ok, view} <- open_draft(prefix, id, ctx),
         :ok <- issue_check(prefix, id),
         {:ok, summary} <- summarize(prefix, view),
         {:ok, token, row} <- store(prefix, id, view, ctx, lang, transcript) do
      {:ok,
       %{
         "action" => "post",
         "summary" => summary,
         "spoken" => spoken(lang, summary),
         "token" => token,
         "confirmation_id" => row.id,
         "expires_in" => @ttl_seconds
       }}
    end
  end

  defp gate(prefix, ctx) do
    cond do
      not enabled?(prefix) -> refuse(422, "voice_post_off")
      ctx.can_approve != true -> refuse(403, "post_not_permitted")
      true -> :ok
    end
  end

  defp cast(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :not_found}
    end
  end

  defp require_command(transcript) do
    if VoiceCommand.classify(transcript) == :post,
      do: :ok,
      else: refuse(422, "not_a_post_command")
  end

  defp open_draft(prefix, id, ctx), do: open_draft(prefix, id, ctx, nil)

  defp open_draft(prefix, id, ctx, view) do
    with {:ok, view} <- if(view, do: {:ok, view}, else: fetch(prefix, id, ctx)) do
      cond do
        view.state != "draft" -> refuse(422, "document_not_draft")
        view.kind not in @kinds -> refuse(422, "kind_not_voice_postable")
        view.lines == [] -> refuse(422, "no_lines")
        length(view.lines) > @max_lines -> refuse(422, "too_many_lines")
        true -> {:ok, view}
      end
    end
  end

  defp fetch(prefix, id, ctx) do
    case Documents.fetch(prefix, id, ctx.authorized) do
      {:ok, view} -> {:ok, view}
      _ -> {:error, :not_found}
    end
  end

  defp issue_check(prefix, id) do
    case Documents.issue_check(prefix, id) do
      :ok -> :ok
      {:error, :not_found} -> {:error, :not_found}
      {:error, reason} -> refuse(422, reason_code(reason, "issue_refused"))
    end
  end

  # -- the summary, built from the STORED document ------------------------------------------------

  defp summarize(prefix, view) do
    lines =
      Enum.map(view.lines, fn line ->
        item = lookup(CatalogItems.lookup(prefix, line.catalog_item_id))
        uom = lookup(CatalogItems.lookup(prefix, line.catalog_uom_id))

        %{
          "line_no" => line.line_no,
          "item_name" => item["name"],
          "item_code" => item["code"],
          "quantity" => trim_quantity(line.quantity),
          "unit" => uom["code"]
        }
      end)

    places =
      for key <- @place_keys, id = Map.get(view, key), is_binary(id) do
        place = lookup(Locations.lookup(prefix, id))
        %{"field" => Atom.to_string(key), "code" => place["code"], "name" => place["name"]}
      end

    {:ok, %{"kind" => view.kind, "lines" => lines, "places" => places}}
  end

  defp lookup({:ok, %{} = record}), do: record
  defp lookup(_), do: %{}

  defp trim_quantity(quantity) when is_binary(quantity) do
    case Decimal.parse(quantity) do
      {%Decimal{} = d, ""} -> d |> Decimal.normalize() |> Decimal.to_string(:normal)
      _ -> quantity
    end
  end

  defp trim_quantity(other), do: to_string(other)

  # Russian first; Kazakh is a MACHINE DRAFT (D-234); anything else reads English.
  defp spoken(lang, summary) do
    t = texts(lang)

    lines =
      Enum.map_join(summary["lines"], " ", fn l ->
        "#{t.line} #{l["line_no"]}: #{l["item_name"]}, #{l["quantity"]} #{l["unit"]}."
      end)

    places =
      case summary["places"] do
        [] -> ""
        places -> " " <> t.place <> ": " <> Enum.map_join(places, ", ", &place_text/1) <> "."
      end

    "#{t.post}: #{Map.fetch!(t.kinds, summary["kind"])}. #{lines}#{places} #{t.say}"
  end

  defp place_text(%{"name" => name, "code" => code}) when is_binary(name) and is_binary(code),
    do: "#{name} #{code}"

  defp place_text(%{"name" => name}) when is_binary(name), do: name
  defp place_text(%{"code" => code}) when is_binary(code), do: code
  defp place_text(_), do: ""

  defp texts("ru") do
    %{
      post: "Провести документ",
      line: "Позиция",
      place: "Место",
      say: "Для подтверждения скажите: подтверждаю.",
      kinds: %{"receipt" => "поступление", "issue" => "расход", "transfer" => "перемещение"}
    }
  end

  # MACHINE DRAFT (unchecked by a speaker).
  defp texts("kk") do
    %{
      post: "Құжатты өткізу",
      line: "Жол",
      place: "Орын",
      say: "Растау үшін айтыңыз: растаймын.",
      kinds: %{"receipt" => "түсім", "issue" => "шығыс", "transfer" => "жылжыту"}
    }
  end

  defp texts(_en) do
    %{
      post: "Post the document",
      line: "Line",
      place: "Place",
      say: "To confirm, say: confirm.",
      kinds: %{"receipt" => "receipt", "issue" => "issue", "transfer" => "transfer"}
    }
  end

  # -- the token row ------------------------------------------------------------------------------

  defp store(prefix, id, view, ctx, lang, transcript) do
    token = Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
    {:ok, phrase} = VoiceCommand.normalize(transcript)
    at = now()

    row = %VoiceConfirmation{
      id: Ecto.UUID.generate(),
      user_id: ctx.actor_id,
      document_id: id,
      content_hash: content_hash(view),
      action: "post",
      lang: lang,
      token_hash: token_hash(token),
      command_transcript: phrase,
      expires_at: DateTime.add(at, @ttl_seconds, :second),
      inserted_at: at
    }

    result =
      Repo.transaction(fn ->
        # One open confirmation per user: simultaneous intents of the user queue here, so the
        # supersession UPDATE of the second sees the INSERT of the first.
        Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", [
          "stock_voice_confirmation:" <> prefix <> ":" <> ctx.actor_id
        ])

        Repo.update_all(
          from(c in VoiceConfirmation, where: c.user_id == ^ctx.actor_id and is_nil(c.used_at)),
          [set: [used_at: at, outcome: "cancelled", outcome_reason: "superseded"]],
          prefix: prefix
        )

        Repo.insert!(row, prefix: prefix)
      end)

    case result do
      {:ok, row} -> {:ok, token, row}
      {:error, _} -> {:error, :internal}
    end
  end

  defp token_hash(token), do: Base.encode16(:crypto.hash(:sha256, token), case: :lower)

  # The hash of what the user is shown: the kind, the lines and the places of the stored document.
  defp content_hash(view) do
    parts =
      view
      |> Enum.filter(fn {key, _} -> hashed_key?(key) end)
      |> Enum.sort()

    :sha256
    |> :crypto.hash(:erlang.term_to_binary(parts, [:deterministic]))
    |> Base.encode16(case: :lower)
  end

  defp hashed_key?(key) when key in [:kind, :lines, :event_time], do: true

  defp hashed_key?(key) when is_atom(key),
    do:
      String.ends_with?(Atom.to_string(key), [
        "location_id",
        "org_unit_id",
        "responsible_id",
        "counterparty_id"
      ])

  defp hashed_key?(_), do: false

  # -- the typed command (T-4084): the same action with no audio -----------------------------------

  @doc """
  T-4084: `POST /voice/documents/:id/post-direct`. The typed "Провести" of the mobile form: the same
  code as the confirmed voice command (issue under the document lock, then the user's own `post` task
  through `VoicePostGuard.check/4` and `Engine.complete_task/3`), with no audio and no token, and not
  gated by the company voice switch. The refusals are those of the voice path (`post_not_permitted`,
  the issue reasons, `issued_not_posted` with a reason for a four-eyes document). `idem_key` is the
  caller's idempotency key (a minted one when the header is absent): the stored row of the key answers
  a retry with the first outcome. The row keeps `by: "button"` (its check constraint) and marks the
  command with `command_transcript: "typed"`; the body and the audit entry say `by: "typed"`.
  """
  @spec direct(String.t(), term(), ctx(), String.t()) :: {:ok, map()} | {:error, term()}
  def direct(prefix, id, ctx, idem_key) when is_binary(idem_key) do
    token = "direct:" <> to_string(ctx.actor_id) <> ":" <> idem_key

    with {:ok, id} <- cast(id),
         {:ok, view} <- fetch(prefix, id, ctx),
         :ok <- if(ctx.can_approve == true, do: :ok, else: refuse(403, "post_not_permitted")),
         {:ok, row} <- direct_row(prefix, id, ctx, view, token) do
      resolve(prefix, id, ctx, row, :button, %{})
    end
  end

  defp direct_row(prefix, id, ctx, view, token) do
    case find(prefix, id, ctx.actor_id, token) do
      {:ok, row} ->
        {:ok, row}

      {:error, :not_found} ->
        with {:ok, view} <- open_draft(prefix, id, ctx, view),
             :ok <- issue_check(prefix, id) do
          at = now()

          Repo.insert!(
            %VoiceConfirmation{
              id: Ecto.UUID.generate(),
              user_id: ctx.actor_id,
              document_id: id,
              content_hash: content_hash(view),
              action: "post",
              lang: "ru",
              token_hash: token_hash(token),
              command_transcript: "typed",
              expires_at: DateTime.add(at, @ttl_seconds, :second),
              inserted_at: at
            },
            prefix: prefix,
            on_conflict: :nothing
          )

          case find(prefix, id, ctx.actor_id, token) do
            {:ok, row} -> {:ok, row}
            _ -> refuse(409, "idempotency_key_reuse")
          end
        end
    end
  end

  @doc """
  T-4084: what the mobile form needs to show or hide "Выдать в работу" for the stored `view`:
  `can_post` (the caller holds the approval right) and `four_eyes_on` (the `post` node of the kind's
  active (else the latest stamped) definition names `distinct_from`, so the route never posts it; a graph that cannot be read is
  ON, fail closed).
  """
  @spec capabilities(String.t(), map(), ctx()) :: %{atom() => boolean()}
  def capabilities(prefix, view, ctx) do
    %{
      can_post: ctx.can_approve == true and Map.get(view, :kind) in @kinds,
      four_eyes_on: VoicePostGuard.four_eyes_on?(prefix, Map.get(view, :kind))
    }
  end

  # -- step 2: the confirmation -------------------------------------------------------------------

  @doc """
  The confirmation of a post intent. `params` is the parsed body: `token` and either the audio
  (`audio`, `lang`) or `by: "button"`. `{:ok, body}` with `outcome` one of `posted`, `issued_not_posted`,
  `cancelled`, `refused` (a repeat answers the stored first body), or a refusal.
  """
  @spec confirm(String.t(), term(), ctx(), term()) :: {:ok, map()} | {:error, term()}
  def confirm(prefix, id, ctx, params) do
    with {:ok, id} <- cast(id),
         {:ok, _} <- fetch(prefix, id, ctx),
         :ok <- gate(prefix, ctx),
         {:ok, token, mode} <- confirm_params(params),
         {:ok, row} <- find(prefix, id, ctx.actor_id, token) do
      resolve(prefix, id, ctx, row, mode, params)
    end
  end

  defp confirm_params(params) when is_map(params) and not is_struct(params) do
    with {:ok, token} <- token_param(params) do
      case Map.get(params, "by") do
        "button" -> button_mode(params, token)
        nil -> {:ok, token, :voice}
        _ -> refuse(422, "field_invalid", %{"field" => "by"})
      end
    end
  end

  defp confirm_params(_), do: refuse(422, "field_invalid", %{"field" => "token"})

  defp token_param(%{"token" => token})
       when is_binary(token) and byte_size(token) in 1..@max_token_bytes,
       do: {:ok, token}

  defp token_param(_), do: refuse(422, "field_invalid", %{"field" => "token"})

  defp button_mode(params, token) do
    case params |> Map.keys() |> Enum.reject(&(&1 in ["token", "by"])) do
      [] -> {:ok, token, :button}
      [key | _] -> refuse(422, "field_not_allowed", %{"field" => to_string(key)})
    end
  end

  defp find(prefix, id, actor_id, token) do
    hash = token_hash(token)

    query =
      from(c in VoiceConfirmation,
        where: c.token_hash == ^hash and c.user_id == ^actor_id and c.document_id == ^id
      )

    case Repo.one(query, prefix: prefix) do
      nil -> {:error, :not_found}
      row -> {:ok, row}
    end
  end

  defp resolve(
         prefix,
         id,
         ctx,
         %VoiceConfirmation{used_at: %DateTime{}} = row,
         _mode,
         _params
       ),
       do: stored(prefix, id, ctx, row)

  defp resolve(prefix, id, ctx, row, mode, params) do
    if DateTime.compare(row.expires_at, now()) != :gt do
      void(prefix, row, "expired")
      refuse(422, "confirmation_expired")
    else
      case heard(mode, params) do
        {:ok, by, phrase} -> claim_and_act(prefix, id, ctx, row, by, phrase)
        {:cancel, reason} -> cancel(prefix, id, ctx, row, reason)
        {:error, _} = error -> error
      end
    end
  end

  # The confirmation word, from the button or from a fresh transcription. Anything else cancels.
  defp heard(:button, _params), do: {:ok, "button", nil}

  defp heard(:voice, params) do
    with {:ok, transcript, _lang} <- VoiceService.hear(params, ["token", "audio", "lang"]) do
      case VoiceCommand.classify(transcript) do
        :confirm ->
          {:ok, phrase} = VoiceCommand.normalize(transcript)
          {:ok, "voice", phrase}

        :cancel ->
          {:cancel, "cancel_word"}

        _ ->
          {:cancel, "not_confirmed"}
      end
    end
  end

  defp cancel(prefix, id, ctx, row, reason) do
    case claim(prefix, row, "voice", nil) do
      {:ok, claimed} -> finish(prefix, id, ctx, claimed, "cancelled", reason, false)
      :lost -> reread(prefix, id, ctx, row)
    end
  end

  # The claim, the content check under the document lock, the required audit entry and the issue are ONE
  # transaction: a crash or a failed audit rolls all of it back (the token stays usable, nothing issued).
  defp claim_and_act(prefix, id, ctx, row, by, phrase) do
    result =
      Repo.transaction(fn -> locked_issue(prefix, id, ctx, row, by, phrase) end)

    case result do
      {:ok, claimed} -> post(prefix, id, ctx, claimed)
      {:error, :lost} -> reread(prefix, id, ctx, row)
      {:error, {:refused, reason}} -> refuse_after_claim(prefix, id, ctx, row, by, phrase, reason)
      {:error, _} -> {:error, :internal}
    end
  rescue
    _ -> {:error, :internal}
  end

  defp locked_issue(prefix, id, ctx, row, by, phrase) do
    # The same row lock `Letflow.Documents` takes: a concurrent replace or discard waits for us.
    locked =
      Repo.one(from(d in Letflow.Documents.Document, where: d.id == ^id, lock: "FOR UPDATE"),
        prefix: prefix
      )

    claimed =
      case claim(prefix, row, by, phrase) do
        {:ok, claimed} -> claimed
        :lost -> Repo.rollback(:lost)
      end

    view =
      case locked && fetch(prefix, id, ctx) do
        {:ok, view} -> view
        _ -> Repo.rollback({:refused, "document_changed"})
      end

    if content_hash(view) != row.content_hash or view.state != "draft",
      do: Repo.rollback({:refused, "document_changed"})

    case audit(prefix, id, ctx, claimed, "issuing", nil, true) do
      :ok -> :ok
      {:error, _} -> Repo.rollback(:audit_failed)
    end

    opts = [activator: ctx.activator, authorized: ctx.authorized]

    case Documents.issue(prefix, id, ctx.actor_id, opts) do
      {:ok, _view} -> claimed
      {:error, reason} -> Repo.rollback({:refused, reason_code(reason, "issue_refused")})
    end
  end

  defp refuse_after_claim(prefix, id, ctx, row, by, phrase, reason) do
    case claim(prefix, row, by, phrase) do
      {:ok, claimed} -> finish(prefix, id, ctx, claimed, "refused", reason, false)
      :lost -> reread(prefix, id, ctx, row)
    end
  end

  defp reread(prefix, id, ctx, row) do
    case Repo.get(VoiceConfirmation, row.id, prefix: prefix) do
      %VoiceConfirmation{} = current -> stored(prefix, id, ctx, current)
      nil -> {:error, :not_found}
    end
  end

  defp claim(prefix, row, by, phrase) do
    at = now()

    query =
      from(c in VoiceConfirmation,
        where: c.id == ^row.id and is_nil(c.used_at) and c.expires_at > ^at,
        select: c
      )

    case Repo.update_all(query, [set: [used_at: at, by: by, confirmation_transcript: phrase]],
           prefix: prefix
         ) do
      {1, [claimed]} -> {:ok, claimed}
      _ -> :lost
    end
  end

  defp void(prefix, row, reason) do
    Repo.update_all(
      from(c in VoiceConfirmation, where: c.id == ^row.id and is_nil(c.used_at)),
      [set: [used_at: now(), outcome: "cancelled", outcome_reason: reason]],
      prefix: prefix
    )

    :ok
  end

  # A used token answers the stored first outcome; one still in flight is a conflict.
  # A claim with no outcome for longer than the stall bound was interrupted (crash after the claim):
  # the outcome is derived from the stored document and written once (durable recovery).
  # A row that was never claimed (the token expired while the audio was transcribed): expired, typed.
  defp stored(prefix, _id, _ctx, %VoiceConfirmation{used_at: nil} = row) do
    void(prefix, row, "expired")
    refuse(422, "confirmation_expired")
  end

  defp stored(prefix, id, ctx, %VoiceConfirmation{outcome: nil} = row) do
    if DateTime.diff(now(), row.used_at, :second) > @stall_seconds,
      do: recover(prefix, id, ctx, row),
      else: refuse(409, "confirmation_in_progress")
  end

  defp stored(_prefix, _id, _ctx, row), do: {:ok, body(row, row.outcome, row.outcome_reason)}

  defp recover(prefix, id, ctx, row) do
    case fetch(prefix, id, ctx) do
      {:ok, %{posted_at: posted_at}} when not is_nil(posted_at) ->
        finish(prefix, id, ctx, row, "posted", nil, true)

      {:ok, %{state: "draft"}} ->
        finish(prefix, id, ctx, row, "refused", "interrupted", false)

      {:ok, _issued} ->
        finish(prefix, id, ctx, row, "issued_not_posted", "interrupted", true)

      _ ->
        {:error, :internal}
    end
  end

  defp body(row, outcome, reason) do
    %{
      "outcome" => outcome,
      "reason" => reason,
      "by" => by_of(row),
      "document_id" => row.document_id
    }
  end

  # -- the action: the same functions as the buttons (issue above, under the lock) ----------------

  defp post(prefix, id, ctx, row) do
    case Posting.pending_task_id(prefix, id, "post") do
      nil ->
        finish(prefix, id, ctx, row, "issued_not_posted", "posting_not_started", true)

      task_id ->
        # T-3581: the server's own checks first (own instance, no second person, the right).
        case VoicePostGuard.check(prefix, id, task_id, ctx) do
          :ok -> complete(prefix, id, ctx, row, task_id)
          {:error, reason} -> issued_not_posted(prefix, id, ctx, row, reason)
        end
    end
  end

  defp complete(prefix, id, ctx, row, task_id) do
    attrs = %{
      output_variables: %{},
      actor_id: ctx.actor_id,
      idempotency_key: "voice-post:" <> row.id
    }

    case Engine.complete_task(task_id, attrs, prefix: prefix, credential: ctx.credential) do
      {:ok, _result} ->
        read_back(prefix, id, ctx, row)

      {:error, reason} ->
        issued_not_posted(prefix, id, ctx, row, reason_code(reason, "posting_refused"))
    end
  end

  # "Posted" only when the server reads the document back as posted.
  defp read_back(prefix, id, ctx, row) do
    case Documents.fetch(prefix, id, ctx.authorized) do
      {:ok, %{posted_at: posted_at}} when not is_nil(posted_at) ->
        finish(prefix, id, ctx, row, "posted", nil, true)

      _ ->
        issued_not_posted(prefix, id, ctx, row, "not_posted_after_completion")
    end
  end

  defp issued_not_posted(prefix, id, ctx, row, reason),
    do: finish(prefix, id, ctx, row, "issued_not_posted", reason, true)

  # Stores the outcome and writes the audit entry in one transaction, answers the body. When the audit
  # cannot be written the outcome stays unset (recovery above) and the caller gets an internal error.
  defp finish(prefix, id, ctx, row, outcome, reason, transcripts?) do
    result =
      Repo.transaction(fn ->
        # Serialised on the confirmation row: the outcome is written once, and only that write audits.
        current =
          Repo.one(from(c in VoiceConfirmation, where: c.id == ^row.id, lock: "FOR UPDATE"),
            prefix: prefix
          )

        cond do
          is_nil(current) ->
            Repo.rollback(:not_found)

          not is_nil(current.outcome) ->
            {:already, current}

          true ->
            Repo.update_all(
              from(c in VoiceConfirmation, where: c.id == ^row.id),
              [set: [outcome: outcome, outcome_reason: reason]],
              prefix: prefix
            )

            case audit(prefix, id, ctx, row, outcome, reason, transcripts?) do
              :ok -> :written
              {:error, _} -> Repo.rollback(:audit_failed)
            end
        end
      end)

    case result do
      {:ok, :written} -> {:ok, body(row, outcome, reason)}
      {:ok, {:already, cur}} -> {:ok, body(cur, cur.outcome, cur.outcome_reason)}
      _ -> {:error, :internal}
    end
  rescue
    _ -> {:error, :internal}
  end

  defp audit(prefix, id, ctx, row, outcome, reason, transcripts?) do
    entry = %{
      actor_id: ctx.actor_id,
      action: "stock.document.voice_post",
      resource_type: "stock_document",
      resource_id: id,
      before_state: nil,
      after_state: %{
        "by" => by_of(row),
        "lang" => row.lang,
        "action" => row.action,
        "content_hash" => row.content_hash,
        "outcome" => outcome,
        "reason" => reason,
        "command_transcript" => if(transcripts?, do: row.command_transcript),
        "confirmation_transcript" => if(transcripts?, do: row.confirmation_transcript)
      }
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _entry} ->
        :ok

      {:error, reason} ->
        Logger.error("stock_voice_post_audit_failed")
        {:error, reason}
    end
  end

  # -- helpers ------------------------------------------------------------------------------------

  defp reason_code(reason, _default) when is_atom(reason) and not is_nil(reason),
    do: Atom.to_string(reason)

  defp reason_code({reason, _extras}, default) when is_binary(reason) or is_atom(reason),
    do: reason_code(reason, default)

  defp reason_code(reason, default) when is_binary(reason) and byte_size(reason) <= 64,
    do: if(String.valid?(reason), do: reason, else: default)

  defp reason_code(reason, default) when is_tuple(reason) and tuple_size(reason) > 1,
    do: reason |> elem(0) |> reason_code(default)

  defp reason_code(_reason, default), do: default

  defp by_of(%VoiceConfirmation{command_transcript: "typed"}), do: "typed"
  defp by_of(row), do: row.by

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:microsecond)

  defp refuse(status, reason, extras \\ %{}), do: {:error, {:refuse, status, reason, extras}}
end
