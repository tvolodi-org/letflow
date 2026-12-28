import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.

# REQ-190 (docs/migration/decisions/0016-secrets-storage-backend.md §B,
# lib/letflow/design/req190-secrets-core.md §2): the envelope-encryption
# master key for Letflow.Secrets. Read here (NOT nested inside the
# `if config_env() == :prod do` block below) because 0016 §B requires
# startup to fail in EVERY environment, including CI/test — this repo's
# test setup (config/test.exs / test/test_helper.exs) must inject a real
# (test-only) 64-hex-char value; this block must never be weakened to make
# tests pass.
#
# Validation, in order (0016 §B, exact):
#   1. absent (nil) -> raise
#   2. not exactly 64 lowercase-hex characters -> raise
#   3. Base.decode16(value, case: :lower) must yield exactly 32 bytes
#      (implied by check 2, asserted explicitly per "no speculation")
#   4. the decoded 32 bytes must not be all-zeros or all-0xFF (rejected by
#      literal byte comparison, not the hex string, so it cannot be
#      bypassed by re-encoding) -> raise
#
# No default value of any kind exists anywhere in this file, in
# .env.example, or in any other committed config — absence is always a
# boot-time failure, never a silent fallback.
secrets_master_key_hex = System.get_env("LETFLOW_SECRETS_MASTER_KEY")

secrets_master_key_hex ||
  raise """
  environment variable LETFLOW_SECRETS_MASTER_KEY is missing.
  Required in every environment (including test/CI) -- Letflow.Secrets
  (REQ-190) never falls back to a default master key.
  Generate one with: openssl rand -hex 32
  """

unless byte_size(secrets_master_key_hex) == 64 and
         String.match?(secrets_master_key_hex, ~r/^[0-9a-f]{64}$/) do
  raise """
  environment variable LETFLOW_SECRETS_MASTER_KEY is malformed: it must be
  exactly 64 lowercase hexadecimal characters (32 bytes, hex-encoded).
  Generate one with: openssl rand -hex 32
  """
end

secrets_master_key =
  case Base.decode16(secrets_master_key_hex, case: :lower) do
    {:ok, <<_::binary-size(32)>> = decoded} ->
      decoded

    _ ->
      raise """
      environment variable LETFLOW_SECRETS_MASTER_KEY did not decode to
      exactly 32 bytes despite passing the 64-hex-character format check.
      This should be unreachable -- treat it as a real defect, not a config
      typo, if it fires.
      """
  end

if secrets_master_key == <<0::256>> or secrets_master_key == :binary.copy(<<0xFF>>, 32) do
  raise """
  environment variable LETFLOW_SECRETS_MASTER_KEY is a trivially-guessable
  value (all-zeros or all-0xFF). This is exactly the hardcoded-key failure
  mode docs/migration/decisions/0016-secrets-storage-backend.md exists to
  close off -- generate a real random key with: openssl rand -hex 32
  """
end

config :letflow, :secrets_master_key, secrets_master_key

# REQ-435 (design lib/letflow/design/req434-email-first-login-directory.md §2.2,
# decisions 0042 and 0043 D-C): the keyed-HMAC pepper(s) for the platform
# tenant-login directory (Letflow.LoginDirectory). Same startup discipline as the
# master key above -- read ONCE here, required in every environment
# (config/test.exs injects test-only values), never defaulted. Four variables:
#   LETFLOW_LOGIN_DIRECTORY_PEPPER / _ID                  (required: current pair)
#   LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS / _PREVIOUS_ID (both or neither: rotation)
# An empty or all-whitespace value counts as unset (D19). No message below ever
# echoes a value (INV-4). generate a pepper with: openssl rand -hex 32
ld_get = fn name ->
  case System.get_env(name) do
    nil -> nil
    value -> if String.trim(value) == "", do: nil, else: value
  end
end

ld_pepper = fn name ->
  hex =
    ld_get.(name) ||
      raise """
      environment variable #{name} is missing.
      Required for the login directory (REQ-435); there is no default.
      Generate a pepper with: openssl rand -hex 32
      """

  unless String.match?(hex, ~r/\A[0-9a-f]{64}\z/) do
    raise """
    environment variable #{name} is malformed: it must be exactly 64 lowercase
    hexadecimal characters (32 bytes, hex-encoded).
    Generate a pepper with: openssl rand -hex 32
    """
  end

  pepper = Base.decode16!(hex, case: :lower)

  if pepper == <<0::256>> or pepper == :binary.copy(<<0xFF>>, 32) do
    raise """
    environment variable #{name} is a trivially-guessable value (all-zeros or
    all-0xFF). Generate a real random value with: openssl rand -hex 32
    """
  end

  if pepper == secrets_master_key do
    raise """
    environment variable #{name} must be a distinct secret: it equals
    LETFLOW_SECRETS_MASTER_KEY. Generate a separate value with: openssl rand -hex 32
    """
  end

  pepper
end

ld_id = fn name ->
  id =
    ld_get.(name) ||
      raise """
      environment variable #{name} is missing.
      Required for the login directory (REQ-435); there is no default.
      """

  unless String.match?(id, ~r/\A[a-z0-9_-]{1,32}\z/) do
    raise """
    environment variable #{name} is malformed: it must be 1 to 32 characters
    from [a-z0-9_-].
    """
  end

  id
end

ld_current = %{
  pepper: ld_pepper.("LETFLOW_LOGIN_DIRECTORY_PEPPER"),
  id: ld_id.("LETFLOW_LOGIN_DIRECTORY_PEPPER_ID")
}

ld_previous_set? = {
  ld_get.("LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS") != nil,
  ld_get.("LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS_ID") != nil
}

