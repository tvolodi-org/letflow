defmodule Letflow.Identity.Tenant do
  @moduledoc """
  Ecto schema for the `tenants` table. Ported from R-Co
  `src/design/adp-04b-tenant-realm-binding.md` ("Data model and
  migration/backfill semantics", "Core types" `Tenant` struct, "Key
  invariants" 1-2).

  PROVENANCE (historical, not current decision authority):
  `status` distinguishes `:active` from `:migrating` from `:inactive` —
  `:migrating` is the concrete write-pause state R-Co's
  `src/api/middleware/tenant_status.zig` checks before allowing a mutating
  request through (see REQ-021); `:inactive` (REQ-075) is the broader
  deactivation state `Letflow.Plugs.TenantStatus` rejects on **every** HTTP
  method (not just writes) for any non-`PLATFORM_ADMIN` caller — see that
  module's moduledoc, and `docs/migration/stage-4-api-surface.md`'s
  2026-08-22 (REQ-075) REVIEWER sign-off entry for the exact authorized
  shape. Only `Letflow.Identity.deactivate_tenant/1` and
  `Letflow.Identity.reactivate_tenant/1` (via `status_changeset/2` below)
  ever write `:inactive`/`:active` through this path — `PATCH
  /tenants/:slug` cannot, structurally (see `admin_patch_changeset/2`'s
  @doc).

  `idp_realm_id` is nullable at the column level. adp-04b's own forward
  constraint ("non-default tenant insert requires non-empty idp_realm_id")
  is conditional on runtime OIDC-mode config, which a migration-time CHECK
  constraint cannot see — it is enforced as an application-level (changeset)
  invariant in REQ-019, not here. Its uniqueness (when present) is a
  partial unique index (`tenants_idp_realm_id_partial_index`, see the
  `CreateTenants` migration), resolving adp-04b's own Open Question OQ-2
  explicitly in favor of partial.

  This schema targets Ecto's single default schema — schema-per-tenant
  provisioning (Decision B,
  `docs/migration/decisions/0003-ecto-schema-strategy.md`) is deferred, see
  `lib/letflow/design/identity-schema.md` section 1.

  ## Changesets (REQ-019)

  `create_changeset/3` and `admin_patch_changeset/2` implement
  `lib/letflow/design/req019-tenant-realm-binding.md` §3. (ISS-0993 deleted the
  former `update_changeset/2`, which had no caller under `lib/` and cast
  `:status`; `status_changeset/2` is the only status writer.)

  **`idp_realm_id` is immutable after creation.** This is enforced
  structurally, not by a runtime rejection check: no update-type changeset's
  `cast/3` field list includes `:idp_realm_id`, so there is no field in any
  changeset's allowed inputs that could ever carry a value into it — an
  attempted change to it via `admin_patch_changeset/2` produces no change
  at all (not a validation error), because the field was never cast in the
  first place.

  **No dedicated admin-only rotation function exists in this module.** R-Co's
  own `adp-04b-tenant-realm-binding.md` leaves realm-rotation policy as its
  own unresolved open question (OQ-1: strict immutability vs. a
  dedicated admin operation); REQ-019's acceptance criteria do not ask for
  one, and no other requirement in this codebase currently needs one. So
  `idp_realm_id`, once set, has no code path anywhere in this module that can
  change or clear it again — see the design doc §3.1 for the full reasoning.

  **Narrow bind-once exception (ISS-1030).** A tenant onboarded without a realm
  has `idp_realm_id` NULL and could otherwise never be reached by a login.
  `realm_bind_changeset/2` is the ONLY changeset that casts `:idp_realm_id` on
  an existing row, and the only caller (`Letflow.Identity.bind_tenant_realm/3`)
  applies it under a row lock (`SELECT ... FOR UPDATE`), only while the column is
  still NULL and the tenant is `:active`: a realm that is set can never be changed or cleared. The
  platform operator alone reaches it (`POST /onboarding/:id/bind-realm`).
  """

  use Ecto.Schema
  import Ecto.Changeset

  alias Letflow.Identity.ColorContrast
  alias Letflow.Identity.TenantSettings
  alias Letflow.Identity.TenantTimezone

  @primary_key {:id, :binary_id, autogenerate: true}

  # T-4224 (D-269): the tenant is marked flat; absent or nil = not flat.
  defp validate_org_flat(errors, %{"org.flat" => v}) when v in [true, false, nil], do: errors

  defp validate_org_flat(errors, %{"org.flat" => _v}),
    do: [{:settings, "org.flat must be true or false"} | errors]

  defp validate_org_flat(errors, _settings), do: errors

  # T-2592 (pilot gap G4): the platform CEILING of the tenant's outbound send
  # cap -- the most sends a tenant may make on one channel in an hour and in a
  # day. A tenant may lower its own cap with the two settings; it may never
  # raise it above this ceiling. T-3259: these are the DEFAULTS of the platform
  # value; `LETFLOW_OUTBOUND_CAP_PER_HOUR` / `LETFLOW_OUTBOUND_CAP_PER_DAY`
  # (config/runtime.exs, `:letflow, :outbound_caps`) override them per platform.
  @outbound_cap_per_hour 60
  @outbound_cap_per_day 500

  schema "tenants" do
    field(:slug, :string)
    field(:display_name, :string)
    field(:status, Ecto.Enum, values: [:active, :migrating, :inactive], default: :active)
    field(:idp_realm_id, :string)
    field(:settings, TenantSettings)

    # DB-defaulted (priv/repo/migrations/20260923000001_add_storage_allowance_bytes_to_tenants.exs,
    # default 1_073_741_824), never cast in any changeset -- read_after_writes: true
    # matches this codebase's established pattern for this exact shape (see
    # PromotionAssertionRun.started_at, InstanceDefinitionSnapshot.snapshotted_at).
    # Without it, Repo.insert!/1 returns a struct with this field nil instead of the
    # real DB-assigned value (ISS pending, found via REQ-391's merge-reconciliation CI).
    field(:storage_allowance_bytes, :integer, read_after_writes: true)

    # REQ-442: per-tenant login disclosure mode (platform-security attribute).
    # NULL = use the deployment-wide mode. Cast ONLY by admin_patch_changeset/2
    # (PLATFORM_ADMIN); never in any pre-auth or tenant-admin-readable shape (INV-2).
    field(:login_disclosure_mode, :string)

    # REQ-469: tenant type (`test` | `production`), read by the promotion classifier. A
    # platform-security attribute: cast ONLY by create_changeset/3 and admin_patch_changeset/2.
    field(:tenant_type, :string, default: "test")

    # REQ-497 PR 1b (decision 0051 D12): the per-tenant scope-enforcement flag, read per
    # request by both auth paths from this row. Cast ONLY by scope_enforcement_changeset/2
    # (written only by Letflow.ScopeEnforcement.flip/4). `on` is a stored value since REQ-517 2b;
    # since REQ-519 2f-b only the guarded flip (shadow -> on, six-fact gate) sets it.
    field(:scope_enforcement, Ecto.Enum, values: [:off, :shadow, :on], default: :off)

    timestamps()
  end

  @login_disclosure_modes ["uniform_plus_email", "redirect_single"]

  @doc """
  The two values `login_disclosure_mode` may hold (a NULL means "use the
  deployment-wide mode"); mirrors the `tenants_login_disclosure_mode_check` CHECK.
  """
  @spec login_disclosure_modes() :: [String.t()]
  def login_disclosure_modes, do: @login_disclosure_modes

  @tenant_types ["test", "production"]

  @doc """
  The two values `tenant_type` may hold; mirrors the `tenants_tenant_type_check` CHECK.
  """
  @spec tenant_types() :: [String.t()]
  def tenant_types, do: @tenant_types

  @default_tenant_slug "bpm-default"

  # D-158: platform, infrastructure and mail hosts cannot be assigned to a company.
  # Shared by tenant creation and both hostname-assignment paths; existing rows are unchanged.
  @reserved_slugs ~w(auth app www pwa api qa staging mail send rsend demo admin status)

  @doc "The slugs no tenant may take (host names infra serves under the tenant wildcard)."
  @spec reserved_slugs() :: [String.t()]
  def reserved_slugs, do: @reserved_slugs

  @doc "True for a reserved slug, compared trimmed and case-insensitively."
  @spec reserved_slug?(term()) :: boolean()
  def reserved_slug?(value) when is_binary(value),
    do: value |> String.trim() |> String.downcase() |> then(&(&1 in @reserved_slugs))

  def reserved_slug?(_other), do: false

  defp validate_slug_not_reserved(changeset) do
    validate_change(changeset, :slug, fn :slug, slug ->
      if reserved_slug?(slug), do: [slug: "is reserved"], else: []
    end)
  end

  @doc """
  Changeset for creating a new tenant. `oidc_mode` (`:enabled` or
  `:disabled`) is caller-resolved and passed in explicitly — this changeset
  does not read OIDC-enabled state from `Application` config itself, since no
  config key for a global OIDC-enabled/disabled toggle currently exists (see
  `lib/letflow/design/req019-tenant-realm-binding.md` §8 OQ-1). When
  `oidc_mode == :enabled` and the tenant being created is not the default
  tenant (`slug != "bpm-default"`), `idp_realm_id` is required. Otherwise it
  remains optional (nullable at the column level regardless).

  The default tenant (`slug == "bpm-default"`) is additionally pinned:
  its `idp_realm_id` must equal exactly `"bpm-default"`.
  """
  @spec create_changeset(t :: %__MODULE__{}, attrs :: map(), oidc_mode :: :enabled | :disabled) ::
          Ecto.Changeset.t()
  def create_changeset(tenant, attrs, oidc_mode) when oidc_mode in [:enabled, :disabled] do
    tenant
    |> cast(attrs, [:slug, :display_name, :status, :idp_realm_id, :tenant_type])
    |> validate_required([:slug, :display_name])
    |> put_default_country()
    |> validate_slug_not_reserved()
    |> validate_inclusion(:tenant_type, @tenant_types)
    |> check_constraint(:tenant_type, name: :tenants_tenant_type_check)
    |> validate_default_tenant_pinning()
    |> validate_idp_realm_id_required(oidc_mode)
    |> unique_constraint(:slug)
    |> unique_constraint(:idp_realm_id, name: :tenants_idp_realm_id_partial_index)
  end

  # REQ-943 part 5 (SR-22): a NEW tenant stores the platform default country in its settings; no
  # caller's attrs carry a country, and no existing row is touched.
  defp put_default_country(changeset),
    do: put_change(changeset, :settings, %{"country" => Letflow.CountryPack.default_country()})

  @doc """
  REQ-572 / decision 0072 D3: the changeset of a tenant made by the provisioner credential. It is
  the only changeset that casts `:id` (the caller's tenant id becomes `tenants.id`). `:slug` and
  `:display_name` are derived/validated by the caller; `status` is forced to `:migrating` (activated
  by `Letflow.TenantOnboarding.provision_and_migrate/1`) and `tenant_type` to `"test"`. No realm is
  cast: it is bound after provisioning, like the onboarding route.
  """
  @spec provisioning_changeset(t :: %__MODULE__{}, attrs :: map()) :: Ecto.Changeset.t()
  def provisioning_changeset(tenant, attrs) do
    tenant
    |> cast(attrs, [:id, :slug, :display_name])
    |> validate_required([:id, :slug, :display_name])
    |> validate_slug_not_reserved()
    |> put_change(:status, :migrating)
    |> put_change(:tenant_type, "test")
    |> put_default_country()
    |> unique_constraint(:slug)
    |> unique_constraint(:id, name: :tenants_pkey)
  end

  @doc """
  Changeset for `PATCH /tenants/:slug` (REQ-075) — casts **only**
  `:display_name`, (REQ-442) `:login_disclosure_mode`, the latter validated
  against `login_disclosure_modes/0` (`nil` is allowed: reset to the deployment
  fallback), and (REQ-469) `:tenant_type`, validated against `tenant_types/0` (never
  null). With `create_changeset/3` it is the only changeset that casts `:tenant_type`;
  it is the only one that casts `:login_disclosure_mode`.
  `:status` is deliberately absent from this changeset's
  cast list (see
  `lib/letflow/design/req075-tenant-administration-routes.md` §6.4): this is
  what makes it structurally impossible for `PATCH /tenants/:slug` to ever
  flip a tenant's `:status`, so `deactivate_tenant/1`/`reactivate_tenant/1`
  (via `status_changeset/2`) remain the only two writers of that field. `:slug`
  and `:idp_realm_id` are absent for the same reason (immutability).
  """
  @spec admin_patch_changeset(t :: %__MODULE__{}, attrs :: map()) :: Ecto.Changeset.t()
  def admin_patch_changeset(tenant, attrs) do
    tenant
    |> cast(attrs, [:display_name, :login_disclosure_mode, :tenant_type])
    |> validate_inclusion(:login_disclosure_mode, @login_disclosure_modes)
    |> validate_required([:tenant_type])
    |> validate_inclusion(:tenant_type, @tenant_types)
    |> check_constraint(:login_disclosure_mode, name: :tenants_login_disclosure_mode_check)
    |> check_constraint(:tenant_type, name: :tenants_tenant_type_check)
  end

  @doc """
  REQ-497 PR 1b (decision 0051 D12; design `req497-1b-allowed-flag-shadow-n1.md` section
  3.1): the ONLY changeset that casts `:scope_enforcement`. Casts nothing else. Its one
  caller is `Letflow.ScopeEnforcement.flip/4`, which runs the server-side preconditions and
  the audit entry in the same transaction. The DB CHECK `tenants_scope_enforcement_check`
  is mapped to a changeset error.
  """
  @spec scope_enforcement_changeset(
          tenant :: %__MODULE__{},
          attrs :: %{scope_enforcement: :off | :shadow | :on}
        ) :: Ecto.Changeset.t()
  def scope_enforcement_changeset(tenant, attrs) do
    tenant
    |> cast(attrs, [:scope_enforcement])
    |> validate_required([:scope_enforcement])
    |> check_constraint(:scope_enforcement, name: :tenants_scope_enforcement_check)
  end

  @realm_id_regex ~r/^[A-Za-z0-9][A-Za-z0-9_-]{0,63}\z/
  @reserved_realm_ids ["master"]

  @doc """
  ISS-1030: the format a bindable realm id must have (1..64 ASCII letters,
  digits, `_` or `-`, starting with a letter or digit; no dot, so `.` and `..`
  can never form a path segment). Applied to the TRIMMED value.
  """
  @spec realm_id_format?(term()) :: boolean()
  def realm_id_format?(value) when is_binary(value), do: Regex.match?(@realm_id_regex, value)
  def realm_id_format?(_other), do: false

  @doc """
  ISS-1030: true for a reserved realm id (Keycloak's own administration realm,
  `master`), compared case-insensitively. Such a realm is never bindable.
  """
  @spec reserved_realm_id?(term()) :: boolean()
  def reserved_realm_id?(value) when is_binary(value),
    do: String.downcase(value) in @reserved_realm_ids

  def reserved_realm_id?(_other), do: false

  @doc """
  Changeset for the bind-once realm route (ISS-1030) -- casts **only**
  `:idp_realm_id`, validates its format and the reserved-name rule, and maps the
  partial unique index to a changeset error. It is the only changeset that casts
  `:idp_realm_id` on an existing row; the "only while NULL" rule is enforced by
  the row-locked check in `Letflow.Identity.bind_tenant_realm/3` (only while NULL
  and `:active`), not here.
  """
  @spec realm_bind_changeset(t :: %__MODULE__{}, attrs :: map()) :: Ecto.Changeset.t()
  def realm_bind_changeset(tenant, attrs) do
    tenant
    |> cast(attrs, [:idp_realm_id])
    |> validate_required([:idp_realm_id])
    |> validate_change(:idp_realm_id, fn :idp_realm_id, value ->
      cond do
        not realm_id_format?(value) -> [idp_realm_id: "has an invalid format"]
        reserved_realm_id?(value) -> [idp_realm_id: "is reserved"]
        true -> []
      end
    end)
    |> unique_constraint(:idp_realm_id, name: :tenants_idp_realm_id_partial_index)
  end

  @doc """
  Changeset for `POST /tenants/:slug/deactivate` and `POST
  /tenants/:slug/reactivate` (REQ-075) — casts **only** `:status`. Mirrors
  `admin_patch_changeset/2`'s structural-impossibility discipline in the
  other direction: this changeset cannot ever touch `:display_name`.
  """
  @spec status_changeset(t :: %__MODULE__{}, attrs :: map()) :: Ecto.Changeset.t()
  def status_changeset(tenant, attrs) do
    tenant
    |> cast(attrs, [:status])
    |> validate_required([:status])
  end

  @doc """
  Changeset for writing a tenant's `:settings` (REQ-280,
  `lib/letflow/design/req280-tenant-settings-store.md` §4) — casts **only**
  `:settings`. Mirrors `admin_patch_changeset/2`'s and `status_changeset/2`'s
  structural-impossibility discipline: `:status`, `:slug`, `:idp_realm_id`
  and `:display_name` are all structurally absent from this changeset's
  `cast/3` list, so none of them can ever be changed via this path,
  regardless of what `attrs` contains.

  No `validate_required/2` for `:settings` — a `nil` settings value ("tenant
  configured nothing yet") is a legal, expected state, and this changeset may
  also be called to clear settings back to `nil`.

  The closed top-level key vocabulary (exactly `app_name`, `logo_url`,
  `brand_colors`, `locales`, `default_locale`, `signatory_name`,
  `signatory_title`, `timezone`) is enforced by
  `Letflow.Identity.TenantSettings`, the custom `Ecto.Type` used for this
  field — an unrecognized top-level key is rejected by `cast/3` itself,
  before this function's own per-key value validation ever runs.

  Per-key value validation (design §5):

    * `app_name` — non-empty string, at most 100 characters (a conservative
      bound; no existing field in this schema states one either, so this
      picks a typical display-name-class limit rather than leaving it
      unbounded).
    * `logo_url` — an absolute `http`/`https` URL (via `URI.parse/1`), or
      `nil`.
    * `brand_colors` — a map whose only allowed keys are `"primary"` and
      `"secondary"` (REQ-585; further slots are new scope), whose values
      must each be a 6-digit hex color (`#RRGGBB`) with the same contrast
      rule.
    * `locales` — a non-empty list of locale-shaped strings (light shape
      check: `~r/^[a-z]{2,3}(-[A-Z]{2})?\z/`, not full BCP-47/CLDR
      validation — see design §9 OQ-3).
    * `default_locale` — a single locale-shaped string that, when `locales`
      is also present in the same write, must be a member of it.
    * `signatory_name`, `signatory_title` (REQ-595) — a string that is not
      blank, at most 100 characters, with no control character (code points
      below 0x20 or 0x7F), or `nil` to clear it.
    * `timezone` (REQ-703) — an IANA time zone name known to PostgreSQL
      (`pg_catalog.pg_timezone_names`, bound parameter), 1 to 64 characters,
      or `nil` to clear it (read as the default). The check runs only when the
      key is present. The router shallow-merges the stored settings, so every
      PATCH re-validates a stored zone; if PostgreSQL's tzdata ever drops a
      stored name, later PATCHes return 422 until the admin resets it
      (accepted, not handled).
    * `ui.document_layout_default` (T-1390) — one of the values of the user
      preference `ui.document_layout` (`"row"`, `"tabs"`), or `nil` to clear it
      (read as `"row"`).
    * `stock.conclusion_warning_days` (T-4605, slice S8 of
      `docs/bp/stock/conclusions.md`) — a whole number of days from 1 to 365, or
      `nil` to clear it (absent reads as 30).
    * `stock.conclusion_warning_user_ids` (T-4605, slice S8) — a list of at
      most 20 user ids of this company (UUIDs, no repeats), or `nil` to clear it
      (absent or empty = nobody is warned).
  """
  @spec settings_changeset(t :: %__MODULE__{}, attrs :: map()) :: Ecto.Changeset.t()
  def settings_changeset(tenant, attrs) do
    tenant
    |> cast(attrs, [:settings])
    |> validate_change(:settings, &validate_settings_value/2)
  end

  defp validate_settings_value(:settings, settings) when is_map(settings) do
    []
    |> validate_app_name(settings)
    |> validate_logo_url(settings)
    |> validate_brand_colors(settings)
    |> validate_locales_and_default_locale(settings)
    |> validate_signatory_name(settings)
    |> validate_signatory_title(settings)
    |> validate_timezone(settings)
    |> validate_document_layout_default(settings)
    |> validate_email_copy(settings)
    |> validate_org_flat(settings)
    |> validate_country(settings)
    |> validate_leave_days(settings)
    |> validate_leave_public_holidays(settings)
    |> validate_module_upgrade_window(settings)
    |> validate_outbound_caps(settings)
    |> validate_conclusion_warning_days(settings)
    |> validate_conclusion_warning_user_ids(settings)
    |> validate_module_settings_moved(settings)
  end

  defp validate_settings_value(:settings, _nil_or_other), do: []

  # T-4218 (BP-PLATFORM-35): the company country is a code that has a data pack; nil clears it (reads KZ).
  defp validate_country(errors, %{"country" => nil}), do: errors

  defp validate_country(errors, %{"country" => v}) do
    if is_binary(v) and v in Letflow.CountryPack.countries() do
      errors
    else
      codes = Enum.join(Letflow.CountryPack.countries(), ", ")
      [{:settings, "country must be the code of a country with a data pack (#{codes})"} | errors]
    end
  end

  defp validate_country(errors, _settings), do: errors

  # T-4218 (BP-PLATFORM-37): annual leave days a company may raise above the legal minimum of its
  # country but never go below. The check reads the merged settings, so a changed country is judged too.
  defp validate_leave_days(errors, %{"leave.days_per_year" => nil}), do: errors

  defp validate_leave_days(errors, %{"leave.days_per_year" => v} = settings) do
    country = Letflow.CountryPack.country_of(settings)
    min = Letflow.CountryPack.leave_minimum(country, "annual")

    cond do
      not (is_integer(v) and v in 1..366) ->
        [{:settings, "leave.days_per_year must be a whole number from 1 to 366"} | errors]

      min != nil and v < min.days ->
        [
          {:settings,
           "leave.days_per_year must not be below the legal minimum of #{min.days} #{min.unit} for #{country}"}
          | errors
        ]

      true ->
        errors
    end
  end

  defp validate_leave_days(errors, _settings), do: errors

  # T-4456 (H5-1, D-276): whether public holidays inside a leave are counted as leave days.
  defp validate_leave_public_holidays(errors, %{"leave.public_holidays" => v})
       when v in ["excluded", "counted"],
       do: errors

  defp validate_leave_public_holidays(errors, %{"leave.public_holidays" => _v}),
    do: [{:settings, "leave.public_holidays must be \"excluded\" or \"counted\""} | errors]

  defp validate_leave_public_holidays(errors, _settings), do: errors

  defp validate_timezone(errors, %{"timezone" => nil}), do: errors

  defp validate_timezone(errors, %{"timezone" => v}) do
    if is_binary(v) and String.valid?(v) and byte_size(v) in 1..64 and
         TenantTimezone.known_zone?(v) do
      errors
    else
      [{:settings, "timezone must be an IANA time zone name"} | errors]
    end
  end

  defp validate_timezone(errors, _settings), do: errors

  defp validate_document_layout_default(errors, %{"ui.document_layout_default" => nil}),
    do: errors

  defp validate_document_layout_default(errors, %{"ui.document_layout_default" => v}) do
    if is_binary(v) and v in Letflow.UserPreferences.allowed_values("ui.document_layout") do
      errors
    else
      [{:settings, "ui.document_layout_default must be \"row\" or \"tabs\""} | errors]
    end
  end

  defp validate_document_layout_default(errors, _settings), do: errors

  # T-1571: the per-tenant switch of the e-mail copy of the bell; absent or nil = off.
  defp validate_email_copy(errors, %{"notifications.email_copy" => v})
       when v in [true, false, nil],
       do: errors

  defp validate_email_copy(errors, %{"notifications.email_copy" => _v}),
    do: [{:settings, "notifications.email_copy must be true or false"} | errors]

  defp validate_email_copy(errors, _settings), do: errors

  # T-2592 (pilot gap G4): the tenant's own OUTBOUND SEND CAP. A tenant may
  # LOWER the platform ceiling by writing the setting; it may never raise it
  # above the ceiling (the cap is a cost guard of the platform, not a tenant
  # preference), so a value above the ceiling is refused at write time rather
  # than silently ignored at read time.
  defp validate_outbound_caps(errors, settings) do
    errors
    |> validate_outbound_cap(settings, "notifications.outbound_cap_per_hour", :per_hour)
    |> validate_outbound_cap(settings, "notifications.outbound_cap_per_day", :per_day)
  end

  defp validate_outbound_cap(errors, settings, key, ceiling_key) do
    ceiling = outbound_cap_ceiling()[ceiling_key]

    case Map.get(settings, key) do
      nil ->
        errors

      value ->
        if is_integer(value) and value > 0 and value <= ceiling do
          errors
        else
          [
            {:settings, "#{key} must be a whole number of sends between 1 and #{ceiling}"}
            | errors
          ]
        end
    end
  end

  # T-4605 (slice S8 of `docs/bp/stock/conclusions.md` section 6): how many days before the end
  # of a customs conclusion the warning goes out. nil clears the key (absent reads as 30).
  defp validate_conclusion_warning_days(errors, %{"stock.conclusion_warning_days" => nil}),
    do: errors

  defp validate_conclusion_warning_days(errors, %{"stock.conclusion_warning_days" => v}) do
    if is_integer(v) and v in 1..365 do
      errors
    else
      [{:settings, "stock.conclusion_warning_days must be a whole number from 1 to 365"} | errors]
    end
  end

  defp validate_conclusion_warning_days(errors, _settings), do: errors

  # T-4605 (slice S8): the users of the company that are warned. nil or an empty list clears the
  # key (absent or empty = nobody is warned). A user id is a UUID: the bound is checked on the
  # BYTES first, so a long string never reaches the parser (SF-01).
  defp validate_conclusion_warning_user_ids(
         errors,
         %{"stock.conclusion_warning_user_ids" => nil}
       ),
       do: errors

  defp validate_conclusion_warning_user_ids(errors, %{"stock.conclusion_warning_user_ids" => v}) do
    cond do
      not is_list(v) ->
        [{:settings, "stock.conclusion_warning_user_ids must be a list of user ids"} | errors]

      length(v) > Letflow.Identity.TenantSettings.max_conclusion_warning_user_ids() ->
        [
          {:settings,
           "stock.conclusion_warning_user_ids must hold at most #{Letflow.Identity.TenantSettings.max_conclusion_warning_user_ids()} user ids"}
          | errors
        ]

      not Enum.all?(v, &conclusion_warning_user_id?/1) ->
        [{:settings, "stock.conclusion_warning_user_ids must hold user ids (UUIDs)"} | errors]

      Enum.uniq(v) != v ->
        [{:settings, "stock.conclusion_warning_user_ids must not repeat a user id"} | errors]

      true ->
        errors
    end
  end

  defp validate_conclusion_warning_user_ids(errors, _settings), do: errors

  defp conclusion_warning_user_id?(id) when is_binary(id) and byte_size(id) == 36 do
    match?({:ok, _}, Ecto.UUID.cast(id))
  end

  defp conclusion_warning_user_id?(_id), do: false

  # T-4820: the module settings that moved from the module row to the tenant settings. nil clears
  # the key (the reader then falls back to the legacy module-row value, then to the default).
  defp validate_module_settings_moved(errors, settings) do
    errors
    |> check_moved(
      "assets.count_signer_role",
      settings,
      fn v ->
        is_binary(v) and byte_size(v) <= 512 and String.length(v) in 1..128
      end,
      "a role name of 1 to 128 characters"
    )
    |> check_moved(
      "assets.count_freeze_limit_minutes",
      settings,
      fn v ->
        is_integer(v) and v in 1..5760
      end,
      "a whole number from 1 to 5760"
    )
    |> check_moved(
      "assets.expiry_lead_days",
      settings,
      fn v ->
        is_integer(v) and v in 1..3650
      end,
      "a whole number from 1 to 3650"
    )
    |> check_moved(
      "hr.unlinked_kinds",
      settings,
      fn v ->
        is_list(v) and length(v) <= 50 and
          Enum.all?(
            v,
            &(is_binary(&1) and byte_size(&1) <= 64 and &1 =~ ~r/\A[a-z][a-z0-9_]*\z/ and
                &1 != "cancellation")
          ) and
          Enum.uniq(v) == v
      end,
      "a list of distinct order kind names (not cancellation); unknown kinds are dropped when read"
    )
  end

  defp check_moved(errors, key, settings, valid?, what) do
    case settings do
      %{^key => nil} ->
        errors

      %{^key => v} ->
        if valid?.(v), do: errors, else: [{:settings, "#{key} must be #{what}"} | errors]

      _ ->
        errors
    end
  end

  @doc """
  The platform CEILING of the tenant's outbound send cap (T-2592, pilot gap G4):
  the most sends a tenant may make on one channel in an hour and in a day. A
  tenant may lower its own cap with the `notifications.outbound_cap_per_hour` and
  `notifications.outbound_cap_per_day` settings; it may never raise it above this
  ceiling.

  The ceiling lives with the settings that may not pass it, so the write side and
  the read side (`outbound_caps/1`) share one number.
  """
  @spec outbound_cap_ceiling() :: %{per_hour: pos_integer(), per_day: pos_integer()}
  def outbound_cap_ceiling do
    env = Application.get_env(:letflow, :outbound_caps, [])

    %{
      per_hour: positive_or(Keyword.get(env, :per_hour), @outbound_cap_per_hour),
      per_day: positive_or(Keyword.get(env, :per_day), @outbound_cap_per_day)
    }
  end

  defp positive_or(value, _default) when is_integer(value) and value > 0, do: value
  defp positive_or(_value, default), do: default

  @doc """
  Parses the platform cap override of one environment variable (T-3259).

  Unset or empty gives `{:ok, nil}` (the default stays); a positive integer gives
  `{:ok, n}`; anything else (zero, negative, text, a trailing character) gives
  `{:error, message}` naming the variable and never the value (INV-4). The
  release calls this at boot and refuses to start on an error.
  """
  @spec parse_outbound_cap_env(String.t(), String.t() | nil) ::
          {:ok, pos_integer() | nil} | {:error, String.t()}
  def parse_outbound_cap_env(_name, value) when value in [nil, ""], do: {:ok, nil}

  def parse_outbound_cap_env(name, value) when is_binary(value) do
    case Integer.parse(value) do
      {n, ""} when n > 0 ->
        {:ok, n}

      _other ->
        {:error,
         "environment variable #{name} must be a positive integer. The value is not echoed."}
    end
  end

  @doc """
  The caps a tenant's settings ask for, each clamped to the platform ceiling.

  An absent, malformed or too-large value falls back to the ceiling: a tenant
  cannot raise the platform's cost guard by writing a setting.
  """
  @spec outbound_caps(map() | nil) :: {pos_integer(), pos_integer()}
  def outbound_caps(settings) when is_map(settings) do
    ceiling = outbound_cap_ceiling()

    {clamp_cap(Map.get(settings, "notifications.outbound_cap_per_hour"), ceiling.per_hour),
     clamp_cap(Map.get(settings, "notifications.outbound_cap_per_day"), ceiling.per_day)}
  end

  def outbound_caps(_settings) do
    ceiling = outbound_cap_ceiling()
    {ceiling.per_hour, ceiling.per_day}
  end

  defp clamp_cap(value, ceiling) when is_integer(value) and value > 0 and value <= ceiling,
    do: value

  defp clamp_cap(_value, ceiling), do: ceiling

  # T-1640: the optional fleet-rollout window; nil or absent = any time. No value is echoed.
  defp validate_module_upgrade_window(errors, %{"module_upgrade.window" => nil}), do: errors

  defp validate_module_upgrade_window(errors, %{"module_upgrade.window" => v}) do
    case v do
      %{"start" => s, "end" => e} = map
      when map_size(map) == 2 and is_binary(s) and is_binary(e) and s != e ->
        if hhmm?(s) and hhmm?(e),
          do: errors,
          else: [window_error() | errors]

      _other ->
        [window_error() | errors]
    end
  end

  defp validate_module_upgrade_window(errors, _settings), do: errors

  defp hhmm?(v), do: Regex.match?(~r/\A([01]\d|2[0-3]):[0-5]\d\z/, v)

  defp window_error,
    do:
      {:settings, "module_upgrade.window must be {start, end} as HH:MM, start different from end"}

  @signatory_max_length 100

  defp validate_signatory_name(errors, %{"signatory_name" => v}),
    do: validate_signatory_value(errors, "signatory_name", v)

  defp validate_signatory_name(errors, _settings), do: errors

  defp validate_signatory_title(errors, %{"signatory_title" => v}),
    do: validate_signatory_value(errors, "signatory_title", v)

  defp validate_signatory_title(errors, _settings), do: errors

  defp validate_signatory_value(errors, _key, nil), do: errors

  defp validate_signatory_value(errors, key, value) do
    if is_binary(value) and String.valid?(value) and String.trim(value) != "" and
         String.length(value) <= @signatory_max_length and
         not String.match?(value, ~r/[\x00-\x1F\x7F]/) do
      errors
    else
      [
        {:settings,
         "#{key} must be a non-empty string of at most #{@signatory_max_length} characters without control characters"}
        | errors
      ]
    end
  end

  @app_name_max_length 100

  defp validate_app_name(errors, %{"app_name" => app_name}) do
    cond do
      not is_binary(app_name) or app_name == "" ->
        [
          {:settings,
           "app_name must be a non-empty string of at most #{@app_name_max_length} characters"}
          | errors
        ]

      String.length(app_name) > @app_name_max_length ->
        [
          {:settings,
           "app_name must be a non-empty string of at most #{@app_name_max_length} characters"}
          | errors
        ]

      true ->
        errors
    end
  end

  defp validate_app_name(errors, _settings), do: errors

  defp validate_logo_url(errors, %{"logo_url" => nil}), do: errors

  defp validate_logo_url(errors, %{"logo_url" => logo_url}) do
    valid? =
      is_binary(logo_url) and
        case URI.parse(logo_url) do
          %URI{scheme: scheme, host: host} when scheme in ["http", "https"] and is_binary(host) ->
            true

          _other ->
            false
        end

    if valid? do
      errors
    else
      [{:settings, "logo_url must be an absolute http(s) URL"} | errors]
    end
  end

  defp validate_logo_url(errors, _settings), do: errors

  @brand_colors_allowed_keys ~w(primary secondary)
  @hex_color_regex ~r/^#[0-9A-Fa-f]{6}\z/

  # REQ-382 §2.6 — the two `tokens.css` reference background surfaces
  # `brand_colors.primary` renders as interactive/link text against
  # (`--surface-page`/`--surface-card`). Typed once here rather than parsed
  # live from `tokens.css` (no CSS-parsing mechanism exists in this Elixir
  # codebase, and building one for two literals would be disproportionate) —
  # if `tokens.css`'s values ever change, these two literals must be updated
  # in lockstep; there is no automated check tying them together today (see
  # design doc §2.6, flagged as an open question for a future drift-detecting
  # test, out of this requirement's own scope).
  @surface_page_hex "#F8F9FA"
  @surface_card_hex "#FFFFFF"

  @doc """
  The closed `brand_colors` sub-key vocabulary (REQ-382) — exposes
  `@brand_colors_allowed_keys` so a caller (`Letflow.Routers.TenantSettings`)
  can partition a raw `brand_colors` map into recognized/rejected sub-keys
  using the exact same list `validate_brand_colors/2` itself enforces.
  """
  @spec brand_colors_allowed_keys() :: [String.t()]
  def brand_colors_allowed_keys, do: @brand_colors_allowed_keys

  defp validate_brand_colors(errors, %{"brand_colors" => brand_colors})
       when is_map(brand_colors) do
    unrecognized_key =
      brand_colors
      |> Map.keys()
      |> Enum.find(fn key -> key not in @brand_colors_allowed_keys end)

    cond do
      unrecognized_key != nil ->
        [{:settings, "unrecognized brand_colors key: #{inspect(unrecognized_key)}"} | errors]

      true ->
        Enum.reduce(brand_colors, errors, fn {key, value}, acc ->
          cond do
            not (is_binary(value) and Regex.match?(@hex_color_regex, value)) ->
              [{:settings, "brand_colors.#{key} must be a 6-digit hex color (#RRGGBB)"} | acc]

            not ColorContrast.meets_wcag_aa_normal_text?(value, @surface_page_hex) or
                not ColorContrast.meets_wcag_aa_normal_text?(value, @surface_card_hex) ->
              [{:settings, brand_colors_contrast_error(key, value)} | acc]

            true ->
              acc
          end
        end)
    end
  end

  defp validate_brand_colors(errors, %{"brand_colors" => _not_a_map}) do
    [{:settings, "brand_colors must be a map"} | errors]
  end

  defp validate_brand_colors(errors, _settings), do: errors

  # REQ-382 §2.4 — plain-language, verbatim-surfaceable error naming the
  # threshold, both computed ratios, and which reference background(s)
  # failed, so the caller isn't left guessing how close the submitted color
  # came to passing.
  defp brand_colors_contrast_error(key, value) do
    page_ratio = Float.round(ColorContrast.contrast_ratio(value, @surface_page_hex), 2)
    card_ratio = Float.round(ColorContrast.contrast_ratio(value, @surface_card_hex), 2)
    min_ratio = ColorContrast.aa_normal_text_min_ratio()

    "brand_colors.#{key} (#{value}) does not meet the WCAG AA contrast minimum " <>
      "(#{min_ratio}:1) against the page/card background; computed contrast ratio is " <>
      "#{page_ratio}:1 against #{@surface_page_hex} (page) and #{card_ratio}:1 against " <>
      "#{@surface_card_hex} (card)"
  end

  @locale_regex ~r/^[a-z]{2,3}(-[A-Z]{2})?\z/

  defp validate_locales_and_default_locale(errors, settings) do
    errors
    |> validate_locales(settings)
    |> validate_default_locale(settings)
  end

  defp validate_locales(errors, %{"locales" => locales}) do
    valid? =
      is_list(locales) and locales != [] and
        Enum.all?(locales, fn locale ->
          is_binary(locale) and Regex.match?(@locale_regex, locale)
        end)

    if valid? do
      errors
    else
      [{:settings, "locales must be a non-empty list of locale codes"} | errors]
    end
  end

  defp validate_locales(errors, _settings), do: errors

  defp validate_default_locale(errors, %{"default_locale" => default_locale} = settings) do
    shape_valid? = is_binary(default_locale) and Regex.match?(@locale_regex, default_locale)

    cond do
      not shape_valid? ->
        [{:settings, "default_locale must be one of the supplied locales"} | errors]

      Map.has_key?(settings, "locales") and is_list(settings["locales"]) and
          default_locale not in settings["locales"] ->
        [{:settings, "default_locale must be one of the supplied locales"} | errors]

      true ->
        errors
    end
  end

  defp validate_default_locale(errors, _settings), do: errors

  defp validate_default_tenant_pinning(changeset) do
    if get_field(changeset, :slug) == @default_tenant_slug do
      validate_change(changeset, :idp_realm_id, fn :idp_realm_id, idp_realm_id ->
        if idp_realm_id == @default_tenant_slug do
          []
        else
          [idp_realm_id: "must equal \"#{@default_tenant_slug}\" for the default tenant"]
        end
      end)
      |> validate_required([:idp_realm_id])
    else
      changeset
    end
  end

  defp validate_idp_realm_id_required(changeset, :enabled) do
    if get_field(changeset, :slug) == @default_tenant_slug do
      changeset
    else
      validate_required(changeset, [:idp_realm_id])
    end
  end

  defp validate_idp_realm_id_required(changeset, :disabled), do: changeset
end
