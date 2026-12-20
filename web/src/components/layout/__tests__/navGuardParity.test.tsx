// @vitest-environment jsdom
/**
 * T-1522 / D-114(1) N10: a nav entry declares the permission its page needs, and the page's own route guard
 * (RequirePermission) must name the same permission: one source, next to the route, machine-checked.
 * Entries whose page has no RequirePermission are listed in NO_GUARD; the server refuses those calls itself.
 */
import { isValidElement, type ReactElement, type ReactNode } from 'react'
import type { RouteObject } from 'react-router-dom'
import { describe, expect, it } from 'vitest'
import { RequirePermission } from '@/auth/access'
import { appRoutes } from '@/router'
import { ALL_BASELINE_ITEMS } from '@/test-utils/menuBaseline'
import { NAV_ITEMS } from '../AppShell'
import { startableNavItems } from '../startableNav'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { navMessages } from '../navMessages'
import { definitionsMessages } from '@/pages/definitions/definitionsMessages'

interface Guard {
  permission: string
  /** The second permission the guard accepts (T-4699: the HR order register also opens for the director's read). */
  orPermission?: string
  platformOnly: boolean
}

function findGuard(node: ReactNode): Guard | null {
  if (!isValidElement(node)) return null
  const el = node as ReactElement<{ permission?: string; orPermission?: string; platformOnly?: boolean; children?: ReactNode }>
  if (el.type === RequirePermission) return {
      permission: String(el.props.permission),
      orPermission: el.props.orPermission == null ? undefined : String(el.props.orPermission),
      platformOnly: !!el.props.platformOnly,
    }
  return findGuard(el.props.children)
}

/** Flat map (an index route is registered under its parent's path): full path -> guard (null when the page has none). Pathless wrappers (ModuleGuard) add no segment. */
function collect(routes: RouteObject[], prefix: string, out: Map<string, Guard | null>) {
  for (const r of routes) {
    const here = r.path ? `${prefix}/${r.path}`.replace(/\/+/g, '/') : prefix
    if ((r.path || r.index) && (r.element || r.Component || r.lazy)) out.set(here, findGuard(r.element))
    if (r.children) collect(r.children, here, out)
  }
}

const guards = new Map<string, Guard | null>()
collect(appRoutes, '', guards)

/** Entries whose route has no RequirePermission (the server enforces the entry's permission on the page's calls). */
const NO_GUARD = new Set([
  '/instances', '/tasks', '/definitions', '/admin/metrics', '/solution-packs', '/admin/module-lifecycle',
  '/exam', '/admin/questions',
  // T-4555 (owner D-276 point 1): the employee cards of the Chief HR Officer are NOT in this list any more.
  // The HR permission is a permission of a ROLE, and the access list of the SPA (`GET /me/access`) carries it
  // (the request edge loads the tenant's grant overlay), so the employee routes carry `RequirePermission`
  // like the order routes -- the rule of the per-user officer list is gone.
  // T-4414 (HR slice H6, row H6-4): the month timesheet is NOT in this list either -- it carries
  // `RequirePermission` with the same atom (`HrAccess`) for the same reason.
])

const entries = [
  ...NAV_ITEMS.map((n) => ({ to: n.to, permission: String(n.permission), platformOnly: !!n.platformOnly })),
  ...ALL_BASELINE_ITEMS.map((n) => ({ to: n.to, permission: n.permission, platformOnly: false })),
]

describe('N10 nav entry permission equals its route guard', () => {
  it.each(entries.map((e) => [e.to, e] as const))('%s', (to, e) => {
    // a nav entry may carry a query (T-4699): the route is the path before it
    const path = to.split('?')[0]
    const guard = guards.get(path)
    if (guard === undefined) throw new Error(`no route object found for nav entry ${to}`)
    if (guard === null) {
      expect(NO_GUARD.has(path), `${to} has no RequirePermission and is not listed in NO_GUARD`).toBe(true)
      return
    }
    expect(NO_GUARD.has(path), `${to} has a guard now: remove it from NO_GUARD`).toBe(false)
    expect([guard.permission, guard.orPermission]).toContain(e.permission)
    expect(guard.platformOnly).toBe(e.platformOnly)
  })
})

it('T-3298 a startable process entry (built from the server list) carries the permission of its page guard', () => {
  const row = { name: 'leave_request', group: 'work', label: { en: 'Leave', ru: 'Отпуск', kk: 'Демалыс' } }
  for (const item of startableNavItems([row], 'en', false)) {
    expect(item.to).toBe('/start/leave_request')
    expect(guards.get('/start/:name')).toEqual({ permission: item.permission, platformOnly: false })
  }
  expect(startableNavItems([row], 'en', false)).toHaveLength(1)
})

it('T2012 every page is in the menu or has a documented exception', () => {
  const doc = readFileSync(resolve(__dirname, '../../../../../docs/design-system/navigation-exceptions.md'), 'utf8')
  const exceptions = new Set([...doc.matchAll(/^\| `([^`]+)` \| .+ \|$/gm)].map(m => m[1]))
  const menu = new Set(entries.map(e => e.to.split('?')[0]))
  const pages = [...guards.keys()].filter(p => !menu.has(p)).sort()
  expect(pages.filter(p => !exceptions.has(p)), 'Pages missing a menu entry or documented exception').toEqual([])
  expect([...exceptions].filter(p => !guards.has(p)), 'Remove stale exceptions').toEqual([])
})

it.each(['en', 'ru', 'kk'] as const)('T2012 the %s admin guide explains process editing and publishing', locale => {
  const guide = readFileSync(resolve(__dirname, `../../../../../docs/guides/tenant-admin/${locale}.md`), 'utf8')
  expect(guide).toContain('## 10.')
  expect(guide).toContain(navMessages[locale].items['/definitions'])
  expect(guide).toContain(definitionsMessages[locale].publish)
  expect(guide).toContain('DefinitionsRead')
  expect(guide).toContain('DefinitionsWrite')
})