ld_previous =
  case ld_previous_set? do
    {false, false} ->
      nil

    {true, true} ->
      previous = %{
        pepper: ld_pepper.("LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS"),
        id: ld_id.("LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS_ID")
      }

      if previous.pepper == ld_current.pepper do
        raise """
        environment variable LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS must differ
        from LETFLOW_LOGIN_DIRECTORY_PEPPER.
        """
      end

      if previous.id == ld_current.id do
        raise """
        environment variable LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS_ID must differ
        from LETFLOW_LOGIN_DIRECTORY_PEPPER_ID (a key id must never be reused).
        """
      end

      previous

    _one_of_two ->
      raise """
      LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS and
      LETFLOW_LOGIN_DIRECTORY_PEPPER_PREVIOUS_ID must be set together or not at
      all (a rotation needs both the previous pepper and its id).
      """
  end

config :letflow, :login_directory_keys, current: ld_current, previous: ld_previous

# REQ-193: structured log level. Defaults to :info when LOG_LEVEL is absent in dev/prod,
# :debug in test (so capture_log([level: :debug]) can capture debug messages -- runtime.exs
# runs after all compile-time config and would otherwise override the default :debug level
# that ExUnit.CaptureLog relies on).
# Unrecognised values are fatal at startup (mirrors the LETFLOW_SECRETS_MASTER_KEY
# "boot-time failure via raise" pattern).
log_level_atom =
  case System.get_env("LOG_LEVEL", if(config_env() == :test, do: "debug", else: "info")) do
    "debug" ->
      :debug

    "info" ->
      :info

    "warn" ->
      :warning

    "warning" ->
      :warning

    "error" ->
      :error

    invalid ->
      raise "Invalid LOG_LEVEL=#{inspect(invalid)}. Must be one of: debug, info, warn, warning, error."
  end

config :logger, level: log_level_atom

# REQ-439 (REQ-CIP; design lib/letflow/design/req439-trusted-proxy-client-ip.md s4):
# trusted-proxy client-IP list and the login-discovery mount switch. Placed
# outside the prod-only block below (the :prod boot refusal needs config_env()
# and must fire before the prod-only DATABASE_URL raise) and evaluated in EVERY
# environment. Every message here is fixed text: no env value, header value or
# CIDR entry is ever echoed (INV-4). Logger is not guaranteed started while
# config evaluates (e.g. on a release), so warnings go to standard error.
trusted_proxies =
  case Letflow.Plugs.ClientIp.parse_cidrs(System.get_env("LETFLOW_TRUSTED_PROXIES") || "") do
    {:ok, cidrs} ->
      cidrs

    {:error, :invalid_cidr} ->
      raise "environment variable LETFLOW_TRUSTED_PROXIES contains an invalid CIDR entry. " <>
              "Expected a comma-separated list of IPv4/IPv6 addresses or CIDRs (for example a/N). " <>
              "The value is not echoed."
  end

login_discovery_enabled =
  case Letflow.Plugs.ClientIp.parse_enabled(
         System.get_env("LETFLOW_LOGIN_DISCOVERY_ENABLED"),
         config_env() != :prod
       ) do
    {:ok, enabled} ->
      enabled

    {:error, :invalid_boolean} ->
      raise "environment variable LETFLOW_LOGIN_DISCOVERY_ENABLED must be exactly true or false. " <>
              "The value is not echoed."
  end

case Letflow.Plugs.ClientIp.boot_check(config_env(), login_discovery_enabled, trusted_proxies) do
  {:error, :prod_requires_trusted_proxies} ->
    raise "LETFLOW_LOGIN_DISCOVERY_ENABLED is true but LETFLOW_TRUSTED_PROXIES is empty or " <>
            "unset: refusing to boot. Without a trusted proxy list the per-IP rate-limit key " <>
            "is the proxy hop shared by every visitor. Set LETFLOW_TRUSTED_PROXIES to the " <>
            "reverse proxy's CIDR(s), or set LETFLOW_LOGIN_DISCOVERY_ENABLED=false."

  :warn_zero_prefix ->
    IO.puts(
      :stderr,
      "[warning] LETFLOW_TRUSTED_PROXIES contains a /0 CIDR: every peer of that address " <>
        "family is trusted, so X-Real-IP is spoofable. Review the list."
    )

  :warn ->
    IO.puts(
      :stderr,
      "[warning] LETFLOW_LOGIN_DISCOVERY_ENABLED is true with LETFLOW_TRUSTED_PROXIES empty: " <>
        "per-IP rate limiting keys on the proxy hop (single shared bucket). Not allowed in prod."
    )

  :ok ->
    :ok
end

# REQ-772 (decision 0080 Q3): upgrade on deploy. Default off; exactly true or false.
module_upgrade_on_boot =
  case Letflow.Plugs.ClientIp.parse_enabled(
         System.get_env("LETFLOW_MODULE_UPGRADE_ON_BOOT"),
         false
       ) do
    {:ok, enabled} ->
      enabled

    {:error, :invalid_boolean} ->
      raise "environment variable LETFLOW_MODULE_UPGRADE_ON_BOOT must be exactly true or false. " <>
              "The value is not echoed."
  end

config :letflow, :module_upgrade_on_boot, module_upgrade_on_boot

# T-2739: seed the shipped platform definitions at boot. Default OFF (production); QA and runner
# hosts set LETFLOW_SEED_PLATFORM_DEFINITIONS=true. Exactly the string "true" turns it on.
config :letflow,
       :seed_platform_definitions_on_boot,
       System.get_env("LETFLOW_SEED_PLATFORM_DEFINITIONS") == "true"

# T-3302: WHICH document the platform seed writes. Default OFF: the seed writes v3 of
# platform.register_tenant (the document of the platform before T-3302), the menu carries no entry of the
# process and the process has no start form. ON: the seed writes v5 (the start form, the menu entry of
# the process and the descriptions) and switches it on. Exactly the string "true" turns it on; the switch-on is the owner's word.
config :letflow,
       :seed_register_tenant_v4,
       System.get_env("LETFLOW_SEED_REGISTER_TENANT_V4") == "true"

