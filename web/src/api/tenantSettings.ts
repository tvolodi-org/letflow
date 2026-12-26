/** REQ-383 — tenant self-service settings API client.
 *
 * Wraps `PATCH /api/v1/tenant/settings` (REQ-382,
 * `lib/letflow/routers/tenant_settings.ex`). Unlike `tenants.ts`, this
 * endpoint has NO target-tenant path parameter — it always patches the
 * caller's own tenant (`conn.assigns.auth_context.tenant_id`). Kept as its
 * own module rather than added to `tenants.ts`, whose whole surface is
 * slug-addressed per-tenant-registry operations (design doc §1/§3.3).
 *
 * This screen sends exactly one shape and nothing else:
 * `{ brand_colors: { primary } }` — flat, matching
 * `lib/letflow/routers/tenant_settings.ex`'s `partition_top_level/1`, which
 * partitions the request body's TOP-LEVEL keys against
 * `TenantSettings.allowed_keys/0`. There is no `settings` wrapper key in the
 * router's real contract (see `test/letflow/routers/tenant_settings_test.exs`,
 * whose every dispatch uses this flat shape). A previous version of this
 * comment and client asserted a wrapped `{ settings: { brand_colors: {...} } }`
 * shape was correct; that was wrong (ISS-0887) — the router treated
 * `"settings"` as an unrecognized top-level key, silently no-op'd, and
 * returned 200 without persisting anything.
 */
import { client } from './client'

export interface TenantSettingsPatchBody {
  brand_colors: {
    primary: string // "#RRGGBB" — the only key this screen ever sends
  }
}

export interface TenantSettingsPatchResponse {
  tenant_id: string
  settings: Record<string, unknown> // full merged settings map (REQ-382 §3 step 9b)
}

/** T-2403 — `GET /api/v1/tenant/settings`: the effective company name (null when never set) and time zone.
 *  T-4605 — the two keys of the stock conclusion warning: the window in days (30 when the company
 *  set none) and the users of the company that are warned (empty = nobody). */
export interface TenantSettingsAnswer {
  tenant_id: string
  app_name: string | null
  timezone: string
  /** REQ-943 part 7 — the country code of the company: read-only, set when the company is created. */
  country: string
  'stock.conclusion_warning_days': number
  'stock.conclusion_warning_user_ids': string[]
  /** T-4820 — the module settings that moved from the module row; null = never set at tenant level. */
  'assets.count_signer_role'?: string | null
  'assets.count_freeze_limit_minutes'?: number | null
  'assets.expiry_lead_days'?: number | null
  'hr.unlinked_kinds'?: string[] | null
}

export const tenantSettingsApi = {
  get: () => client.get<TenantSettingsAnswer>('/api/v1/tenant/settings'),
  /** T-2403 — company name and time zone through the same PATCH (flat top-level keys). */
  patchCompany: (body: { app_name: string; timezone: string }) =>
    client.patch<TenantSettingsPatchResponse>('/api/v1/tenant/settings', body),
  patchBrandColorPrimary: (primary: string) =>
    client.patch<TenantSettingsPatchResponse>('/api/v1/tenant/settings', {
      brand_colors: { primary },
    } satisfies TenantSettingsPatchBody),
  /** T-1391 — the tenant default of the document-form layout (flat top-level key, like the colour). */
  patchDocumentLayoutDefault: (layout: string) =>
    client.patch<TenantSettingsPatchResponse>('/api/v1/tenant/settings', { 'ui.document_layout_default': layout }),
  /** T-4605 — the warning window of the stock conclusion register and the users that are warned
   *  (flat top-level keys, like the colour and the layout). */
  patchConclusionWarnings: (body: {
    'stock.conclusion_warning_days': number
    'stock.conclusion_warning_user_ids': string[]
  }) => client.patch<TenantSettingsPatchResponse>('/api/v1/tenant/settings', body),
  /** T-4820 — the module settings that moved here (flat keys; null clears a key). */
  patchModuleSettings: (body: {
    'assets.count_signer_role': string | null
    'assets.count_freeze_limit_minutes': number | null
    'assets.expiry_lead_days': number | null
    'hr.unlinked_kinds': string[] | null
  }) => client.patch<TenantSettingsPatchResponse>('/api/v1/tenant/settings', body),
}
