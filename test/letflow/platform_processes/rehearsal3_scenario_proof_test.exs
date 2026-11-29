defmodule Letflow.PlatformProcesses.Rehearsal3ScenarioProofTest do
  @moduledoc """
  T-2979: `test/uat/processes/BP-QOIMEKS-REHEARSAL-03.json` is played by the REAL runner
  (`scripts/uat/runner.py`) against the real router: route 3 with the provisioner credential, the
  seeded registration definition and the platform step runner, the provisioner stub, the first sign-in of
  the new administrator, the 134-place / 666-item / 600-balance load, issue, approval and posting, the
  quantity and masters compares, and the retirement of the tenant. Every step and cleanup step passes.

  What it cannot prove is QA itself: the edge in front of `/admin/v1`, infra's provisioner, the real
  mail trap and the identity provider's pages (stood in for by `Letflow.Test.UatRunnerStubs`).

  `async: false`: the platform pin, the OIDC verifier and the provisioner settings are VM-global.
  """

  use Letflow.DataCase, async: false
  @moduletag timeout: 600_000
  # T-3319: one test, ~60 s on an idle host and over the runner's 120 s per-file stall limit on a
  # loaded CI runner (run 46198142800). Under the 480 s output-silence bound.
  @moduletag file_stall_limit_s: 360

  import ExUnit.CaptureLog
  import Letflow.Test.SignupHelpers

  alias Letflow.Engine.NotifyStepRunner
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.Identity.GroupMember
  alias Letflow.Identity.TenantRole
  alias Letflow.Repo
  alias Letflow.Signup.RealmProvisioner
  alias Letflow.Support.PendingAdminHelper
  alias Letflow.Support.PendingAdminTokenVerifierDouble, as: Token
  alias Letflow.Support.PlatformCallFixture, as: PlatformCall
  alias Letflow.Support.RegisterTenantProcessFixture
  alias Letflow.Test.ProvisionerStub, as: Stub
  alias Letflow.Test.UatRunnerStubs, as: Stubs

  @scenario "test/uat/processes/BP-QOIMEKS-REHEARSAL-03.json"
  @credential "t2979-provisioner-credential"

  setup do
    PendingAdminHelper.use_double!()
    System.put_env(RealmProvisioner.token_env(), "tok-t2979-caller")
    on_exit(fn -> System.delete_env(RealmProvisioner.token_env()) end)
    {:ok, _} = Application.ensure_all_started(:inets)

    previous_runner = Application.get_env(:letflow, :start_platform_step_runner)
    previous_auth = Application.get_env(:letflow, Letflow.Plugs.ProvisionerAuth)
    Application.put_env(:letflow, :start_platform_step_runner, true)

    on_exit(fn ->
      restore(:start_platform_step_runner, previous_runner)
      restore(Letflow.Plugs.ProvisionerAuth, previous_auth)
    end)

    platform = tenant_create_env!("letflow.qa.bizdala.com")
    RegisterTenantProcessFixture.seed!(platform.schema_name)

    # QA: create-via-process on; no default modules, so the scenario installs them itself.
    Application.put_env(:letflow, Letflow.TenantProvisioner,
      allowed_hostname_suffixes: ["letflow.qa.bizdala.com"],
      demo_lifetime_days: 14,
      default_modules: [],
      create_via_process: true,
      create_wait_seconds: 0
    )

    Application.put_env(:letflow, Letflow.Plugs.ProvisionerAuth,
      write_sha256: :sha256 |> :crypto.hash(@credential) |> Base.encode16(case: :lower)
    )

    provisioner =
      Stub.start!([{201, {:reply, fn body -> Stub.created(body["tenant_id"]) end}}])

    enable!(
      provisioner_url: provisioner.url,
      hostname_domain: "letflow.qa.bizdala.com",
      retry_delays_ms: [],
      http_timeout_ms: 2_000
    )

    Letflow.Test.SmtpHelpers.put_app_env!(Letflow.LoginDiscovery.Notifier,
      adapter: Letflow.LoginDiscoveryNotifierDouble,
      timeout_ms: 100,
      max_concurrent: 5
    )

    root = Path.join(System.tmp_dir!(), "t2979_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(root, "project/scripts"))
    on_exit(fn -> File.rm_rf!(root) end)

    %{platform: platform, root: root}
  end

  defp restore(key, nil), do: Application.delete_env(:letflow, key)
  defp restore(key, value), do: Application.put_env(:letflow, key, value)

  defp administrator_token!(platform) do
    user = PlatformCall.user!(platform.schema_name, "t2979-operator")
    role = Repo.get_by!(TenantRole, [name: "PLATFORM_ADMIN"], prefix: platform.schema_name)

    Repo.insert!(%GroupMember{group_id: role.group_id, user_id: user.id},
      prefix: platform.schema_name
    )

    {:ok, %{plaintext: token}} =
      Letflow.Identity.create_token(user.id, %{roles: ["PLATFORM_ADMIN"], expires_at: nil},
        prefix: platform.schema_name
      )

    token
  end

  # Runs the host's step runners and moves the sent mails into the trap until the runner process ends.
  defp serve(task, platform, outside) do
    PlatformStepRunner.run_due(platform.schema_name)
    NotifyStepRunner.run_due(platform.schema_name)
    forward_mails(outside)

    case Task.yield(task, 100) do
      nil -> serve(task, platform, outside)
      {:ok, result} -> result
    end
  end

  defp forward_mails(outside) do
    receive do
      {:deliver_message, message} ->
        Stubs.deliver(outside, message)
        forward_mails(outside)
    after
      0 -> :ok
    end
  end

  defp records(run_dir) do
    run_dir
    |> Path.join("run.jsonl")
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Enum.map(&Jason.decode!/1)
  end

  test "R3 the scenario file is green from the registration to the retirement of the tenant",
       %{platform: platform, root: root} do
    admin_token = administrator_token!(platform)
    api = Stubs.start_api!(admin_token, platform.tenant.slug)

    outside =
      Stubs.start_outside!(fn realm, email ->
        Token.token(realm, sub: "t2979-first-admin", email: email)
      end)

    File.write!(
      Path.join(root, "project/scripts/uat_creds.sh"),
      "echo \"Token: #{admin_token}\"\n"
    )

    run_dir = Path.join(root, "run")

    # Every tenant the run made is dropped, also after a red step.
    on_exit(fn ->
      Letflow.Test.SandboxAutoMode.enter_auto_mode!(Repo)

      with {:ok, text} <- File.read(Path.join(run_dir, "context.json")),
           %{"tenant_id1" => id} <- Jason.decode!(text) do
        drop_tenant!(id)
      end
    end)

    args =
      ["-B", "scripts/uat/runner.py", "run", @scenario, "--tenant", platform.tenant.slug] ++
        ["--base-url", api, "--actors", "admin=admin-user", "--run-dir", run_dir] ++
        ["--mail-trap-url", outside.url, "--no-stable-check", "--poll-interval", "0.2"]

    env = [
      {"TEAM_ROOT", root},
      {"UAT_QA_PROVISIONER_CREDENTIAL", @credential},
      {"BPM_IDP_BASE_URL", outside.url}
    ]

    {{output, code}, _log} =
      with_log(fn ->
        task =
          Task.async(fn ->
            System.cmd("python3", args, env: env, stderr_to_stdout: true)
          end)

        serve(task, platform, outside)
      end)

    lines = records(run_dir)

    not_green =
      for line <- lines, line["verdict"] != "pass" do
        Map.take(line, ~w(step verdict status error response_excerpt tool_lines))
      end

    assert not_green == [], inspect(not_green, pretty: true, limit: :infinity)
    assert code == 0, output

    played = for line <- lines, do: line["step"]
    scenario = @scenario |> File.read!() |> Jason.decode!()
    for step <- scenario["steps"] ++ scenario["cleanup"], do: assert(step["id"] in played)

    # the first sign-in took a code grant; no secret reached a file of the run
    assert hd(Stubs.grants(outside)) == "authorization_code"
    written = File.read!(Path.join(run_dir, "run.jsonl"))
    refute written =~ @credential
    refute written =~ admin_token
  end
end