# T-2703: the platform step runner (pilot gap G1). Default off; exactly the string "true" turns it on.
config :letflow,
       :start_platform_step_runner,
       Letflow.Supervisor.Pollers.parse_platform_step_runner(
         System.get_env("LETFLOW_START_PLATFORM_STEP_RUNNER")
       )

# T-1641: release of the QA-only demo module (0.1.0, 0.2.0 or 0.3.0). No effect unless the build included the
# module (LETFLOW_INCLUDE_RUNTIME_DEMO). Recreate the container after changing it.
config :letflow,
       :runtime_demo_release,
       Letflow.Modules.RuntimeDemo.parse_release(System.get_env("LETFLOW_RUNTIME_DEMO_RELEASE"))

# REQ-773 (decision 0080 Q5): record-count cap of the one-transaction data-step apply. Default 1000.
config :letflow,
       :module_upgrade_one_tx_max_records,
       Letflow.ModuleUpgrade.Settings.parse_one_tx_max_records(
         System.get_env("LETFLOW_MODULE_UPGRADE_ONE_TX_MAX_RECORDS")
       )

# RU-S6: the fleet driver halts a rollout after this many consecutive failed tenants. Default 3.
config :letflow,
       :module_rollout_halt_after,
       Letflow.ModuleUpgrade.Settings.parse_rollout_halt_after(
         System.get_env("LETFLOW_MODULE_ROLLOUT_HALT_AFTER")
       )

config :letflow, Letflow.Plugs.ClientIp, trusted_proxies: trusted_proxies

# GH T-1558: failed-credential limit per address and minute (Letflow.Plugs.AuthAttemptLimit).
# Unset keeps the defaults; the production value is the process owner's. Never echoed.
case Letflow.Plugs.AuthAttemptLimit.parse_failures_per_min(
       System.get_env("LETFLOW_AUTH_FAILURES_PER_MIN")
     ) do
  :unset ->
    :ok

  {:ok, per_min} ->
    config :letflow, Letflow.Plugs.AuthAttemptLimit,
      failure_capacity: per_min,
      failure_refill_per_sec: per_min / 60

  {:error, :invalid} ->
    raise "environment variable LETFLOW_AUTH_FAILURES_PER_MIN must be a positive integer. " <>
            "The value is not echoed."
end

config :letflow, Letflow.Routers.LoginDiscovery, enabled: login_discovery_enabled

# T-1579 (TA-SL2a, decision 0084): the public tenant sign-up, part 1. OFF unless
# LETFLOW_SIGNUP_ENABLED is exactly "true" (any other non-empty value raises; unset/empty is false).
# The other variables are starting values, not rules (the owner sets real ones with the captcha /
# terms / mail-sender decisions). Every message is fixed text: no value is echoed (INV-4).
signup_bool = fn name ->
  case System.get_env(name) do
    value when value in [nil, "", "false"] ->
      false

    "true" ->
      true

    _other ->
      raise "environment variable #{name} must be exactly true or false. The value is not echoed."
  end
end

signup_int = fn name, default ->
  case System.get_env(name) do
    value when value in [nil, ""] ->
      default

    value ->
      case Integer.parse(value) do
        {int, ""} when int > 0 ->
          int

        _other ->
          raise "environment variable #{name} must be a positive integer. The value is not echoed."
      end
  end
end

# T-1620 (TA-SL3): a comma list of lower-case DNS names (empty/unset = the default). Entries that are not
# DNS names raise without echoing the value (INV-4).
signup_domains = fn name, default ->
  case System.get_env(name) do
    value when value in [nil, ""] ->
      default

    value ->
      entries = value |> String.split(",") |> Enum.map(&String.trim/1) |> Enum.reject(&(&1 == ""))

      if entries != [] and
           Enum.all?(
             entries,
             &Regex.match?(
               ~r/^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/,
               &1
             )
           ) do
        entries
      else
        raise "environment variable #{name} must be a comma list of lower-case DNS names. The value is not echoed."
      end
  end
end

# The captcha hook has no vendor yet (owner question Q3): only unset or "off" is accepted.
case System.get_env("LETFLOW_SIGNUP_CAPTCHA") do
  value when value in [nil, "", "off"] ->
    :ok

  _other ->
    raise "environment variable LETFLOW_SIGNUP_CAPTCHA accepts only off: no captcha vendor is implemented. The value is not echoed."
end

signup_enabled = signup_bool.("LETFLOW_SIGNUP_ENABLED")
# Origin of the link in the verification mail (a different link from the login-discovery mail).
signup_base_url = System.get_env("LETFLOW_SIGNUP_BASE_URL")

if signup_enabled and config_env() not in [:dev, :test] do
  if Letflow.Plugs.ClientIp.boot_check(config_env(), true, trusted_proxies) ==
       {:error, :prod_requires_trusted_proxies} do
    raise "LETFLOW_SIGNUP_ENABLED is true but LETFLOW_TRUSTED_PROXIES is empty or unset: " <>
            "refusing to boot (the per-IP sign-up cap would key on the proxy hop)."
  end

  if not is_binary(signup_base_url) or not String.starts_with?(signup_base_url, "https://") do
    raise "LETFLOW_SIGNUP_ENABLED is true but LETFLOW_SIGNUP_BASE_URL is not an https:// URL: " <>
            "refusing to boot."
  end
end

# T-1593 (decision 0085): the realm step. URL + token + hostname domain are all-or-nothing; the URL must be
# http:// on a loopback / private address (INV-9). The token is checked for presence only and is NOT put
# in the application config (INV-4): the client reads it from the environment at call time.
signup_prov_url = System.get_env("LETFLOW_SIGNUP_PROVISIONER_URL")
signup_prov_token = System.get_env("LETFLOW_SIGNUP_PROVISIONER_TOKEN")
signup_hostname_domain = System.get_env("LETFLOW_SIGNUP_HOSTNAME_DOMAIN")
signup_set? = fn v -> v not in [nil, ""] end

