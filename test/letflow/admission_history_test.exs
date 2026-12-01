defmodule Letflow.AdmissionHistoryTest do
  @moduledoc """
  T-3478: the hourly peaks and refusals per company and caller kind, and their
  platform-only rendering. `async: false`: reads the application's singleton too.
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.Admission
  alias Letflow.Admission.Observability
  alias Letflow.AdmissionTestHelpers
  alias Letflow.Support.PlatformTenantFixture, as: Fixture

  @hour 500_000

  defp server!(opts \\ []) do
    {:ok, clock} = Agent.start_link(fn -> 0 end)
    name = :"admission_history_#{System.unique_integer([:positive])}"
    now = fn -> (@hour + Agent.get(clock, & &1)) * 3600 end
    opts = Keyword.merge([name: name, pool_size: 10, reserved_headroom: 0, clock: now], opts)
    start_supervised!({Admission, opts})
    {name, fn hours -> Agent.update(clock, fn _ -> hours end) end}
  end

  defp acquire!(server, pool, kind) do
    {:ok, ref} = Admission.try_acquire(pool, server, kind: kind)
    ref
  end

  # -> {peak, refused} of one row, nil when there is no such row.
  defp row(server, hour \\ 0, company, kind) do
    Enum.find_value(Admission.history(server), fn r ->
      if {r.hour, r.company, r.kind} == {@hour + hour, company, kind}, do: {r.peak, r.refused}
    end)
  end

  test "the peak stays after the release, split by company and kind, with the totals" do
    {server, _at} = server!()
    a1 = acquire!(server, {:tenant, "a"}, :person)
    a2 = acquire!(server, {:tenant, "a"}, :person)
    acquire!(server, {:tenant, "a"}, :runner)
    acquire!(server, {:tenant, "b"}, "not a kind")
    acquire!(server, :global, :sweep)
    Admission.release(a1, server)
    Admission.release(a2, server)
    acquire!(server, {:tenant, "a"}, :person)

    assert row(server, "a", :person) == {2, 0}
    assert row(server, "a", :runner) == {1, 0}
    assert row(server, "a", :all) == {3, 0}
    assert row(server, "b", :other) == {1, 0}
    assert row(server, nil, :sweep) == {1, 0}
    assert row(server, :all, :person) == {2, 0}
    assert row(server, :all, :all) == {5, 0}
  end

  test "a refusal is counted on its company and kind and holds nothing" do
    {server, _at} = server!(pool_size: 1)
    acquire!(server, {:tenant, "a"}, :person)
    assert {:error, :capacity} = Admission.try_acquire({:tenant, "b"}, server, kind: :api_token)
    assert {:error, :capacity} = Admission.try_acquire(:global, server, kind: :sweep)

    assert row(server, "b", :api_token) == {0, 1}
    assert row(server, nil, :sweep) == {0, 1}
    assert row(server, :all, :all) == {1, 2}
  end

  test "a later hour counts what is still held, not what was released; 25 hours are kept" do
    {server, at} = server!()
    acquire!(server, {:tenant, "a"}, :person)
    Admission.release(acquire!(server, {:tenant, "a"}, :person), server)
    at.(1)
    acquire!(server, {:tenant, "a"}, :person)

    assert row(server, "a", :person) == {2, 0}
    assert row(server, 1, "a", :person) == {2, 0}

    at.(24)
    assert row(server, "a", :person) == {2, 0}
    at.(25)
    assert row(server, "a", :person) == nil
    assert row(server, 1, "a", :person) == {2, 0}
  end

  test "the HTTP gates name the caller kind" do
    AdmissionTestHelpers.restart_admission!(pool_size: 9, reserved_headroom: 0)
    auth = %{tenant_id: Ecto.UUID.generate()}

    for {pool, auth_context, agent} <- [
          {:tenant, Map.put(auth, :credential, :oidc), "Mozilla/5.0"},
          {:tenant, Map.put(auth, :credential, :api_token), nil},
          {:tenant, Map.put(auth, :credential, :oidc), "uat-runner/0"},
          {:tenant, auth, nil},
          {:global, nil, nil}
        ] do
      conn = conn(:get, "/api/v1/tasks") |> assign(:auth_context, auth_context)
      conn = if agent, do: put_req_header(conn, "user-agent", agent), else: conn
      Letflow.Plugs.Admission.call(conn, pool: pool)
    end

    kinds = for r <- Admission.history(), is_binary(r.company), r.kind != :all, do: r.kind
    assert Enum.sort(kinds) == [:api_token, :other, :person, :runner]
    assert Enum.any?(Admission.history(), &(&1.company == nil and &1.kind == :unauthenticated))
  end

  describe "on the application's server" do
    setup do
      tenants = Fixture.three_tenants!()
      Fixture.pin!(tenants.p.tenant_id)
      AdmissionTestHelpers.restart_admission!(pool_size: 6, reserved_headroom: 1)
      {:ok, tenants}
    end

    test "the platform route carries the hourly rows with hashed company names", ctx do
      schema = "tenant_" <> String.replace(Ecto.UUID.generate(), "-", "")
      {:ok, ref} = Admission.try_acquire({:tenant, schema}, Admission, kind: :api_token)
      Admission.release(ref)
      token = Fixture.mint_token!(ctx.p, ["PLATFORM_ADMIN"])

      resp =
        Fixture.api_conn(:get, "/api/v1/platform-status/admission", token, ctx.p.tenant.slug, nil)
        |> Fixture.dispatch_api()

      assert resp.status == 200
      refute resp.resp_body =~ schema
      history = Jason.decode!(resp.resp_body)["history"]
      hashed = Observability.hash_tenant(schema)

      assert %{"peak" => 1, "refused" => 0, "hour" => hour} =
               Enum.find(history, &(&1["company"] == hashed and &1["kind"] == "api_token"))

      assert {:ok, %DateTime{minute: 0, second: 0}, 0} = DateTime.from_iso8601(hour)
      assert Enum.any?(history, &(&1["company"] == "none"))
      assert Enum.any?(history, &(&1["company"] == "all" and &1["kind"] == "all"))
    end

    test "the public /health block carries no history and no company" do
      {:ok, ref} = Admission.try_acquire({:tenant, "tenant_secret_name"})
      Admission.release(ref)
      resp = conn(:get, "/health") |> Letflow.Router.call(Letflow.Router.init([]))

      refute Map.has_key?(Jason.decode!(resp.resp_body)["admission"], "history")
      refute resp.resp_body =~ Observability.hash_tenant("tenant_secret_name")
    end

    test "a scheduler sweep is counted as a sweep" do
      state = %{last_retention_run_at: nil, last_partition_maintenance_run_at: nil}
      assert {:noreply, _} = Letflow.Scheduler.Poller.handle_info(:tick, state)

      assert Enum.any?(Admission.history(), &(&1.kind == :sweep and &1.peak >= 1))
    end
  end
end
