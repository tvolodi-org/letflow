defmodule Letflow.Webhooks.DeliveryPinningTest do
  @moduledoc """
  T-5450 (audit T-5436, finding 18, DNS rebinding): `Letflow.Webhooks.deliver/3` itself connects
  to the address it checked. The resolver answers a public address first and an internal one on
  any later lookup; the arguments really handed to `:httpc.request/5` are read with a call trace.

  `async: false`: application env, a global call trace and tenant provisioning.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Secrets
  alias Letflow.TenantProvisioning
  alias Letflow.Webhooks
  alias Letflow.Webhooks.Delivery
  alias Letflow.Webhooks.Subscription

  @name "hooks.t5450.invalid"
  # Reserved addresses: a connect to them fails, nothing is reached.
  @first {240, 0, 0, 1}
  @second {240, 0, 0, 2}
  @internal {127, 0, 0, 1}

  setup do
    on_exit(fn ->
      Application.delete_env(:letflow, :webhook_dns_resolver)
      :erlang.trace_pattern({:httpc, :request, 5}, false, [])
    end)

    {:module, :httpc} = Code.ensure_loaded(:httpc)
    1 = :erlang.trace_pattern({:httpc, :request, 5}, true, [])
    %{schema_name: schema} = Letflow.TenantFixture.provisioned_tenant!(slug_prefix: "t5450-pin")
    {:ok, schema: schema, subscription: subscription!(schema, "https://#{@name}/p")}
  end

  defp subscription!(schema, target_url) do
    {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(schema)
    id = Ecto.UUID.generate()

    {:ok, secret} =
      Secrets.put(%{
        tenant_id: tenant_id,
        namespace: "webhook",
        name: id,
        purpose: :webhook_hmac,
        plaintext: "lf_whsec_" <> Base.encode16(:crypto.strong_rand_bytes(32), case: :lower),
        created_by: "system:test_helper"
      })

    %Subscription{}
    |> Subscription.insert_changeset(%{
      id: id,
      tenant_id: tenant_id,
      target_url: target_url,
      secret_ref: secret.reference,
      secret_key_id: secret.key_id,
      description: nil,
      event_types: [],
      created_at: DateTime.utc_now() |> DateTime.truncate(:second)
    })
    |> Repo.insert!(prefix: schema)
  end

  # Answers `first` on the first lookup and `later` on every later one; counts the lookups.
  defp resolver(first, later) do
    lookups = :counters.new(1, [])

    Application.put_env(:letflow, :webhook_dns_resolver, fn _host ->
      :counters.add(lookups, 1, 1)
      addresses = if :counters.get(lookups, 1) == 1, do: first, else: later
      {:ok, Enum.map(addresses, &{:inet, &1, []})}
    end)

    lookups
  end

  defp deliver(subscription) do
    :erlang.trace(:new_processes, true, [:call])

    try do
      Webhooks.deliver(subscription, "t5450.pin", %{"x" => 1})
    after
      :erlang.trace(:new_processes, false, [:call])
    end
  end

  defp requests(acc \\ []) do
    receive do
      {:trace, _pid, :call, {:httpc, :request, [:post, request, http_options, _, _]}} ->
        requests([{request, http_options} | acc])
    after
      200 -> Enum.reverse(acc)
    end
  end

  test "the request goes to the checked address, under the name, after one lookup", ctx do
    lookups = resolver([@first], [@internal])
    assert {:ok, delivery} = deliver(ctx.subscription)

    assert [{{url, headers, _, _}, http_options}] = requests()
    assert url == ~c"https://240.0.0.1/p"
    assert {~c"host", ~c"hooks.t5450.invalid"} in headers
    assert http_options[:ssl][:server_name_indication] == ~c"hooks.t5450.invalid"
    assert http_options[:ssl][:verify] == :verify_peer
    assert http_options[:autoredirect] == false

    # One lookup per attempt: the three retries got the internal answer and sent nothing.
    assert :counters.get(lookups, 1) == 4
    assert delivery.last_error == "target_url not allowed (SSRF protection)"
  end

  test "an unreachable checked address gives way to the next checked one", ctx do
    resolver([@first, @second], [@internal])
    assert {:ok, delivery} = deliver(ctx.subscription)

    assert [{{first, _, _, _}, _}, {{second, _, _, _}, _}] = requests()
    assert first == ~c"https://240.0.0.1/p"
    assert second == ~c"https://240.0.0.2/p"

    assert [attempt | _] =
             Delivery
             |> where(delivery_id: ^delivery.delivery_id)
             |> order_by(:attempt_count)
             |> Repo.all(prefix: ctx.schema)

    assert attempt.last_error == "transport error: connection failed"
  end
end