if Enum.any?([signup_prov_url, signup_prov_token, signup_hostname_domain], signup_set?) do
  if not Enum.all?([signup_prov_url, signup_prov_token, signup_hostname_domain], signup_set?) do
    raise "LETFLOW_SIGNUP_PROVISIONER_URL, LETFLOW_SIGNUP_PROVISIONER_TOKEN and " <>
            "LETFLOW_SIGNUP_HOSTNAME_DOMAIN must be set together. The values are not echoed."
  end

  if not Letflow.Signup.RealmProvisioner.valid_base_url?(signup_prov_url) do
    raise "environment variable LETFLOW_SIGNUP_PROVISIONER_URL must be http://<loopback or private IP, " <>
            "or localhost>:<port> with no credentials or path. The value is not echoed."
  end

  if not Regex.match?(~r/^[a-z0-9]([a-z0-9.-]{0,251}[a-z0-9])?$/, signup_hostname_domain) do
    raise "environment variable LETFLOW_SIGNUP_HOSTNAME_DOMAIN must be a lower-case DNS domain. " <>
            "The value is not echoed."
  end

  # T-2781: valid on their own. The pilot wiring (platform.register_tenant creates the tenant's realm)
  # sets these three with public sign-up OFF; the sign-up routes keep their own flag.
end

config :letflow, Letflow.Signup,
  enabled: signup_enabled,
  base_url: signup_base_url,
  provisioner_url: if(signup_set?.(signup_prov_url), do: signup_prov_url),
  hostname_domain: if(signup_set?.(signup_hostname_domain), do: signup_hostname_domain),
  pending_cap: signup_int.("LETFLOW_SIGNUP_PENDING_CAP", 50),
  ip_hourly_cap: signup_int.("LETFLOW_SIGNUP_IP_HOURLY_CAP", 5),
  resend_interval_seconds: signup_int.("LETFLOW_SIGNUP_RESEND_INTERVAL_SECONDS", 60),
  token_ttl_hours: signup_int.("LETFLOW_SIGNUP_TOKEN_TTL_HOURS", 24),
  abandon_days: signup_int.("LETFLOW_SIGNUP_ABANDON_DAYS", 7),
  domain_hourly_cap: signup_int.("LETFLOW_SIGNUP_DOMAIN_HOURLY_CAP", 20),
  domain_cap_exempt:
    signup_domains.(
      "LETFLOW_SIGNUP_DOMAIN_CAP_EXEMPT",
      ~w(gmail.com mail.ru yandex.ru outlook.com icloud.com bk.ru inbox.ru list.ru yahoo.com)
    ),
  disposable_domains: signup_domains.("LETFLOW_SIGNUP_DISPOSABLE_DOMAINS", []),
  allow_domains: signup_domains.("LETFLOW_SIGNUP_ALLOW_DOMAINS", []),
  captcha_adapter: nil

# T-1730 (REQ-807, decision 0072 section 8b): sign-in creation for created users. OFF by default.
# Exactly "true" enables; unset or empty is off; every other non-empty value, "false" included,
# stops boot WITHOUT echoing it. URL and token must be set together and only with the flag.
users_enabled =
  case System.get_env("LETFLOW_REALM_USERS_ENABLED") do
    nil ->
      false

    "" ->
      false

    "true" ->
      true

    _other ->
      raise "environment variable LETFLOW_REALM_USERS_ENABLED must be \"true\" or unset. The value is not echoed."
  end

users_url = System.get_env("LETFLOW_REALM_USERS_PROVISIONER_URL")
users_token = System.get_env("LETFLOW_REALM_USERS_PROVISIONER_TOKEN")
users_set? = fn v -> v not in [nil, ""] end

if users_enabled or users_set?.(users_url) or users_set?.(users_token) do
  if not (users_enabled and users_set?.(users_url) and users_set?.(users_token)) do
    raise "LETFLOW_REALM_USERS_ENABLED, LETFLOW_REALM_USERS_PROVISIONER_URL and " <>
            "LETFLOW_REALM_USERS_PROVISIONER_TOKEN must be set together. The values are not echoed."
  end

  if not Letflow.Signup.RealmProvisioner.valid_base_url?(users_url) do
    raise "environment variable LETFLOW_REALM_USERS_PROVISIONER_URL must be http://<loopback or private IP, " <>
            "or localhost>:<port> with no path. The value is not echoed."
  end
end

config :letflow, Letflow.Signup.RealmUsers,
  enabled: users_enabled,
  provisioner_url: if(users_set?.(users_url), do: users_url)

# REQ-437 (design req434 s7, D21/D22): OPTIONAL LETFLOW_LOGIN_DISCOVERY_MODE. Unset,
# empty or all-whitespace writes nothing, so the config/config.exs default
# (:redirect_single) stands in every environment; a set value must be exactly
# uniform_plus_email or redirect_single, anything else stops boot WITHOUT echoing it.
# Parsed by the single parser Letflow.LoginDirectory.parse_deployment_mode/1. The key is
# Letflow.LoginDiscovery, never Letflow.Routers.LoginDiscovery (that env stays
# exactly [enabled: boolean], asserted by REQ-439's runtime-config test).
case Letflow.LoginDirectory.parse_deployment_mode(System.get_env("LETFLOW_LOGIN_DISCOVERY_MODE")) do
  {:ok, nil} ->
    :ok

  {:ok, login_discovery_mode} ->
    config :letflow, Letflow.LoginDiscovery, mode: login_discovery_mode

  {:error, :invalid_mode} ->
    raise "environment variable LETFLOW_LOGIN_DISCOVERY_MODE must be unset/blank or exactly " <>
            "uniform_plus_email or redirect_single. The value is not echoed."
end

