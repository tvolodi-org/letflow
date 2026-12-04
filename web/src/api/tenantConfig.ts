/** T-3814 — company logo and configuration bundle client (BP-TENANT-ADMIN-17, 18).
 *  `PUT|DELETE /api/v1/tenant/logo` (REQ-590) and `GET /api/v1/tenant/config-bundle`,
 *  `POST /api/v1/tenant/config-bundle/import` (REQ-552). No tenant identifier in any path or body:
 *  the server takes the tenant from the token. */
import { client } from './client'

export const LOGO_TYPES = ['image/png', 'image/jpeg', 'image/webp'] as const
/** Mirrors the server's logo limit (`@request_too_large_logo_bytes` in ApiPipeline). */
export const LOGO_MAX_BYTES = 524_288
/** A bundle is settings text; a file past this is not one (the server bounds it again). */
export const BUNDLE_MAX_BYTES = 1_048_576

export interface LogoAnswer {
  content_type: string
  byte_size: number
  content_hash: string
  updated_at: string
}

export interface BundleImportCounts {
  tenant_settings_changed: number
  modules_changed: number
  modules_unchanged: number
  label_overrides_changed: number
  label_overrides_unchanged: number
  notification_templates_changed: number
  notification_templates_unchanged: number
}

export const tenantConfigApi = {
  putLogo: (file: Blob, contentType: string) => client.putRaw<LogoAnswer>('/api/v1/tenant/logo', file, contentType),
  deleteLogo: () => client.delete<{ deleted: boolean }>('/api/v1/tenant/logo'),
  exportBundle: () => client.get<Record<string, unknown>>('/api/v1/tenant/config-bundle'),
  importBundle: (bundle: Record<string, unknown>) =>
    client.post<BundleImportCounts>('/api/v1/tenant/config-bundle/import', bundle),
}
