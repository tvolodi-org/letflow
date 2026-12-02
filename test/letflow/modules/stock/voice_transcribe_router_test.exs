Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.VoiceTranscribeRouterTest do
  @moduledoc """
  T-3656: `POST /voice/transcribe` of module `stock` through the full router with real OIDC tokens on
  committed tenants. The speech provider is the double of `Letflow.Support.VoiceDoubles`; the match is
  `VoiceMatch` (no second matcher). Tests: TR-1 code match, TR-2 name match, TR-3 none, TR-4 tenant
  isolation (INV-1/INV-10), TR-5 refusals (INV-8).
  """

  use Letflow.DataCase, async: false

  alias Letflow.Modules.Locations
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.Support.VoiceDoubles

  @m4a <<0, 0, 0, 24, "ftypM4A ", 0, 0, 0, 0>>

  setup do
    ctx = S.setup_oidc!([:a, :b])
    a = S.tenant!("stk-tra", ctx.names.a)
    b = S.tenant!("stk-trb", ctx.names.b)
    Map.merge(ctx, %{a: a, b: b, tok_a: S.token(ctx, :a, ["TENANT_ADMIN"])})
  end

  defp node!(schema, code, name) do
    {:ok, node} =
      Locations.create_node(
        schema,
        %{"code" => code, "name" => name, "node_kind" => "zone"},
        %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
      )

    node
  end

  defp post(token, parts, ct_parts \\ nil) do
    boundary = "----lftr"

    body =
      Enum.map_join(parts, fn
        {name, nil, data} ->
          "--#{boundary}\r\ncontent-disposition: form-data; name=\"#{name}\"\r\n\r\n#{data}\r\n"

        {name, file, data} ->
          "--#{boundary}\r\ncontent-disposition: form-data; name=\"#{name}\"; filename=\"#{file}\"\r\n" <>
            "content-type: audio/webm\r\n\r\n#{data}\r\n"
      end) <> "--#{boundary}--\r\n"

    ct = ct_parts || "multipart/form-data; boundary=" <> boundary

    Plug.Test.conn(:post, S.base() <> "/voice/transcribe", body)
    |> Plug.Conn.put_req_header("content-type", ct)
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> Letflow.Router.call(Letflow.Router.init([]))
  end

  defp spoken(token, words, extra \\ []) do
    VoiceDoubles.install!(speech: {:ok, words})
    post(token, [{"audio", "a.m4a", @m4a}, {"lang", nil, "ru"}] ++ extra)
  end

  defp ok!(conn) do
    assert conn.status == 200, "got #{conn.status}: #{conn.resp_body}"
    S.json(conn)
  end

  test "TR-1 a spoken code is a code match with one candidate", ctx do
    n = node!(ctx.a.schema_name, "RI2", "Right shelf")
    body = spoken(ctx.tok_a, "справа и два") |> ok!()
    assert body["transcript"] == "справа и два"
    id = n["record_id"]

    assert %{
             "match" => "code",
             "candidates" => [
               %{"id" => ^id, "code" => "RI2", "name" => "Right shelf", "score" => _}
             ]
           } =
             body["matches"]["location"]
  end

  test "TR-2 a spoken name is a name match with several candidates", ctx do
    node!(ctx.a.schema_name, "W1", "Склад основной")
    node!(ctx.a.schema_name, "W2", "Склад запасной")
    body = spoken(ctx.tok_a, "склад", [{"fields", nil, "location,to_location"}]) |> ok!()
    loc = body["matches"]["location"]
    assert loc["match"] == "name"
    assert length(loc["candidates"]) == 2
    assert Enum.all?(loc["candidates"], &(Map.keys(&1) |> Enum.sort() == ~w(code id name score)))
    assert body["matches"]["to_location"] == loc
  end

  test "TR-3 nothing found is none with no candidates", ctx do
    node!(ctx.a.schema_name, "W1", "Склад")
    body = spoken(ctx.tok_a, "зябликово") |> ok!()
    assert body["matches"]["location"] == %{"match" => "none", "candidates" => []}
  end

  test "TR-4 a record of another tenant is never returned", ctx do
    node!(ctx.b.schema_name, "ZZ9", "Чужой склад")
    node!(ctx.a.schema_name, "W1", "Свой")
    body = spoken(ctx.tok_a, "чужой склад") |> ok!()
    assert body["matches"]["location"]["candidates"] == []
    refute spoken(ctx.tok_a, "ZZ9") |> ok!() |> Jason.encode!() |> String.contains?("Чужой")
  end

  test "TR-5 refusals are clean: no audio, bad fields, bad format, not multipart, too large",
       ctx do
    VoiceDoubles.install!()
    assert post(ctx.tok_a, [{"lang", nil, "ru"}]).status == 422

    assert post(ctx.tok_a, [{"audio", "a", @m4a}, {"lang", nil, "ru"}, {"fields", nil, "bogus"}]).status ==
             422

    assert post(ctx.tok_a, [{"audio", "a", "plain text"}, {"lang", nil, "ru"}]).status == 415

    big = @m4a <> :binary.copy(<<0>>, 10_485_760)
    assert post(ctx.tok_a, [{"audio", "a", big}, {"lang", nil, "ru"}]).status == 413

    json =
      Plug.Test.conn(:post, S.base() <> "/voice/transcribe", "[1]")
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_a)
      |> Letflow.Router.call(Letflow.Router.init([]))

    assert json.status == 422
    _ = D
  end
end
