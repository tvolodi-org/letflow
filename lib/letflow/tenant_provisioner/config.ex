defmodule Letflow.TenantProvisioner.Config do
  @moduledoc """
  REQ-572 / decision 0072 D6: the pure parser behind `config/runtime.exs` for the provisioner
  credential. It takes a map of the OS environment and returns the application config to write, or
  `{:error, variable_name}`; a raise in `runtime.exs` names the variable and never a value (INV-4).

  | Variable | Meaning | Unset |
  |---|---|---|
  | `LETFLOW_PROVISIONER_CREDENTIAL_SHA256` | SHA-256 (64 lowercase hex) of the write credential | `/admin/v1` answers 404 |
  | `LETFLOW_PROVISIONER_READONLY_CREDENTIAL_SHA256` | the same, for the read-only class (GET only) | no read class |
  | `LETFLOW_PROVISIONER_ALLOWED_HOSTNAME_SUFFIXES` | comma-separated suffixes a tenant hostname must end in | every hostname refused |
  | `LETFLOW_PROVISIONER_DEMO_LIFETIME_DAYS` | default `expires_at` offset (1..3650) | 14 |
  | `LETFLOW_PROVISIONER_RETENTION_DAYS` | days a deactivated tenant's data is kept before purge (0..3650) | 30 |
  | `LETFLOW_PROVISIONER_DEMO_CAP` | most demo tenants (lifecycle not deleted) before a create answers 409 (0..100000) | 30 |
  | `LETFLOW_PROVISIONER_SOURCE_DAILY_BUDGET` | most NEW demo tenants one request `source_key` may create in a rolling 24 h (0..100000; 0 = no limit) | 0 |
  | `LETFLOW_PROVISIONER_EMAIL_DOMAIN_DAILY_BUDGET` | the same per owner e-mail domain (0..100000; 0 = no limit) | 0 |
  | `LETFLOW_PROVISIONER_DEMO_ALARM` | demo count at which a create logs one warning (0..100000); name as in decision 0072 | 25 |
  | `LETFLOW_PROVISIONER_SWEEP_INTERVAL_MINUTES` | minutes between scheduled sweeps (1..10080) | 60 |
  | `LETFLOW_PROVISIONER_DEFAULT_MODULES` | comma-separated module ids installed (with their dependencies) on create; `none` = no install (≤ 20 ids) | org, locations, catalog_items, stock |
  | `LETFLOW_PROVISIONER_CREATE_VIA_PROCESS` | `true` runs a create (route 3 and the sign-up) through the `platform.register_tenant` process; anything else but `false` is invalid (T-2728) | `false`: the old synchronous path |
  | `LETFLOW_PROVISIONER_CREATE_WAIT_SECONDS` | seconds the route holds a process create before it answers 202 (0..55) | 30 |
  | `LETFLOW_RESTORE_ASIDE_KEEP_DAYS` | days the aside copy of a restored tenant is kept before the sweep removes it (1..3650; QA sets 7, T-3444) | 14 |
  | `LETFLOW_PUBLIC_BASE_URL` | the `server_url` of the create answer (the REQ-441 variable) | create answers 500 |

  The write and read hashes must differ (otherwise the write class would silently win).
  """

  alias Letflow.LoginDiscovery.Notifier.Smtp.Config, as: SmtpConfig

  @hash_vars [
    {"LETFLOW_PROVISIONER_CREDENTIAL_SHA256", :write_sha256},
    {"LETFLOW_PROVISIONER_READONLY_CREDENTIAL_SHA256", :read_sha256}
  ]
  @suffixes_var "LETFLOW_PROVISIONER_ALLOWED_HOSTNAME_SUFFIXES"
  @days_var "LETFLOW_PROVISIONER_DEMO_LIFETIME_DAYS"
  @retention_var "LETFLOW_PROVISIONER_RETENTION_DAYS"
  @default_retention_days 30
  @demo_cap_var "LETFLOW_PROVISIONER_DEMO_CAP"
  @alarm_var "LETFLOW_PROVISIONER_DEMO_ALARM"
  @source_budget_var "LETFLOW_PROVISIONER_SOURCE_DAILY_BUDGET"
  @domain_budget_var "LETFLOW_PROVISIONER_EMAIL_DOMAIN_DAILY_BUDGET"
  @interval_var "LETFLOW_PROVISIONER_SWEEP_INTERVAL_MINUTES"
  @default_demo_cap 30
  @default_alarm_threshold 25
  @default_sweep_interval_minutes 60
  @url_var "LETFLOW_PUBLIC_BASE_URL"
  @aside_var "LETFLOW_RESTORE_ASIDE_KEEP_DAYS"
  @default_aside_keep_days 14
  @modules_var "LETFLOW_PROVISIONER_DEFAULT_MODULES"
  @via_process_var "LETFLOW_PROVISIONER_CREATE_VIA_PROCESS"
  @wait_var "LETFLOW_PROVISIONER_CREATE_WAIT_SECONDS"
  @default_wait_seconds 30
  @default_modules ["org", "locations", "catalog_items", "stock"]

  @type parsed :: %{
          auth: keyword(),
          provisioner: keyword(),
          public_base_url: String.t() | nil
        }

  @doc "Parses the provisioner variables of `env` (a map of name => value or nil)."
  @spec parse(map(), atom()) :: {:ok, parsed()} | {:error, String.t()}
  def parse(env, config_env) do
    with {:ok, auth} <- parse_hashes(env),
         {:ok, suffixes} <- parse_suffixes(env),
         {:ok, days} <- parse_days(env),
         {:ok, retention} <- parse_retention(env),
         {:ok, demo_cap} <- parse_int(env, @demo_cap_var, 0..100_000),
         {:ok, alarm} <- parse_int(env, @alarm_var, 0..100_000),
         {:ok, source_budget} <- parse_int(env, @source_budget_var, 0..100_000),
         {:ok, domain_budget} <- parse_int(env, @domain_budget_var, 0..100_000),
         {:ok, interval} <- parse_int(env, @interval_var, 1..10_080),
         {:ok, modules} <- parse_modules(env),
         {:ok, via_process} <- parse_via_process(env),
         {:ok, wait} <- parse_int(env, @wait_var, 0..55),
         {:ok, aside_days} <- parse_int(env, @aside_var, 1..3650),
         {:ok, url} <- parse_url(env, config_env) do
      provisioner =
        Enum.reject(
          [
            allowed_hostname_suffixes: suffixes,
            demo_lifetime_days: days,
            retention_days: retention,
            demo_cap: demo_cap,
            demo_alarm_threshold: alarm,
            source_daily_budget: source_budget,
            email_domain_daily_budget: domain_budget,
            sweep_interval_minutes: interval,
            default_modules: modules,
            create_via_process: via_process,
            create_wait_seconds: wait,
            restore_aside_keep_days: aside_days
          ],
          fn {_key, value} -> is_nil(value) end
        )

      {:ok, %{auth: auth, provisioner: provisioner, public_base_url: url}}
    end
  end

  @doc "True for exactly 64 lowercase hexadecimal characters."
  @spec valid_hash?(term()) :: boolean()
  def valid_hash?(value) when is_binary(value), do: Regex.match?(~r/\A[0-9a-f]{64}\z/, value)
  def valid_hash?(_other), do: false

  defp parse_hashes(env) do
    hashes =
      Enum.reduce_while(@hash_vars, {:ok, []}, fn {name, key}, {:ok, acc} ->
        case blank_to_nil(Map.get(env, name)) do
          nil ->
            {:cont, {:ok, acc}}

          value ->
            if valid_hash?(value),
              do: {:cont, {:ok, [{key, value} | acc]}},
              else: {:halt, {:error, name}}
        end
      end)

    with {:ok, auth} <- hashes do
      if Keyword.has_key?(auth, :write_sha256) and
           Keyword.get(auth, :write_sha256) == Keyword.get(auth, :read_sha256) do
        {:error, "LETFLOW_PROVISIONER_READONLY_CREDENTIAL_SHA256"}
      else
        {:ok, Enum.sort(auth)}
      end
    end
  end

  defp parse_suffixes(env) do
    case blank_to_nil(Map.get(env, @suffixes_var)) do
      nil ->
        {:ok, nil}

      text ->
        suffixes =
          text
          |> String.split(",", trim: true)
          |> Enum.map(&(&1 |> String.trim() |> String.downcase()))

        if suffixes != [] and Enum.all?(suffixes, &suffix?/1),
          do: {:ok, suffixes},
          else: {:error, @suffixes_var}
    end
  end

  @doc "Guarded runtime company-host suffixes shared by provisioning and login-directory mail; since T-2621 they grant no CORS allowance (the CORS decision is taken per host, see `Letflow.Plugs.Cors`)."
  @spec allowed_hostname_suffixes() :: [String.t()]
  def allowed_hostname_suffixes do
    config = Application.get_env(:letflow, Letflow.TenantProvisioner, [])
    value = if Keyword.keyword?(config), do: Keyword.get(config, :allowed_hostname_suffixes, [])
    if is_list(value) and Enum.all?(value, &suffix?/1), do: value, else: []
  end

  defp suffix?(value) when not is_binary(value), do: false

  defp suffix?(value),
    do:
      byte_size(value) <= 200 and
        Regex.match?(
          ~r/\A([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+\z/,
          value
        )

  defp parse_days(env) do
    case blank_to_nil(Map.get(env, @days_var)) do
      nil ->
        {:ok, nil}

      text ->
        case Integer.parse(text) do
          {n, ""} when n in 1..3650 -> {:ok, n}
          _other -> {:error, @days_var}
        end
    end
  end

  # 0..3650, unlike the demo lifetime (1..3650): 0 means "purge as soon as the tenant is deactivated".
  defp parse_retention(env) do
    case blank_to_nil(Map.get(env, @retention_var)) do
      nil ->
        {:ok, nil}

      text ->
        case Integer.parse(text) do
          {n, ""} when n in 0..3650 -> {:ok, n}
          _other -> {:error, @retention_var}
        end
    end
  end

  @doc "REQ-580: days a deactivated tenant's data is kept before purge (setting, default 30)."
  @spec retention_days() :: non_neg_integer()
  def retention_days do
    :letflow
    |> Application.get_env(Letflow.TenantProvisioner, [])
    |> Keyword.get(:retention_days, @default_retention_days)
  end

  defp parse_int(env, var, range) do
    case blank_to_nil(Map.get(env, var)) do
      nil ->
        {:ok, nil}

      text ->
        case Integer.parse(text) do
          {n, ""} -> if n in range, do: {:ok, n}, else: {:error, var}
          _other -> {:error, var}
        end
    end
  end

  @doc "T-3444: days an aside copy of a restored tenant is kept (default 14, the production value)."
  @spec restore_aside_keep_days() :: pos_integer()
  def restore_aside_keep_days,
    do: setting(:restore_aside_keep_days, @default_aside_keep_days)

  @doc "REQ-572 criterion 19: most demo tenants (lifecycle not `deleted`) before a create answers 409 (default 30)."
  @spec demo_cap() :: non_neg_integer()
  def demo_cap, do: setting(:demo_cap, @default_demo_cap)

  @doc "T-1621: most new demo tenants per request `source_key` in a rolling 24 h (0 = no limit, default)."
  @spec source_daily_budget() :: non_neg_integer()
  def source_daily_budget, do: setting(:source_daily_budget, 0)

  @doc "T-1621: most new demo tenants per owner e-mail domain in a rolling 24 h (0 = no limit, default)."
  @spec email_domain_daily_budget() :: non_neg_integer()
  def email_domain_daily_budget, do: setting(:email_domain_daily_budget, 0)

  @doc "REQ-572 criterion 19: demo count at which a create logs one warning (default 25)."
  @spec demo_alarm_threshold() :: non_neg_integer()
  def demo_alarm_threshold, do: setting(:demo_alarm_threshold, @default_alarm_threshold)

  @doc "REQ-572 criterion 19: minutes between scheduled sweeps (default 60)."
  @spec sweep_interval_minutes() :: pos_integer()
  def sweep_interval_minutes,
    do: setting(:sweep_interval_minutes, @default_sweep_interval_minutes)

  @doc "T-1580 / decision 0072 D8: module ids installed on create (default org, locations, catalog_items, stock)."
  @spec default_modules() :: [String.t()]
  def default_modules, do: setting(:default_modules, @default_modules)

  @doc """
  T-2728 (contract amendment, `docs/platform-register-tenant-v2.md` section 9.1): whether a create
  runs through the `platform.register_tenant` process. Default `false`: the old synchronous path.
  Switching it on outside QA is the owner's step, never a task's.
  """
  @spec create_via_process?() :: boolean()
  def create_via_process?, do: setting(:create_via_process, false) == true

  @doc "T-2728: seconds a process create holds the request before it answers 202 (0..55, default 30)."
  @spec create_wait_seconds() :: non_neg_integer()
  def create_wait_seconds, do: setting(:create_wait_seconds, @default_wait_seconds)

  defp parse_via_process(env) do
    case blank_to_nil(Map.get(env, @via_process_var)) do
      nil -> {:ok, nil}
      "true" -> {:ok, true}
      "false" -> {:ok, false}
      _other -> {:error, @via_process_var}
    end
  end

  # Format-checked ids only (INV-7); membership in the Catalog is checked at install time.
  defp parse_modules(env) do
    case blank_to_nil(Map.get(env, @modules_var)) do
      nil ->
        {:ok, nil}

      text ->
        ids =
          text |> String.split(",", trim: true) |> Enum.map(&String.trim/1) |> Enum.uniq()

        cond do
          ids == ["none"] -> {:ok, []}
          ids != [] and length(ids) <= 20 and Enum.all?(ids, &module_id?/1) -> {:ok, ids}
          true -> {:error, @modules_var}
        end
    end
  end

  defp module_id?(id), do: Regex.match?(~r/\A[a-z][a-z0-9_]{0,40}\z/, id)

  defp setting(key, default) do
    :letflow
    |> Application.get_env(Letflow.TenantProvisioner, [])
    |> Keyword.get(key, default)
  end

  defp parse_url(env, config_env) do
    case blank_to_nil(Map.get(env, @url_var)) do
      nil ->
        {:ok, nil}

      url ->
        case SmtpConfig.validate_base_url(url, config_env) do
          {:ok, trimmed} -> {:ok, trimmed}
          :error -> {:error, @url_var}
        end
    end
  end

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(_other), do: nil
end
