// @vitest-environment jsdom
/**
 * AppShell navigation from a mocked GET /me/access (REQ-450 slices 1 and 2b): entries per role and
 * the three sidebar groups (Work, Company administration, Platform) for each of the eight roles.
 */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { AccessStateProvider } from '../AccessContext'
import { accessState, ACCESS_FIXTURES, ERROR_STATE, LOADING_STATE, type AccessFixtureName } from '../fixtures'
import type { AccessState } from '../types'
expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', () => ({ useQuery: vi.fn(() => ({ data: undefined })) }))
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({
    session: {
      token: 'tok',
      display_name: 'Test User',
      loginSource: null,
      tenant_slug: 'fixture-co',
      tenant_display_name: 'Fixture Co',
      tenant_id: 'tid-fixture-co',
      tenant_type: 'production',
    },
    logout: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  }),
}))
vi.mock('@/hooks/useInstalledModules', () => ({ useInstalledModules: () => ({ data: [] }) }))
vi.mock('@/api/client', () => ({ client: { get: vi.fn(() => Promise.resolve({ items: [] })) } }))

import { AppShell } from '@/components/layout/AppShell'

afterEach(cleanup)

// T-4513: Promotion Reviews and DLQ are tools of the platform (owner, 12 Dec 2026), so they sit in the
// Platform group and a company tenant does not see them.
const PLATFORM_ENTRIES = ['Tenants', 'Register Tenant', 'Services', 'Health', 'Platform Migrations', 'Event Retention', 'Promotion Reviews', 'DLQ']
const ADMIN_ENTRIES = ['Users', 'Groups', 'Tokens', 'Webhooks', 'Audit', 'Metrics', 'Business processes', 'Running processes', 'My Tasks']

function renderShell(state: AccessState) {
  return render(
    <MemoryRouter initialEntries={['/instances']}>
      <AccessStateProvider state={state}>
        <AppShell />
      </AccessStateProvider>
    </MemoryRouter>,
  )
}

function navLabels(): string[] {
  openBranches()
  // The skip link (REQ-608) is not a nav entry. REQ-957: the top-bar My reports (REQ-872) and My settings
  // (T-1391) icon links are gone from the top bar; they are items of the menu of the person now, and the
  // menu is closed while the nav is read.
  return screen
    .queryAllByRole('link')
    .filter(a => a.getAttribute('href') !== '#main-content')
    .map(a => a.textContent ?? '')
}

/** REQ-945: the entries of Company administration sit in branches, and a closed branch draws no links. Open every
 *  branch of the menu before reading the links (the pattern of the walk of the roles). */
function openBranches(): void {
  for (;;) {
    const closed = screen.getByRole('navigation', { name: 'Main' }).querySelector('.lf-sidenav__branch[aria-expanded="false"]')
    if (closed == null) break
    fireEvent.click(closed)
  }
}

describe('AppShell nav from /me/access', () => {
  it('tenant admin (not the platform tenant): admin entries, no platform entries', () => {
    renderShell(accessState('tenantAdmin'))
    const labels = navLabels()
    for (const l of ADMIN_ENTRIES) expect(labels).toContain(l)
    for (const l of PLATFORM_ENTRIES) expect(labels).not.toContain(l)
  })

  it('platform admin: platform entries are shown too', () => {
    renderShell(accessState('platformAdmin'))
    const labels = navLabels()
    for (const l of [...ADMIN_ENTRIES, ...PLATFORM_ENTRIES]) expect(labels).toContain(l)
  })

  it('auditor: read entries only', () => {
    renderShell(accessState('auditor'))
    const labels = navLabels()
    expect(labels).toContain('Audit')
    expect(labels).toContain('Metrics')
    for (const l of ['Users', 'Groups', 'Tokens', 'Webhooks', 'Promotion Reviews', ...PLATFORM_ENTRIES]) expect(labels).not.toContain(l)
  })

  it('task worker: no admin entries', () => {
    renderShell(accessState('taskWorker'))
    const labels = navLabels()
    expect(labels).toContain('My Tasks')
    for (const l of ['Users', 'Groups', 'Tokens', 'Webhooks', 'Promotion Reviews', 'Audit', ...PLATFORM_ENTRIES]) {
      expect(labels).not.toContain(l)
    }
  })

  it('storekeeper: stock-side entries only, none of the tenant administration entries', () => {
    renderShell(accessState('storekeeper'))
    const labels = navLabels()
    expect(labels).toContain('My Tasks')
    for (const l of ['Users', 'Groups', 'Tokens', 'Webhooks', 'Promotion Reviews', 'Audit', 'Business processes', 'Running processes', ...PLATFORM_ENTRIES]) {
      expect(labels).not.toContain(l)
    }
  })

  it.each([
    ['loading', LOADING_STATE],
    ['error', ERROR_STATE],
  ])('while /me/access is %s no nav entry renders, but the shell chrome does', (_name, state) => {
    renderShell(state)
    expect(navLabels()).toEqual([])
    expect(screen.getByTestId('user-menu-trigger')).toBeInTheDocument()
    // REQ-957: the role line is the line of the header of the menu of the person, and it is absent
    // while the access answer is not ready.
    fireEvent.click(screen.getByTestId('user-menu-trigger'))
    expect(screen.queryByTestId('user-menu-roles')).toBeNull()
  })
})

