Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.VoiceTranscribeRouteTest do
  @moduledoc """
  T-3657 / SR-8 A10: `POST /voice/transcribe` of module `stock` through the full router with real
  OIDC tokens on committed tenants. The speech client is the double of `Letflow.Support.VoiceDoubles`;
  no model call, nothing stored.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Locations
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.Support.VoiceDoubles

  @m4a <<0, 0, 0, 24, "ftypM4A ", 0, 0, 0, 0>>

  setup do
    ctx = S.setup_oidc!([:a, :b, :c])
    a = S.tenant!("stk-tra", ctx.names.a)
    b = S.tenant!("stk-trb", ctx.names.b)

    Map.merge(ctx, %{
      a: a,
      b: b,
      ma: D.masters!(a.schema_name),
      mb: D.masters!(b.schema_name),
      tok_a: S.token(ctx, :a, ["TENANT_ADMIN"])
    })
  end

  defp dispatch(conn), do: Letflow.Router.call(conn, Letflow.Router.init([]))

  defp post(token, parts) do
    boundary = "----lftr"

    body =
      Enum.map_join(parts, fn
        {name, nil, data} ->
          "--#{boundary}\r\ncontent-disposition: form-data; name=\"#{name}\"\r\n\r\n#{data}\r\n"

        {name, file, data} ->
          "--#{boundary}\r\ncontent-disposition: form-data; name=\"#{name}\"; filename=\"#{file}\"\r\n" <>
            "content-type: audio/webm\r\n\r\n#{data}\r\n"
      end) <> "--#{boundary}--\r\n"

    Plug.Test.conn(:post, S.base() <> "/voice/transcribe", body)
    |> Plug.Conn.put_req_header("content-type", "multipart/form-data; boundary=" <> boundary)
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> dispatch()
  end

  defp ask(token, target, lang \\ "ru", audio \\ @m4a) do
    post(token, [{"audio", "a.m4a", audio}, {"lang", nil, lang}, {"target", nil, target}])
  end

  defp status!(conn, status) do
    assert conn.status == status, "expected #{status}, got #{conn.status}: #{conn.resp_body}"
    S.json(conn)
  end

  defp calls do
    receive do
      {:speech, _, _, _} = c -> [c | calls()]
      {:model, _, _} = c -> [c | calls()]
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

  test "TR-1 a spoken location code matches by code, no model call, nothing written", ctx do
    {:ok, loc} = Locations.lookup(ctx.a.schema_name, ctx.ma.location)
    VoiceDoubles.install!(speech: {:ok, String.downcase(loc["code"])})
    # The first request of a user provisions the user row (an audit line): warm up, then count.
    ask(ctx.tok_a, "location") |> status!(200)
    calls()
    before = snapshot(ctx.a.schema_name)

    body = ask(ctx.tok_a, "location") |> status!(200)

    assert body["match"] == "code"
    assert body["transcript"] == String.downcase(loc["code"])
    assert [%{"id" => id, "code" => code, "name" => _, "score" => 1.0}] = body["candidates"]
    assert id == ctx.ma.location and code == loc["code"]
    assert [{:speech, "audio/mp4", "ru", _}] = calls()
    assert snapshot(ctx.a.schema_name) == before
  end

  test "TR-2 item, supplier, org unit and responsible targets find their records", ctx do
    {:ok, item} = CatalogItems.lookup(ctx.a.schema_name, ctx.ma.item)

    for {target, id, code} <- [
          {"item", ctx.ma.item, item["code"]},
          {"supplier", ctx.ma.supplier, nil},
          {"org_unit", ctx.ma.unit, nil},
          {"responsible", ctx.ma.employee, nil}
        ] do
      code = code || code_of(ctx.a.schema_name, target, id)
      VoiceDoubles.install!(speech: {:ok, code})
      body = ask(ctx.tok_a, target) |> status!(200)
      assert Enum.any?(body["candidates"], &(&1["id"] == id)), "#{target}: #{inspect(body)}"
      assert length(body["candidates"]) <= 5
    end
  end

  defp code_of(schema, target, id) do
    type = %{"supplier" => "catalog_counterparty", "org_unit" => "org_unit"}
    {:ok, rec} = Letflow.Modules.ReadApi.lookup(schema, id, [type[target] || "org_employee"])
    rec["code"]
  end

  test "TR-3 nothing matches: none and no candidates; note never matches", ctx do
    VoiceDoubles.install!(speech: {:ok, "qqqqzzzz"})
    assert %{"match" => "none", "candidates" => []} = ask(ctx.tok_a, "location") |> status!(200)
    assert %{"match" => "none", "candidates" => []} = ask(ctx.tok_a, "note") |> status!(200)
  end

  test "TR-4 records of another tenant are never offered", ctx do
    {:ok, loc_b} = Locations.lookup(ctx.b.schema_name, ctx.mb.location)
    VoiceDoubles.install!(speech: {:ok, loc_b["code"]})
    body = ask(ctx.tok_a, "location") |> status!(200)
    refute Enum.any?(body["candidates"], &(&1["id"] == ctx.mb.location))
  end

  test "TR-5 refusals: target, lang, audio, extra field, format, size, no speech key", ctx do
    VoiceDoubles.install!()
    p = fn conn, s -> status!(conn, s)["reason"] end

    assert p.(ask(ctx.tok_a, "price"), 422) == "field_invalid"

    assert p.(post(ctx.tok_a, [{"audio", "a.m4a", @m4a}, {"lang", nil, "ru"}]), 422) ==
             "field_invalid"

    assert p.(ask(ctx.tok_a, "item", "en"), 422) == "bad_language"

    assert p.(post(ctx.tok_a, [{"lang", nil, "ru"}, {"target", nil, "item"}]), 422) ==
             "field_invalid"

    extra = [
      {"audio", "a.m4a", @m4a},
      {"lang", nil, "ru"},
      {"target", nil, "item"},
      {"kind", nil, "x"}
    ]

    assert p.(post(ctx.tok_a, extra), 422) == "field_not_allowed"
    assert p.(ask(ctx.tok_a, "item", "ru", "plain text"), 415) == "audio_format"

    big = @m4a <> :binary.copy(<<0>>, 10_485_760)
    assert p.(ask(ctx.tok_a, "item", "ru", big), 413) == "audio_too_large"
    assert calls() == []

    VoiceDoubles.install!(speech_on: false)
    assert p.(ask(ctx.tok_a, "item"), 503) == "speech_off"
  end

  test "TR-6 a provider failure is 502/504 without its body", ctx do
    VoiceDoubles.install!(speech: {:error, :provider_timeout})
    assert ask(ctx.tok_a, "item") |> status!(504) |> Map.get("reason") == "provider_timeout"
    VoiceDoubles.install!(speech: :raise)
    conn = ask(ctx.tok_a, "item")
    status!(conn, 502)
    refute conn.resp_body =~ VoiceDoubles.sentinel()
  end

  test "TR-7 no bearer token is 401, a tenant without the module is 404", ctx do
    VoiceDoubles.install!()

    conn =
      Plug.Test.conn(:post, S.base() <> "/voice/transcribe", "")
      |> dispatch()

    assert conn.status in [401, 403]

    S.tenant!("stk-trref", ctx.names.c, install: false)
    tok = S.token(ctx, :c, ["TENANT_ADMIN"], sub: "ref-admin-tr")
    ask(tok, "item") |> status!(404)
    assert calls() == []
  end
end
