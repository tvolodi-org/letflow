// @vitest-environment jsdom
/** T-5596: the walks of the night test/uat/browser/BP-HR-92-holiday-ui.json and
 *  test/uat/browser/BP-HR-93-transfer-ui.json write into the year of the month before the run
 *  (`previous_month_year`) and take THAT year over. The screen of the working calendar
 *  (web/src/modules/hr/HrCalendarPage.tsx) opens on the year of the company's today, so on a run of
 *  January the two years differ: the screen shows a year the company has not opened and it offers no
 *  write button (the red of both walks on 1 January 2027). A walk therefore shows the year it writes
 *  before it writes. The first step of the screen of each walk is played here against the screen on
 *  such a run. */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { REGISTERED_MODULE_ROUTE_OBJECTS } from '@/modules/registry'

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

// The company has the HR module installed (the guard of the module routes asks for the list).
vi.mock('@/hooks/useInstalledModules', () => ({
  useInstalledModules: () => ({ data: [{ module_id: 'hr' }], isLoading: false }),
}))

type Verb = { click?: string; fill?: Record<string, string>; expect_visible?: string }
type Scenario = { steps: { id: string; ui?: Verb[] }[] }

/** The year the walk writes and the company's today, one day into the year after it. */
const WALK_YEAR = new Date().getUTCFullYear()
const TODAY = `${WALK_YEAR + 1}-01-01`

/** The one variable of the walks that the screen steps carry, as the driver substitutes it. */
const withYear = (text: string) => text.replace('${previous_month_year}', String(WALK_YEAR))

function Routes() {
  return useRoutes(REGISTERED_MODULE_ROUTE_OBJECTS)
}

afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().setLocale('en')
})

describe('the walks of the working calendar on a run of January', () => {
  it.each(['BP-HR-92-holiday-ui', 'BP-HR-93-transfer-ui'])('%s reaches its form', async (name) => {
    useUiLocaleStore.getState().setLocale('ru')
    // The company opened the year of the walk and holds no day of it; the next year is not opened.
    clientMock.get.mockImplementation(async (_path: string, query?: { year?: string }) => {
      const own = query?.year === String(WALK_YEAR)
      return {
        items: [],
        year: Number(query?.year),
        source: own ? 'company' : 'country',
        schedule: { hours_per_day: 8 },
        today: TODAY,
      }
    })
    render(
      <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
        <AccessStateProvider
          state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
        >
          <MemoryRouter initialEntries={['/admin/hr/calendar']}>
            <Routes />
          </MemoryRouter>
        </AccessStateProvider>
      </QueryClientProvider>,
    )
    // The screen has moved to the year of the company's today, which is not the company's own.
    await screen.findByRole('button', { name: `Открыть календарь компании за ${WALK_YEAR + 1} год` })

    const file = resolve(__dirname, '../../../test/uat/browser', `${name}.json`)
    const ui = (JSON.parse(readFileSync(file, 'utf8')) as Scenario).steps.find((s) => s.id === 'U1')?.ui ?? []
    expect(ui.length).toBeGreaterThan(0)
    for (const verb of ui) {
      if (verb.click !== undefined) {
        fireEvent.click(await screen.findByRole('button', { name: verb.click }))
      } else if (verb.fill !== undefined) {
        for (const [label, value] of Object.entries(verb.fill)) {
          fireEvent.change(await screen.findByLabelText(label), {
            target: { value: withYear(value) },
          })
        }
      } else if (verb.expect_visible !== undefined) {
        expect((await screen.findAllByText(withYear(verb.expect_visible))).length).toBeGreaterThan(0)
      }
    }
  })
})