function groupLabels(): string[] {
  return screen.queryAllByRole('group').map(g => g.getAttribute('aria-label') ?? '')
}

function linksIn(group: string): string[] {
  openBranches()
  return Array.from(screen.getByRole('group', { name: group }).querySelectorAll('a')).map(a => a.textContent ?? '')
}

// Expected sidebar groups for each fixture role (the grant matrix in fixtures.ts decides).
const WORK = 'Work'
const TENANT_ADMIN = 'Company administration'
const PLATFORM = 'Platform'
const GROUPS_BY_ROLE: Record<AccessFixtureName, string[]> = {
  platformAdmin: [WORK, TENANT_ADMIN, PLATFORM],
  tenantAdmin: [WORK, TENANT_ADMIN],
  designer: [WORK],
  operator: [WORK, TENANT_ADMIN],
  taskWorker: [WORK],
  auditor: [WORK, TENANT_ADMIN],
  storekeeper: [WORK],
  agentRunner: [],
  candidate: [],
}

describe('AppShell Print Templates entry (REQ-614 AC2)', () => {
  it.each(['tenantAdmin', 'platformAdmin'] as const)('%s sees the entry', (name) => {
    renderShell(accessState(name))
    // REQ-945: the entry sits in the group Documents and print, so the branch is open first.
    openBranches()
    const link = screen.getByRole('link', { name: 'Print Templates' })
    expect(link.getAttribute('href')).toBe('/admin/print-templates')
  })

  it.each(['designer', 'auditor'] as const)('%s does not see the entry', (name) => {
    renderShell(accessState(name))
    expect(navLabels()).not.toContain('Print Templates')
  })
})

describe('AppShell nav groups from /me/access (GH 2238 slice 2b)', () => {
  it.each(Object.keys(ACCESS_FIXTURES) as AccessFixtureName[])('%s: renders exactly the expected groups', (name) => {
    renderShell(accessState(name))
    expect(groupLabels()).toEqual(GROUPS_BY_ROLE[name])
  })

  it('non-platform tenant admin: Company administration, no Platform group or entry', () => {
    renderShell(accessState('tenantAdmin'))
    expect(groupLabels()).not.toContain(PLATFORM)
    expect(linksIn(TENANT_ADMIN)).toEqual(expect.arrayContaining(['Users', 'Groups', 'Tokens', 'Audit']))
    for (const l of PLATFORM_ENTRIES) expect(navLabels()).not.toContain(l)
  })

  it('platform-tenant platform admin: all three groups with their entries', () => {
    renderShell(accessState('platformAdmin'))
    expect(linksIn(WORK)).toEqual(['Running processes', 'My Tasks', 'Business processes', 'Reports'])
    expect(linksIn(TENANT_ADMIN)).toEqual(expect.arrayContaining(['Users', 'Tokens', 'Audit']))
    // T-4513: Promotion Reviews and DLQ are in the Platform group for the platform operator.
    expect(linksIn(PLATFORM)).toEqual(expect.arrayContaining([...PLATFORM_ENTRIES, 'Promotion Reviews', 'DLQ']))
  })

  it('auditor: read pages only (no write-surface entries, no Platform group)', () => {
    renderShell(accessState('auditor'))
    expect(linksIn(WORK)).toEqual(['Running processes', 'My Tasks', 'Business processes', 'Reports'])
    expect(linksIn(TENANT_ADMIN)).toEqual(['Audit', 'Process metrics', 'Metrics'])
  })

  it('task worker: neither admin group', () => {
    renderShell(accessState('taskWorker'))
    expect(groupLabels()).not.toContain(TENANT_ADMIN)
    expect(groupLabels()).not.toContain(PLATFORM)
  })

  it.each([
    ['loading', LOADING_STATE],
    ['error', ERROR_STATE],
  ])('while /me/access is %s no group renders', (_name, state) => {
    renderShell(state)
    expect(groupLabels()).toEqual([])
  })
})
