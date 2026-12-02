Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.VoiceTranscribeRouterTest do
  @moduledoc """
  T-3567 / SR-8 A10: `POST /voice/transcribe` through the full router with real tokens. Tests T-ACL-1,
  T-MAT-1..4, T-TEN-1, T-LIM-1, T-NIL-1. Provider calls go to `Letflow.Support.VoiceDoubles`.
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureLog

  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Locations
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.Support.VoiceDoubles

  @max 10_485_760
  @m4a <<0, 0, 0, 24, "ftypM4A ", 0, 0, 0, 0>>
  @webm <<0x1A, 0x45, 0xDF, 0xA3, 0, 0, 0, 0>>

  setup do
    ctx = S.setup_oidc!([:a, :b, :s, :c])
    a = S.tenant!("stk-va", ctx.names.a)
    b = S.tenant!("stk-vb", ctx.names.b)

    Map.merge(ctx, %{
      a: a,
      b: b,
      ma: D.masters!(a.schema_name),
      mb: D.masters!(b.schema_name),
      tok_a: S.token(ctx, :a, ["TENANT_ADMIN"]),
      tok_b: S.token(ctx, :b, ["TENANT_ADMIN"])
    })
  end

  defp status!(conn, status) do
    assert conn.status == status, "expected #{status}, got #{conn.status}: #{conn.resp_body}"
    S.json(conn)
  end

  defp auth(conn, token, extra \\ []) do
    Enum.reduce(extra, Plug.Conn.put_req_header(conn, "authorization", "Bearer " <> token), fn
      {k, v}, acc -> Plug.Conn.put_req_header(acc, k, v)
    end)
  end

  defp call(conn), do: Letflow.Router.call(conn, Letflow.Router.init([]))

  # A real multipart body: parts are `{name, filename | nil, data}`.
  defp multipart(parts) do
    boundary = "----lfvoice"

    body =
      Enum.map_join(parts, fn
        {name, nil, data} ->
          "--#{boundary}\r\ncontent-disposition: form-data; name=\"#{name}\"\r\n\r\n#{data}\r\n"

        {name, file, data} ->
          "--#{boundary}\r\ncontent-disposition: form-data; name=\"#{name}\"; filename=\"#{file}\"\r\n" <>
            "content-type: audio/webm\r\n\r\n#{data}\r\n"
      end) <> "--#{boundary}--\r\n"

    {"multipart/form-data; boundary=" <> boundary, body}
  end

  defp m4a(size), do: @m4a <> :binary.copy(<<0>>, size - byte_size(@m4a))

  defp calls do
    receive do
      {:speech, _, _, _} = call -> [call | calls()]
      {:model, _, _} = call -> [call | calls()]
    after
      0 -> []
    end
  end

  defp snapshot(schema) do
    for table <- ["entity_record_latest", "events", "audit_entries"] do
      %{rows: [[n]]} = Letflow.Repo.query!("SELECT count(*) FROM \"#{schema}\".\"#{table}\"")
      n
    end
  end

  defp reasons(conn, status) do
    body = status!(conn, status)
    {body["reason"], body["source"], body["field"]}
  end

  defp transcribe(token, target, data \\ @m4a, lang \\ "ru") do
    {ct, body} =
      multipart([{"audio", "a.m4a", data}, {"lang", nil, lang}, {"target", nil, target}])

    Plug.Test.conn(:post, S.base() <> "/voice/transcribe", body)
    |> Plug.Conn.put_req_header("content-type", ct)
    |> auth(token)
    |> call()
  end

  describe "transcribe" do
    test "T-ACL-1 a tenant admin gets 200; a task worker is forbidden", ctx do
      VoiceDoubles.install!()
      body = transcribe(ctx.tok_a, "note") |> status!(200)
      assert body == %{"transcript" => "transcript", "match" => "none", "candidates" => []}
      calls = calls()
      refute Enum.any?(calls, &match?({:model, _, _}, &1))

      tok = S.token(ctx, :b, ["TASK_WORKER"])
      assert transcribe(tok, "note").status in [403, 404]
    end

    test "T-MAT-1 an exact code is one match for every record target", ctx do
      schema = ctx.a.schema_name
      m = ctx.ma
      {:ok, loc} = Locations.lookup(schema, m.location)
      {:ok, item} = CatalogItems.lookup(schema, m.item)
      {:ok, sup} = CatalogItems.lookup(schema, m.supplier)

      for {target, rec, id} <- [
            {"location", loc, m.location},
            {"item", item, m.item},
            {"supplier", sup, m.supplier}
          ] do
        VoiceDoubles.install!(speech: {:ok, rec["code"]})
        body = transcribe(ctx.tok_a, target) |> status!(200)

        assert %{
                 "match" => "code",
                 "candidates" => [%{"id" => ^id, "code" => code, "score" => 1.0}]
               } =
                 body

        assert code == rec["code"]
      end
    end

    test "T-MAT-2 a name is a name match, a stranger is none", ctx do
      {:ok, item} = CatalogItems.lookup(ctx.a.schema_name, ctx.ma.item)
      VoiceDoubles.install!(speech: {:ok, item["name"]})
      body = transcribe(ctx.tok_a, "item") |> status!(200)
      assert body["match"] in ["name", "code"]
      assert Enum.any?(body["candidates"], &(&1["id"] == ctx.ma.item))

      VoiceDoubles.install!(speech: {:ok, "qwertyuiop zzxxcc"})

      assert %{"match" => "none", "candidates" => []} =
               transcribe(ctx.tok_a, "item") |> status!(200)
    end

    test "T-MAT-3 a bad or missing target is 422", ctx do
      VoiceDoubles.install!()
      assert {"field_invalid", _, "target"} = reasons(transcribe(ctx.tok_a, "lot"), 422)

      {ct, body} = multipart([{"audio", "a.m4a", @m4a}, {"lang", nil, "ru"}])

      conn =
        Plug.Test.conn(:post, S.base() <> "/voice/transcribe", body)
        |> Plug.Conn.put_req_header("content-type", ct)
        |> auth(ctx.tok_a)
        |> call()

      assert {"field_invalid", _, "target"} = reasons(conn, 422)
    end

    test "T-TEN-1 tenant A's codes are never candidates for tenant B", ctx do
      {:ok, loc} = Locations.lookup(ctx.a.schema_name, ctx.ma.location)
      VoiceDoubles.install!(speech: {:ok, loc["code"]})
      body = transcribe(ctx.tok_b, "location") |> status!(200)
      refute Enum.any?(body["candidates"], &(&1["id"] == ctx.ma.location))
    end

    test "T-LIM-1 the limits of the draft route hold", ctx do
      VoiceDoubles.install!()
      transcribe(ctx.tok_a, "note", m4a(@max + 1)) |> status!(413)
      transcribe(ctx.tok_a, "note", "not audio at all") |> status!(415)
      assert {"bad_language", _, _} = reasons(transcribe(ctx.tok_a, "note", @m4a, "en"), 422)
      VoiceDoubles.install!(speech_on: false)
      assert {"speech_off", "speech", _} = reasons(transcribe(ctx.tok_a, "note"), 503)
    end

    test "T-NIL-1 nothing is stored and the log holds no transcript", ctx do
      schema = ctx.a.schema_name
      VoiceDoubles.install!(speech: {:ok, "ZZ-spoken-phrase-93"})
      transcribe(ctx.tok_a, "note") |> status!(200)
      before = snapshot(schema)

      log =
        capture_log([level: :debug], fn ->
          transcribe(ctx.tok_a, "item") |> status!(200)
          transcribe(ctx.tok_a, "note") |> status!(200)
        end)

      refute log =~ "ZZ-spoken-phrase-93"
      assert snapshot(schema) == before
    end
  end
end
