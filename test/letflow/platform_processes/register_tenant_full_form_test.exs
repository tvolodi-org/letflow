defmodule Letflow.PlatformProcesses.RegisterTenantFullFormTest do
  @moduledoc """
  T-4333: the registration of the QA spec `pilot-register-tenant-full-form-qa` (every field of the
  start form filled: a hostname, a language, the tenant type, an admin e-mail, an empty realm) is
  played through the SEEDED `platform.register_tenant` definition, task by task, and must end
  COMPLETED. A failed step ends the instance in ERROR with an `error_detail` (the failed function
  and failure_kind) that the test names.

  `async: false`: the platform tenant pin and the provisioner settings are VM-global.
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureLog
  import Ecto.Query, only: [from: 2]
  import Letflow.Test.SignupHelpers

  alias Letflow.Engine
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.Tenant
  alias Letflow.OutboundDestinations
  alias Letflow.Repo
  alias Letflow.Signup.RealmProvisioner
  alias Letflow.Support.RegisterTenantProcessFixture
  alias Letflow.Test.ProvisionerStub, as: Stub

  @token "tok-SECRET-caller-token"

  setup do
    System.put_env(RealmProvisioner.token_env(), @token)
    on_exit(fn -> System.delete_env(RealmProvisioner.token_env()) end)
    {:ok, _} = Application.ensure_all_started(:inets)

    # QA seeds the form version (v6) with this switch on; the default seeds v3, which has no form
    previous_switch = Application.get_env(:letflow, :seed_register_tenant_v4)
    Application.put_env(:letflow, :seed_register_tenant_v4, true)

    on_exit(fn ->
      if is_nil(previous_switch),
        do: Application.delete_env(:letflow, :seed_register_tenant_v4),
        else: Application.put_env(:letflow, :seed_register_tenant_v4, previous_switch)
    end)

    platform = tenant_create_env!()
    RegisterTenantProcessFixture.seed!(platform.schema_name)

    # the seed fixture made a PLATFORM_ADMIN (the role name is unique): the person who registers is it
    admin =
      Repo.one!(
        from(u in Letflow.Identity.User, where: like(u.username, "pcf-reg-activator-%")),
        prefix: platform.schema_name
      )

    previous_prov = Application.get_env(:letflow, Letflow.TenantProvisioner)

    Application.put_env(:letflow, Letflow.TenantProvisioner,
      allowed_hostname_suffixes: ["qa.example.test"],
      demo_lifetime_days: 14,
      default_modules: []
    )

    on_exit(fn ->
      if previous_prov,
        do: Application.put_env(:letflow, Letflow.TenantProvisioner, previous_prov),
        else: Application.delete_env(:letflow, Letflow.TenantProvisioner)
    end)

    %{platform: platform, admin: admin}
  end

  defp register(ctx, form) do
    {:ok, started} =
      Engine.create(
        %{
          definition_name: "platform.register_tenant",
          initial_variables: %{},
          actor_id: ctx.admin.id,
          idempotency_key: Ecto.UUID.generate()
        },
        prefix: ctx.platform.schema_name,
        auth_context: %{
          user_id: ctx.admin.id,
          tenant_id: ctx.platform.tenant_id,
          roles: ["PLATFORM_ADMIN"]
        }
      )

    [task] =
      Repo.all(from(t in Task, where: t.instance_id == ^started.instance_id),
        prefix: ctx.platform.schema_name
      )

    {:ok, _} =
      Engine.complete_task(
        task.id,
        %{
          output_variables: form,
          actor_id: ctx.admin.id,
          idempotency_key: Ecto.UUID.generate()
        },
        prefix: ctx.platform.schema_name
      )

    Enum.each(1..24, fn _ -> PlatformStepRunner.run_due(ctx.platform.schema_name) end)

    Repo.get!(InstanceProjection, started.instance_id, prefix: ctx.platform.schema_name)
  end

  defp open_notice_domain!(ctx) do
    {:ok, _} = OutboundDestinations.add(ctx.platform.schema_name, nil, "email", nil)
    {:ok, _} = OutboundDestinations.add(ctx.platform.schema_name, nil, "email", "example.test")
  end

  for {name, tenant_type, language} <- [
        {"production, en", "production", "en"},
        {"test, ru", "test", "ru"}
      ] do
    test "F1 every field filled (#{name}) ends COMPLETED", ctx do
      slug = "ff#{System.unique_integer([:positive])}"
      # the process makes the tenant id: the stub answers for the id the request carries
      stub = Stub.start!([{201, {:reply, fn body -> Stub.created(body["tenant_id"]) end}}])
      open_notice_domain!(ctx)

      enable!(
        provisioner_url: stub.url,
        hostname_domain: "qa.example.test",
        retry_delays_ms: [],
        http_timeout_ms: 2_000
      )

      form = %{
        "slug" => slug,
        "name" => "Full Form #{slug}",
        "hostname" => "#{slug}.qa.example.test",
        "realm_id" => "",
        "admin_email" => "reg-#{slug}@example.test",
        "tenant_type" => unquote(tenant_type),
        "language" => unquote(language)
      }

      log = capture_log(fn -> send(self(), {:instance, register(ctx, form)}) end)
      assert_received {:instance, instance}

      on_exit(fn ->
        case Repo.get_by(Tenant, slug: slug) do
          nil -> :ok
          tenant -> drop_tenant!(tenant.id)
        end
      end)

      assert instance.status in [:completed, "COMPLETED"],
             "instance ended #{inspect(instance.status)}; error_detail: " <>
               "#{inspect(Map.get(instance, :error_detail))}\n#{log}"
    end
  end

  test "F2 a failing step ends the instance in ERROR and the log names the function and kind",
       ctx do
    slug = "ff#{System.unique_integer([:positive])}"
    stub = Stub.start!([{500, %{}}])

    enable!(
      provisioner_url: stub.url,
      hostname_domain: "qa.example.test",
      retry_delays_ms: [],
      http_timeout_ms: 2_000
    )

    form = %{
      "slug" => slug,
      "name" => "Full Form #{slug}",
      "hostname" => "#{slug}.qa.example.test",
      "admin_email" => "reg-#{slug}@example.test",
      "tenant_type" => "production",
      "language" => "en"
    }

    log = capture_log(fn -> send(self(), {:instance, register(ctx, form)}) end)
    assert_received {:instance, instance}

    on_exit(fn ->
      case Repo.get_by(Tenant, slug: slug) do
        nil -> :ok
        tenant -> drop_tenant!(tenant.id)
      end
    end)

    assert instance.status in [:error, "ERROR"]
    assert log =~ "set_instance_error requested for instance #{instance.instance_id}"
    assert log =~ ~s(function="tenant.provision_realm_and_invite")
    assert log =~ ~s(failure_kind="platform_call_idp_unreachable")
    refute log =~ "reg-#{slug}@example.test"
  end

  test "F2b a provisioner 403 names realm_create_unauthorized in the error (T-4361)",
       ctx do
    slug = "fg#{System.unique_integer([:positive])}"
    stub = Stub.start!([{403, %{}}])

    enable!(
      provisioner_url: stub.url,
      hostname_domain: "qa.example.test",
      retry_delays_ms: [],
      http_timeout_ms: 2_000
    )

    form = %{
      "slug" => slug,
      "name" => "Full Form #{slug}",
      "hostname" => "#{slug}.qa.example.test",
      "admin_email" => "reg-#{slug}@example.test",
      "tenant_type" => "production",
      "language" => "en"
    }

    log = capture_log(fn -> send(self(), {:instance, register(ctx, form)}) end)
    assert_received {:instance, instance}

    on_exit(fn ->
      case Repo.get_by(Tenant, slug: slug) do
        nil -> :ok
        tenant -> drop_tenant!(tenant.id)
      end
    end)

    assert instance.status in [:error, "ERROR"]
    assert log =~ "set_instance_error requested for instance #{instance.instance_id}"
    assert log =~ ~s(function="tenant.provision_realm_and_invite")
    assert log =~ ~s(failure_kind="platform_call_realm_create_unauthorized")
    refute log =~ "reg-#{slug}@example.test"

    detail = inspect(instance.error_detail)

    assert get_in(instance.error_detail, ["details", "failure_kind"]) ==
             "platform_call_realm_create_unauthorized",
           "error_detail: #{detail}"

    refute detail =~ "reg-#{slug}@example.test"
  end

  test "F3 a recipient domain off the allow-list ends COMPLETED with a warning (T-4343)",
       ctx do
    assert_notice_refused_completes(ctx, "example.test")
  end

  test "F4 an admin on gmail.com, no gmail.com entry, ends COMPLETED with a warning (T-4343)",
       ctx do
    assert_notice_refused_completes(ctx, "gmail.com")
  end

  defp assert_notice_refused_completes(ctx, mail_domain) do
    slug = "ff#{System.unique_integer([:positive])}"
    stub = Stub.start!([{201, {:reply, fn body -> Stub.created(body["tenant_id"]) end}}])

    enable!(
      provisioner_url: stub.url,
      hostname_domain: "qa.example.test",
      retry_delays_ms: [],
      http_timeout_ms: 2_000
    )

    address = "qa-t4343-#{slug}@#{mail_domain}"

    form = %{
      "slug" => slug,
      "name" => "Full Form #{slug}",
      "hostname" => "#{slug}.qa.example.test",
      "admin_email" => address,
      "tenant_type" => "production",
      "language" => "en"
    }

    log = capture_log(fn -> send(self(), {:instance, register(ctx, form)}) end)
    assert_received {:instance, instance}

    on_exit(fn ->
      case Repo.get_by(Tenant, slug: slug) do
        nil -> :ok
        tenant -> drop_tenant!(tenant.id)
      end
    end)

    assert instance.status in [:completed, "COMPLETED"]

    # the warning is ON THE INSTANCE: the completed notify step of the timeline carries the stable
    # code (no address, no text), the other steps carry none
    {:ok, steps} =
      Letflow.Instances.StepLog.steps(instance.instance_id, prefix: ctx.platform.schema_name)

    notify = Enum.find(steps, &(&1.node_id == "notify"))
    assert notify.result == "completed"
    assert notify.last_failure_kind == "platform_call_notify_refused"

    assert steps
           |> Enum.reject(&(&1.node_id == "notify"))
           |> Enum.all?(&is_nil(&1.last_failure_kind))

    refute inspect(steps) =~ address
    assert log =~ "welcome notice not sent (platform_call_notify_refused)"
    refute log =~ address
    refute log =~ ~s(failure_kind="platform_call_notify_refused")
  end
end
