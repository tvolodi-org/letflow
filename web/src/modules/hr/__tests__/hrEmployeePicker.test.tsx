// @vitest-environment jsdom
/** QA report SR-15: the employee picker of the order forms. The cards of the fixtures are invented (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { useState } from 'react'
import { IntlProvider } from 'react-intl'
import { HrEmployeePicker, pickerFilters } from '../HrEmployeePicker'
import { hrMessages } from '../hrMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), patch: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const LIST = '/api/v1/modules/hr/employees'
const CARD = { record_id: 'c-1', surname: 'Invented', name: 'Employee', personnel_number: '000001', iin: '900101300123' }
const CARD2 = { record_id: 'c-2', surname: 'Invented', name: 'Second', personnel_number: '000002' }

function Harness({ initial = '' }: { initial?: string }) {
  const [v, setV] = useState(initial)
  return <HrEmployeePicker name="p" label="Employee" value={v} onChange={setV} />
}

function renderPicker(initial = '') {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <IntlProvider locale="en" messages={hrMessages.en}>
        <Harness initial={initial} />
      </IntlProvider>
    </QueryClientProvider>,
  )
}

const type = (text: string) =>
  fireEvent.change(document.querySelector('[name="p"]') as HTMLInputElement, { target: { value: text } })

beforeEach(() => {
  clientMock.get.mockReset()
})
afterEach(() => cleanup())

describe('pickerFilters', () => {
  it('reads 12 digits as an IIN, other text as a personnel number and the start of a surname, blank as nothing', () => {
    expect(pickerFilters('900101300123')).toEqual([{ iin: '900101300123' }])
    expect(pickerFilters(' Invented ')).toEqual([{ code: 'Invented' }, { surname_prefix: 'Invented' }])
    expect(pickerFilters('  ')).toEqual([])
  })
})

describe('HrEmployeePicker', () => {
  it('names the search field by the label the officer reads, so a run that fills it by that label finds the input', () => {
    renderPicker()
    const field = screen.getByLabelText('Employee')
    expect(field).toBe(document.querySelector('[name="p"]'))
    expect(field).toHaveAttribute('role', 'combobox')
  })

  it('searches, shows surname name, personnel number, never the IIN, and keeps the card id on pick', async () => {
    clientMock.get.mockImplementation(async (path: string, q?: Record<string, string>) =>
      path === `${LIST}/c-1`
        ? CARD
        : path === LIST && q?.iin
          ? { items: [CARD], next_cursor: null }
          : { items: [], next_cursor: null },
    )
    renderPicker()
    type('900101300123')
    fireEvent.click(screen.getByTestId('p-search'))
    const opt = await screen.findByTestId('p-opt-0')
    expect(opt).toHaveTextContent('Invented Employee, 000001')
    expect(document.body.textContent).not.toContain('900101300123')
    fireEvent.click(opt)
    await waitFor(() => expect(screen.getByTestId('p-chosen')).toHaveTextContent('Invented Employee, 000001'))
    expect(document.body.textContent).not.toContain('900101300123')
    expect(clientMock.get).toHaveBeenCalledWith(LIST, expect.objectContaining({ iin: '900101300123' }))
  })

  it('picks with the arrow keys and Enter', async () => {
    clientMock.get.mockImplementation(async (path: string, q?: Record<string, string>) => {
      if (path === `${LIST}/c-2`) return CARD2
      return q?.surname_prefix ? { items: [CARD, CARD2], next_cursor: null } : { items: [], next_cursor: null }
    })
    renderPicker()
    type('Invented')
    const input = document.querySelector('[name="p"]') as HTMLInputElement
    fireEvent.keyDown(input, { key: 'Enter' })
    await screen.findByTestId('p-opt-1')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Enter' })
    await waitFor(() => expect(screen.getByTestId('p-chosen')).toHaveTextContent('Invented Second'))
  })

  it('asks the server for the start of a surname, so that a surname is found by its prefix', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    renderPicker()
    type('Inv')
    fireEvent.click(screen.getByTestId('p-search'))
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith(LIST, expect.objectContaining({ surname_prefix: 'Inv' })))
  })

  it('clears the pick so that another employee can be chosen', async () => {
    clientMock.get.mockResolvedValue(CARD)
    renderPicker('c-1')
    await waitFor(() => expect(screen.getByTestId('p-chosen')).toHaveTextContent('Invented Employee'))
    fireEvent.click(screen.getByTestId('p-clear'))
    expect(document.querySelector('[name="p"]')).toHaveValue('')
  })

  it('says so when nobody matches', async () => {
    clientMock.get.mockResolvedValue({ items: [], next_cursor: null })
    renderPicker()
    type('Nobody')
    fireEvent.click(screen.getByTestId('p-search'))
    expect(await screen.findByTestId('p-empty')).toHaveTextContent('No employee found.')
  })

  it('says the search is refused when the server answers 403, and lists nothing', async () => {
    clientMock.get.mockRejectedValue({ status: 403, details: {} })
    renderPicker()
    type('000001')
    fireEvent.click(screen.getByTestId('p-search'))
    await waitFor(() => expect(screen.getByTestId('p-error')).toHaveTextContent('You may not search the employees.'))
    expect(screen.queryByTestId('p-list')).toBeNull()
  })

  it('says the search failed on another error', async () => {
    clientMock.get.mockRejectedValue({ status: 500, details: {} })
    renderPicker()
    type('000001')
    fireEvent.click(screen.getByTestId('p-search'))
    expect(await screen.findByTestId('p-error')).toHaveTextContent('The search failed. Try again.')
  })
})
