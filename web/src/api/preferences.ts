/** (T-1431 adds the typed `ui.layout` key below; the server sanitizes it, see `Letflow.UserPreferences.sanitize_layout/1`.)
 *  Preferences API — `GET/PUT /api/v1/me/preferences` (T-1389). GET answers `{ preferences, effective,
 *  tenant_defaults }`; PUT takes `{ preferences: { key: value | null } }` and merges (`null` resets a key).
 *  T-5759: the e-mail copy of the bell rides along — the user's own `notifications.email` in `effective`
 *  and the company switch `notifications.email_copy` in `tenant_defaults`.
 *  No tenant id is sent: the route takes the tenant from the auth context (INV-10). */
import { client } from './client'
import { emptyLayout, parseLayoutJson } from '@/lib/layoutPrefs'

export const DOCUMENT_LAYOUT_KEY = 'ui.document_layout'
export const DOCUMENT_LAYOUT_DEFAULT_KEY = 'ui.document_layout_default'
/** T-5759: the user's own switch of the e-mail copy of the bell ("on" | "off"). */
export const NOTIFICATIONS_EMAIL_KEY = 'notifications.email'
/** T-5759: the company switch of the e-mail channel (a boolean of the tenant settings). */
export const EMAIL_COPY_TENANT_KEY = 'notifications.email_copy'

export interface PreferencesAnswer {
  preferences: Record<string, unknown>
  effective: Record<string, unknown>
  tenant_defaults: Record<string, unknown>
}

export const UI_LAYOUT_KEY = 'ui.layout' as const

export interface UiLayout {
  v: 1
  shell: { sidenav: { collapsed?: boolean; w?: number } }
  screens: Record<
    string,
    {
      panes?: Record<string, (number | null)[]>
      collapsed?: Record<string, number[]>
      cols?: Record<string, Record<string, number>>
      /** T-1448: the remembered entry mode of the lines editor on this screen. */
      linesMode?: 'grid' | 'form'
    }
  >
}

export function emptyUiLayout(): UiLayout {
  return emptyLayout()
}

/** Tolerant parse of the stored value: anything that is not a JSON object string gives the empty layout; the
 *  rest is sanitized with the twin of the server rules (`lib/layoutPrefs.ts`). */
export function parseUiLayout(raw: unknown): UiLayout {
  return parseLayoutJson(raw)
}

export function serializeUiLayout(layout: UiLayout): string {
  return JSON.stringify(layout)
}

export const preferencesApi = {
  get: () => client.get<PreferencesAnswer>('/api/v1/me/preferences'),
  put: (preferences: Record<string, unknown>) => client.put<PreferencesAnswer>('/api/v1/me/preferences', { preferences }),
}

/** T-5759: the effective e-mail copy of the bell of the caller — "on" unless the server says "off". */
export function emailCopyFromAnswer(data: unknown): 'on' | 'off' {
  const map = (data as Record<string, unknown> | null | undefined)?.effective
  const value = map && typeof map === 'object' ? (map as Record<string, unknown>)[NOTIFICATIONS_EMAIL_KEY] : undefined
  return value === 'off' ? 'off' : 'on'
}

/** T-5759: true when the company has the e-mail channel on (`notifications.email_copy` is true). */
export function companyEmailCopyOn(data: unknown): boolean {
  const map = (data as Record<string, unknown> | null | undefined)?.tenant_defaults
  const value = map && typeof map === 'object' ? (map as Record<string, unknown>)[EMAIL_COPY_TENANT_KEY] : undefined
  return value === true
}