# ISS-1030 (design iss1030-onboarding-administrator.md s4.4; decision 0048): OPTIONAL
# LETFLOW_OIDC_ADMIN_BIND_UNVERIFIED_REALMS, a comma-separated list of realm names whose
# e-mail claim may bind a pending administrator grant WITHOUT `email_verified=true`.
# Unset or empty means none (the default, OFF). It is the ONLY source of the setting: no
# database column, API, tenant setting or claim can set it. A name outside the realm
# alphabet stops boot WITHOUT echoing it (INV-4). Read at boot; restart to change.
admin_bind_unverified_realms =
  "LETFLOW_OIDC_ADMIN_BIND_UNVERIFIED_REALMS"
  |> System.get_env()
  |> Kernel.||("")
  |> String.split(",", trim: true)
  |> Enum.map(&String.trim/1)
  |> Enum.reject(&(&1 == ""))

if not Enum.all?(admin_bind_unverified_realms, &Letflow.Identity.Tenant.realm_id_format?/1) or
     Enum.any?(admin_bind_unverified_realms, &Letflow.Identity.Tenant.reserved_realm_id?/1) do
  raise "environment variable LETFLOW_OIDC_ADMIN_BIND_UNVERIFIED_REALMS must be a comma-separated " <>
          "list of realm names (letters, digits, _ and -, at most 64 characters, not master). " <>
          "The value is not echoed."
end

config :letflow, :oidc_admin_bind_unverified_realms, admin_bind_unverified_realms

# REQ-441 (design lib/letflow/design/req441-mail-notifier-adapter.md s3; decision 0045):
# the notifier mail adapter. ALL variables are OPTIONAL: LETFLOW_MAIL_ADAPTER unset or
# blank writes nothing (the config/config.exs Noop default, or the config/test.exs double,
# stands); `noop` keeps Noop; `smtp` selects Letflow.LoginDiscovery.Notifier.Smtp and then
# requires LETFLOW_SMTP_HOST/PORT/USERNAME/PASSWORD, LETFLOW_MAIL_FROM and
# LETFLOW_PUBLIC_BASE_URL (optional: LETFLOW_SMTP_TLS, LETFLOW_MAIL_TIMEOUT_MS). INV-4: the
# username and password are passed to the parser ONLY as presence markers and are never
# written to app env (the adapter reads them from the OS env at call time); every raise
# names the variable, never a value. The adapter key written is the one REQ-444 reads.
mail_secret_present? = fn name ->
  case System.get_env(name) do
    value when is_binary(value) ->
      String.trim(value) != "" and not String.contains?(value, [<<0>>, "\r", "\n"])

    _unset ->
      false
  end
end

# REQ-740 (assets D2b): voice service settings. ALL nine variables are OPTIONAL and unset by
# default; an unset value turns that step off (Letflow.Voice.Settings answers :off), so typed
# and scanned entry work with no provider. Blank is treated as unset. The API keys are platform
# env settings like LETFLOW_SMTP_PASSWORD (INV-4: never logged, answered or inspected; the
# settings structs hide them). :timeout_ms is app env, not an env var, so a test can lower it.
voice_get = fn name ->
  case System.get_env(name) do
    value when is_binary(value) ->
      case String.trim(value) do
        "" -> nil
        trimmed -> trimmed
      end

    _unset ->
      nil
  end
end

config :letflow, :voice,
  stt_provider: voice_get.("LETFLOW_VOICE_STT_PROVIDER"),
  stt_model: voice_get.("LETFLOW_VOICE_STT_MODEL"),
  stt_base_url: voice_get.("LETFLOW_VOICE_STT_BASE_URL"),
  stt_api_key: voice_get.("LETFLOW_VOICE_STT_API_KEY"),
  llm_provider: voice_get.("LETFLOW_VOICE_LLM_PROVIDER"),
  llm_model: voice_get.("LETFLOW_VOICE_LLM_MODEL"),
  llm_base_url: voice_get.("LETFLOW_VOICE_LLM_BASE_URL"),
  llm_api_key: voice_get.("LETFLOW_VOICE_LLM_API_KEY"),
  llm_json_mode: voice_get.("LETFLOW_VOICE_LLM_JSON_MODE"),
  timeout_ms: 60_000

mail_env =
  ~w(LETFLOW_MAIL_ADAPTER LETFLOW_SMTP_HOST LETFLOW_SMTP_PORT LETFLOW_SMTP_TLS
     LETFLOW_MAIL_FROM LETFLOW_PUBLIC_BASE_URL LETFLOW_MAIL_TIMEOUT_MS)
  |> Map.new(fn name -> {name, System.get_env(name)} end)
  |> Map.put("LETFLOW_SMTP_USERNAME", mail_secret_present?.("LETFLOW_SMTP_USERNAME"))
  |> Map.put("LETFLOW_SMTP_PASSWORD", mail_secret_present?.("LETFLOW_SMTP_PASSWORD"))

# `mail_adapter` is the adapter module THIS block wrote into config (nil when
# LETFLOW_MAIL_ADAPTER was unset/blank and nothing was written, in which case the
# config/config.exs default stands). Code placed after this block (REQ-444's boot gate)
# reads this variable so it sees exactly the value the block resolved.
mail_adapter =
  case Letflow.LoginDiscovery.Notifier.Smtp.Config.parse(mail_env, config_env()) do
    {:ok, :unset} ->
      nil

    {:ok, {:noop, mail_parsed}} ->
      config :letflow, Letflow.LoginDiscovery.Notifier, mail_parsed.notifier
      Keyword.fetch!(mail_parsed.notifier, :adapter)

    {:ok, {:smtp, mail_parsed}} ->
      config :letflow, Letflow.LoginDiscovery.Notifier, mail_parsed.notifier
      config :letflow, Letflow.LoginDiscovery.Notifier.Smtp, mail_parsed.smtp
      Keyword.fetch!(mail_parsed.notifier, :adapter)

    {:error, {_kind, mail_var}} ->
      raise "environment variable #{mail_var} is missing or invalid for the selected mail " <>
              "adapter; the value is not echoed. LETFLOW_MAIL_ADAPTER accepts unset/blank, " <>
              "noop or smtp; LETFLOW_SMTP_TLS accepts unset/blank, starttls, tls or none " <>
              "(none only for a loopback host and never in :prod)."
  end

