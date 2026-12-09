defmodule Letflow.TenantProvisioner.Request do
  @moduledoc """
  REQ-572 / decision 0072: the pure validation of the create body of `POST /admin/v1/tenants`.
  No I/O, no `Repo`. Every rule is checked before any write; an error names the FIELD only and never
  echoes the value (INV-4, INV-8).

  | Field | Rule |
  |---|---|
  | `tenant_id` | a UUID (`Ecto.UUID.cast/1`); the canonical lowercase form is used everywhere (P8) |
  | `name` | string, trimmed, 1..200 graphemes and code points |
  | `language` | `ru`, `kk` or `en` |
  | `tier` | `demo` only; `production` is refused (P14, decision 0072 D6) |
  | `owner_email` | `PendingAdminGrants.normalize_email/1` |
  | `hostname` | one label + `.` + a configured suffix (D5b) |
  | `idp_realm_id` | OPTIONAL (T-3154). Absent: the registration process makes the realm and the first administrator (`owner_email` is required anyway). Present: `t-` + the first 20 hex digits of the tenant id (P13), and it must exist (probed at admission) |
  | `expires_at` | optional ISO 8601 UTC in the future; default now + the demo lifetime |
  | `source_key` | optional opaque visitor-source id chosen by the front door, 1..128 printable ASCII; kept only as a SHA-256 (T-1621) |
  """

  alias Letflow.Identity.PendingAdminGrants
  alias Letflow.Identity.Tenant

  @keys ~w(tenant_id name language tier owner_email hostname idp_realm_id expires_at source_key)
  @required ~w(tenant_id name language tier owner_email hostname)
  @languages ~w(ru kk en)
  @label_regex ~r/\A[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\z/
  @canonical_uuid ~r/\A[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\z/
  @default_lifetime_days 14

  @type t :: %{
          tenant_id: String.t(),
          name: String.t(),
          language: String.t(),
          tier: String.t(),
          email_key: String.t(),
          hostname: String.t(),
          idp_realm_id: String.t() | nil,
          expires_at: DateTime.t(),
          expires_at_sent: String.t() | nil,
          source_ip_key: binary() | nil,
          email_domain_key: binary()
        }

  @doc """
  Validates a decoded JSON body. `{:ok, request}` or `{:error, field}` (the first failing field, as a
  string; `"body"` for a body that is not an object or has an unknown key).
  """
  @spec parse(term(), keyword()) :: {:ok, t()} | {:error, String.t()}
  def parse(body, opts \\ [])

  def parse(%{} = body, opts) do
    now = Keyword.get(opts, :now) || DateTime.utc_now()

    with :ok <- known_keys(body),
         :ok <- required_keys(body),
         {:ok, tenant_id} <- tenant_id(body["tenant_id"]),
         {:ok, name} <- name(body["name"]),
         {:ok, language} <- language(body["language"]),
         {:ok, tier} <- tier(body["tier"]),
         {:ok, email_key} <- email(body["owner_email"]),
         {:ok, hostname} <- hostname(body["hostname"], suffixes()),
         {:ok, realm} <- realm(Map.get(body, "idp_realm_id"), tenant_id),
         {:ok, expires_at} <- expires_at(Map.get(body, "expires_at"), now),
         {:ok, source_ip_key} <- source_key(Map.get(body, "source_key")) do
      {:ok,
       %{
         tenant_id: tenant_id,
         name: name,
         language: language,
         tier: tier,
         email_key: email_key,
         hostname: hostname,
         idp_realm_id: realm,
         expires_at: expires_at,
         # The value AS SENT (nil when absent): the request fingerprint of a process create (T-2728)
         # is built from it, never from the computed default, so a replay that omits it matches.
         expires_at_sent: Map.get(body, "expires_at"),
         source_ip_key: source_ip_key,
         email_domain_key: domain_key(email_key)
       }}
    end
  end

  def parse(_other, _opts), do: {:error, "body"}

  @doc "The slug of a provisioned tenant: `t-` + the 32 hex digits of its id."
  @spec slug(String.t()) :: String.t()
  def slug(tenant_id), do: "t-" <> String.replace(tenant_id, "-", "")

  @doc "The realm a tenant id must bind: `t-` + the first 20 hex digits (decision 0072 P13)."
  @spec realm_for(String.t()) :: String.t()
  def realm_for(tenant_id), do: "t-" <> String.slice(String.replace(tenant_id, "-", ""), 0, 20)

  @doc "Validates a hostname against `suffixes` (a list of lowercase suffixes)."
  @spec hostname(term(), [String.t()]) :: {:ok, String.t()} | {:error, String.t()}
  def hostname(raw, suffixes) when is_binary(raw) do
    host = raw |> String.trim() |> String.downcase()

    with true <- byte_size(host) in 1..253,
         false <- host in suffixes,
         [suffix] <-
           Enum.filter(suffixes, &String.ends_with?(host, "." <> &1))
           |> Enum.sort_by(&byte_size/1, :desc)
           |> Enum.take(1),
         label = binary_part(host, 0, byte_size(host) - byte_size(suffix) - 1),
         true <- Regex.match?(@label_regex, label),
         false <- Tenant.reserved_slug?(label) do
      {:ok, host}
    else
      _invalid -> {:error, "hostname"}
    end
  end

  def hostname(_raw, _suffixes), do: {:error, "hostname"}

  @doc """
  D-270: the hostname a registration gets when the typed one is EMPTY: the short name, a dot and the
  FIRST of the allowed suffixes (the list keeps the order of the environment variable), checked by
  `hostname/2` like a typed one. `:none` when `suffixes` is empty (the hostname stays empty);
  `{:error, "hostname"}` when the derived value is refused (a reserved short name, a label that is not
  a DNS label). Pure; never raises.
  """
  @spec derive_hostname(term(), [String.t()]) :: {:ok, String.t()} | :none | {:error, String.t()}
  def derive_hostname(_slug, []), do: :none

  def derive_hostname(slug, [first | _rest] = suffixes) when is_binary(slug) do
    # Byte bound first: no per-character work on an oversized short name.
    if byte_size(slug) in 1..253,
      do: hostname(slug <> "." <> first, suffixes),
      else: {:error, "hostname"}
  end

  def derive_hostname(_slug, _suffixes), do: {:error, "hostname"}

  defp suffixes, do: Letflow.TenantProvisioner.Config.allowed_hostname_suffixes()

  defp known_keys(body),
    do: if(Enum.all?(Map.keys(body), &(&1 in @keys)), do: :ok, else: {:error, "body"})

  defp required_keys(body) do
    case Enum.find(@required, &(not Map.has_key?(body, &1))) do
      nil -> :ok
      missing -> {:error, missing}
    end
  end

  defp tenant_id(raw) when is_binary(raw) do
    # Decision 0072 P8: only the canonical lower-case form; Ecto.UUID.cast would accept
    # upper-case, braced or unhyphenated forms and normalise them.
    with true <- Regex.match?(@canonical_uuid, raw),
         {:ok, uuid} <- Ecto.UUID.cast(raw) do
      {:ok, uuid}
    else
      _other -> {:error, "tenant_id"}
    end
  end

  defp tenant_id(_raw), do: {:error, "tenant_id"}

  defp name(raw) when is_binary(raw) do
    trimmed = String.trim(raw)

    if String.length(trimmed) in 1..200 and length(String.to_charlist(trimmed)) <= 200,
      do: {:ok, trimmed},
      else: {:error, "name"}
  end

  defp name(_raw), do: {:error, "name"}

  defp language(raw) when raw in @languages, do: {:ok, raw}
  defp language(_raw), do: {:error, "language"}

  defp tier("demo"), do: {:ok, "demo"}
  defp tier(_raw), do: {:error, "tier"}

  defp email(raw) do
    case PendingAdminGrants.normalize_email(raw) do
      {:ok, key} -> {:ok, key}
      :error -> {:error, "owner_email"}
    end
  end

  # T-1621: the raw source value and the e-mail domain are never kept; only these digests reach the table.
  defp source_key(nil), do: {:ok, nil}

  defp source_key(raw) when is_binary(raw) do
    trimmed = String.trim(raw)

    if byte_size(trimmed) in 1..128 and Regex.match?(~r/\A[\x21-\x7E]+\z/, trimmed),
      do: {:ok, :crypto.hash(:sha256, "letflow:provisioner:source:v1:" <> trimmed)},
      else: {:error, "source_key"}
  end

  defp source_key(_raw), do: {:error, "source_key"}

  defp domain_key(email_key) do
    domain = email_key |> String.split("@") |> List.last()
    :crypto.hash(:sha256, "letflow:provisioner:domain:v1:" <> domain)
  end

  # T-3154: absent (or JSON null) is valid: the process makes the realm.
  defp realm(nil, _tenant_id), do: {:ok, nil}

  defp realm(raw, tenant_id) when is_binary(raw) do
    trimmed = String.trim(raw)

    if Tenant.realm_id_format?(trimmed) and not Tenant.reserved_realm_id?(trimmed) and
         trimmed == realm_for(tenant_id),
       do: {:ok, trimmed},
       else: {:error, "idp_realm_id"}
  end

  defp realm(_raw, _tenant_id), do: {:error, "idp_realm_id"}

  defp expires_at(nil, now), do: {:ok, DateTime.add(now, lifetime_days() * 86_400, :second)}

  defp expires_at(raw, now) when is_binary(raw) do
    case DateTime.from_iso8601(raw) do
      {:ok, at, 0} ->
        if DateTime.compare(at, now) == :gt, do: {:ok, at}, else: {:error, "expires_at"}

      _invalid ->
        {:error, "expires_at"}
    end
  end

  defp expires_at(_raw, _now), do: {:error, "expires_at"}

  defp lifetime_days do
    :letflow
    |> Application.get_env(Letflow.TenantProvisioner, [])
    |> Keyword.get(:demo_lifetime_days, @default_lifetime_days)
  end
end
