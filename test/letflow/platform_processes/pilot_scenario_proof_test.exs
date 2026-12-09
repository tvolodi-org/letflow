defmodule Letflow.PlatformProcesses.PilotScenarioProofTest do
  @moduledoc """
  T-3155 (owner item 11 / D-195, slice G3): "a tenant created by the process is runnable", proved in
  the suite for what the QA smoke plays and for what it cannot play.

    * Q1 -- the registration steps of `test/uat/processes/BP-PLATFORM-01-register-tenant.json` are
      played FROM THE FILE against the real router, the seeded v4 definition, the platform step runner
      and the provisioner stub: every status, value, step-log row and saved name the file states
      holds; the whole run asks the provisioner for exactly ONE realm (B1: E1 and G3 start the
      definition directly with `provision_realm` false, F6 runs a graph without the step); the new
      administrator (the realm's token, no tenant header, as the runner sends it) holds TENANT_ADMIN
      and the file's stock call answers 200. The mail trap and the identity provider's pages are the
      runner's own tests (`scripts/uat/tests/test_first_signin.py`).
    * Q2 -- route 4 (the sign-up, off on QA): the saga and the process make the tenant and its realm,
      ONE credential mail carries the temporary password, the owner holds TENANT_ADMIN at the first
      request with the realm's token and the stock call answers 200.

  `async: false`: the platform pin, the OIDC verifier and the provisioner settings are VM-global.
  """

  use Letflow.DataCase, async: false
  @moduletag timeout: 180_000

  import ExUnit.CaptureLog
  import Letflow.Test.SignupHelpers

  alias Letflow.Engine.NotifyStepRunner
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.Identity.GroupMember
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.TenantRole
  alias Letflow.Repo
  alias Letflow.Signup.{Provisioning, RealmProvisioner, Request}
  alias Letflow.Support.PendingAdminHelper
  alias Letflow.Support.PendingAdminTokenVerifierDouble, as: Token
  alias Letflow.Support.PlatformCallFixture, as: PlatformCall
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.RegisterTenantProcessFixture
  alias Letflow.Test.ProvisionerStub, as: Stub

  @scenario "test/uat/processes/BP-PLATFORM-01-register-tenant.json"
  @default_modules ["org", "locations", "catalog_items", "stock"]
  @password "Tmp-Pa55-ONE-time"

  setup do
    PendingAdminHelper.use_double!()
    System.put_env(RealmProvisioner.token_env(), "tok-t3155-caller")
    on_exit(fn -> System.delete_env(RealmProvisioner.token_env()) end)
    {:ok, _} = Application.ensure_all_started(:inets)

    previous_runner = Application.get_env(:letflow, :start_platform_step_runner)
    Application.put_env(:letflow, :start_platform_step_runner, true)

    on_exit(fn ->
      case previous_runner do
        nil -> Application.delete_env(:letflow, :start_platform_step_runner)
        value -> Application.put_env(:letflow, :start_platform_step_runner, value)
      end
    end)

    platform = tenant_create_env!("letflow.qa.bizdala.com")

    # T-3302: the seeded document is the host's switch: this proof plays the v4 document (the
    # start form and the menu entry), so the switch is on for the run and restored after it.
    previous_v4 = Application.get_env(:letflow, :seed_register_tenant_v4)

    Application.put_env(:letflow, :seed_register_tenant_v4, true)

    on_exit(fn ->
      case previous_v4 do
        nil -> Application.delete_env(:letflow, :seed_register_tenant_v4)
        value -> Application.put_env(:letflow, :seed_register_tenant_v4, value)
      end
    end)

    RegisterTenantProcessFixture.seed!(platform.schema_name)

    Application.put_env(:letflow, Letflow.TenantProvisioner,
      allowed_hostname_suffixes: ["letflow.qa.bizdala.com"],
      demo_lifetime_days: 14,
      default_modules: @default_modules,
      create_via_process: true,
      create_wait_seconds: 0
    )

    stub = Stub.start!([{201, {:reply, &created/1}}])

    # `enable!` also selects the notifier double: every mail of the run arrives in this process.
    enable!(
      provisioner_url: stub.url,
      hostname_domain: "letflow.qa.bizdala.com",
      retry_delays_ms: [],
      http_timeout_ms: 2_000
    )

    Letflow.Test.SmtpHelpers.put_app_env!(Letflow.LoginDiscovery.Notifier,
      adapter: Letflow.LoginDiscoveryNotifierDouble,
      timeout_ms: 100,
      max_concurrent: 5
    )

    %{platform: platform, stub: stub}
  end

  defp created(body), do: Stub.created(body["tenant_id"])

  # A platform administrator the database knows as one: the version the F steps switch on is signed by
  # its activator, whose roles the run-time fence reads again.
  defp administrator_token!(platform) do
    user = PlatformCall.user!(platform.schema_name, "t3155-operator")

    role =
      Repo.get_by!(TenantRole, [name: "PLATFORM_ADMIN"], prefix: platform.schema_name)

    Repo.insert!(%GroupMember{group_id: role.group_id, user_id: user.id},
      prefix: platform.schema_name
    )

    {:ok, %{plaintext: token}} =
      Letflow.Identity.create_token(user.id, %{roles: ["PLATFORM_ADMIN"], expires_at: nil},
        prefix: platform.schema_name
      )

    token
  end

  # One round of the two step runners of the host: platform calls, and the `notify` attribute nodes
  # of the draft the F steps write.
  defp run_once(platform) do
    PlatformStepRunner.run_due(platform.schema_name)
    NotifyStepRunner.run_due(platform.schema_name)
  end

  defp run_steps(platform), do: Enum.each(1..20, fn _ -> run_once(platform) end)

  defp mails do
    receive do
      {:deliver_message, message} -> [message | mails()]
    after
      50 -> []
    end
  end

  # With no slug: the runner's own request of the new administrator, a bearer token and nothing else.
  defp call(method, path, token, slug, body) do
    conn = Fixture.api_conn(method, path, token, slug || "none", body)

    conn =
      if slug, do: conn, else: Plug.Conn.delete_req_header(conn, "x-tenant-slug")

    Fixture.dispatch_api(conn)
  end

  # ── the scenario file, played ─────────────────────────────────────────────

  defp substitute(value, ctx) when is_binary(value) do
    Regex.replace(~r/\$\{([^}]*)\}/, value, fn _all, name ->
      case Regex.run(~r/\A(\w+)\|hex\[0:(\d+)\]\z/, name) do
        [_, variable, count] ->
          ctx
          |> Map.fetch!(variable)
          |> String.replace("-", "")
          |> String.slice(0, String.to_integer(count))

        nil ->
          to_string(Map.fetch!(ctx, name))
      end
    end)
  end

  defp substitute(map, ctx) when is_map(map),
    do: Map.new(map, fn {key, value} -> {key, substitute(value, ctx)} end)

  defp substitute(list, ctx) when is_list(list), do: Enum.map(list, &substitute(&1, ctx))
  defp substitute(other, _ctx), do: other

  # "$.a.b[2].c" and "$.items[?name=x&kind=y].c", the paths the played steps use.
  defp lookup(document, "$." <> path) do
    ~r/\[\?[^\]]*\]|\[\d+\]|[^.\[\]]+/
    |> Regex.scan(path)
    |> List.flatten()
    |> Enum.reduce_while({:ok, document}, fn
      "[?" <> selector, {:ok, list} when is_list(list) ->
        wanted =
          for part <- selector |> String.trim_trailing("]") |> String.split("&"),
              do: String.split(part, "=", parts: 2)

        found(
          Enum.find(list, fn item ->
            Enum.all?(wanted, fn [key, value] -> to_string(item[key]) == value end)
          end)
        )

      "[" <> index, {:ok, list} when is_list(list) ->
        {n, "]"} = Integer.parse(index)
        if n < length(list), do: {:cont, {:ok, Enum.at(list, n)}}, else: {:halt, :absent}

      key, {:ok, map} when is_map(map) ->
        case Map.fetch(map, key) do
          {:ok, value} -> {:cont, {:ok, value}}
          :error -> {:halt, :absent}
        end

      _key, _other ->
        {:halt, :absent}
    end)
  end

  defp found(nil), do: {:halt, :absent}
  defp found(item), do: {:cont, {:ok, item}}

  defp matches?(found, %{"exists" => true}), do: match?({:ok, value} when value != nil, found)

  defp matches?(found, %{"absent" => absent}),
    do: match?(x when x in [:absent, {:ok, nil}], found) == absent

  defp matches?({:ok, value}, %{"regex" => regex}),
    do: Regex.match?(Regex.compile!(regex), to_string(value))

  defp matches?({:ok, list}, %{"contains" => wanted}) when is_list(list), do: wanted in list
  defp matches?(found, wanted), do: found == {:ok, wanted}

  defp mismatches(step, conn, ctx) do
    expect = substitute(step["expect"], ctx)
    statuses = List.wrap(expect["status"])
    body = if conn.resp_body in [nil, ""], do: %{}, else: Jason.decode!(conn.resp_body)

    status =
      if conn.status in statuses,
        do: [],
        else: [{"status", conn.status, String.slice(conn.resp_body, 0, 300)}]

    status ++
      for {path, wanted} <- Map.get(expect, "json", %{}),
          not matches?(lookup(body, path), wanted),
          do: {path, wanted, lookup(body, path)}
  end

  # Plays one step; a polled step runs the platform steps until its expectation holds.
  defp play(id, {steps, ctx}, env) do
    step = Map.fetch!(steps, id)
    %{"api" => api, "path" => path} = step["do"]
    method = api |> String.downcase() |> String.to_existing_atom()

    {token, slug} =
      case step["bearer"] do
        "new_admin" -> {env.new_admin.(ctx), nil}
        nil -> {env.token, env.platform.tenant.slug}
      end

    attempts = if step["poll"], do: 40, else: 1

    {conn, wrong} =
      Enum.reduce_while(1..attempts, nil, fn attempt, _last ->
        conn =
          call(method, substitute(path, ctx), token, slug, substitute(step["do"]["body"], ctx))

        case mismatches(step, conn, ctx) do
          [] ->
            {:halt, {conn, []}}

          wrong when attempt < attempts ->
            run_once(env.platform)
            {:cont, {conn, wrong}}

          wrong ->
            {:halt, {conn, wrong}}
        end
      end)

    assert wrong == [], "step #{id}: #{inspect(wrong, pretty: true)}"

    body = if conn.resp_body in [nil, ""], do: %{}, else: Jason.decode!(conn.resp_body)

    saved =
      Enum.reduce(Map.get(step, "save", %{}), ctx, fn
        {name, "$." <> _ = from}, acc ->
          {:ok, value} = lookup(body, from)
          Map.put(acc, name, value)

        {name, template}, acc ->
          Map.put(acc, name, substitute(template, acc))
      end)

    {steps, saved}
  end

  test "Q1 the pilot scenario's registrations hold, make ONE realm, and that tenant is runnable",
       %{platform: platform, stub: stub} do
    scenario = @scenario |> File.read!() |> Jason.decode!()
    steps = Map.new(scenario["steps"], &{&1["id"], &1})

    ctx =
      scenario["defaults"]
      |> Map.put("run_id", "t3155-#{System.unique_integer([:positive])}")
      |> Map.merge(Map.new(1..5, &{"uuid#{&1}", Ecto.UUID.generate()}))

    # Every tenant of the file's slugs is dropped, also after a red step.
    slugs = Enum.map(1..4, &"uat-tmp-#{ctx["uuid#{&1}"]}")

    on_exit(fn ->
      Letflow.Test.SandboxAutoMode.enter_auto_mode!(Repo)
      for slug <- slugs, tenant = Repo.get_by(Tenant, slug: slug), do: drop_tenant!(tenant.id)
    end)

    email = "reg-#{ctx["uuid1"]}@uat.letflow.internal"

    env = %{
      platform: platform,
      token: administrator_token!(platform),
      # the first sign-in's token of the new realm: username = e-mail, verified (the realm template)
      new_admin: fn ctx -> Token.token(ctx["realm1"], sub: "t3155-first-admin", email: email) end
    }

    run = fn ids, state -> Enum.reduce(ids, state, &play(&1, &2, env)) end

    capture_log(fn ->
      # T-3302: B1 starts the instance through the menu route, B1t finds its start-form task,
      # B1f completes that form and B1v reads the values the instance holds.
      state = run.(~w(A1 A2 A3a B0a B0b B0c B1 B1t B1f B1v), {steps, ctx})
      state = run.(~w(B2 B3 C1 C2 C3 C3r), state)
      {_, after_b} = state

      # D1, D2: both mails left; the password is in the credential mail only
      sent = mails()
      assert Enum.map(sent, & &1.to) == [email, email]
      assert [credential] = Enum.filter(sent, &(&1.subject == "Your workspace account"))
      assert credential.body =~ "Temporary password: " <> @password
      assert Enum.any?(sent, &(&1.subject == "Tenant #{after_b["slug1"]} is registered"))

      # the realm registers exactly the host the runner's redirect names
      assert [post] = Stub.posts(stub)
      redirect = substitute(steps["D3"]["do"]["first_signin"]["redirect_uri"], after_b)
      assert redirect == "https://#{post.body["hostname"]}/"
      assert after_b["realm1"] == RealmProvisioner.label(after_b["tenant1_id"])

      state = run.(~w(D4 M1 M2 M3 M4 M5 D5), state)
      state = run.(~w(E1 E2 E3 E4 E5 E6), state)
      state = run.(~w(F1 F5 F6 F7 F8), state)
      run.(~w(G1 G2 G3 G4 G5), state)
    end)

    # one realm for the whole file
    assert length(Stub.posts(stub)) == 1
  end

  test "Q1r T-4330 the registration instance replays through provision_realm (the form's derived variables are in the event)",
       %{platform: platform} do
    scenario = @scenario |> File.read!() |> Jason.decode!()
    steps = Map.new(scenario["steps"], &{&1["id"], &1})

    ctx =
      scenario["defaults"]
      |> Map.put("run_id", "t4330-#{System.unique_integer([:positive])}")
      |> Map.merge(Map.new(1..5, &{"uuid#{&1}", Ecto.UUID.generate()}))

    slugs = Enum.map(1..4, &"uat-tmp-#{ctx["uuid#{&1}"]}")

    on_exit(fn ->
      Letflow.Test.SandboxAutoMode.enter_auto_mode!(Repo)
      for slug <- slugs, tenant = Repo.get_by(Tenant, slug: slug), do: drop_tenant!(tenant.id)
    end)

    env = %{
      platform: platform,
      token: administrator_token!(platform),
      new_admin: fn _ctx -> "" end
    }

    {_, after_form} =
      capture_log(fn ->
        send(
          self(),
          {:state,
           Enum.reduce(
             ~w(A1 A2 A3a B0a B0b B0c B1 B1t B1f B1v B2 B3 C1 C2 C3),
             {steps, ctx},
             &play(&1, &2, env)
           )}
        )
      end)
      |> then(fn _log ->
        receive do
          {:state, state} -> state
        end
      end)

    instance_id = after_form["instance_id1"]
    assert is_binary(instance_id)

    # the replay folds only the events: without provision_realm in TASK_COMPLETED it ends
    # {:replay_failed, {:ambiguous_task_node, "provision_realm"}}
    assert {:ok, %{instance_state: replayed}} =
             Letflow.Engine.Reconstruction.reconstruct_instance(instance_id,
               prefix: platform.schema_name
             )

    # the replayed state carries what the live state carries, and neither is an error state
    assert replayed.variables["provision_realm"] == true
    refute replayed.status == :error

    live =
      Repo.get_by!(Letflow.EventStore.InstanceProjection, [instance_id: instance_id],
        prefix: platform.schema_name
      )

    assert live.variables["provision_realm"] == true
    refute live.status == :error
  end

  test "Q1w T-4296 the full web-form payload (realm_id and language typed and cleared) is 200 or a typed 422",
       %{platform: platform} do
    scenario = @scenario |> File.read!() |> Jason.decode!()
    steps = Map.new(scenario["steps"], &{&1["id"], &1})

    ctx =
      scenario["defaults"]
      |> Map.put("run_id", "t4296-#{System.unique_integer([:positive])}")
      |> Map.merge(Map.new(1..7, &{"uuid#{&1}", Ecto.UUID.generate()}))

    slugs = Enum.map(1..7, &"uat-tmp-#{ctx["uuid#{&1}"]}")

    on_exit(fn ->
      Letflow.Test.SandboxAutoMode.enter_auto_mode!(Repo)
      for slug <- slugs, tenant = Repo.get_by(Tenant, slug: slug), do: drop_tenant!(tenant.id)
    end)

    env = %{
      platform: platform,
      token: administrator_token!(platform),
      new_admin: fn _ctx -> "" end
    }

    capture_log(fn ->
      Enum.reduce(~w(W1 W1t W1f), {steps, ctx}, &play(&1, &2, env))
    end)
  end

  test "Q2 route 4 (sign-up): realm, one credential mail, first sign-in, a stock call",
       %{platform: platform, stub: stub} do
    tenant_id = Ecto.UUID.generate()
    track_tenant(tenant_id)
    email = "owner-t3155@uat.letflow.internal"

    Repo.insert!(%Request{
      tenant_id: tenant_id,
      email: email,
      company_name: "Acme Ltd",
      language: "en",
      state: "verified",
      step: "ready_for_provisioning",
      ip_key: :crypto.hash(:sha256, tenant_id),
      terms_version: "t",
      terms_accepted_at: DateTime.utc_now(),
      verified_at: DateTime.utc_now()
    })

    capture_log(fn ->
      Provisioning.run(tenant_id)
      run_steps(platform)
      Provisioning.resume()
    end)

    assert [_post] = Stub.posts(stub)
    realm = RealmProvisioner.label(tenant_id)
    assert %Tenant{idp_realm_id: ^realm, status: :active} = Repo.get!(Tenant, tenant_id)

    credentials = Enum.filter(mails(), &(&1.body =~ @password))
    assert [%{to: ^email, subject: "Your workspace account"}] = credentials

    token = Token.token(realm, sub: "t3155-owner", email: email)

    access = call(:get, "/api/v1/me/access", token, nil, nil)
    assert access.status == 200, access.resp_body
    assert "TENANT_ADMIN" in Jason.decode!(access.resp_body)["roles"]

    stock = call(:get, "/api/v1/modules/stock/documents", token, nil, nil)
    assert stock.status == 200, stock.resp_body
  end
end