# T-5384 (decision 0096): the OPTIONAL Word-to-PDF converter client. Every variable unset writes
# nothing, so the converter stays OFF. QA proof only; not set in production.
pdf_converter_env =
  ~w(LETFLOW_PDF_CONVERTER_ENABLED LETFLOW_PDF_CONVERTER_URL LETFLOW_PDF_CONVERTER_TIMEOUT_MS
     LETFLOW_PDF_CONVERTER_MAX_INPUT_BYTES LETFLOW_PDF_CONVERTER_MAX_OUTPUT_BYTES)
  |> Map.new(fn name -> {name, System.get_env(name)} end)

case Letflow.Documents.PdfConverter.Config.parse(pdf_converter_env) do
  {:ok, []} ->
    :ok

  {:ok, pdf_converter} ->
    config :letflow, Letflow.Documents.PdfConverter, pdf_converter

  {:error, pdf_converter_var} ->
    raise "environment variable #{pdf_converter_var} is invalid; the value is not echoed."
end

# REQ-572 / GH 3252 (decision 0072 D6): the tenant provisioner credential, QA only. ALL variables are
# OPTIONAL and unset writes nothing (`/admin/v1` then answers 404). Only SHA-256 hashes are configured,
# never the credential. Every raise names the variable, never a value (INV-4). Parsed by the single
# parser Letflow.TenantProvisioner.Config.
provisioner_env =
  ~w(LETFLOW_PROVISIONER_CREDENTIAL_SHA256 LETFLOW_PROVISIONER_READONLY_CREDENTIAL_SHA256
     LETFLOW_PROVISIONER_ALLOWED_HOSTNAME_SUFFIXES LETFLOW_PROVISIONER_DEMO_LIFETIME_DAYS
     LETFLOW_PROVISIONER_RETENTION_DAYS LETFLOW_PROVISIONER_DEMO_CAP
     LETFLOW_PROVISIONER_DEMO_ALARM LETFLOW_PROVISIONER_SWEEP_INTERVAL_MINUTES
     LETFLOW_PROVISIONER_DEFAULT_MODULES LETFLOW_PROVISIONER_CREATE_VIA_PROCESS
     LETFLOW_PROVISIONER_CREATE_WAIT_SECONDS LETFLOW_PUBLIC_BASE_URL LETFLOW_RESTORE_ASIDE_KEEP_DAYS)
  |> Map.new(fn name -> {name, System.get_env(name)} end)

case Letflow.TenantProvisioner.Config.parse(provisioner_env, config_env()) do
  {:ok, provisioner_parsed} ->
    if provisioner_parsed.auth != [] do
      config :letflow, Letflow.Plugs.ProvisionerAuth, provisioner_parsed.auth
    end

    if provisioner_parsed.provisioner != [] do
      config :letflow, Letflow.TenantProvisioner, provisioner_parsed.provisioner
    end

    if provisioner_parsed.public_base_url do
      config :letflow, :provisioner_public_base_url, provisioner_parsed.public_base_url
    end

  {:error, provisioner_var} ->
    raise "environment variable #{provisioner_var} is invalid; the value is not echoed. The " <>
            "credential variables take 64 lowercase hex characters (a SHA-256), and the write " <>
            "and read hashes must differ."
end

# T-1948 (maintenance slice 1): OPTIONAL LETFLOW_PROBLEM_REPORT_EXPORT_SHA256, the SHA-256 of the read-only
# token of the problem-report export (`/maintenance/v1`, the PM handoff). Unset or blank writes nothing and
# the mount answers 404. Invalid stops boot WITHOUT echoing the value (INV-4).
case Letflow.ProblemReports.ExportConfig.parse_hash(
       System.get_env("LETFLOW_PROBLEM_REPORT_EXPORT_SHA256")
     ) do
  {:ok, nil} ->
    :ok

  {:ok, report_export_hash} ->
    config :letflow, Letflow.Plugs.ReportExportAuth, sha256: report_export_hash

  {:error, message} ->
    raise message
end

# REQ-858 (decision 0091 section 3): OPTIONAL LETFLOW_SHARED_STOCK_ACCESS_TENANTS, a comma-separated list
# of tenant slugs that may hold a shared stock access (the old Qoimeks token). Unset or empty: no tenant.
# QA only until the owner decides otherwise; read at every call, so removing a slug acts at once.
config :letflow,
       :shared_stock_access_tenants,
       Letflow.SharedStockAccess.parse_tenants(
         System.get_env("LETFLOW_SHARED_STOCK_ACCESS_TENANTS")
       )

# T-3259: the PLATFORM value of the outbound send caps per channel (T-2592). OPTIONAL
# LETFLOW_OUTBOUND_CAP_PER_HOUR / LETFLOW_OUTBOUND_CAP_PER_DAY: positive integers; unset = the
# defaults 60 per hour and 500 per day. A tenant may only lower its own cap below this value.
# An invalid, zero or negative value stops the boot, naming the variable and not the value.
outbound_cap_env = fn name ->
  case Letflow.Identity.Tenant.parse_outbound_cap_env(name, System.get_env(name)) do
    {:ok, value} -> value
    {:error, message} -> raise message
  end
end

config :letflow, :outbound_caps,
  per_hour: outbound_cap_env.("LETFLOW_OUTBOUND_CAP_PER_HOUR"),
  per_day: outbound_cap_env.("LETFLOW_OUTBOUND_CAP_PER_DAY")

# T-1951 (maintenance slice 3): server error capture. OFF unless LETFLOW_ERROR_CAPTURE_ENABLED is "true".
# OPTIONAL LETFLOW_ERROR_GROWTH_ALERT_PER_HOUR: a positive integer; anything else keeps the default (20).
error_capture_cfg = Application.get_env(:letflow, :error_capture, [])

