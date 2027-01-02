Code.require_file("../stock/stock_fixture.exs", __DIR__)
Code.require_file("../assets/assets_fixture.exs", __DIR__)

defmodule Letflow.Modules.Maintenance.ClassesRouterTest do
  @moduledoc """
  M-6 (REQ-914, BP-MAINTENANCE-24/25) through the full `Letflow.Router` with real OIDC bearer tokens on
  committed tenants: CL (classes), LK (card link and exceptions), CB/ST (the derived plan and the
  combine setting), OF (order fields), SC (isolation, roles, flag). `async: false`, Sandbox `:auto`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsFixture, as: A
  alias Letflow.Audit.Entry
  alias Letflow.Modules.Installs
  alias Letflow.StockFixture, as: S

  @base "/api/v1/modules/maintenance"
  @modules ["org", "catalog_items", "locations", "codes", "stock", "assets", "maintenance"]

  setup do
    ctx = S.setup_oidc!([:a, :b, :s, :n])
    a = tenant!("mnt-ra", ctx.names.a)
    b = tenant!("mnt-rb", ctx.names.b)

    ctx =
      Map.merge(ctx, %{
        a: a,
        b: b,
        tok_a: S.token(ctx, :a, ["TENANT_ADMIN"]),
        tok_b: S.token(ctx, :b, ["TENANT_ADMIN"])
      })

    {:ok, Map.merge(ctx, %{unit_a: unit!(ctx.tok_a), unit_b: unit!(ctx.tok_b)})}
  end

  defp tenant!(prefix, realm) do
    t = S.tenant!(prefix, realm, install: false)
    {:ok, _} = Letflow.Entities.EventTypes.seed!(t.schema_name)
    on_exit(fn -> S.drop_pack_rows!(t.tenant_id) end)

    for m <- @modules do
      {:ok, _} =
        Installs.install(m, Ecto.UUID.generate(),
          prefix: t.schema_name,
          rationale: "test: M-6"
        )
    end

    t
  end

  defp req(method, path, token, body) do
    conn =
      case body do
        nil -> Plug.Test.conn(method, path)
        body -> Plug.Test.conn(method, path, Jason.encode!(body))
      end

    conn
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp key, do: Ecto.UUID.generate()
  defp mnt(tok, method, path, body \\ nil), do: req(method, @base <> path, tok, body)

  defp ok!(conn, status) do
    assert conn.status == status, "expected #{status}, got #{conn.status}: #{conn.resp_body}"
    Jason.decode!(conn.resp_body)
  end

  defp org!(tok, path, body) do
    ok!(
      req(:post, "/api/v1/modules/org" <> path, tok, Map.put(body, "idempotency_key", key())),
      201
    )
  end

  defp unit!(tok) do
    n = System.unique_integer([:positive])

    le =
      org!(tok, "/legal-entities", %{
        "code" => "L#{n}",
        "name" => "L#{n}",
        "bin" => String.pad_leading("#{n}", 12, "1")
      })["record_id"]

    site =
      org!(tok, "/sites", %{"code" => "S#{n}", "name" => "S#{n}", "legal_entity_id" => le})[
        "record_id"
      ]

    org!(tok, "/units", %{
      "code" => "U#{n}",
      "name" => "U#{n}",
      "legal_entity_id" => le,
      "site_id" => site
    })["record_id"]
  end

  defp card!(schema, unit, extra \\ %{}) do
    n = "M-#{System.unique_integer([:positive])}"

    A.card!(
      schema,
      n,
      Map.merge(
        %{
          "org_unit_id" => unit,
          "acquisition_cost" => "987654321.000000000",
          "name" => "Pump #{n}"
        },
        extra
      )
    ).record_id
  end

  @wts [
    %{"key" => "check", "name" => "Check", "period_value" => 1, "period_unit" => "month"},
    %{"key" => "lube", "name" => "Lubrication", "period_value" => 3, "period_unit" => "month"}
  ]

  defp class!(ctx, code \\ nil, wts \\ @wts) do
    code = code || "C#{System.unique_integer([:positive])}"

    ok!(
      mnt(ctx.tok_a, :post, "/classes", %{
        "code" => code,
        "name" => "Pumps",
        "work_types" => wts,
        "idempotency_key" => key()
      }),
      201
    )
  end

  describe "CL: classes" do
    test "CL-1/CL-3/CL-4 create, read, replace, end, duplicate code", ctx do
      c = class!(ctx, "PUMP")
      assert Enum.map(c["work_types"], & &1["period_value"]) == [1, 3]
      assert ok!(mnt(ctx.tok_a, :get, "/classes/#{c["id"]}"), 200)["card_count"] == 0

      assert [%{"code" => "PUMP"}] =
               ok!(mnt(ctx.tok_a, :get, "/classes?active=true"), 200)["rows"]

      dup = %{"code" => "PUMP", "name" => "x", "work_types" => @wts, "idempotency_key" => key()}
      assert ok!(mnt(ctx.tok_a, :post, "/classes", dup), 409)["reason"] == "class_code_taken"

      one = [%{"key" => "oil", "name" => "Oil", "period_value" => 6, "period_unit" => "month"}]
      body = %{"name" => "Pumps 2", "work_types" => one, "active" => false}
      put = ok!(mnt(ctx.tok_a, :put, "/classes/#{c["id"]}", body), 200)
      assert put["active"] == false
      assert [%{"key" => "oil"}] = put["work_types"]

      bad = Map.put(body, "code", "OTHER")

      assert ok!(mnt(ctx.tok_a, :put, "/classes/#{c["id"]}", bad), 422)["reason"] ==
               "field_not_allowed"

      assert [] == ok!(mnt(ctx.tok_a, :get, "/classes?active=true"), 200)["rows"]
    end

    test "CL-1x: an x_ key of the body is dropped, not refused (REQ-550 slice I3)", ctx do
      # Design `docs/design/x-values-on-module-managed-types.md` section 5.3: a module route that
      # takes a record document drops an `x_` key of the body. `maintenance_class` is an
      # EXTENSIBLE type (the maintenance module closes the request and the order only).
      c =
        ok!(
          mnt(ctx.tok_a, :post, "/classes", %{
            "code" => "PUMPX",
            "name" => "Pumps",
            "work_types" => @wts,
            "x_note" => "attempt",
            "idempotency_key" => key()
          }),
          201
        )

      assert c["code"] == "PUMPX"
      refute Map.has_key?(c, "x_note")
    end

    test "CL-2 refusals write nothing", ctx do
      w = hd(@wts)

      for {reason, wts} <- [
            {"work_types_invalid", []},
            {"work_types_invalid", List.duplicate(w, 21)},
            {"work_type_key_duplicate", [w, w]},
            {"work_type_invalid", [Map.put(w, "period_value", 0)]},
            {"work_type_invalid", [Map.put(w, "period_unit", "week")]},
            {"work_type_invalid", [Map.put(w, "name", " ")]},
            {"work_type_invalid", [Map.put(w, "extra", 1)]}
          ] do
        b = %{"code" => "X1", "name" => "x", "work_types" => wts, "idempotency_key" => key()}
        assert ok!(mnt(ctx.tok_a, :post, "/classes", b), 422)["reason"] == reason
      end

      b = %{"code" => "bad code", "name" => "x", "work_types" => @wts, "idempotency_key" => key()}
      assert ok!(mnt(ctx.tok_a, :post, "/classes", b), 422)["reason"] == "code_invalid"
      assert [] == ok!(mnt(ctx.tok_a, :get, "/classes"), 200)["rows"]
    end

    test "CL-5 idempotency", ctx do
      k = key()
      b = %{"code" => "ID1", "name" => "x", "work_types" => @wts, "idempotency_key" => k}
      first = ok!(mnt(ctx.tok_a, :post, "/classes", b), 201)
      assert first["id"] == ok!(mnt(ctx.tok_a, :post, "/classes", b), 201)["id"]
      other = Map.put(b, "name", "y")

      assert ok!(mnt(ctx.tok_a, :post, "/classes", other), 409)["reason"] ==
               "idempotency_key_reuse"
    end
  end

  describe "LK/CB/ST: link, plan, setting" do
    test "LK-1..4 and CB through the plan route; ST-1..3 the setting", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      path = "/cards/#{card}/class"

      assert %{"works" => [], "class" => nil} =
               ok!(mnt(ctx.tok_a, :get, "/cards/#{card}/plan"), 200)

      assert ok!(mnt(ctx.tok_a, :get, "/settings"), 200)["combine_mode"] == "absorb"

      link = ok!(mnt(ctx.tok_a, :put, path, %{"class_id" => c["id"]}), 200)
      assert link["class_id"] == c["id"] and link["exceptions"] == %{}
      assert ok!(mnt(ctx.tok_a, :get, "/classes/#{c["id"]}"), 200)["card_count"] == 1

      plan = ok!(mnt(ctx.tok_a, :get, "/cards/#{card}/plan?from=#{link["linked_on"]}"), 200)
      assert plan["combine_mode"] == "absorb" and length(plan["works"]) == 2
      # absorb: 12 monthly dates in a year, every third one led by the quarterly work
      assert length(plan["due"]) in 11..13
      assert Enum.any?(plan["due"], &(&1["work_key"] == "lube" and &1["includes"] == ["check"]))

      # the company setting changes the shape, with one audit row
      assert ok!(mnt(ctx.tok_a, :put, "/settings", %{"combine_mode" => "add_up"}), 200) ==
               %{"combine_mode" => "add_up"}

      assert ok!(mnt(ctx.tok_a, :get, "/settings"), 200)["combine_mode"] == "add_up"
      plan2 = ok!(mnt(ctx.tok_a, :get, "/cards/#{card}/plan"), 200)
      assert plan2["combine_mode"] == "add_up"
      assert length(plan2["due"]) > length(plan["due"])
      assert Enum.all?(plan2["due"], &(&1["includes"] == []))

      assert [
               %Entry{
                 before_state: %{"combine_mode" => "absorb"},
                 after_state: %{"combine_mode" => "add_up"}
               }
             ] =
               Repo.all(from(e in Entry, where: e.action == "maintenance.settings.update"),
                 prefix: ctx.a.schema_name
               )

      for bad <- [%{"combine_mode" => "both"}, %{}, %{"combine_mode" => "absorb", "x" => 1}] do
        ok!(mnt(ctx.tok_a, :put, "/settings", bad), 422)
      end

      # exceptions: exclude a work, give a card its own period
      ex = %{
        "check" => %{"excluded" => true},
        "lube" => %{"period_value" => 6, "period_unit" => "month"}
      }

      body = %{"class_id" => c["id"], "exceptions" => ex}
      assert ok!(mnt(ctx.tok_a, :put, path, body), 200)["exceptions"] == ex
      p3 = ok!(mnt(ctx.tok_a, :get, "/cards/#{card}/plan"), 200)
      assert Enum.map(p3["works"], & &1["key"]) == ["lube"]
      assert Enum.all?(p3["due"], &(&1["work_key"] == "lube"))

      bad_ex = %{"class_id" => c["id"], "exceptions" => %{"nope" => %{"excluded" => true}}}
      assert ok!(mnt(ctx.tok_a, :put, path, bad_ex), 422)["reason"] == "exception_invalid"

      # a second class is refused until the card is unlinked
      c2 = class!(ctx)

      assert ok!(mnt(ctx.tok_a, :put, path, %{"class_id" => c2["id"]}), 409)["reason"] ==
               "card_has_class"

      assert ok!(mnt(ctx.tok_a, :put, path, %{"class_id" => nil}), 200)["class_id"] == nil

      assert ok!(mnt(ctx.tok_a, :put, path, %{"class_id" => c2["id"]}), 200)["class_id"] ==
               c2["id"]
    end

    test "LK-4 refusals", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      path = "/cards/#{card}/class"
      unknown = Ecto.UUID.generate()

      assert ok!(mnt(ctx.tok_a, :put, "/cards/#{unknown}/class", %{"class_id" => c["id"]}), 422)[
               "reason"
             ] ==
               "asset_card_not_found"

      assert ok!(mnt(ctx.tok_a, :put, path, %{"class_id" => unknown}), 422)["reason"] ==
               "class_not_found"

      ok!(mnt(ctx.tok_a, :get, "/cards/#{unknown}/plan"), 404)

      assert ok!(
               mnt(ctx.tok_a, :get, "/cards/#{card}/plan?from=2026-02-01&until=2026-01-01"),
               422
             )["reason"] == "invalid_range"

      off = %{"name" => "x", "work_types" => @wts, "active" => false}
      ok!(mnt(ctx.tok_a, :put, "/classes/#{c["id"]}", off), 200)

      assert ok!(mnt(ctx.tok_a, :put, path, %{"class_id" => c["id"]}), 422)["reason"] ==
               "class_inactive"
    end
  end

  describe "CR: the stored exceptions of a card" do
    test "CR-1 the route answers what is stored, not what the plan derives", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      path = "/cards/#{card}/class"

      # a card that is not linked: an empty link
      empty = ok!(mnt(ctx.tok_a, :get, path), 200)
      assert empty["card_id"] == card
      assert empty["class_id"] == nil and empty["exceptions"] == %{}

      ex = %{
        "check" => %{"excluded" => true},
        "lube" => %{"period_value" => 6, "period_unit" => "month"}
      }

      link = ok!(mnt(ctx.tok_a, :put, path, %{"class_id" => c["id"], "exceptions" => ex}), 200)

      stored = ok!(mnt(ctx.tok_a, :get, path), 200)
      assert stored["card_id"] == card and stored["class_id"] == c["id"]
      assert stored["exceptions"] == ex
      assert stored["linked_on"] == link["linked_on"]

      # the plan of the card drops the excluded work and takes the own period; the route keeps both
      plan = ok!(mnt(ctx.tok_a, :get, "/cards/#{card}/plan"), 200)
      assert Enum.map(plan["works"], & &1["key"]) == ["lube"]
      assert hd(plan["works"])["period_value"] == 6
      assert Enum.sort(Map.keys(stored["exceptions"])) == ["check", "lube"]

      # the unlink clears the stored exceptions
      ok!(mnt(ctx.tok_a, :put, path, %{"class_id" => nil}), 200)
      cleared = ok!(mnt(ctx.tok_a, :get, path), 200)
      assert cleared["class_id"] == nil and cleared["exceptions"] == %{}
    end

    test "CR-2 another tenant's card answers the 404 of an unknown id", ctx do
      card_a = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      ok!(mnt(ctx.tok_a, :put, "/cards/#{card_a}/class", %{"class_id" => c["id"]}), 200)

      foreign = mnt(ctx.tok_b, :get, "/cards/#{card_a}/class")
      missing = mnt(ctx.tok_b, :get, "/cards/#{Ecto.UUID.generate()}/class")

      # the same answer for both (apart from the trace id of the request): the caller learns
      # nothing about the card of the other tenant (INV-5)
      assert foreign.status == 404 and missing.status == 404

      assert Plug.Conn.get_resp_header(foreign, "content-type") ==
               Plug.Conn.get_resp_header(missing, "content-type")

      assert Map.delete(Jason.decode!(foreign.resp_body), "trace_id") ==
               Map.delete(Jason.decode!(missing.resp_body), "trace_id")

      # a malformed card id is the same 404, never a 500 (the card id is read as a record id)
      assert mnt(ctx.tok_b, :get, "/cards/not-a-uuid/class").status == 404

      # the card of the own tenant is still there
      assert ok!(mnt(ctx.tok_a, :get, "/cards/#{card_a}/class"), 200)["class_id"] == c["id"]
    end

    test "CR-3 a role without the atom gets 403 and the flag off 404", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      ok!(mnt(ctx.tok_a, :put, "/cards/#{card}/class", %{"class_id" => c["id"]}), 200)

      for role <- ["TASK_WORKER", "PROCESS_OPERATOR", "STOREKEEPER", "TENANT_AUDITOR"] do
        tok = S.token(ctx, :a, [role], sub: "mnt-cr-#{role}")
        assert ok!(mnt(tok, :get, "/cards/#{card}/class"), 403)["title"] == "Forbidden"
      end

      old = Application.get_env(:letflow, :maintenance_enabled)
      Application.put_env(:letflow, :maintenance_enabled, false)
      on_exit(fn -> Application.put_env(:letflow, :maintenance_enabled, old) end)

      ok!(mnt(ctx.tok_a, :get, "/cards/#{card}/class"), 404)
    end
  end

  describe "OF: order fields" do
    test "OF-1..3 type, planned date and the type filter", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      b = %{"asset_card_id" => card, "description" => "Oil", "urgency" => "normal"}

      plain = ok!(mnt(ctx.tok_a, :post, "/orders", Map.put(b, "idempotency_key", key())), 201)

      assert plain["type"] == "corrective" and plain["planned_date"] == nil and
               plain["plan_id"] == nil

      pre =
        Map.merge(b, %{
          "type" => "preventive",
          "planned_date" => "2026-12-31",
          "idempotency_key" => key()
        })

      made = ok!(mnt(ctx.tok_a, :post, "/orders", pre), 201)
      assert made["type"] == "preventive" and made["planned_date"] == "2026-12-31"

      for {extra, reason} <- [
            {%{"type" => "x"}, "invalid_order_type"},
            {%{"planned_date" => "31-12-2026"}, "invalid_planned_date"},
            {%{"plan_id" => Ecto.UUID.generate()}, "field_not_allowed"}
          ] do
        bad = b |> Map.merge(extra) |> Map.put("idempotency_key", key())
        assert ok!(mnt(ctx.tok_a, :post, "/orders", bad), 422)["reason"] == reason
      end

      only = ok!(mnt(ctx.tok_a, :get, "/orders?type=preventive"), 200)["rows"]
      assert Enum.map(only, & &1["id"]) == [made["id"]]
      assert length(ok!(mnt(ctx.tok_a, :get, "/orders?type=corrective"), 200)["rows"]) == 1
      assert ok!(mnt(ctx.tok_a, :get, "/orders?type=x"), 422)["reason"] == "invalid_filter"
    end
  end

  describe "SC: security" do
    test "SC-1 another tenant's ids are unknown ids and nothing changes", ctx do
      card_a = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      ok!(mnt(ctx.tok_a, :put, "/cards/#{card_a}/class", %{"class_id" => c["id"]}), 200)

      ok!(mnt(ctx.tok_b, :get, "/classes/#{c["id"]}"), 404)
      body = %{"name" => "hijack", "work_types" => @wts, "active" => false}
      ok!(mnt(ctx.tok_b, :put, "/classes/#{c["id"]}", body), 404)
      ok!(mnt(ctx.tok_b, :get, "/cards/#{card_a}/plan"), 404)
      r = ok!(mnt(ctx.tok_b, :put, "/cards/#{card_a}/class", %{"class_id" => nil}), 422)
      assert r["reason"] == "asset_card_not_found"
      assert [] == ok!(mnt(ctx.tok_b, :get, "/classes"), 200)["rows"]
      assert ok!(mnt(ctx.tok_a, :get, "/classes/#{c["id"]}"), 200)["name"] == "Pumps"
      assert ok!(mnt(ctx.tok_a, :get, "/cards/#{card_a}/plan"), 200)["class"]["id"] == c["id"]
    end

    test "SC-2 roles without the atoms get 403 on all eight routes", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      c = class!(ctx)
      wt = %{"name" => "x", "work_types" => @wts, "active" => true}

      for role <- ["TASK_WORKER", "PROCESS_OPERATOR", "STOREKEEPER", "TENANT_AUDITOR"] do
        tok = S.token(ctx, :a, [role], sub: "mnt-#{role}")

        for {m, p, b} <- [
              {:post, "/classes",
               %{"code" => "Z", "name" => "x", "work_types" => @wts, "idempotency_key" => key()}},
              {:get, "/classes", nil},
              {:get, "/classes/#{c["id"]}", nil},
              {:put, "/classes/#{c["id"]}", wt},
              {:put, "/cards/#{card}/class", %{"class_id" => nil}},
              {:get, "/cards/#{card}/plan", nil},
              {:get, "/settings", nil},
              {:put, "/settings", %{"combine_mode" => "add_up"}}
            ] do
          assert ok!(mnt(tok, m, p, b), 403)["title"] == "Forbidden", "#{role} #{p}"
        end
      end

      assert ok!(mnt(ctx.tok_a, :get, "/settings"), 200)["combine_mode"] == "absorb"
    end

    test "SC-4 flag off: 404 on every route", ctx do
      card = card!(ctx.a.schema_name, ctx.unit_a)
      old = Application.get_env(:letflow, :maintenance_enabled)
      Application.put_env(:letflow, :maintenance_enabled, false)
      on_exit(fn -> Application.put_env(:letflow, :maintenance_enabled, old) end)

      for {m, p, b} <- [
            {:post, "/classes",
             %{"code" => "Z", "name" => "x", "work_types" => @wts, "idempotency_key" => key()}},
            {:get, "/classes", nil},
            {:put, "/cards/#{card}/class", %{"class_id" => nil}},
            {:get, "/cards/#{card}/plan", nil},
            {:get, "/settings", nil},
            {:put, "/settings", %{"combine_mode" => "add_up"}}
          ] do
        ok!(mnt(ctx.tok_a, m, p, b), 404)
      end
    end
  end
end
