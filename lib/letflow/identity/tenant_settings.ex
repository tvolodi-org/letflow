defmodule Letflow.Identity.TenantSettings do
  @moduledoc """
  Custom `Ecto.Type` for `Letflow.Identity.Tenant`'s `:settings` column.

  REQ-280 (`lib/letflow/design/req280-tenant-settings-store.md` §3) — enforces
  a **closed** top-level key vocabulary for tenant-supplied settings, exactly
  once, at exactly one load/dump/cast boundary, in both directions (write and
  read). The values reach a pre-authentication public endpoint in
  REQ-281/282, so an open-ended settings blob would be an unbounded
  disclosure surface: an unrecognized key must be rejected at write time, not
  filtered at read time.

  Underlying DB representation is still `:map` (JSONB on Postgres) — this
  type only adds the closed-key-set enforcement on top; per-key value
  validation (format/type of each recognized key's value) lives in
  `Letflow.Identity.Tenant.settings_changeset/2`, not here.

  ## Allowed keys

  Exactly twenty-three string keys, no more, no fewer: `"app_name"`, `"logo_url"`,
  `"brand_colors"`, `"locales"`, `"default_locale"`, `"signatory_name"`,
  `"signatory_title"` (REQ-595), `"timezone"` (REQ-703),
  `"ui.document_layout_default"` (T-1390), `"notifications.email_copy"` (T-1571, boolean, absent = off),
  `"module_upgrade.window"` (T-1640, `{start, end}` as HH:MM in the tenant time zone, absent = any time),
  `"notifications.outbound_cap_per_hour"` and `"notifications.outbound_cap_per_day"`
  (T-2592, the tenant's own outbound send cap: a whole number of sends that may
  LOWER the platform ceiling, never raise it), `"org.flat"` (T-4224, D-269, boolean,
  absent = off: the company is flat, so the go-live onboarding check needs no storekeeper and
  accepts any number of employees), `"country"` (T-4218, BP-PLATFORM-35, a code with a data
  pack, absent = KZ) and `"leave.days_per_year"` (T-4218, BP-PLATFORM-37, never below the legal minimum
  of the country pack) and `"leave.public_holidays"` (T-4456, H5-1, D-276, `"excluded"` or `"counted"`,
  absent = `"excluded"`) and `"stock.conclusion_warning_days"` and
  `"stock.conclusion_warning_user_ids"` (T-4605, slice S8 of `docs/bp/stock/conclusions.md`
  section 6: how many days before the end of a customs conclusion the warning goes out —
  absent = 30 — and the users of the company that are warned — absent or empty = nobody).
  T-4820 (D-277, one way for all modules) moves four module settings here from the module row
  (`tenant_modules.settings`): `"assets.count_signer_role"`, `"assets.count_freeze_limit_minutes"`,
  `"assets.expiry_lead_days"` and `"hr.unlinked_kinds"`. Readers fall back to the legacy module-row
  value while the tenant key is absent, so existing companies keep their values.
  String-keyed (not atom)
  to match how a value arrives after JSON-decoding at the (out-of-scope-here)
  HTTP boundary, and this codebase's existing convention for `:map`-typed
  fields reaching the DB as JSONB (e.g. `tasks.form_schema`).
  """

  use Ecto.Type

  @allowed_keys ~w(app_name logo_url brand_colors locales default_locale signatory_name signatory_title timezone ui.document_layout_default notifications.email_copy module_upgrade.window notifications.outbound_cap_per_hour notifications.outbound_cap_per_day org.flat country leave.days_per_year leave.public_holidays stock.conclusion_warning_days stock.conclusion_warning_user_ids assets.count_signer_role assets.count_freeze_limit_minutes assets.expiry_lead_days hr.unlinked_kinds)

  # T-4605 (slice S8 of `docs/bp/stock/conclusions.md` section 6): the warning window of the
  # stock conclusion register when the company set none, and the bound of the recipient list.
  @default_conclusion_warning_days 30
  @max_conclusion_warning_user_ids 20

  @assets_default_signer_role "accountant"
  @assets_default_freeze_limit 120

  # REQ-940 (SR-17): the kinds the employee card offers under "New document" when the company
  # stored no list of its own -- the kinds the module writes by hand, the ones whose start is
  # draft in the registry (`Letflow.Modules.Hr.OrderKinds`).
  @hr_default_unlinked_kinds ["bonus", "weekend_work", "overtime", "business_trip", "transfer"]

  @doc "The default role that signs an asset count sheet (T-4820)."
  @spec assets_default_signer_role() :: String.t()
  def assets_default_signer_role, do: @assets_default_signer_role

  @doc "The default longest freeze of locations for an asset count, in minutes (T-4820)."
  @spec assets_default_freeze_limit() :: pos_integer()
  def assets_default_freeze_limit, do: @assets_default_freeze_limit

  @doc "The default unlinked order kinds of the employee card: the kinds written by hand (T-4820, REQ-940)."
  @spec hr_default_unlinked_kinds() :: [String.t()]
  def hr_default_unlinked_kinds, do: @hr_default_unlinked_kinds

  @doc """
  The tenant settings map of the company the schema `prefix` names, or `nil` (T-4820).

  The prefix is inverted to the tenant id on the server, never read from a request (INV-1).
  """
  @spec of_prefix(String.t()) :: map() | nil
  def of_prefix(prefix) when is_binary(prefix) do
    with {:ok, tenant_id} <- Letflow.TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Letflow.Identity.get_tenant(tenant_id) do
      tenant.settings
    else
      _other -> nil
    end
  rescue
    _ -> nil
  end

  @doc "The tenant value of `assets.count_signer_role` (1..128 codepoints), or `nil` when absent or invalid."
  @spec assets_count_signer_role(map() | nil) :: String.t() | nil
  def assets_count_signer_role(%{"assets.count_signer_role" => r}) when is_binary(r) do
    if String.length(r) in 1..128, do: r, else: nil
  end

  def assets_count_signer_role(_settings), do: nil

  @doc "The tenant value of `assets.count_freeze_limit_minutes` (1..5760), or `nil`."
  @spec assets_count_freeze_limit_minutes(map() | nil) :: pos_integer() | nil
  def assets_count_freeze_limit_minutes(%{"assets.count_freeze_limit_minutes" => m})
      when is_integer(m) and m in 1..5760,
      do: m

  def assets_count_freeze_limit_minutes(_settings), do: nil

  @doc "The tenant value of `assets.expiry_lead_days` (1..3650), or `nil`."
  @spec assets_expiry_lead_days(map() | nil) :: pos_integer() | nil
  def assets_expiry_lead_days(%{"assets.expiry_lead_days" => d})
      when is_integer(d) and d in 1..3650,
      do: d

  def assets_expiry_lead_days(_settings), do: nil

  @doc "The tenant value of `hr.unlinked_kinds` as a list of strings, or `nil` when absent."
  @spec hr_unlinked_kinds(map() | nil) :: [String.t()] | nil
  def hr_unlinked_kinds(%{"hr.unlinked_kinds" => kinds}) when is_list(kinds) do
    Enum.filter(kinds, &is_binary/1)
  end

  def hr_unlinked_kinds(_settings), do: nil

  @doc false
  @impl Ecto.Type
  @spec type() :: :map
  def type, do: :map

  @doc """
  The closed top-level key vocabulary (REQ-382) — exposes `@allowed_keys` so
  a caller (`Letflow.Routers.TenantSettings`) can partition a raw request
  body into recognized/rejected top-level keys using the exact same list
  `cast/1` itself enforces, rather than an independently-drifting second
  copy of this vocabulary.
  """
  @spec allowed_keys() :: [String.t()]
  def allowed_keys, do: @allowed_keys

  @doc """
  The effective warning window of the stock conclusion register, in days.

  T-4605 (slice S8 of `docs/bp/stock/conclusions.md` section 6): a company sets
  `"stock.conclusion_warning_days"`; absent it reads as #{@default_conclusion_warning_days}.
  This function is the ONE place that default lives, so the "ending" pill and filter of the
  register, the mail of the expiry sweep and the settings card all read the same number.

  A stored value outside the validated range (1 to 365) is not trusted here: the value is
  validated at write time by `Letflow.Identity.Tenant.settings_changeset/2`, and a value that
  arrived another way reads as the default.
  """
  @spec conclusion_warning_days(map() | nil) :: pos_integer()
  def conclusion_warning_days(settings) when is_map(settings) do
    case settings do
      %{"stock.conclusion_warning_days" => days} when is_integer(days) and days in 1..365 ->
        days

      _ ->
        @default_conclusion_warning_days
    end
  end

  def conclusion_warning_days(_settings), do: @default_conclusion_warning_days

  @doc """
  The users of the company that are warned when a stock conclusion is about to end.

  T-4605 (slice S8 of `docs/bp/stock/conclusions.md` section 6): absent or empty means
  NOBODY is warned — the off state, without a feature flag.

  The list holds ids of users of THIS company; they mean nothing in another company, so the
  company configuration bundle leaves them out (see `Letflow.TenantConfigBundle`).
  """
  @spec conclusion_warning_user_ids(map() | nil) :: [String.t()]
  def conclusion_warning_user_ids(settings) when is_map(settings) do
    case settings do
      %{"stock.conclusion_warning_user_ids" => ids} when is_list(ids) ->
        ids |> Enum.filter(&is_binary/1) |> Enum.uniq()

      _ ->
        []
    end
  end

  def conclusion_warning_user_ids(_settings), do: []

  @doc "The bound of the recipient list of the stock conclusion warning (T-4605, slice S8)."
  @spec max_conclusion_warning_user_ids() :: pos_integer()
  def max_conclusion_warning_user_ids, do: @max_conclusion_warning_user_ids

  @doc """
  Casts an input map, rejecting the first unrecognized top-level key
  (deterministic: input's own key order) with a typed, field-scoped error
  naming that key. Never silently drops an unknown key, never silently
  stores it.
  """
  @impl Ecto.Type
  @spec cast(term()) :: {:ok, map()} | {:error, keyword()}
  def cast(input) when is_map(input) do
    string_keyed = for {k, v} <- input, into: %{}, do: {to_string(k), v}

    case first_unrecognized_key(string_keyed) do
      nil ->
        {:ok, string_keyed}

      key ->
        {:error,
         [
           message: "unrecognized tenant setting key: #{inspect(key)}",
           validation: :unrecognized_key
         ]}
    end
  end

  def cast(nil), do: {:ok, nil}
  def cast(_other), do: :error

  @doc "Trusts the DB (already validated at write time); passes the stored map through unchanged."
  @impl Ecto.Type
  @spec load(term()) :: {:ok, map() | nil}
  def load(nil), do: {:ok, nil}
  def load(value) when is_map(value), do: {:ok, value}
  def load(_other), do: :error

  @doc """
  Re-validates the same allowed-key set defensively before writing
  (belt-and-braces against any future write path that bypasses the
  changeset, e.g. a raw `Repo.insert!/2` with a struct literal).
  """
  @impl Ecto.Type
  @spec dump(term()) :: {:ok, map() | nil} | :error
  def dump(nil), do: {:ok, nil}

  def dump(value) when is_map(value) do
    string_keyed = for {k, v} <- value, into: %{}, do: {to_string(k), v}

    case first_unrecognized_key(string_keyed) do
      nil -> {:ok, string_keyed}
      _key -> :error
    end
  end

  def dump(_other), do: :error

  defp first_unrecognized_key(map) do
    map
    |> Map.keys()
    |> Enum.find(fn key -> key not in @allowed_keys end)
  end
end