error_capture_cfg =
  if System.get_env("LETFLOW_ERROR_CAPTURE_ENABLED") == "true",
    do: Keyword.put(error_capture_cfg, :enabled, true),
    else: error_capture_cfg

error_capture_cfg =
  case Integer.parse(System.get_env("LETFLOW_ERROR_GROWTH_ALERT_PER_HOUR") || "") do
    {n, ""} when n > 0 -> Keyword.put(error_capture_cfg, :growth_alert_per_hour, n)
    _ -> error_capture_cfg
  end

config :letflow, :error_capture, error_capture_cfg

# T-1963: OPTIONAL LETFLOW_OWNER_LIST_SHA256, the SHA-256 of the WRITE token of the owner list
# (`/maintenance/v1/owner-list`: the import now, the team writes of part B). Unset or blank: that mount
# answers 404. Invalid, or equal to the export hash: boot stops WITHOUT echoing a value (INV-4).
with {:ok, owner_list_hash} <-
       Letflow.ProblemReports.ExportConfig.parse_hash(
         System.get_env("LETFLOW_OWNER_LIST_SHA256"),
         Letflow.ProblemReports.ExportConfig.owner_list_var()
       ),
     {:ok, export_hash} <-
       Letflow.ProblemReports.ExportConfig.parse_hash(
         System.get_env("LETFLOW_PROBLEM_REPORT_EXPORT_SHA256")
       ),
     :ok <- Letflow.ProblemReports.ExportConfig.distinct(export_hash, owner_list_hash) do
  if owner_list_hash do
    config :letflow, Letflow.Plugs.ReportExportAuth, owner_list_sha256: owner_list_hash
  end
else
  {:error, message} -> raise message
end

# ISS-0993 / ISS-0994 (design iss0993-platform-scope-separation.md section 3): OPTIONAL
# LETFLOW_PLATFORM_TENANT_ID, the tenants.id UUID of the platform tenant (not a secret,
# never echoed). Unset, empty or whitespace writes nothing (config/config.exs default
# nil: nobody has platform scope) and boot continues. Malformed stops boot WITHOUT
# echoing the value. Parsed by the single parser Letflow.PlatformTenant.parse_env/1.
case Letflow.PlatformTenant.parse_env(System.get_env("LETFLOW_PLATFORM_TENANT_ID")) do
  {:ok, nil} ->
    # A2 text (design section 3). Silent under :test, where the pin is always unset.
    if config_env() != :test do
      IO.puts(
        :stderr,
        "[warning] LETFLOW_PLATFORM_TENANT_ID is unset: platform-scope operations are denied for every caller."
      )
    end

  {:ok, platform_tenant_id} ->
    config :letflow, Letflow.PlatformTenant, tenant_id: platform_tenant_id

  {:error, :invalid_uuid} ->
    raise "environment variable LETFLOW_PLATFORM_TENANT_ID must be unset/blank or a UUID. " <>
            "The value is not echoed."
end

# REQ-444 (decision 0043 D-D, 0042 OQ-3): the email-first ENABLEMENT GATE. Placed after
# REQ-439's trusted-proxy check and REQ-441's mail block so it sees the resolved
# `login_discovery_enabled` and `mail_adapter` (nil when LETFLOW_MAIL_ADAPTER is unset).
# Outside :dev/:test, an enabled mount refuses to boot without a legal-confirmation marker
# and a delivering adapter. The marker is ADVISORY: it cannot prove a confirmation
# happened, it only makes enabling without one a deliberate, auditable act. The raised
# text is fixed and never contains the marker or adapter value (INV-4).
login_directory_legal_marker = ld_get.("LETFLOW_LOGIN_DIRECTORY_LEGAL_CONFIRMATION")

case Letflow.LoginDiscovery.BootCheck.check(
       config_env(),
       login_discovery_enabled,
       login_directory_legal_marker,
       mail_adapter
     ) do
  :ok -> :ok
  {:error, reason} -> raise Letflow.LoginDiscovery.BootCheck.message(reason)
end

