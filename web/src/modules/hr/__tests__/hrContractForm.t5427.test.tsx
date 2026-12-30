// @vitest-environment jsdom
/** T-5427 (GUI audit 29 Dec, G4; design rules 23 and 28): the labour contract form of the employee card marks
 *  its required fields, stands in four groups on the card surface, names every wrong field of an empty save
 *  at the field and in a summary that takes the focus, and the shared frame leaves one filled button. */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { Button } from '@/components/ui/Button'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { DocBar, DocLayout } from '@/components/ui/doc/DocLayout'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { HrContractTab } from '../HrContractTab'
import { HrIntlProvider } from '../hrMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

beforeEach(() => {
  clientMock.get.mockImplementation(async (path: string) =>
    path.endsWith('/contracts')
      ? { contract: {}, number: null, state: null }
      : { items: [], schedule: { hours_per_day: 8 } },
  )
  clientMock.post.mockImplementation(async () => ({ items: [], next_cursor: null }))
})

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  useUiLocaleStore.getState().setLocaleTransient('en')
})

async function renderForm(): Promise<HTMLElement> {
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}>
        <HrIntlProvider>
          <MemoryRouter>
            <HrContractTab cardId="card-1" />
          </MemoryRouter>
        </HrIntlProvider>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
  return screen.findByTestId('hr-contract-form')
}

/** True when the label of the control carries the mark `*`. */
const marked = (testId: string): boolean => {
  const root = screen.getByTestId(testId)
  const field = root.closest('.lf-field') ?? root.querySelector('.lf-field') ?? root
  return field.querySelector('label .lf-label__req') !== null
}

describe('T-5427 the labour contract form', () => {
  it('stands on the card surface in four groups with a heading', async () => {
    const form = await renderForm()
    expect(form.closest('.lf-card')).not.toBeNull()
    expect(within(form).getAllByRole('heading').map(h => h.textContent)).toEqual([
      'Contract',
      'Work',
      'Pay and trial period',
      'Signer',
    ])
  })

  it('marks what the server or the form requires, and the end date once a fixed term shows it', async () => {
    await renderForm()
    for (const id of ['hr-contract-kind', 'hr-contract-contract-date', 'hr-contract-start-date', 'hr-contract-unit', 'hr-contract-position', 'hr-contract-salary', 'hr-contract-probation-reason']) {
      expect(marked(id), id).toBe(true)
    }
    expect(marked('hr-contract-work-place')).toBe(false)
    expect(marked('hr-contract-conclusion-place')).toBe(false)
    expect(marked('hr-contract-probation-months')).toBe(false)

    fireEvent.change(screen.getByLabelText(/^Kind of the contract/), { target: { value: 'fixed_term' } })
    expect(marked('hr-contract-end-date')).toBe(true)
    fireEvent.change(screen.getByTestId('hr-contract-probation-months'), { target: { value: '2' } })
    expect(marked('hr-contract-probation-from')).toBe(true)
    expect(marked('hr-contract-probation-to')).toBe(true)
  })

  it('names every field of an empty save at the field and in a summary that takes the focus', async () => {
    const form = await renderForm()
    expect(screen.queryByTestId('form-error-summary')).not.toBeInTheDocument()

    fireEvent.submit(form)

    const summary = await screen.findByTestId('hr-contract-summary')
    await waitFor(() => expect(summary).toHaveFocus())
    const links = within(summary).getAllByRole('link')
    expect(links.map(a => a.textContent)).toEqual([
      'Kind of the contract: Choose the kind of the contract.',
      'Date of the contract: Write the date of the contract.',
      'Start date: Write the start date of the work.',
      'Department: Choose the department of the contract.',
      'Position: Choose the position of the contract.',
      'Salary (tenge): Write the salary of the contract.',
      'Why there is no probation: Write why there is no probation.',
    ])
    expect(screen.getByText('Write the salary of the contract.', { selector: '.lf-error' })).toBeInTheDocument()
    // a link moves the focus to the control of its field
    await waitFor(() => expect(links[5].getAttribute('href')).toBe('#hr-contract-salary'))
    fireEvent.click(links[1])
    expect(screen.getByTestId('hr-contract-contract-date').querySelector('input')).toHaveFocus()
    expect(clientMock.post).not.toHaveBeenCalledWith(expect.stringContaining('/contracts'), expect.anything())
  })

  it.each([
    ['ru', ['Договор', 'Работа', 'Оплата и испытательный срок', 'Подписант'], 'обязательно', 'Дата договора: Укажите дату договора.'],
    ['kk', ['Шарт', 'Жұмыс', 'Еңбекақы және сынақ мерзімі', 'Қол қоюшы'], 'міндетті', null],
  ])('has the groups, the marks and the summary in %s', async (locale, headings, word, line) => {
    useUiLocaleStore.getState().setLocaleTransient(locale as 'ru' | 'kk')
    const form = await renderForm()
    expect(within(form).getAllByRole('heading').map(h => h.textContent)).toEqual(headings)
    expect(screen.getByTestId('hr-contract-contract-date').querySelector('label')?.textContent).toContain(`*${word}`)
    fireEvent.submit(form)
    const links = within(await screen.findByTestId('hr-contract-summary')).getAllByRole('link')
    expect(links).toHaveLength(7)
    if (line) expect(links[1]).toHaveTextContent(line)
  })
})

/** The selectors of the one-filled-button rule, read from the stylesheet itself. */
function outlinedSelectors(): string[] {
  const css = readFileSync(resolve(__dirname, '../../../styles/base.css'), 'utf8')
  const start = css.indexOf('/* T-5427 (design rule 28')
  const block = css.slice(css.indexOf('*/', start) + 2, css.indexOf('/* T-5427: the labour contract form'))
  const [first] = block.split('{')
  return [first.trim()]
}

describe('T-5427 one filled button (the shared frame)', () => {
  /** True when the rule draws the element outlined. */
  const outlined = (testId: string): boolean => {
    const element = screen.getByTestId(testId)
    return outlinedSelectors().some(selector => Array.from(document.querySelectorAll(selector)).includes(element))
  }

  /** The create action of a page header above the frame under test (the real shared components). */
  const page = (frame: React.ReactNode) =>
    render(
      <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
        <PageHeader title="Page" actions={<Button variant="primary" data-testid="create">New</Button>} />
        {frame}
      </QueryClientProvider>,
    )

  const shell = (detail: React.ReactNode) =>
    page(<ListDetail screen="test.frame" listLabel="List" detailOpen detail={detail} onClose={() => undefined} />)

  const save = <Button variant="primary">Save</Button>

  it('keeps the create action filled with nothing open and with a card open for reading', () => {
    shell(
      <>
        <DetailHeader title="Card" />
        <div hidden>
          <form className="lf-form">{save}</form>
        </div>
      </>,
    )
    expect(outlined('create')).toBe(false)
  })

  it('outlines the create action and the card header button while a form is open', () => {
    shell(
      <>
        <DetailHeader title="Card" actions={<Button variant="primary" data-testid="head">Approve</Button>} />
        <form className="lf-form">{save}</form>
      </>,
    )
    expect(outlined('create')).toBe(true)
    expect(outlined('head')).toBe(true)
  })

  it('outlines the create action of a document page for its form, not for its list alone', () => {
    page(
      <DocLayout detailOpen={false}>
        <section className="lf-doc__list">{save}</section>
      </DocLayout>,
    )
    expect(outlined('create')).toBe(false)
    cleanup()
    page(
      <DocLayout detailOpen>
        <DocBar title="Document" editing actions={save} />
      </DocLayout>,
    )
    expect(outlined('create')).toBe(true)
  })
})
