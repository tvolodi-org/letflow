/** T-3298 (START-2b) — the side menu entries built from `GET /definitions/startable`: one per process the server
 *  returns (it hides what the caller may not start). The entry's group key picks the menu group; a key the menu does
 *  not know goes to Work, and so does "platform" outside the platform tenant. Presentation only. */
import type { StartableEntry } from '@/api/definitions'
import { P } from '@/auth/access'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import type { NavGroup, NavItem } from './navVisibility'

export function startPath(name: string): string {
  return `/start/${encodeURIComponent(name)}`
}

/** T-3300: the router state a click on a start entry carries. It is what asks the start page to start the process;
 *  the address alone starts nothing. */
export const START_REQUEST = { start: true } as const

export function isStartRequest(state: unknown): boolean {
  return (state as { start?: unknown } | null)?.start === true
}

/** The state of a side menu link: only a start entry carries one. */
export function navLinkState(to: string): typeof START_REQUEST | undefined {
  return to.startsWith('/start/') ? START_REQUEST : undefined
}

/** T-3403 (START-5b): the process whose server-driven menu entry replaces the static "Register Tenant" nav item.
 *  The definition v4 of `platform.register_tenant` carries the `entry` attribute; the server lists it in
 *  `GET /definitions/startable` when the caller may start it, and the menu shows it instead of the static item. */
export const REGISTER_TENANT_PROCESS = 'platform.register_tenant'

/** The static nav item the server-driven entry replaces (T-3403). */
export const REGISTER_TENANT_NAV_ITEM = '/admin/onboarding/new'

/** Does the server's menu carry the register-tenant entry (T-3403)? A list that could not be read (undefined)
 *  or one that does not carry it answers false: the caller then keeps the old page and the old nav item
 *  (fail safe -- the switch that seeds the entry is off by default). */
export function hasRegisterTenantEntry(rows: unknown): boolean {
  if (!Array.isArray(rows)) return false
  return rows.some((row) => (row as { name?: unknown } | null | undefined)?.name === REGISTER_TENANT_PROCESS)
}

function menuGroup(key: string, isPlatformTenant: boolean): NavGroup {
  if (key === 'platform') return isPlatformTenant ? 'platform' : 'work'
  return key === 'tenant_admin' || key === 'tenant-admin' ? 'tenantAdmin' : 'work'
}

function isEntry(row: unknown): row is StartableEntry {
  const e = row as Partial<StartableEntry> | null | undefined
  return (
    typeof e?.name === 'string' &&
    typeof e.group === 'string' &&
    (['en', 'ru', 'kk'] as const).every((l) => typeof e.label?.[l] === 'string')
  )
}

/** Rows without a name, a group and the three labels are dropped. */
export function startableNavItems(rows: unknown, locale: UiLocale, isPlatformTenant: boolean): NavItem[] {
  if (!Array.isArray(rows)) return []
  return rows.filter(isEntry).map((e) => ({
    to: startPath(e.name),
    label: e.label[locale],
    group: menuGroup(e.group, isPlatformTenant),
    permission: P.InstancesStart,
  }))
}