# ISS-1043 (GH #2384): the git commit SHA the release was built from, reported by the
# public GET /health as `sha`. deploy/Dockerfile's runtime stage sets LETFLOW_BUILD_SHA
# from the GIT_SHA build arg that deploy/redeploy-*.sh pass. Only 7..40 lowercase hex
# characters are kept (Letflow.BuildInfo.normalize_sha/1); unset, empty or junk -> nil,
# which /health reports as null. Not fatal when absent: a local or test build has no SHA.
config :letflow, :build_sha, Letflow.BuildInfo.normalize_sha(System.get_env("LETFLOW_BUILD_SHA"))

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://letflow:PASSWORD@db/letflow_prod
      """

  # ISS-0908 (GH-2032): prior default (10) drove Letflow.Admission's derived
  # global_cap (pool_size - reserved_headroom) down to 8 on QA, rejecting
  # ordinary SPA page loads (3-5 parallel requests) with 503 "tenant at
  # capacity". Raised to 30 -- the SAME value config/dev.exs already settled
  # on for ISS-0786's identical root-cause class -- mirroring that fix, not
  # re-deriving it. POOL_SIZE remains fully operator-overridable via env var;
  # only the fallback used when it's absent changes.
  config :letflow, Letflow.Repo,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "30")

  # ISS-0908 (GH-2032): wires Letflow.Admission's reserved_headroom to a real
  # env var in prod/QA -- previously no config file ever set
  # :letflow, :admission, :reserved_headroom, so the module's own
  # @default_reserved_headroom (2) always applied with no way for an operator
  # to tune it without a redeploy. Default kept at 2, matching
  # @default_reserved_headroom exactly -- this fix targets the pool_size side
  # of the cap, not the headroom side.
  config :letflow, :admission,
    reserved_headroom: String.to_integer(System.get_env("RESERVED_HEADROOM") || "2"),
    # T-3034: the age bound of an in-flight admission. An admission held longer
    # than this is LOGGED ONCE with its route class and its age -- it is never
    # released: Letflow.Admission's own contract forbids revoking a held
    # admission, and a forced release would hand the unit to a request that is
    # still running. The bound exists so an operator learns WHICH request class
    # holds the budget instead of guessing. MAX_INFLIGHT_AGE_MS=0 switches the
    # sweep off entirely. The sweep period (how often the node looks for an
    # over-age admission) is a second value, STALE_SWEEP_INTERVAL_MS, default
    # one second.
    max_in_flight_age_ms: String.to_integer(System.get_env("MAX_INFLIGHT_AGE_MS") || "120000"),
    stale_sweep_interval_ms:
      String.to_integer(System.get_env("STALE_SWEEP_INTERVAL_MS") || "1000")

  # ISS-0015 (GH#71): the port was previously hardcoded in
  # lib/letflow/application.ex, despite config/prod.exs's own comment
  # already stating runtime-dependent values (DB connection, port) belong
  # here. Fixed alongside the port-collision fix for config/test.exs.
  config :letflow, http_port: String.to_integer(System.get_env("PORT") || "4000")

  # REQ-118: allowed CORS origins for the browser-origin SPA. Fail-closed —
  # an unset or empty CORS_ALLOWED_ORIGINS yields [] (no exact origin
  # trusted), never a silent fallback to Letflow.Plugs.Cors's dev/test
  # default (`localhost:5173`/`127.0.0.1:4173`), which would be a security
  # hole in a real deployment. Comma-separated exact origins, e.g.
  # "https://app.example.com,https://staging.example.com".
  #
  # T-2621: these are the APP's own origins (the platform host, the PWA host the
  # SPA is served from); a listed origin is allowed on every host. A company's own
  # host needs no entry here: Letflow.Plugs.Cors takes the allow decision PER
  # HOST, so a company origin is allowed on its own host and on no other one. The
  # guarded provisioner suffix list grants no CORS allowance at all (it is a
  # provisioning policy: which hostname a company may be given).
  config :letflow,
         :cors_allowed_origins,
         (System.get_env("CORS_ALLOWED_ORIGINS") || "") |> String.split(",", trim: true)

  # :oidc keycloak_base_url/client_id: runtime-configurable (not baked into
  # the release image at compile time) so each deployed environment can
  # point at its own Keycloak host without a rebuild —
  # signing_algs/token_verifier stay in config/prod.exs since those don't
  # vary per environment. `Config` merges keys within :oidc across files
  # (config/prod.exs then this file), so this only adds/overrides
  # :keycloak_base_url and :client_id, it doesn't replace the whole keyword
  # list.
  #
  # REQ-370 (design req370-multi-issuer-oidc-verification.md §6):
  # :oidc, :issuer is retired as the trust source -- the tenants table is
  # now the sole source of issuer trust (Letflow.Oidc.ProviderRegistry
  # resolves each realm's own issuer as "#{keycloak_base_url}/realms/#{realm}").
  # OIDC_ISSUER is kept ONLY as a one-deprecation-cycle legacy-derivation
  # fallback for keycloak_base_url, so an already-deployed environment that
  # has only ever set OIDC_ISSUER continues to resolve its bpm-default realm
  # correctly without an immediate operator action. It is never consulted to
  # decide whether a non-default realm is trusted.
  #
  # derive_base_url_from_legacy_issuer/1 below is a small pure helper (a
  # local anonymous function, not a module function -- this file is a plain
  # script, not a module) that strips a trailing "/realms/<anything>" suffix
  # off a full legacy OIDC_ISSUER URL, yielding the shared Keycloak host.
  derive_base_url_from_legacy_issuer = fn
    nil ->
      nil

    issuer when is_binary(issuer) ->
      case Regex.run(~r{\A(.*?)/realms/[^/]+\z}, issuer) do
        [_full, base_url] -> base_url
        nil -> nil
      end
  end

  config :letflow, :oidc,
    keycloak_base_url:
      System.get_env("OIDC_KEYCLOAK_BASE_URL") ||
        derive_base_url_from_legacy_issuer.(System.get_env("OIDC_ISSUER")) ||
        "https://placeholder-keycloak.invalid",
    client_id: System.get_env("OIDC_CLIENT_ID") || "letflow-placeholder-client"
end

# T-1607: optional directory holding the backup jobs' status files (`$BACKUP_ROOT/status`, see
# scripts/backup/README.md). New because the web process may not see BACKUP_ROOT itself; the
# operator mounts the status directory read-only or leaves this unset ("not configured here").
# Read only by Letflow.BackupStatus; never a path taken from a request.
config :letflow,
       :backup_status_dir,
       (case System.get_env("LETFLOW_BACKUP_STATUS_DIR") do
          value when value in [nil, ""] -> nil
          value -> value
        end)

# T-3472: the units an ACTIVE tenant is always able to hold while the global admission cap has
# room (lowered to cap / active tenants); above it, what the others leave. OPTIONAL
# LETFLOW_ADMISSION_TENANT_FLOOR (prod only, beside the other admission variables above), a
# positive integer; unset or blank = 2. Any other value stops the boot, naming the variable and
# not the value. Kept at the end of this file: the runbooks cite its line numbers.
if config_env() == :prod do
  admission_tenant_floor =
    case System.get_env("LETFLOW_ADMISSION_TENANT_FLOOR") do
      blank when blank in [nil, ""] ->
        2

      value ->
        case Integer.parse(value) do
          {floor, ""} when floor >= 1 ->
            floor

          _ ->
            raise "environment variable LETFLOW_ADMISSION_TENANT_FLOOR must be a positive integer"
        end
    end

  config :letflow, :admission, tenant_floor: admission_tenant_floor
end
