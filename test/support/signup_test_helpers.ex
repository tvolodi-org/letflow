defmodule Letflow.Test.SignupHelpers do
  @moduledoc """
  T-1579 test helpers (test-only): drive the real `Letflow.Router` at `/api/signup`, configure the
  flag and settings, and wait for the off-request mail task.
  """

  import Plug.Conn
  import Plug.Test

  @router_opts Letflow.Router.init([])
  @supervisor Letflow.LoginDiscovery.TaskSupervisor
  @base "https://qa.example.test"

  def base_url, do: @base

  @doc "Turns the flag on with generous defaults; `overrides` win. Restores in on_exit."
  def enable!(overrides \\ []) do
    previous = Application.get_env(:letflow, Letflow.Signup)
    notifier = Application.get_env(:letflow, Letflow.LoginDiscovery.Notifier)

    Application.put_env(
      :letflow,
      Letflow.Signup,
      Keyword.merge(
        [
          enabled: true,
          base_url: @base,
          pending_cap: 50,
          ip_hourly_cap: 100,
          resend_interval_seconds: 60,
          token_ttl_hours: 24,
          abandon_days: 7
        ],
        overrides
      )
    )

    Letflow.LoginDiscoveryNotifierDouble.set_owner(self())

    ExUnit.Callbacks.on_exit(fn ->
      Letflow.LoginDiscoveryNotifierDouble.reset()
      restore(Letflow.Signup, previous)
      restore(Letflow.LoginDiscovery.Notifier, notifier)
    end)
  end

  defp restore(key, nil), do: Application.delete_env(:letflow, key)
  defp restore(key, value), do: Application.put_env(:letflow, key, value)

  def request(method, path, body \\ nil, opts \\ []) do
    conn =
      case body do
        nil -> conn(method, path)
        raw when is_binary(raw) -> conn(method, path, raw)
        map -> conn(method, path, Jason.encode!(map))
      end

    conn =
      if body && Keyword.get(opts, :json, true),
        do: put_req_header(conn, "content-type", "application/json"),
        else: conn

    conn =
      Enum.reduce(Keyword.get(opts, :headers, []), conn, fn {k, v}, c ->
        put_req_header(c, k, v)
      end)

    conn = %{conn | remote_ip: Keyword.get(opts, :ip, {203, 0, 113, 9})}
    Letflow.Router.call(conn, @router_opts)
  end

  def signup_body(overrides \\ %{}) do
    Map.merge(
      %{
        "company_name" => "Acme Ltd",
        "email" => "Owner@Example.test",
        "language" => "en",
        "terms_accepted" => true
      },
      overrides
    )
  end

  def post_signup(overrides \\ %{}, opts \\ []),
    do: request(:post, "/api/signup", signup_body(overrides), opts)

  def json(conn), do: Jason.decode!(conn.resp_body)

  @doc """
  Waits (bounded, event-based) until the mail task supervisor has no running child: it monitors
  each running child and blocks in `receive` for its `:DOWN`, then re-checks for children started
  meanwhile. No polling. The default bound is generous: the provisioning step runs a real
  in-process tenant create, which can take well over 3 s on a loaded CI shard (T-1734).
  """
  def await_mail(deadline_ms \\ 30_000) do
    deadline = System.monotonic_time(:millisecond) + deadline_ms
    do_await(deadline)
  end

  defp do_await(deadline) do
    case Task.Supervisor.children(@supervisor) do
      [] ->
        :ok

      pids ->
        remaining = max(deadline - System.monotonic_time(:millisecond), 0)
        refs = Enum.map(pids, &Process.monitor/1)

        case wait_down(refs, remaining) do
          :ok -> do_await(deadline)
          :timeout -> :timeout
        end
    end
  end

  # Selective receive on our own refs only (`^ref`): unrelated :DOWN messages stay in the mailbox.
  defp wait_down([], _remaining), do: :ok

  defp wait_down([ref | rest], remaining) do
    started = System.monotonic_time(:millisecond)

    receive do
      {:DOWN, ^ref, :process, _pid, _reason} ->
        left = max(remaining - (System.monotonic_time(:millisecond) - started), 0)
        wait_down(rest, left)
    after
      remaining ->
        Enum.each([ref | rest], &Process.demonitor(&1, [:flush]))
        :timeout
    end
  end

  @doc "The token in a delivered message."
  def token_from(%{body: body}) do
    [_, token] = Regex.run(~r{/signup/verify\?token=([A-Za-z0-9_-]+)}, body)
    token
  end

  @doc """
  T-1679: the settings the in-process tenant create needs (platform tenant pinned, hostname suffix,
  public base URL). Restored in on_exit. Returns the platform tenant.
  """
  def tenant_create_env!(suffix \\ "qa.example.test") do
    platform = Letflow.TenantFixture.provisioned_tenant!(slug_prefix: "t1679-plat")
    Letflow.Support.PlatformTenantFixture.pin!(platform.tenant_id)

    prov = Application.get_env(:letflow, Letflow.TenantProvisioner)
    url = Application.get_env(:letflow, :provisioner_public_base_url)

    Application.put_env(:letflow, Letflow.TenantProvisioner,
      allowed_hostname_suffixes: [suffix],
      demo_lifetime_days: 14,
      default_modules: []
    )

    Application.put_env(:letflow, :provisioner_public_base_url, "https://letflow.qa.example")

    ExUnit.Callbacks.on_exit(fn ->
      restore(Letflow.TenantProvisioner, prov)
      restore(:provisioner_public_base_url, url)
    end)

    platform
  end

  @doc "Removes a tenant the saga created (lifecycle row before the tenant row); idempotent."
  def drop_tenant!(tenant_id) do
    import Ecto.Query, only: [from: 2]
    alias Letflow.Repo

    Letflow.Test.SandboxAutoMode.enter_auto_mode!(Repo)

    # T-3333: this runs from an `on_exit/1`, and a CI partition that overran its
    # wall-clock bound is TERMed under the running test -- the Repo is then
    # stopped and these statements fail against a closing database. A cleanup
    # that cannot run because the database is gone is not a test failure.
    Letflow.Test.DbGone.run(fn ->
      case Letflow.TenantProvisioning.schema_name_for_tenant(tenant_id) do
        {:ok, schema} -> Repo.query!(~s(DROP SCHEMA IF EXISTS "#{schema}" CASCADE))
        _invalid -> :ok
      end

      # Module installs add global rows that reference the tenant: delete from every public table with
      # a tenant foreign key before the lifecycle and tenant rows.
      %{rows: tables} =
        Repo.query!("""
        SELECT DISTINCT c.conrelid::regclass::text, a.attname FROM pg_constraint c
        JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
        WHERE c.contype = 'f' AND c.confrelid = 'public.tenants'::regclass
          AND c.conrelid::regclass::text NOT IN ('tenant_lifecycles', 'onboarding_registry', 'tenant_schemas')
        """)

      for [table, column] <- tables do
        Repo.query!("DELETE FROM #{table} WHERE #{column} = $1", [Ecto.UUID.dump!(tenant_id)])
      end

      # T-3154: route 4 starts the registration process, which reserves an admission per tenant.
      for mod <- [
            Letflow.TenantProvisioner.Admission,
            Letflow.TenantProvisioner.Lifecycle,
            Letflow.Identity.OnboardingRecord,
            Letflow.TenantProvisioning.Registration
          ] do
        Repo.delete_all(from(x in mod, where: x.tenant_id == ^tenant_id))
      end

      Repo.delete_all(from(t in Letflow.Identity.Tenant, where: t.id == ^tenant_id))
      Repo.delete_all(from(r in Letflow.Signup.Request, where: r.tenant_id == ^tenant_id))

      :ok
    end)
  end

  @doc "Registers the on_exit cleanup of a tenant the test may create."
  def track_tenant(tenant_id), do: ExUnit.Callbacks.on_exit(fn -> drop_tenant!(tenant_id) end)
end
