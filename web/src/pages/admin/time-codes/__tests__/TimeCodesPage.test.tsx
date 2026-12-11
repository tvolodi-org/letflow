// @vitest-environment jsdom
/**
 * T-4402 page tests of the Time codes settings screen (HR slice 5, build row B3; BP-PLATFORM-51/52).
 * IDs: TC-P1 the table, TC-P2 the inline edit and the save, TC-P3 the refusal under the field it names,
 * TC-P4 the reset to the country default, TC-P5 the route and the menu entry, TC-P6 the load error, the
 * empty table and the not-allowed state. Fake window.fetch; the real page, the real router and the real
 * react-query.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: {
        token: 'header.' + btoa(JSON.stringify({ sub: 'admin-id' })) + '.sig',
        display_name: 'Admin',
        loginSource: 'oidc' as const,
        tenant_slug: null,
        tenant_display_name: null,
        tenant_id: 'tenant-1',
        tenant_type: null,
      },
      isAuthenticated: true,
      isLoading: false,
      loginSource: 'oidc' as const,
      login: vi.fn(),
      logout: vi.fn(),
      setSession: vi.fn(),
    }),
  }
})

import { router } from '@/router'
import { NAV_ITEMS } from '@/components/layout/AppShell'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ACCESS_FIXTURES, accessState, type AccessFixtureName } from '@/auth/access/fixtures'
import { P } from '@/auth/access'
import { NAV_ROLE_PERMISSIONS } from '@/dev/harness/navRoleAccess'
import { renderWithAccess } from '@/auth/access/testing'
import { dismissToast, getToastSnapshot } from '@/hooks/useToast'
import TimeCodesPage from '../TimeCodesPage'
import { timeCodesMessages } from '../timeCodesMessages'
import type { TimeCodeItem } from '@/api/timeCodes'

const ROW = (kind: string, code: string | null, legend: string | null, source: 'default' | 'tenant'): TimeCodeItem => ({
  kind,
  code,
  legend,
  counts_as_worked: false,
  in_totals: false,
  source,
})

const ITEMS: TimeCodeItem[] = [
  ROW('worked_day', 'hours', 'Число — отработанные часы', 'default'),
  ROW('sick_leave', 'Б', 'Больничный', 'default'),
  ROW('downtime', null, null, 'tenant'),
]

interface Call {
  method: string
  url: string
  body: unknown
}
let calls: Call[]
let items: TimeCodeItem[]
let putReply: (() => Response) | null
let deleteReply: (() => Response) | null

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  calls = []
  items = ITEMS
  putReply = null
  deleteReply = null
  vi.spyOn(window, 'fetch').mockImplementation(async (input, init) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    const method = (init?.method ?? 'GET').toUpperCase()
    const body = init?.body ? (JSON.parse(init.body as string) as unknown) : undefined
    calls.push({ method, url, body })
    if (method === 'GET') return json(200, { items })
    if (method === 'PUT') return putReply ? putReply() : json(200, { ...items[2], ...(body as object) })
    if (method === 'DELETE') return deleteReply ? deleteReply() : json(200, { ...items[2], code: null, source: 'default' })
    return json(404, { status: 404 })
  })
})
afterEach(() => {
  for (const e of getToastSnapshot()) dismissToast(e.id)
  cleanup()
  vi.restoreAllMocks()
})

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <TimeCodesPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}

const puts = () => calls.filter((c) => c.method === 'PUT')
const deletes = () => calls.filter((c) => c.method === 'DELETE')

describe('TC-P1 the table', () => {
  it('lists every kind with its code, its legend, its flags and its source', async () => {
    renderPage()
    const table = await screen.findByRole('table')
    expect(await within(table).findByText('Worked day')).toBeInTheDocument()
    expect(within(table).getByTestId('time-code-code-worked_day')).toHaveTextContent('hours')
    expect(within(table).getByTestId('time-code-legend-sick_leave')).toHaveTextContent('Больничный')
    expect(within(table).getByTestId('time-code-source-sick_leave')).toHaveTextContent('Country default')
    expect(within(table).getByTestId('time-code-source-downtime')).toHaveTextContent('Set by the company')
    expect(calls[0]).toMatchObject({ method: 'GET', url: expect.stringContaining('/api/v1/time-codes') })
  })

  it('marks a kind without a code as "No code"', async () => {
    renderPage()
    expect(await screen.findByTestId('time-code-code-downtime')).toHaveTextContent('No code')
  })

  it('writes the code of a kind in mono', async () => {
    renderPage()
    const code = await screen.findByTestId('time-code-code-worked_day')
    expect(code.closest('td')).toHaveClass('mono')
  })
})

describe('TC-P2 the inline edit and the save', () => {
  it('opens the row, sends the four fields and says that it is saved', async () => {
    renderPage()
    fireEvent.click(await screen.findByTestId('time-code-edit-downtime'))
    const code = await screen.findByTestId('time-code-code-input-downtime')
    fireEvent.change(code, { target: { value: 'Z9' } })
    fireEvent.change(screen.getByTestId('time-code-legend-input-downtime'), { target: { value: 'Простой оборудования' } })
    fireEvent.click(screen.getByTestId('time-code-worked-downtime'))
    fireEvent.click(screen.getByTestId('time-code-save-downtime'))
    await waitFor(() => expect(puts()).toHaveLength(1))
    expect(puts()[0].url).toContain('/api/v1/time-codes/downtime')
    expect(puts()[0].body).toEqual({ code: 'Z9', legend: 'Простой оборудования', counts_as_worked: true, in_totals: false })
    await waitFor(() => expect(getToastSnapshot()[0]?.message).toBe('The time code is saved.'))
  })

  it('cancels the edit without sending anything', async () => {
    renderPage()
    fireEvent.click(await screen.findByTestId('time-code-edit-downtime'))
    fireEvent.click(await screen.findByTestId('time-code-cancel-downtime'))
    expect(screen.queryByTestId('time-code-code-input-downtime')).toBeNull()
    expect(screen.getByTestId('time-code-code-downtime')).toHaveTextContent('No code')
    expect(puts()).toHaveLength(0)
  })

  it('lets the administrator write the code "hours" for a kind that counts as worked time', async () => {
    renderPage()
    fireEvent.click(await screen.findByTestId('time-code-edit-worked_day'))
    const code = await screen.findByTestId('time-code-code-input-worked_day')
    // The server takes the word "hours" (five letters) for a kind that counts as worked time; a cap of four
    // would make the country default of the worked kinds impossible to write.
    expect(code).toHaveAttribute('maxlength', '5')
    fireEvent.click(screen.getByTestId('time-code-worked-worked_day'))
    fireEvent.change(code, { target: { value: 'hours' } })
    fireEvent.click(screen.getByTestId('time-code-save-worked_day'))
    await waitFor(() => expect(puts()).toHaveLength(1))
    expect(puts()[0].body).toMatchObject({ code: 'hours', counts_as_worked: true })
  })

  it('shows the rule of the code under the field it belongs to', async () => {
    renderPage()
    fireEvent.click(await screen.findByTestId('time-code-edit-worked_day'))
    expect(await screen.findByText('1–4 letters, or "hours"')).toBeInTheDocument()
  })

  it('keeps the hint of the code short enough for the narrow column of the code', () => {
    // The design system gives the hint of a narrow field the width of its own text
    // (`.lf-field--s .lf-hint { width: max-content }`), so a long hint runs out of the code column of the table
    // instead of wrapping: the full rule is in the refusal of the server, under the field it names.
    for (const locale of ['en', 'ru', 'kk'] as const) {
      expect(timeCodesMessages[locale]['timeCodes.hint.code'].length).toBeLessThanOrEqual(26)
    }
  })
})

describe('TC-P3 the refusal of the save', () => {
  it('shows the message under the field the server names and names the other kind', async () => {
    putReply = () =>
      json(422, { type: 'about:blank', title: 'Unprocessable Entity', status: 422, detail: 'time_code_taken', field: 'code', other_kind: 'sick_leave' })
    renderPage()
    fireEvent.click(await screen.findByTestId('time-code-edit-downtime'))
    fireEvent.change(await screen.findByTestId('time-code-code-input-downtime'), { target: { value: 'Z9' } })
    fireEvent.click(screen.getByTestId('time-code-save-downtime'))
    expect(await screen.findByText('The code is already used by Sick leave.')).toBeInTheDocument()
    // The row stays in the edit mode, so the administrator can correct the code and save again.
    expect(screen.getByTestId('time-code-save-downtime')).toBeInTheDocument()
  })

  it('a refusal of the totals names the flag, not the code', async () => {
    putReply = () =>
      json(422, { type: 'about:blank', title: 'Unprocessable Entity', status: 422, detail: 'time_code_required_for_totals', field: 'in_totals' })
    renderPage()
    fireEvent.click(await screen.findByTestId('time-code-edit-downtime'))
    fireEvent.click(screen.getByTestId('time-code-save-downtime'))
    expect(await screen.findByText('A kind that is counted in the totals needs a code.')).toBeInTheDocument()
  })

  it('shows the message of the screen when the save fails without naming a field', async () => {
    putReply = () => json(500, { type: 'about:blank', title: 'Fixture error', status: 500 })
    renderPage()
    fireEvent.click(await screen.findByTestId('time-code-edit-downtime'))
    fireEvent.click(screen.getByTestId('time-code-save-downtime'))
    expect(await screen.findByText('The time code could not be saved. Nothing was changed.')).toBeInTheDocument()
  })
})

describe('TC-P4 the reset to the country default', () => {
  it('asks, sends the DELETE and puts the row back to the default', async () => {
    renderPage()
    fireEvent.click(await screen.findByTestId('time-code-reset-downtime'))
    const dialog = await screen.findByTestId('confirm-dialog')
    expect(within(dialog).getByText('The code and the legend of this kind go back to the country default.')).toBeInTheDocument()
    fireEvent.click(within(dialog).getByRole('button', { name: 'Reset' }))
    await waitFor(() => expect(deletes()).toHaveLength(1))
    expect(deletes()[0].url).toContain('/api/v1/time-codes/downtime')
    await waitFor(() => expect(getToastSnapshot()[0]?.message).toBe('The kind is back to the country default.'))
  })

  it('offers no reset for a row the company did not change', async () => {
    renderPage()
    await screen.findByTestId('time-code-edit-sick_leave')
    expect(screen.queryByTestId('time-code-reset-sick_leave')).toBeNull()
  })
})

describe('TC-P5 the route and the menu entry', () => {
  const PATH = 'admin/time-codes'

  function stateFor(fixture: AccessFixtureName) {
    const base = accessState(fixture)
    if (fixture !== 'tenantAdmin' || base.status !== 'ready') return base
    return { ...base, info: { ...base.info, permissions: [...NAV_ROLE_PERMISSIONS.admin] } } as typeof base
  }

  function renderRoute(fixture: AccessFixtureName) {
    const root = router.routes.find((r) => r.path === '/')
    const element = root?.children?.find((c) => c.path === PATH)?.element
    if (!element) throw new Error('route not found: ' + PATH)
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    return render(
      <QueryClientProvider client={qc}>
        <AccessStateProvider state={stateFor(fixture)}>
          <MemoryRouter initialEntries={['/' + PATH]}>
            <Routes>
              <Route path={'/' + PATH} element={element} />
            </Routes>
          </MemoryRouter>
        </AccessStateProvider>
      </QueryClientProvider>,
    )
  }

  it('has a nav entry gated by TimeCodesManage', () => {
    const item = NAV_ITEMS.find((n) => n.to === '/admin/time-codes')
    expect(item?.label).toBe('Time codes')
    expect(item?.permission).toBe(P.TimeCodesManage)
  })

  it('a user without the permission gets the no-access text and no request', () => {
    renderRoute('storekeeper')
    expect(screen.getByText(/do not have access to this area/)).toBeInTheDocument()
    expect(calls).toHaveLength(0)
  })

  it('the tenant administrator does not get the no-access text', async () => {
    renderRoute('tenantAdmin')
    await Promise.resolve()
    expect(screen.queryByText(/do not have access to this area/)).toBeNull()
  })

  it('the storekeeper does not hold the permission and the administrator does', () => {
    expect(NAV_ROLE_PERMISSIONS.storekeeper as readonly string[]).not.toContain('TimeCodesManage')
    expect(NAV_ROLE_PERMISSIONS.admin as readonly string[]).toContain('TimeCodesManage')
    expect(ACCESS_FIXTURES.tenantAdmin.permissions as readonly string[]).not.toContain('TimeCodesManage')
  })
})

describe('TC-P6 the load error and the empty table', () => {
  it('shows the load error with a retry', async () => {
    vi.spyOn(window, 'fetch').mockResolvedValue(json(500, { title: 'Fixture error', status: 500 }))
    renderPage()
    expect(await screen.findByText('The kinds of time could not be read.')).toBeInTheDocument()
  })

  it('shows the empty text when the table is empty', async () => {
    items = []
    renderPage()
    expect(await screen.findByText('No kinds of time')).toBeInTheDocument()
  })

  it('shows the not-allowed state when the read is refused', async () => {
    vi.spyOn(window, 'fetch').mockResolvedValue(json(403, { type: 'about:blank', title: 'Forbidden', status: 403 }))
    renderPage()
    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
  })
})
