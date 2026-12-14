// @vitest-environment jsdom
/** HR slice H1, row W3 (BP-HR-04): the Company signer screen of the Chief HR Officer.
 *
 *  The screen keeps the signer periods of one company and names a signer from a date. Every test drives
 *  the screen the way the officer does (choose a company, write the name, the title and the date, save)
 *  and reads what the server was asked for. Invented people only (D-261).
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, useRoutes } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { hrRouteObjects } from '../hrRoutes'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), post: vi.fn(), patch: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const SIGNERS_PATH = '/api/v1/modules/hr/signers'
const QUERY_PATH = '/api/v1/entities/query'

const COMPANY = {
  record_id: 'le-1',
  entity_type: 'org_legal_entity',
  field_values: { code: 'DEMO-LE1', name: 'Invented Holding LLP', bin: '163956876601' },
}
const OTHER_COMPANY = {
  record_id: 'le-2',
  entity_type: 'org_legal_entity',
  field_values: { code: 'DEMO-LE2', name: 'Invented Trading LLP', bin: '163956876602' },
}
const PERIOD = {
  record_id: 's-1',
  legal_entity_id: 'le-1',
  name: 'Invented Director',
  title: 'Director',
  valid_from: '2026-01-01',
  valid_to: null,
}
/** The period of the other company: it must never show under the company of its own. */
const OTHER_PERIOD = {
  record_id: 's-2',
  legal_entity_id: 'le-2',
  name: 'Invented Successor Director',
  title: 'Managing Director',
  valid_from: '2026-02-01',
  valid_to: null,
}

/** The fake server: the companies of the tenant, the periods of the company and the write.
 *  `fail.signers` makes the read of the periods fail, `fail.companies` the read of the companies. */
function fakeServer(
  items: unknown[] = [PERIOD],
  onPost?: (body: unknown) => unknown,
  fail: { signers?: unknown; companies?: unknown } = {},
) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === SIGNERS_PATH) {
      if (fail.signers) throw fail.signers
      return { items }
    }
    return {}
  })
  clientMock.post.mockImplementation(async (path: string, body: unknown) => {
    if (path === QUERY_PATH) {
      if (fail.companies) throw fail.companies
      return { items: [COMPANY, OTHER_COMPANY], next_cursor: null }
    }
    if (path === SIGNERS_PATH) return onPost ? onPost(body) : PERIOD
    return {}
  })
}

function problem(status: number, detail: string) {
  return { status, message: 'x', code: String(status), details: { type: 'about:blank', title: 'x', status, detail } }
}

function Routes() {
  return useRoutes(hrRouteObjects)
}

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
      >
        <MemoryRouter initialEntries={['/hr/signers']}>
          <Routes />
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** Chooses a company of the tenant. The options of the picker arrive with the companies query, so the
 *  test waits for the option before it changes the value: a native select that does not hold the option
 *  yet keeps the placeholder, and the change never reaches the screen. */
async function chooseCompany(id: 'le-1' | 'le-2') {
  const label = id === 'le-1' ? 'Invented Holding LLP' : 'Invented Trading LLP'
  await screen.findByRole('option', { name: label })
  fireEvent.change(screen.getByLabelText('Company'), { target: { value: id } })
}

/** Chooses the company and writes a signer that starts on the given date. */
async function nameASigner(date = '2026-03-01') {
  await chooseCompany('le-1')
  // The periods load under a skeleton that replaces the whole screen, the form with them: the test
  // waits for the form to come back before it writes into it.
  await screen.findByTestId('hr-signer-name')
  fireEvent.change(screen.getByTestId('hr-signer-name'), { target: { value: 'Invented Successor' } })
  fireEvent.change(screen.getByTestId('hr-signer-title'), { target: { value: 'CEO' } })
  fireEvent.change(screen.getByLabelText('Valid from'), { target: { value: date } })
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
})
afterEach(() => cleanup())

