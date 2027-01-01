// @vitest-environment jsdom
/**
 * ISS-0728 — candidate navigation for the exam module.
 *
 * After REQ-412, "Exams" (/exam) and "Question Bank" (/admin/bilimbaga) come
 * from the exam module's `:menu` (GET /me/menu) — they are
 * no longer hardcoded in AppShell's NAV_ITEMS. This test verifies role-gating
 * still works correctly when the exam module is installed.
 *
 * Cases:
 *   1. The candidate fixture with exam installed sees the "Exams" nav entry, linking to /exam.
 *   2. The candidate fixture does NOT see any admin nav entry.
 *   3. "Exams" follows the :ExamSessionStart permission from /me/access: the designer,
 *      operator and task-worker fixtures do NOT see it, while each still sees its own
 *      already-established nav entry. (The platform admin holds the permission, so it
 *      now sees "Exams" too: the old hand-copied role list excluded it.)
 */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { render, screen, cleanup, fireEvent, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import type { UserSession } from '@/types/api'
import type { AccessFixtureName } from '@/auth/access/fixtures'

expect.extend(jestDomMatchers)

// T-4711: the exam module's items come from the server's menu answer (the `:menu` of its manifest).
const EXAM_MENU = {
  modules: ['exam'],
  groups: [],
  items: [
    { key: 'exam.exams', module: 'exam', order: 10, route: '/exam', permission: 'ExamSessionStart', label: { en: 'Exams', ru: 'Exams', kk: 'Exams' } },
    { key: 'exam.questions', module: 'exam', order: 20, route: '/admin/questions', permission: 'EntitiesRecordsWrite', label: { en: 'Question Bank', ru: 'Question Bank', kk: 'Question Bank' } },
  ],
}

vi.mock('@tanstack/react-query', () => ({
  useQuery: vi.fn((opts?: { queryKey?: readonly unknown[] }) => ({ data: opts?.queryKey?.includes('menu') ? EXAM_MENU : undefined })),
}))

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(),
}))

vi.mock('@/hooks/useInstalledModules', () => ({
  useInstalledModules: vi.fn(),
}))

vi.mock('@/api/client', () => ({
  client: { get: vi.fn(() => Promise.resolve({ items: [] })) },
}))

function testSession(): UserSession {
  return {
    token: 'tok',
    display_name: 'Test User',
    loginSource: null,
    tenant_slug: 'acme',
    tenant_display_name: 'Acme Co',
    tenant_id: 'tid-acme',
    tenant_type: 'production',
  }
}

afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

/** Render AppShell with the exam module installed so module nav items appear. */
async function renderAppShellAs(fixture: AccessFixtureName) {
  vi.resetModules()

  const { useAuth } = await import('@/auth/AuthContext')
  const { useInstalledModules } = await import('@/hooks/useInstalledModules')
  vi.mocked(useAuth).mockReturnValue({
    session: testSession(),
    isAuthenticated: true,
    isLoading: false,
    loginSource: null,
    login: vi.fn(),
    logout: vi.fn(),
    setSession: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  })
  // Install the exam module so Exams / Question Bank nav items appear.
  vi.mocked(useInstalledModules).mockReturnValue({
    data: [{ module_id: 'exam', version: '1.0.0' }],
    isLoading: false,
  } as never)

  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AppShell } = await import('../AppShell')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  const { accessState } = await import('@/auth/access/fixtures')

  render(
    <MemoryRouter initialEntries={['/instances']}>
      <BrandingProvider>
        <AccessStateProvider state={accessState(fixture)}>
          <AppShell />
        </AccessStateProvider>
      </BrandingProvider>
    </MemoryRouter>,
  )
}

/** REQ-945: the entries of Company administration sit in branches of the menu, and a closed branch draws no link.
 *  Open every branch before reading the links (the pattern of AppShell.access.test.tsx::openBranches). */
function openBranches(): void {
  for (;;) {
    const nav = screen.queryByRole('navigation', { name: 'Main' })
    if (nav == null) return
    const closed = nav.querySelector('.lf-sidenav__branch[aria-expanded="false"]')
    if (closed == null) return
    fireEvent.click(closed)
  }
}

describe('ISS-0728 — candidate Exams nav entry (module-driven after REQ-412)', () => {
  it('candidate sees the "Exams" nav entry, linking to /exam', async () => {
    await renderAppShellAs('candidate')
    await waitFor(() => expect(screen.getByText('Exams')).toBeInTheDocument())
    expect(screen.getByRole('link', { name: 'Exams' })).toHaveAttribute('href', '/exam')
  })

  it('candidate does NOT see any admin nav entry', async () => {
    await renderAppShellAs('candidate')
    await waitFor(() => expect(screen.getByText('Exams')).toBeInTheDocument())
    // REQ-945: a closed branch draws no link, so every branch is open before the reads below: an entry of a group
    // that this role must not see would otherwise hide in a closed branch and the reads would pass either way.
    openBranches()
    expect(screen.queryByText('Running processes')).not.toBeInTheDocument()
    expect(screen.queryByText('My Tasks')).not.toBeInTheDocument()
    expect(screen.queryByText('Business processes')).not.toBeInTheDocument()
    expect(screen.queryByText('DLQ')).not.toBeInTheDocument()
    expect(screen.queryByText('Webhooks')).not.toBeInTheDocument()
    expect(screen.queryByText('Users')).not.toBeInTheDocument()
    expect(screen.queryByText('Question Bank')).not.toBeInTheDocument()
    // The groups of Company administration draw no branch either: a wrong grant of the entries of a group draws the
    // branch of that group, and the branch is what the reads above would have to see through.
    expect(screen.queryByRole('button', { name: 'People and access' })).not.toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Integrations' })).not.toBeInTheDocument()
  })

  it('platform admin (holds :ExamSessionStart) sees "Exams"', async () => {
    await renderAppShellAs('platformAdmin')
    await waitFor(() => expect(screen.getByText('Question Bank')).toBeInTheDocument())
    expect(screen.getByText('Exams')).toBeInTheDocument()
    // T-5435: the entry of the running processes is named by the word of the glossary, so the menu and
    // the page of the processes say one word. The candidate above must NOT see it, this one must: the
    // word of the entry is what the read of the menu is about.
    const running = screen.getAllByRole('link', { name: 'Running processes' })
    expect(running.length).toBeGreaterThan(0)
    expect(running[0]!).toHaveAttribute('href', '/instances')
  })

  it('designer does NOT see "Exams"', async () => {
    await renderAppShellAs('designer')
    await waitFor(() => expect(screen.getByText('Business processes')).toBeInTheDocument())
    expect(screen.queryByText('Exams')).not.toBeInTheDocument()
  })

  it('operator does NOT see "Exams"', async () => {
    await renderAppShellAs('operator')
    await waitFor(() => expect(screen.getByText('Question Bank')).toBeInTheDocument())
    expect(screen.queryByText('Exams')).not.toBeInTheDocument()
  })

  it('task worker does NOT see "Exams"', async () => {
    await renderAppShellAs('taskWorker')
    await waitFor(() => expect(screen.getByTestId('user-menu-trigger')).toBeInTheDocument())
    expect(screen.queryByText('Exams')).not.toBeInTheDocument()
  })
})

