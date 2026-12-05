Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.VoicePostTest do
  @moduledoc """
  T-3580 (POST BY VOICE part A): the draft command, the post-intent and post-confirm routes through the
  full `Letflow.Router` with real OIDC bearer tokens on committed tenants (Sandbox `:auto`,
  `async: false`). The speech provider is the double of `Letflow.Support.VoiceDoubles`: the audio bytes
  after the m4a header ARE the transcript. No microphone, no network, no real provider.
  Tests: VP-DR-1..2, VP-IN-1..7, VP-CF-1..9, VP-AU-1.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Modules.Stock.VoicePost
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.VoiceDoubles

  @m4a <<0, 0, 0, 24, "ftypM4A ", 0, 0, 0, 0>>

  setup do
    ctx = P.setup!([:a, :b])
    ctx = Map.merge(ctx, P.tenant_b!(ctx))

    VoiceDoubles.install!(
      speech: fn audio ->
        {:ok, binary_part(audio, byte_size(@m4a), byte_size(audio) - byte_size(@m4a))}
      end
    )

    Map.merge(ctx, %{
      tok_keeper: S.token(ctx, :a, ["STOREKEEPER"], sub: "keeper-1"),
      tok_u2: S.token(ctx, :a, ["TENANT_ADMIN"], sub: "second-admin")
    })
  end

  defp on!(ctx), do: VoicePost.put_enabled(ctx.schema, true)

  defp call(conn), do: Letflow.Router.call(conn, Letflow.Router.init([]))

  # A real multipart body whose audio part carries `said` as the "transcript".
  defp say(token, path, said, extra \\ [], lang \\ "ru") do
    boundary = "----lfvoicepost"

    parts =
      [{"audio", "a.m4a", @m4a <> said}, {"lang", nil, lang}] ++ extra

    body =
      Enum.map_join(parts, fn
        {name, nil, data} ->
          "--#{boundary}\r\ncontent-disposition: form-data; name=\"#{name}\"\r\n\r\n#{data}\r\n"

        {name, file, data} ->
          "--#{boundary}\r\ncontent-disposition: form-data; name=\"#{name}\"; filename=\"#{file}\"\r\n" <>
            "content-type: audio/webm\r\n\r\n#{data}\r\n"
      end) <> "--#{boundary}--\r\n"

    Plug.Test.conn(:post, S.base() <> path, body)
    |> Plug.Conn.put_req_header("content-type", "multipart/form-data; boundary=" <> boundary)
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> call()
  end

  defp intent(ctx, id, said \\ "Проведи документ", tok \\ nil),
    do: say(tok || ctx.tok_a, "/voice/documents/#{id}/post-intent", said)

  defp confirm_button(token, id, tok),
    do:
      D.request(:post, "/voice/documents/#{id}/post-confirm", tok, %{
        "token" => token,
        "by" => "button"
      })

  defp confirm_voice(ctx, token, id, said, tok \\ nil),
    do:
      say(tok || ctx.tok_a, "/voice/documents/#{id}/post-confirm", said, [{"token", nil, token}])

  defp draft!(ctx), do: P.save!(ctx)

  defp counts(ctx) do
    for t <- ["entity_record_latest", "events", "audit_entries", "stock_voice_confirmation"] do
      %{rows: [[n]]} = Letflow.Repo.query!("SELECT count(*) FROM \"#{ctx.schema}\".\"#{t}\"")
      n
    end
  end

  defp voice_audit(ctx) do
    %{rows: rows} =
      Letflow.Repo.query!(
        "SELECT after_state FROM \"#{ctx.schema}\".audit_entries WHERE action = 'stock.document.voice_post'"
      )

    Enum.map(rows, fn [state] -> state end)
  end

  describe "the draft routes recognise the command before the model" do
    test "VP-DR-1 the exact command answers command post and never calls the model", ctx do
      body =
        Plug.Test.conn(
          :post,
          S.base() <> "/voice/draft-text",
          Jason.encode!(%{"text" => "Проведи документ."})
        )
        |> Plug.Conn.put_req_header("content-type", "application/json")
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_a)
        |> call()
        |> P.status!(200)

      assert body["command"] == "post" and body["kind"] == "unknown" and body["items"] == []
      refute_received {:model, _, _}
    end

    test "VS-1 T-3627 the whole save phrase answers command save; a note holding the word does not",
         ctx do
      for {text, cmd} <- [
            {"Сохрани.", "save"},
            {"сохранить черновик", "save"},
            {"заметка: сохрани паспорт", nil}
          ] do
        body =
          Plug.Test.conn(
            :post,
            S.base() <> "/voice/draft-text",
            Jason.encode!(%{"text" => text})
          )
          |> Plug.Conn.put_req_header("content-type", "application/json")
          |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_a)
          |> call()
          |> P.status!(200)

        assert body["command"] == cmd, text

        if cmd do
          assert body["items"] == []
          refute_received {:model, _, _}
        end
      end
    end

    test "VS-2 T-3627 the audio route answers command save before the model", ctx do
      body = say(ctx.tok_a, "/voice/draft", "сохрани документ") |> P.status!(200)
      assert body["command"] == "save" and body["items"] == []
      refute_received {:model, _, _}
    end

    test "VP-DR-2 any other phrase carries no command key (old clients see no change)", ctx do
      body =
        Plug.Test.conn(
          :post,
          S.base() <> "/voice/draft-text",
          Jason.encode!(%{"text" => "поступление пять болтов"})
        )
        |> Plug.Conn.put_req_header("content-type", "application/json")
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_a)
        |> call()
        |> P.status!(200)

      refute Map.has_key?(body, "command")
      assert_received {:model, _, _}
    end
  end

  describe "post-intent" do
    test "VP-IN-1 the company switch is OFF by default: nothing is asked", ctx do
      doc = draft!(ctx)
      before = counts(ctx)
      assert %{"reason" => "voice_post_off"} = intent(ctx, doc["id"]) |> P.status!(422)
      assert counts(ctx) == before
    end

    test "VP-IN-2 ON: the summary is built from the stored draft; nothing is saved, no audio kept",
         ctx do
      on!(ctx)
      doc = draft!(ctx)
      before = counts(ctx)
      body = intent(ctx, doc["id"]) |> P.status!(200)

      assert body["action"] == "post" and body["expires_in"] == 60
      assert is_binary(body["token"]) and byte_size(body["token"]) >= 40
      assert body["summary"]["kind"] == "receipt"
      assert length(body["summary"]["lines"]) == 2

      assert Enum.all?(
               body["summary"]["lines"],
               &(is_binary(&1["item_name"]) and is_binary(&1["unit"]))
             )

      assert [%{"field" => "location_id"}] = body["summary"]["places"]
      assert body["spoken"] =~ "Провести документ" and body["spoken"] =~ "подтверждаю"
      assert body["spoken"] =~ "10.5"

      # only the confirmation row is new (the token itself is stored hashed)
      [e, ev, a, c] = counts(ctx)
      [e0, ev0, a0, c0] = before
      assert {e, ev, a, c} == {e0, ev0, a0, c0 + 1}

      %{rows: [[hash]]} =
        Letflow.Repo.query!("SELECT token_hash FROM \"#{ctx.schema}\".stock_voice_confirmation")

      refute hash == body["token"]
      assert P.get!(ctx, doc["id"])["state"] == "draft"
    end

    test "VP-IN-3 a phrase that is not the command is refused", ctx do
      on!(ctx)
      doc = draft!(ctx)

      for said <- ["поступление", "Подтверждаю", "проведи документ пожалуйста"] do
        assert %{"reason" => "not_a_post_command"} =
                 intent(ctx, doc["id"], said) |> P.status!(422)
      end
    end

    test "VP-IN-4 a user without the approve right is refused (no send-for-approval path)", ctx do
      on!(ctx)
      doc = draft!(ctx)

      assert %{"reason" => "post_not_permitted"} =
               intent(ctx, doc["id"], "Проведи документ", ctx.tok_keeper) |> P.status!(403)
    end

    test "VP-IN-5 only an open draft: an issued document is refused", ctx do
      on!(ctx)
      issued = P.issue!(ctx)
      assert %{"reason" => "document_not_draft"} = intent(ctx, issued["id"]) |> P.status!(422)
    end

    test "VP-IN-6 another tenant's document and an unknown id answer the same 404", ctx do
      on!(ctx)
      VoicePost.put_enabled(ctx.b.schema_name, true)
      foreign = D.request(:post, "/documents", ctx.tok_b, D.body(ctx.mb)) |> P.status!(201)
      a = intent(ctx, foreign["id"]) |> P.status!(404)
      b = intent(ctx, Ecto.UUID.generate()) |> P.status!(404)
      assert Map.delete(a, "trace_id") == Map.delete(b, "trace_id")
    end

    test "VP-IN-7 a new intent voids the older open one of the same user", ctx do
      on!(ctx)
      doc = draft!(ctx)
      first = intent(ctx, doc["id"]) |> P.status!(200)
      second = intent(ctx, doc["id"]) |> P.status!(200)
      assert first["token"] != second["token"]

      assert %{"outcome" => "cancelled"} =
               confirm_button(first["token"], doc["id"], ctx.tok_a) |> P.status!(200)

      assert P.get!(ctx, doc["id"])["state"] == "draft"
    end
  end

  describe "post-confirm" do
    test "VP-CF-1 the button posts directly (D-234); a repeat returns the first outcome and posts once",
         ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      first = confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(200)
      assert %{"outcome" => "posted", "by" => "button"} = first
      assert P.get!(ctx, doc["id"])["posted_at"]
      assert P.counts(ctx, doc["id"]).entries == %{"receipt" => 1}

      assert confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(200) == first
      assert P.counts(ctx, doc["id"]).entries == %{"receipt" => 1}
    end

    test "VP-CF-2 the confirmation word by voice posts", ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      assert %{"outcome" => "posted", "by" => "voice"} =
               confirm_voice(ctx, token, doc["id"], "Подтверждаю.") |> P.status!(200)

      assert P.get!(ctx, doc["id"])["posted_at"]
    end

    test "VP-CF-3 any other word, a second command or 'да' cancels and acts on nothing", ctx do
      on!(ctx)

      for said <- ["да", "проведи документ", "отмена", "шум"] do
        doc = draft!(ctx)
        token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

        assert %{"outcome" => "cancelled"} =
                 confirm_voice(ctx, token, doc["id"], said) |> P.status!(200)

        assert P.get!(ctx, doc["id"])["state"] == "draft", said
        # no second try inside a token
        assert %{"outcome" => "cancelled"} =
                 confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(200)
      end
    end

    test "VP-CF-4 another user, another document and an unknown token are one 404", ctx do
      on!(ctx)
      doc = draft!(ctx)
      other = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      a = confirm_button(token, doc["id"], ctx.tok_u2) |> P.status!(404)
      b = confirm_button(token, other["id"], ctx.tok_a) |> P.status!(404)
      c = confirm_button("nope", doc["id"], ctx.tok_a) |> P.status!(404)
      [a, b, c] = Enum.map([a, b, c], &Map.delete(&1, "trace_id"))
      assert a == b and b == c
      assert P.get!(ctx, doc["id"])["state"] == "draft"
    end

    test "VP-CF-4b another tenant's document and token answer the same 404 as an unknown id",
         ctx do
      on!(ctx)
      VoicePost.put_enabled(ctx.b.schema_name, true)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      a = confirm_button(token, doc["id"], ctx.tok_b) |> P.status!(404)
      b = confirm_button(token, Ecto.UUID.generate(), ctx.tok_b) |> P.status!(404)
      assert Map.delete(a, "trace_id") == Map.delete(b, "trace_id")
      assert P.get!(ctx, doc["id"])["state"] == "draft"

      %{rows: [[open]]} =
        Letflow.Repo.query!(
          "SELECT count(*) FROM \"#{ctx.schema}\".stock_voice_confirmation WHERE used_at IS NULL"
        )

      assert open == 1
    end

    test "VP-CF-5 an expired token acts on nothing", ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      Letflow.Repo.query!(
        "UPDATE \"#{ctx.schema}\".stock_voice_confirmation SET expires_at = now() - interval '1 second'"
      )

      assert %{"reason" => "confirmation_expired"} =
               confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(422)

      assert P.get!(ctx, doc["id"])["state"] == "draft"
    end

    test "VP-CF-6 a document changed after the intent is refused: nothing is issued", ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      changed = D.body(ctx.ma, nil, %{"lines" => [Enum.at(D.body(ctx.ma)["lines"], 1)]})
      D.request(:put, "/documents/#{doc["id"]}", ctx.tok_a, changed) |> P.status!(200)

      assert %{"outcome" => "refused", "reason" => "document_changed"} =
               confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(200)

      assert P.get!(ctx, doc["id"])["state"] == "draft"
    end

    test "VP-CF-7 a switch turned OFF after the intent refuses the confirmation", ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")
      VoicePost.put_enabled(ctx.schema, false)

      assert %{"reason" => "voice_post_off"} =
               confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(422)
    end

    test "VP-CF-8 the confirm body is closed: an unknown key and a bad `by` are refused", ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")
      path = "/voice/documents/#{doc["id"]}/post-confirm"

      assert %{"reason" => "field_not_allowed"} =
               D.request(:post, path, ctx.tok_a, %{"token" => token, "by" => "button", "x" => 1})
               |> P.status!(422)

      assert %{"reason" => "field_invalid"} =
               D.request(:post, path, ctx.tok_a, %{"token" => token, "by" => "voice"})
               |> P.status!(422)

      assert %{"reason" => "field_invalid"} =
               D.request(:post, path, ctx.tok_a, ["x"]) |> P.status!(422)
    end

    test "VP-CF-9 the posting itself still obeys the engine: a user who cannot complete the task is refused",
         ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")
      # the approve right is re-checked at the confirmation too
      assert %{"reason" => "post_not_permitted"} =
               confirm_button(token, doc["id"], ctx.tok_keeper) |> P.status!(403)
    end
  end

  describe "audit" do
    test "VP-AU-1 one entry per confirmed action with both phrases, none for a cancel, no audio",
         ctx do
      on!(ctx)
      posted = draft!(ctx)
      t1 = intent(ctx, posted["id"]) |> P.status!(200) |> Map.fetch!("token")
      confirm_voice(ctx, t1, posted["id"], "Подтверждаю") |> P.status!(200)

      cancelled = draft!(ctx)
      t2 = intent(ctx, cancelled["id"]) |> P.status!(200) |> Map.fetch!("token")
      confirm_voice(ctx, t2, cancelled["id"], "да") |> P.status!(200)

      all = voice_audit(ctx)
      # one "issuing" entry (written inside the issuing transaction) plus the final one per action
      assert Enum.count(all, &(&1["outcome"] == "issuing")) == 1
      entries = Enum.reject(all, &(&1["outcome"] == "issuing"))
      assert length(entries) == 2

      assert Enum.any?(
               entries,
               &(&1["outcome"] == "posted" and &1["by"] == "voice" and
                   &1["command_transcript"] == "проведи документ" and
                   &1["confirmation_transcript"] == "подтверждаю" and &1["lang"] == "ru" and
                   is_binary(&1["content_hash"]))
             )

      assert Enum.any?(
               entries,
               &(&1["outcome"] == "cancelled" and &1["reason"] == "not_confirmed" and
                   is_nil(&1["confirmation_transcript"]) and is_nil(&1["command_transcript"]))
             )

      refute Jason.encode!(entries) =~ "ftyp"
    end

    test "VP-AU-2 the persisted audit rows carry the server-resolved actor and the document; a replay adds none",
         ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")
      confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(200)
      confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(200)

      %{rows: rows} =
        Letflow.Repo.query!(
          "SELECT actor_id::text, resource_id::text, after_state->>'by' FROM \"#{ctx.schema}\".audit_entries WHERE action = 'stock.document.voice_post'"
        )

      assert length(rows) == 2

      assert Enum.all?(rows, fn [actor, res, by] ->
               is_binary(actor) and res == doc["id"] and by == "button"
             end)

      assert rows |> Enum.map(&hd/1) |> Enum.uniq() |> length() == 1
    end
  end

  describe "concurrency and recovery" do
    test "VP-IN-8 simultaneous intents of one user leave exactly one open confirmation", ctx do
      on!(ctx)
      docs = for _ <- 1..4, do: draft!(ctx)

      docs
      |> Enum.map(fn doc -> Task.async(fn -> intent(ctx, doc["id"]) end) end)
      |> Task.await_many(30_000)
      |> Enum.each(&P.status!(&1, 200))

      %{rows: [[open]]} =
        Letflow.Repo.query!(
          "SELECT count(*) FROM \"#{ctx.schema}\".stock_voice_confirmation WHERE used_at IS NULL"
        )

      assert open == 1
    end

    test "VP-CF-10 a claim interrupted before its outcome is recovered from the stored document",
         ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      Letflow.Repo.query!(
        "UPDATE \"#{ctx.schema}\".stock_voice_confirmation SET used_at = now() - interval '5 minutes', by = 'button', outcome = NULL"
      )

      assert %{"outcome" => "refused", "reason" => "interrupted"} =
               confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(200)

      assert %{"outcome" => "refused"} =
               confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(200)
    end

    test "VP-CF-12 two simultaneous recoveries of a stalled claim write one outcome and one audit",
         ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      Letflow.Repo.query!(
        "UPDATE \"#{ctx.schema}\".stock_voice_confirmation SET used_at = now() - interval '5 minutes', by = 'button', outcome = NULL"
      )

      [1, 2]
      |> Enum.map(fn _ -> Task.async(fn -> confirm_button(token, doc["id"], ctx.tok_a) end) end)
      |> Task.await_many(30_000)
      |> Enum.each(&P.status!(&1, 200))

      assert length(voice_audit(ctx)) == 1
    end

    for {name, said} <- [{"confirmation", "Подтверждаю"}, {"cancellation", "отмена"}] do
      test "VP-CF-13 a token that expires during transcription of a #{name} is a typed expiry",
           ctx do
        on!(ctx)
        doc = draft!(ctx)
        token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")
        schema = ctx.schema

        VoiceDoubles.install!(
          speech: fn audio ->
            Letflow.Repo.query!(
              "UPDATE \"#{schema}\".stock_voice_confirmation SET expires_at = now() - interval '1 second'"
            )

            {:ok, binary_part(audio, byte_size(@m4a), byte_size(audio) - byte_size(@m4a))}
          end
        )

        assert %{"reason" => "confirmation_expired"} =
                 confirm_voice(ctx, token, doc["id"], unquote(said)) |> P.status!(422)

        assert P.get!(ctx, doc["id"])["state"] == "draft"
        assert voice_audit(ctx) == []
      end
    end

    test "VP-CF-11 an in-flight claim answers 409, not a second action", ctx do
      on!(ctx)
      doc = draft!(ctx)
      token = intent(ctx, doc["id"]) |> P.status!(200) |> Map.fetch!("token")

      Letflow.Repo.query!(
        "UPDATE \"#{ctx.schema}\".stock_voice_confirmation SET used_at = now(), by = 'button', outcome = NULL"
      )

      assert %{"reason" => "confirmation_in_progress"} =
               confirm_button(token, doc["id"], ctx.tok_a) |> P.status!(409)
    end

    test "VP-IN-9 an unknown id answers 404 before the permission detail, like a foreign one",
         ctx do
      on!(ctx)
      a = intent(ctx, Ecto.UUID.generate(), "Проведи документ", ctx.tok_keeper) |> P.status!(404)

      b =
        confirm_button("x", Ecto.UUID.generate(), ctx.tok_keeper) |> P.status!(404)

      assert is_map(a) and is_map(b)
    end
  end
end
