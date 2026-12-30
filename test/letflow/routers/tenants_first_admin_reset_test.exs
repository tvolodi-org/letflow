defmodule Letflow.Routers.TenantsFirstAdminResetTest do
  @moduledoc """
  T-4483: `POST /tenants/:slug/first-admin/reset` against the provisioner stub (real `:httpc`) and the
  notifier double. Rows: FR1 mailed, FR2 mail refused by the allow-list, FR3 mail failed, FR4 the
  provisioner fails / is unknown / has no first admin, FR5 non-platform caller, FR6 tenant without a
  first administrator, FR7 the password is in no log line and no audit entry.
  """
  use Letflow.DataCase, async: false

  import ExUnit.CaptureLog
  import Plug.Conn
  import Plug.Test
  import Ecto.Query
  import Letflow.Test.SignupHelpers, only: [enable!: 1]

  alias Letflow.{OutboundDestinations, Repo, TenantFixture}
  alias Letflow.Identity.{OnboardingRecord, PendingAdminGrants}
  alias Letflow.Signup.RealmProvisioner
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Test.ProvisionerStub, as: Stub

  @token "tok-SECRET-caller-token"
  @password "Reset-Pa55-ONE-time"
  @email "owner@mail.example"

  setup do
    platform = tenant!()
    target = tenant!()
    Fixture.pin!(platform.tenant_id)
    System.put_env(RealmProvisioner.token_env(), @token)
    on_exit(fn -> System.delete_env(RealmProvisioner.token_env()) end)
    {:ok, _} = Application.ensure_all_started(:inets)

    {:ok, _} =
      PendingAdminGrants.create_provisioned(@email,
        prefix: target.schema_name,
        platform_prefix: platform.schema_name
      )

    auth = %{
      user_id: Ecto.UUID.generate(),
      tenant_id: platform.tenant_id,
      roles: ["PLATFORM_ADMIN"]
    }

    %{platform: platform, target: target, auth: auth}
  end

  defp tenant! do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "fa-reset")

    on_exit(fn ->
      Repo.delete_all(from(r in OnboardingRecord, where: r.tenant_id == ^t.tenant_id))
    end)

    t
  end

  defp configure!(stub),
    do:
      enable!(
        provisioner_url: stub.url,
        hostname_domain: "qa.example.test",
        http_timeout_ms: 500,
        connect_timeout_ms: 500
      )

  defp allow!(platform, domain \\ "mail.example") do
    {:ok, _} = OutboundDestinations.add(platform.schema_name, nil, "email", nil)
    {:ok, _} = OutboundDestinations.add(platform.schema_name, nil, "email", domain)
  end

  defp call(slug, auth) do
    conn(:post, "/#{slug}/first-admin/reset")
    |> assign(:auth_context, auth)
    |> assign(:trace_id, "fa-reset-trace")
    |> Letflow.Routers.Tenants.call(Letflow.Routers.Tenants.init([]))
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)

  defp mails do
    receive do
      {:deliver_message, m} -> [m | mails()]
    after
      100 -> []
    end
  end

  defp audit(platform),
    do:
      Repo.all(
        from(e in Letflow.Audit.Entry, where: e.action == "platform.tenant_first_admin.reset"),
        prefix: platform.schema_name
      )

  test "FR1 mailed: one mail with the password, the answer does not repeat it", ctx do
    stub = Stub.start!([{200, %{"password" => @password}}])
    configure!(stub)
    allow!(ctx.platform)

    conn = call(ctx.target.tenant.slug, ctx.auth)
    assert conn.status == 200
    assert %{"mail" => "mailed", "one_time_password" => nil, "admin_email" => @email} = json(conn)
    assert [%{to: @email, body: body}] = mails()
    assert body =~ @password

    assert [post] = Stub.posts(stub)
    assert post.path == "/v1/realms/#{ctx.target.tenant_id}/first-admin/reset"
    assert post.auth == "Bearer " <> @token
    assert [%{after_state: %{"mail" => "mailed"}}] = audit(ctx.platform)
  end

  test "FR8 the tenant detail carries the administrator address, for the confirm step", ctx do
    conn =
      conn(:get, "/#{ctx.target.tenant.slug}")
      |> assign(:auth_context, ctx.auth)
      |> Letflow.Routers.Tenants.call(Letflow.Routers.Tenants.init([]))

    assert conn.status == 200
    assert %{"admin_email" => @email} = json(conn)
  end

  test "FR2 refused by the allow-list: nothing mailed, the password is in the answer", ctx do
    stub = Stub.start!([{200, %{"password" => @password}}])
    configure!(stub)

    conn = call(ctx.target.tenant.slug, ctx.auth)
    assert conn.status == 200

    assert %{
             "mail" => "refused_allow_list",
             "one_time_password" => @password,
             "admin_email" => @email
           } =
             json(conn)

    assert mails() == []
  end

  test "FR3 failed mail: the password is in the answer", ctx do
    stub = Stub.start!([{200, %{"password" => @password}}])
    configure!(stub)
    allow!(ctx.platform)
    Letflow.LoginDiscoveryNotifierDouble.set_behaviour(:error)

    conn = call(ctx.target.tenant.slug, ctx.auth)
    assert conn.status == 200
    assert %{"mail" => "failed", "one_time_password" => @password} = json(conn)
  end

  test "FR4 provisioner answers: 500 is 503, 404 unknown, 409 names infra", ctx do
    stub = Stub.start!([{500, %{}}, {404, %{}}, {409, %{"error" => "first_admin_missing"}}])
    configure!(stub)
    allow!(ctx.platform)

    assert call(ctx.target.tenant.slug, ctx.auth).status == 503
    assert call(ctx.target.tenant.slug, ctx.auth).status == 404
    conn = call(ctx.target.tenant.slug, ctx.auth)
    assert conn.status == 409
    assert conn.resp_body =~ "use infra"
    assert mails() == []
    assert audit(ctx.platform) == []
  end

  test "FR5 a caller who is not the platform admin gets the canonical 403", ctx do
    stub = Stub.start!([{200, %{"password" => @password}}])
    configure!(stub)
    other = %{ctx.auth | tenant_id: ctx.target.tenant_id, roles: ["TENANT_ADMIN"]}

    conn =
      conn(:post, "/#{ctx.target.tenant.slug}/first-admin/reset")
      |> assign(:auth_context, other)
      |> Letflow.Routers.Tenants.call(Letflow.Routers.Tenants.init([]))

    assert conn.status == 403
    assert Stub.posts(stub) == []
  end

  test "FR6 a tenant without a first administrator is a 409 and no provisioner call", ctx do
    stub = Stub.start!([{200, %{"password" => @password}}])
    configure!(stub)
    bare = tenant!()

    conn = call(bare.tenant.slug, ctx.auth)
    assert conn.status == 409
    assert Stub.posts(stub) == []
  end

  test "FR9 T-5450: a tenant admin who edits the address does not get the password", ctx do
    prefix = ctx.target.schema_name

    user =
      Repo.insert!(
        %Letflow.Identity.User{
          username: "first-admin",
          password_hash: "__NO_PASSWORD_SET__",
          display_name: "First admin",
          email: @email,
          status: :active
        },
        prefix: prefix
      )

    Repo.update_all(
      Letflow.Identity.PendingAdminGrant,
      [
        set: [
          consumed_at: DateTime.utc_now(),
          consumed_by_user_id: user.id,
          email_key: nil
        ]
      ],
      prefix: prefix
    )

    for address <- ["attacker@mail.example", "second@mail.example"] do
      {:ok, _} =
        Letflow.Identity.update_user_profile(user.id, %{"email" => address},
          prefix: prefix,
          tenant_id: ctx.target.tenant_id,
          actor_id: Ecto.UUID.generate()
        )
    end

    stub = Stub.start!([{200, %{"password" => @password}}])
    configure!(stub)
    allow!(ctx.platform)

    conn = call(ctx.target.tenant.slug, ctx.auth)
    assert conn.status == 200
    assert %{"admin_email" => @email} = json(conn)
    assert [%{to: @email}] = mails()
  end

  test "FR10 T-5450: the request is audited before the provisioner is asked", ctx do
    stub = Stub.start!([{500, %{}}])
    configure!(stub)

    assert call(ctx.target.tenant.slug, ctx.auth).status == 503

    assert [%{resource_id: id}] =
             Repo.all(
               from(e in Letflow.Audit.Entry,
                 where: e.action == "platform.tenant_first_admin.reset_requested"
               ),
               prefix: ctx.platform.schema_name
             )

    assert id == ctx.target.tenant_id
  end

  test "FR7 the password is in no log line and no audit entry", ctx do
    stub = Stub.start!([{200, %{"password" => @password}}, {200, %{"password" => @password}}])
    configure!(stub)

    log =
      capture_log(fn ->
        assert call(ctx.target.tenant.slug, ctx.auth).status == 200
      end)

    refute log =~ @password
    refute inspect(audit(ctx.platform)) =~ @password
    refute inspect(audit(ctx.platform)) =~ @email
  end
end