describe('W3 the Company signer screen', () => {
  it('shows the periods of the chosen company', async () => {
    fakeServer()
    renderPage()

    await chooseCompany('le-1')
    expect(await screen.findByText('Invented Director')).toBeInTheDocument()
    expect(screen.getByText('2026-01-01')).toBeInTheDocument()
    // the period is open: the end of it is said in words, not left blank
    expect(screen.getByText('open')).toBeInTheDocument()
  })

  it('shows the periods of the company it has chosen and not those of another one', async () => {
    fakeServer([PERIOD, OTHER_PERIOD])
    renderPage()

    await chooseCompany('le-1')
    expect(await screen.findByText('Invented Director')).toBeInTheDocument()
    expect(screen.queryByText('Invented Successor Director')).not.toBeInTheDocument()

    // another company of the tenant: its own periods, and no others
    await chooseCompany('le-2')
    expect(await screen.findByText('Invented Successor Director')).toBeInTheDocument()
    expect(screen.queryByText('Invented Director')).not.toBeInTheDocument()
  })

  it('names a signer from a date', async () => {
    fakeServer()
    renderPage()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    await waitFor(() => expect(clientMock.post).toHaveBeenCalledTimes(2))
    const [path, body] = clientMock.post.mock.calls[1]
    expect(path).toBe(SIGNERS_PATH)
    expect(body).toEqual({
      legal_entity_id: 'le-1',
      name: 'Invented Successor',
      title: 'CEO',
      valid_from: '2026-03-01',
    })
    expect(await screen.findByText('Saved. The period before it ends the day before this date.')).toBeInTheDocument()
  })

  it('shows the refusal of an overlapping period and changes nothing', async () => {
    fakeServer([PERIOD], () => {
      throw problem(422, 'signer_period_overlap')
    })
    renderPage()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText(
        'The periods of one company may not overlap. Choose a date after the period that is open.',
      ),
    ).toBeInTheDocument()
  })

  it('says that the company has no signer yet', async () => {
    fakeServer([])
    renderPage()
    await chooseCompany('le-1')

    expect(await screen.findByText('No signer yet')).toBeInTheDocument()
  })

  it('keeps the save disabled until the company, the name, the title and the date are written', async () => {
    fakeServer()
    renderPage()
    expect(screen.getByTestId('hr-signer-save')).toBeDisabled()

    await chooseCompany('le-1')
    // The skeleton of the loading periods replaces the whole card, the save button with it: the test
    // takes the button the screen shows now.
    const save = (await screen.findByTestId('hr-signer-save')) as HTMLButtonElement
    fireEvent.change(screen.getByTestId('hr-signer-name'), { target: { value: 'Invented Successor' } })
    expect(save).toBeDisabled()

    fireEvent.change(screen.getByTestId('hr-signer-title'), { target: { value: 'CEO' } })
    fireEvent.change(screen.getByLabelText('Valid from'), { target: { value: '2026-03-01' } })
    await waitFor(() => expect(save).not.toBeDisabled())
  })

  it('says what is missing while the save is disabled', async () => {
    fakeServer()
    renderPage()

    // A disabled button says why it is disabled (owner checklist item 13) and the reason is given
    // to the assistive tech as well (aria-describedby, which Button forwards).
    const save = screen.getByTestId('hr-signer-save')
    expect(save).toBeDisabled()
    expect(
      screen.getByText('To save the signer, fill in: Company, Name, Title, Valid from.'),
    ).toBeInTheDocument()
    expect(save).toHaveAttribute('aria-describedby', 'hr-signer-save-hint')
  })

  it('names only the fields that are still missing, and says nothing once all are written', async () => {
    fakeServer()
    renderPage()

    await chooseCompany('le-1')
    await screen.findByTestId('hr-signer-name')
    // the company is chosen: the hint names the three fields that are left
    expect(screen.getByText('To save the signer, fill in: Name, Title, Valid from.')).toBeInTheDocument()

    fireEvent.change(screen.getByTestId('hr-signer-name'), { target: { value: 'Invented Successor' } })
    fireEvent.change(screen.getByTestId('hr-signer-title'), { target: { value: 'CEO' } })
    fireEvent.change(screen.getByLabelText('Valid from'), { target: { value: '2026-03-01' } })

    const save = await screen.findByTestId('hr-signer-save')
    await waitFor(() => expect(save).not.toBeDisabled())
    expect(screen.queryByText(/To save the signer/)).not.toBeInTheDocument()
    expect(save).not.toHaveAttribute('aria-describedby')
  })

  it('says that the periods could not be loaded and offers a retry, without an empty state', async () => {
    fakeServer([], undefined, { signers: problem(500, 'internal_error') })
    renderPage()
    await chooseCompany('le-1')

    expect(await screen.findByText('The signer periods could not be loaded.')).toBeInTheDocument()
    expect(screen.getByText('Try again')).toBeInTheDocument()
    // The screen does not claim that the company has no signer: it does not know that.
    expect(screen.queryByText('No signer yet')).not.toBeInTheDocument()
  })

  it('says that the companies cannot be read and shows no period', async () => {
    fakeServer([], undefined, { companies: problem(500, 'internal_error') })
    renderPage()

    expect(
      await screen.findByText(
        'The companies of this tenant cannot be read, so no company can be chosen here and no signer period can be shown. Ask the administrator of the company for the access to the companies.',
      ),
    ).toBeInTheDocument()
    // The screen does not ask for a company whose periods it cannot show.
    expect(screen.queryByText('Choose a company to see its periods')).not.toBeInTheDocument()
  })

  it('says that the caller may not read the periods of the company', async () => {
    fakeServer([], undefined, { signers: problem(403, 'forbidden') })
    renderPage()
    await chooseCompany('le-1')

    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
  })

  it('shows the refusal of a caller who may not keep the signer', async () => {
    fakeServer([PERIOD], () => {
      throw problem(403, 'forbidden')
    })
    renderPage()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText('You may not keep the company signer of this tenant.'),
    ).toBeInTheDocument()
  })

  it('shows the refusal of a company that is not a company of this tenant', async () => {
    fakeServer([PERIOD], () => {
      throw problem(404, 'legal_entity_not_found')
    })
    renderPage()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText('That company is not a company of this tenant, or it is retired.'),
    ).toBeInTheDocument()
  })

  it('shows the refusal of a field the server refuses', async () => {
    fakeServer([PERIOD], () => {
      throw problem(422, 'field_invalid')
    })
    renderPage()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText('One of the fields is not valid. Check the name, the title and the date.'),
    ).toBeInTheDocument()
  })
})
