Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.VoiceTranscribeRouteTest do
  @moduledoc """
  T-3657 / SR-8 A10: `POST /voice/transcribe` of module `stock` through the full router with real
  OIDC tokens on committed tenants. The speech client is the double of `Letflow.Support.VoiceDoubles`;
  no model call, nothing stored.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Locations
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.Support.ScopeOnFixture, as: SO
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

  @tag timeout: 120_000
  test "T-4050 field route resolves letter names with either supported speech hint", ctx do
    for {phrase, code} <- [
          {"эр дэ четыре", "RD4"},
          {"эл а три", "LA3"},
          {"эр а двенадцать", "RA12"}
        ] do
      {:ok, node} =
        Locations.create_node(
          ctx.a.schema_name,
          %{"code" => code, "name" => "Полка", "node_kind" => "zone"},
          %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
        )

      for lang <- ~w(ru kk) do
        VoiceDoubles.install!(speech: {:ok, phrase})
        body = ask(ctx.tok_a, "location", lang) |> status!(200)
        assert body["transcript"] == phrase
        assert body["match"] == "code"
        assert [%{"id" => id, "code" => ^code}] = body["candidates"]
        assert id == node["record_id"]
        assert [{:speech, "audio/mp4", ^lang, _}] = calls()
      end
    end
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

  # A user of tenant A whose only role row is scoped to the unit of `ctx.ma` (not tenant-wide).
  defp scoped_token!(ctx, role, sub) do
    schema = ctx.a.schema_name
    tok = S.token(ctx, :a, [role], sub: sub)
    ask(tok, "note")

    user =
      Letflow.Repo.one!(
        from(u in Letflow.Identity.User, where: u.username == ^sub),
        prefix: schema
      )

    group = Letflow.Support.RoleScopeGrantsFixture.group_of!(schema, role)
    _ = Letflow.Support.RoleScopeGrantsFixture.raw_delete_rows!(schema, group, role)

    :ok =
      Letflow.Support.RoleScopeGrantsFixture.raw_user_row!(schema, user.id, role, ctx.ma.unit)

    tok
  end

  test "TR-8 a scoped caller sees only its own org unit and no employees (INV-2)", ctx do
    schema = ctx.a.schema_name
    other_unit = D.unit!(schema)
    own_code = code_of(schema, "org_unit", ctx.ma.unit)
    other_code = code_of(schema, "org_unit", other_unit)
    emp_code = code_of(schema, "responsible", ctx.ma.employee)
    refute own_code == other_code

    # Tenant-wide first (the scoped grant below replaces the role rows): the filter is what hides
    # the other unit and the employees from the scoped user.
    VoiceDoubles.install!(speech: {:ok, other_code})
    wide = ask(ctx.tok_a, "org_unit") |> status!(200)
    assert Enum.any?(wide["candidates"], &(&1["id"] == other_unit))
    VoiceDoubles.install!(speech: {:ok, emp_code})
    wide_emp = ask(ctx.tok_a, "responsible") |> status!(200)
    assert Enum.any?(wide_emp["candidates"], &(&1["id"] == ctx.ma.employee))

    # Route level: the route is classified tenant-wide, so a scoped caller is refused 403 at the
    # gate before any record is read.
    :ok = SO.store_mode!(ctx.a, :on)
    tok = scoped_token!(ctx, "STOREKEEPER", "scoped-voice")
    VoiceDoubles.install!(speech: {:ok, other_code})

    for target <- ["org_unit", "responsible", "item"] do
      conn = ask(tok, target)
      assert conn.status in [403, 404], "#{target}: #{conn.status}"
    end

    # Context level (the INV-2 filter behind the gate): a node scope sees its own unit only and no
    # employees.
    path = Path.join(System.tmp_dir!(), "tr8-#{System.unique_integer([:positive])}.m4a")
    File.write!(path, @m4a)
    on_exit(fn -> File.rm(path) end)
    scope = {:nodes, [ctx.ma.unit]}

    call = fn target, code ->
      VoiceDoubles.install!(speech: {:ok, code})

      params = %{
        "audio" => %Plug.Upload{path: path, filename: "a.m4a"},
        "lang" => "ru",
        "target" => target
      }

      assert {:ok, body} =
               Letflow.Modules.Stock.VoiceService.transcribe_audio(schema, params, scope)

      body
    end

    other = call.("org_unit", other_code)
    assert other.match == :none or other.match == "none"
    assert other.candidates == []

    own = call.("org_unit", own_code)
    assert Enum.map(own.candidates, & &1.id) == [ctx.ma.unit]

    assert call.("responsible", emp_code).candidates == []
  end
end
