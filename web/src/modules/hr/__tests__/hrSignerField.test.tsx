// @vitest-environment jsdom
/** T-5366 (design T-5361 part a, screen 2): the Signer field of a document -- the default of the server,
 *  the choice, the warning of an expired power of attorney, a company without a signer and the stored
 *  values of an approved document, in the three languages. Invented people only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { HrSignerField, signerPrintNotice, type HrSignerFieldProps } from '../HrSignerField'
import { HrIntlProvider, hrMessages } from '../hrMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), post: vi.fn(), patch: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const DIRECTOR = {
  record_id: 's-1',
  name: 'Invented Director',
  title: 'Director',
  basis: 'charter',
  valid_from: '2026-01-01',
  valid_to: null,
  expired: false,
}
const DEPUTY = {
  record_id: 's-2',
  name: 'Invented Deputy',
  title: 'Deputy',
  basis: 'power_of_attorney',
  valid_from: '2026-01-01',
  valid_to: '2026-02-01',
  expired: true,
}

const onChange = vi.fn()

function renderField(props: Partial<HrSignerFieldProps> = {}) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <HrIntlProvider>
          <HrSignerField cardId="card-1" date="2026-03-01" value="" onChange={onChange} {...props} />
        </HrIntlProvider>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

const answer = (items: unknown[], defaultId: string | null) =>
  clientMock.get.mockResolvedValue({ company_id: 'le-1', default_id: defaultId, items })

beforeEach(() => {
  clientMock.get.mockReset()
  onChange.mockReset()
})
afterEach(() => cleanup())

describe('T-5366 the Signer field of a document', () => {
  it('shows the default of the server and tells the choice of another signer', async () => {
    answer([DIRECTOR, DEPUTY], 's-1')
    renderField({ author: 'u-1' })

    const select = (await screen.findByDisplayValue('Invented Director, Director, Charter')) as HTMLSelectElement
    expect(clientMock.get).toHaveBeenCalledWith('/api/v1/modules/hr/signers', {
      card_id: 'card-1',
      date: '2026-03-01',
      author: 'u-1',
    })
    expect(screen.queryByTestId('hr-signer-expired')).not.toBeInTheDocument()
    // the same maximum width on every screen that carries the field (the dismissal notice included)
    expect(select.closest('.lf-field')).toHaveClass('lf-field--l')
    fireEvent.change(select, { target: { value: 's-2' } })
    expect(onChange).toHaveBeenCalledWith('s-2')
  })

  it('keeps an expired power of attorney selectable and warns under the field', async () => {
    answer([DIRECTOR, DEPUTY], 's-1')
    renderField({ value: 's-2' })

    expect(await screen.findByTestId('hr-signer-expired')).toHaveTextContent(
      'The power of attorney of this signer expired on',
    )
    expect(screen.getByRole('combobox')).not.toBeDisabled()
  })

  it('says in one hint line under the field that the company has no signer, with the link', async () => {
    answer([], null)
    renderField()

    const hint = await screen.findByTestId('hr-signer-none')
    expect(hint).toHaveClass('lf-hint')
    expect(hint).toHaveTextContent('This company has no signer. Add one')
    expect(screen.queryByTestId('select-empty-state')).not.toBeInTheDocument()
    expect(screen.getByRole('link', { name: 'Add one' })).toHaveAttribute(
      'href',
      '/admin/org/legal-entities',
    )
  })

  it('sends an empty author for a document that holds none, and none for a new one', async () => {
    answer([DIRECTOR], 's-1')
    renderField({ author: '' })
    await screen.findByDisplayValue('Invented Director, Director, Charter')
    expect(clientMock.get.mock.calls[0][1]).toEqual({ card_id: 'card-1', date: '2026-03-01', author: '' })
    cleanup()
    clientMock.get.mockClear()
    renderField()
    await screen.findByDisplayValue('Invented Director, Director, Charter')
    expect(clientMock.get.mock.calls[0][1]).toEqual({ card_id: 'card-1', date: '2026-03-01' })
  })

  it('keeps a chosen signer whose period does not cover the date and warns, in every language', async () => {
    const former = { ...DIRECTOR, record_id: 's-7', name: 'Invented Former', valid_to: '2026-01-31' }
    clientMock.get.mockResolvedValue({ company_id: 'le-1', default_id: 's-1', main_id: 's-1', items: [DIRECTOR], others: [former] })
    renderField({ value: 's-7' })
    expect(await screen.findByDisplayValue('Invented Former, Director, Charter')).toBeInTheDocument()
    expect(screen.getByTestId('hr-signer-period')).toHaveTextContent(
      "This signer's period does not cover the date of the document.",
    )
    expect(onChange).not.toHaveBeenCalled()
    for (const lang of ['ru', 'kk'] as const) expect(hrMessages[lang]['hr.signer.period']).toBeTruthy()
  })

  it('warns for a chosen signer not yet in their period, and not for one who covers the date', async () => {
    const later = { ...DIRECTOR, record_id: 's-8', name: 'Invented Later', valid_from: '2026-09-01' }
    clientMock.get.mockResolvedValue({ company_id: 'le-1', default_id: 's-1', items: [DIRECTOR], others: [later] })
    renderField({ value: 's-8' })
    expect(await screen.findByTestId('hr-signer-period')).toBeInTheDocument()
    cleanup()
    renderField({ value: 's-1' })
    await screen.findByDisplayValue('Invented Director, Director, Charter')
    expect(screen.queryByTestId('hr-signer-period')).not.toBeInTheDocument()
  })

  it('names the main signer who prints a document without a stored signer', async () => {
    clientMock.get.mockResolvedValue({ company_id: 'le-1', default_id: 's-2', main_id: 's-1', items: [DIRECTOR, DEPUTY] })
    renderField({ byDate: true })
    expect(await screen.findByTestId('hr-signer-by-date')).toHaveTextContent(
      'Prints: Invented Director, main signer on the date of the document.',
    )
    expect((screen.getByRole('combobox') as HTMLSelectElement).value).toBe('')
    cleanup()
    renderField({ approved: true, stored: null })
    expect(await screen.findByTestId('hr-signer-by-date')).toHaveTextContent('Prints: Invented Director')
    cleanup()
    clientMock.get.mockResolvedValue({ company_id: 'le-1', default_id: null, main_id: null, items: [] })
    renderField({ byDate: true, date: '2025-01-01' })
    expect(await screen.findByTestId('hr-signer-none')).toHaveTextContent('This company has no signer. Add one')
  })

  it('shows the stored name and no error when the list cannot be read', async () => {
    clientMock.get.mockRejectedValue({ status: 403 })
    renderField({ value: 's-1', storedName: 'Invented Director' })
    expect(await screen.findByTestId('hr-signer-stored')).toHaveTextContent('Invented Director')
    expect(screen.queryByText('The signers could not be loaded.')).not.toBeInTheDocument()
  })

  it('words the warning of the print from the header of the server', () => {
    const t = (id: string, values?: Record<string, string>) => `${id}${values ? `:${values.date}` : ''}`
    expect(signerPrintNotice('period;expired=2026-02-01', t, 'en')).toContain('hr.signer.periodPrint hr.signer.expired:')
    expect(signerPrintNotice('other', t, 'en')).toBeNull()
  })

  it('asks to choose when the only signer on the list is an expired power of attorney', async () => {
    answer([DEPUTY], null)
    renderField()
    await screen.findByRole('option', { name: /Invented Deputy/ })
    expect((screen.getByRole('combobox') as HTMLSelectElement).value).toBe('')
    expect(screen.getByRole('option', { name: 'Choose a signer' })).toBeInTheDocument()
  })

  it('offers a retry when the signers could not be read', async () => {
    clientMock.get.mockRejectedValue({ status: 500 })
    renderField()

    expect(await screen.findByText('The signers could not be loaded.')).toBeInTheDocument()
    expect(screen.getByText('Try again')).toBeInTheDocument()
  })

  it('shows what the approval stored and reads no list', () => {
    renderField({
      approved: true,
      stored: { signer_id: 's-9', name: 'Invented Former', title: 'Director', basis: 'charter' },
    })

    expect(screen.getByTestId('hr-signer-stored')).toHaveTextContent('Invented Former, Director, Charter')
    expect(clientMock.get).not.toHaveBeenCalled()
  })

  it('has every word of the field in the three languages', () => {
    const keys = Object.keys(hrMessages.en).filter((k) => k.startsWith('hr.signer'))
    for (const lang of ['ru', 'kk'] as const) {
      for (const key of keys) expect(hrMessages[lang][key], `${lang} ${key}`).toBeTruthy()
    }
  })
})
