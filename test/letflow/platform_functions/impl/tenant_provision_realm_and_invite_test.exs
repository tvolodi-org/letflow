defmodule Letflow.PlatformFunctions.Impl.TenantProvisionRealmAndInviteTest do
  @moduledoc """
  The body of `tenant.provision_realm_and_invite` (T-3153, owner item 11 / D-195, slice G1; design
  `docs/design/provision-realm-and-invite-paths.md` rows P1..P3 and A3), against the provisioner stub
  (Bandit on a loopback port, real `:httpc`) and the notifier double.

    * PR1 -- P1 success: the realm id is the output, ONE mail carries the one-time password, the
      provisioner got the bearer and the tenant id as its key;
    * PR2 -- P2 realm create fails (500, timeout): nothing mailed, a code; the retry asks the provisioner
      again with the SAME key and succeeds;
    * PR3 -- P3 invite fails after the realm exists: a code; the retry is a replay (no second realm, no
      password) and repeats the invite as the "Forgot password" hint;
    * PR4 -- replay of a finished step: provisioner replay, a hint mail, same realm id;
    * PR5 -- masked logs: no password, address, realm, hostname or token in any log line, error or output;
    * PR6 -- configuration absent (URL, token, hostname domain): refused before any call, no POST;
    * PR7 -- bad inputs refused before any call (SF-01), language fallback and the three languages;
    * PR8 -- the body is registered, its codes are codes of the dispatch row;
    * PR9 -- (T-3154) the realm registers the tenant's HOST: the first label of the `hostname` input,
      the slug when no hostname is given.
  """

  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Letflow.Test.SignupHelpers, only: [enable!: 1]

  alias Letflow.LoginDiscoveryNotifierDouble, as: Double
  alias Letflow.PlatformFunctions.Impl.TenantProvisionRealmAndInvite, as: Body
  alias Letflow.PlatformFunctions.Registry
  alias Letflow.Signup.RealmProvisioner
  alias Letflow.Test.ProvisionerStub, as: Stub

  @token "tok-SECRET-caller-token"
  @password "Tmp-Pa55-ONE-time"

  setup do
    System.put_env(RealmProvisioner.token_env(), @token)
    on_exit(fn -> System.delete_env(RealmProvisioner.token_env()) end)
    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, tenant_id: Ecto.UUID.generate()}
  end

  defp configure!(stub, overrides \\ []) do
    enable!(
      Keyword.merge(
        [
          provisioner_url: stub.url,
          hostname_domain: "qa.example.test",
          http_timeout_ms: 500,
          connect_timeout_ms: 500
        ],
        overrides
      )
    )
  end

  defp context(tenant_id, overrides \\ %{}) do
    %{
      inputs:
        Map.merge(
          %{
            "tenant_id" => tenant_id,
            "admin_email" => "owner@example.test",
            "name" => "Acme Ltd",
            "slug" => "acme",
            "language" => "en"
          },
          overrides
        ),
      dispatch: %{instance_id: Ecto.UUID.generate()}
    }
  end

  defp mails do
    receive do
      {:deliver_message, m} -> [m | mails()]
    after
      100 -> []
    end
  end

  defp replay(tenant_id), do: Stub.created(tenant_id, %{"first_admin" => nil})

  test "PR1 success: realm id out, one mail with the password, key and bearer to the provisioner",
       %{tenant_id: tenant_id} do
    stub = Stub.start!([{201, Stub.created(tenant_id)}])
    configure!(stub)
    label = RealmProvisioner.label(tenant_id)

    assert {:ok, outputs} = Body.run(context(tenant_id))
    assert outputs == %{"realm_id" => label}
    refute inspect(outputs) =~ @password

    assert [%{to: "owner@example.test", body: body}] = mails()
    assert body =~ @password

    assert [post] = Stub.posts(stub)
    assert post.auth == "Bearer " <> @token
    assert post.body["tenant_id"] == tenant_id
    assert post.body["owner_email"] == "owner@example.test"
    assert post.body["hostname"] == "acme.qa.example.test"
  end

  test "PR2 realm create fails: nothing mailed; the retry uses the same key", %{
    tenant_id: tenant_id
  } do
    stub = Stub.start!([{500, %{}}, {201, Stub.created(tenant_id)}])
    configure!(stub)

    assert {:error, :platform_call_idp_unreachable} = Body.run(context(tenant_id))
    assert mails() == []

    assert {:ok, %{"realm_id" => _}} = Body.run(context(tenant_id))
    assert length(mails()) == 1

    keys = stub |> Stub.posts() |> Enum.map(& &1.body["tenant_id"])
    assert keys == [tenant_id, tenant_id]
  end

  test "PR2 a provisioner timeout is idp_unreachable, nothing mailed", %{tenant_id: tenant_id} do
    stub = Stub.start!([{200, {:sleep, 1500}}])
    configure!(stub, http_timeout_ms: 100)

    assert {:error, :platform_call_idp_unreachable} = Body.run(context(tenant_id))
    assert mails() == []
  end

  test "PR2 503 of the proxy is idp_unreachable", %{tenant_id: tenant_id} do
    stub = Stub.start!([{503, %{}}])
    configure!(stub)
    assert {:error, :platform_call_idp_unreachable} = Body.run(context(tenant_id))
    assert mails() == []
  end

  test "T-4696 503 with Retry-After carries the delay; a bare 502/503/504 stays idp_unreachable",
       %{tenant_id: tenant_id} do
    busy = :platform_call_provisioner_busy

    for {status, resp, expected} <- [
          {503, {:headers, [{"retry-after", "30"}], %{"error" => "creator token too large"}},
           {busy, 30}},
          {503, {:raw, ~s({"error":"creator_token_too_large"})}, busy},
          {503, {:headers, [{"retry-after", "99999"}], %{}}, busy},
          {503, {:headers, [{"retry-after", "soon"}], %{}}, busy},
          {503, %{}, :platform_call_idp_unreachable},
          {502, %{}, :platform_call_idp_unreachable},
          {504, %{}, :platform_call_idp_unreachable}
        ] do
      stub = Stub.start!([{status, resp}])
      configure!(stub)
      assert {:error, ^expected} = Body.run(context(tenant_id))
      assert mails() == []
    end
  end

  test "T-4696 the client keeps a bounded Retry-After and 429 is unchanged", %{
    tenant_id: tenant_id
  } do
    request = %{
      tenant_id: tenant_id,
      company_name: "Co",
      language: "en",
      email: "o@example.test",
      slug: "co"
    }

    for {resp, expected} <- [
          {{:headers, [{"retry-after", "30"}], %{}}, {:busy, 30}},
          {{:headers, [{"retry-after", "99999"}], %{}}, {:busy, nil}}
        ] do
      stub = Stub.start!([{503, resp}])
      configure!(stub)

      assert {:error, ^expected} =
               Letflow.Signup.RealmProvisioner.create_realm(request, Letflow.Signup.config())
    end

    stub = Stub.start!([{429, {:headers, [{"retry-after", "2"}], %{}}}])
    configure!(stub)

    assert {:error, {:rate_limited, 2000}} =
             Letflow.Signup.RealmProvisioner.create_realm(request, Letflow.Signup.config())
  end

  test "T-4696 the stored failure kind renders as the readable text" do
    assert Body.kind_message("platform_call_provisioner_busy:30", "en") ==
             "The registration service is busy; try again in 30 seconds."

    assert Body.kind_message("platform_call_provisioner_busy", "en") =~ "a few minutes"
    assert Body.kind_message("platform_call_provisioner_busy:30", "ru") =~ "30"
    assert Body.kind_message("platform_call_idp_unreachable", "en") == nil
  end

  test "T-4696 the busy message in en, ru, kk" do
    assert Body.busy_message("en", 30) ==
             "The registration service is busy; try again in 30 seconds."

    assert Body.busy_message("en", nil) ==
             "The registration service is busy; try again in a few minutes."

    assert Body.busy_message("ru", 30) =~ "30"
    assert Body.busy_message("ru", nil) =~ "несколько минут"
    assert Body.busy_message("kk", 30) =~ "30"
    assert Body.busy_message("kk", nil) =~ "бірнеше минут"
    assert Body.busy_message("xx", 5) =~ "5 seconds"
  end

  test "PR2 a 403 is realm_create_unauthorized", %{tenant_id: tenant_id} do
    stub = Stub.start!([{403, %{}}])
    configure!(stub)
    assert {:error, :platform_call_realm_create_unauthorized} = Body.run(context(tenant_id))
    assert mails() == []
  end

  test "PR2 a 400 is realm_create_refused", %{tenant_id: tenant_id} do
    stub = Stub.start!([{400, %{}}])
    configure!(stub)
    assert {:error, :platform_call_realm_create_refused} = Body.run(context(tenant_id))
    assert mails() == []
  end

  test "PR2 a 401 is realm_create_unauthorized", %{tenant_id: tenant_id} do
    stub = Stub.start!([{401, %{}}])
    configure!(stub)
    assert {:error, :platform_call_realm_create_unauthorized} = Body.run(context(tenant_id))
  end

  test "PR2 the demo cap is realm_create_demo_cap", %{tenant_id: tenant_id} do
    stub = Stub.start!([{409, %{"error" => "demo_cap_reached"}}])
    configure!(stub)
    assert {:error, :platform_call_realm_create_demo_cap} = Body.run(context(tenant_id))
  end

  test "PR2 a realm-exists answer (200 replay) succeeds, it is no failure class", %{
    tenant_id: tenant_id
  } do
    stub = Stub.start!([{200, replay(tenant_id)}])
    configure!(stub)

    assert {:ok, %{"realm_id" => _}} = Body.run(context(tenant_id))
  end

  test "PR9 sign-up OFF, provisioner configured: the function works", %{tenant_id: tenant_id} do
    stub = Stub.start!([{201, Stub.created(tenant_id)}])
    configure!(stub, enabled: false)

    refute Letflow.Signup.enabled?()
    assert {:ok, %{"realm_id" => _}} = Body.run(context(tenant_id))
    assert length(mails()) == 1
  end

  test "PR3 invite fails after the realm exists: the retry is a replay and repeats the invite", %{
    tenant_id: tenant_id
  } do
    stub = Stub.start!([{201, Stub.created(tenant_id)}, {200, replay(tenant_id)}])
    configure!(stub)

    Double.set_behaviour(:error)
    assert {:error, :platform_call_invite_failed} = Body.run(context(tenant_id))

    # The double reports the attempt even when it fails: that first (failed) message holds the password.
    assert [%{body: failed_body}] = mails()
    assert failed_body =~ @password

    Double.set_behaviour(:ok)
    assert {:ok, %{"realm_id" => realm}} = Body.run(context(tenant_id))
    assert realm == RealmProvisioner.label(tenant_id)

    sent = mails()
    assert length(sent) == 1
    refute hd(sent).body =~ @password
    assert [_, _] = Stub.posts(stub)
  end

  test "PR4 a replay of a finished step sends the hint, never a password", %{
    tenant_id: tenant_id
  } do
    stub = Stub.start!([{200, replay(tenant_id)}])
    configure!(stub)

    assert {:ok, %{"realm_id" => _}} = Body.run(context(tenant_id))
    assert {:ok, %{"realm_id" => _}} = Body.run(context(tenant_id))
    assert Enum.all?(mails(), &(not (&1.body =~ @password)))
  end

  test "PR5 no password, address, realm, hostname or token in any log line or result", %{
    tenant_id: tenant_id
  } do
    stub = Stub.start!([{201, Stub.created(tenant_id)}, {500, %{}}])
    configure!(stub)

    log =
      capture_log([level: :debug], fn ->
        send(self(), {:first, Body.run(context(tenant_id))})
        send(self(), {:second, Body.run(context(Ecto.UUID.generate()))})
      end)

    assert_received {:first, {:ok, out}}
    assert_received {:second, {:error, code}}
    seen = log <> inspect(out) <> inspect(code)

    for secret <- [@password, @token, "owner@example.test", "acme.qa.example.test"] do
      refute seen =~ secret
    end

    refute log =~ RealmProvisioner.label(tenant_id)
  end

  test "PR6 configuration absent: refused before any call, nothing half-created", %{
    tenant_id: tenant_id
  } do
    stub = Stub.start!([{201, Stub.created(tenant_id)}])

    configure!(stub, provisioner_url: nil)
    assert {:error, :platform_call_provisioner_not_configured} = Body.run(context(tenant_id))

    configure!(stub, hostname_domain: nil)
    assert {:error, :platform_call_provisioner_not_configured} = Body.run(context(tenant_id))

    configure!(stub)
    System.delete_env(RealmProvisioner.token_env())
    assert {:error, :platform_call_provisioner_not_configured} = Body.run(context(tenant_id))

    configure!(stub, provisioner_url: "http://example.com:80")
    System.put_env(RealmProvisioner.token_env(), @token)
    assert {:error, :platform_call_provisioner_not_configured} = Body.run(context(tenant_id))

    assert Stub.posts(stub) == []
    assert mails() == []
  end

  test "PR7 bad inputs are refused before any call; the language falls back", %{
    tenant_id: tenant_id
  } do
    stub = Stub.start!([{201, Stub.created(tenant_id)}])
    configure!(stub)

    assert {:error, :platform_call_arg_invalid} = Body.run(context("nope"))
    assert {:error, :platform_call_arg_invalid} = Body.run(%{inputs: :x})

    for bad <- [nil, 5, "no-at-sign", String.duplicate("a", 250) <> "@x.test"] do
      assert {:error, :platform_call_invalid_email} =
               Body.run(context(tenant_id, %{"admin_email" => bad}))
    end

    for bad <- [nil, "", "A B", "-x", String.duplicate("a", 64)] do
      assert {:error, :platform_call_invalid_slug} =
               Body.run(context(tenant_id, %{"slug" => bad}))
    end

    assert {:error, :platform_call_arg_invalid} =
             Body.run(context(tenant_id, %{"name" => String.duplicate("n", 201)}))

    assert Stub.posts(stub) == []

    for lang <- ["ru", "kk", "en", "xx", nil] do
      id = Ecto.UUID.generate()
      stub2 = Stub.start!([{201, Stub.created(id)}])
      configure!(stub2)
      assert {:ok, _} = Body.run(context(id, %{"language" => lang}))
      assert [_] = mails()
    end
  end

  test "PR8 the body is registered; its codes are codes of the dispatch row" do
    assert {:ok, {Body, :run, 1}} = Registry.fetch("tenant.provision_realm_and_invite")

    source = File.read!("lib/letflow/platform_functions/dispatcher.ex")

    for code <-
          ~w(platform_call_realm_create_failed platform_call_realm_create_unauthorized
                   platform_call_realm_create_demo_cap platform_call_realm_create_refused platform_call_idp_unreachable platform_call_provisioner_busy platform_call_invite_failed
                   platform_call_provisioner_not_configured platform_call_invalid_slug) do
      assert source =~ code
    end

    entry = Letflow.PlatformFunctions.Catalog.fetch("tenant.provision_realm_and_invite")
    assert {:ok, %{outputs: [%{name: "realm_id"}], idempotency_key: ["tenant_id"]}} = entry
  end

  test "PR9 the host the realm registers is the label of the hostname input, else the slug", %{
    tenant_id: tenant_id
  } do
    stub = Stub.start!([{201, Stub.created(tenant_id)}, {201, Stub.created(tenant_id)}])
    configure!(stub)

    assert {:ok, _} =
             Body.run(context(tenant_id, %{"hostname" => "chosen-label.qa.example.test"}))

    assert {:ok, _} = Body.run(context(tenant_id))
    assert [with_host, without_host] = Stub.posts(stub)
    assert with_host.body["hostname"] == "chosen-label.qa.example.test"
    assert without_host.body["hostname"] == "acme.qa.example.test"

    # a hostname that is not a plain label host falls back to the slug's check, never to a crash
    assert {:error, :platform_call_invalid_slug} =
             Body.run(context(tenant_id, %{"hostname" => String.duplicate("a", 64) <> ".x"}))

    _ = mails()
  end
end
