// @vitest-environment jsdom
/** REQ-971: the unit and the position pickers of the HR screens, on the create form of the card. */
import { useState } from 'react'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { HrOrgOption } from '@/hooks/useHrOrgOptions'
import { noUuidOnScreen } from '@/test-utils/noUuidInDom'
import HrEmployeeForm, { type HrEmployeeValues } from '../HrEmployeeForm'
import { HrIntlProvider } from '../hrMessages'
import { choose, optionTexts, pickerInput } from './hrPickerDriver'

expect.extend(jestDomMatchers)

// The dictionary fields of the card read their values through the client.
vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
vi.mock('@/api/client', async (importOriginal) => ({
  ...(await importOriginal<object>()),
  client: { get: vi.fn(async () => ({ items: [] })) },
}))

const U1 = '11111111-1111-4111-8111-111111111111'
const U2 = '22222222-2222-4222-8222-222222222222'
const P1 = '33333333-3333-4333-8333-333333333333'

const UNITS: HrOrgOption[] = [
  { id: U1, label: 'Head office (HQ)', name: 'Head office', code: 'HQ', active: true },
  { id: U2, label: 'Учёт (ACC)', name: 'Учёт', code: 'ACC', parents: 'Head office', active: true },
]
const POSITIONS: HrOrgOption[] = [
  { id: P1, label: 'Accountant (ACT)', name: 'Accountant', code: 'ACT', unitId: U2, active: true },
]

function Form({ units, positions }: { units: HrOrgOption[]; positions: HrOrgOption[] }) {
  const [values, setValues] = useState<HrEmployeeValues>({})
  return (
    <HrEmployeeForm withOrg values={values} units={units} positions={positions}
      onChange={(key, value) => setValues(previous => ({ ...previous, [key]: value }))} />
  )
}

function renderForm(units = UNITS, positions = POSITIONS, permissions: string[] = []) {
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions } }}>
        <MemoryRouter>
          <HrIntlProvider locale="en">
            <Form units={units} positions={positions} />
          </HrIntlProvider>
        </MemoryRouter>
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => useUiLocaleStore.setState({ locale: 'en' } as never))
afterEach(() => cleanup())

const UNIT = 'hr-org-unit'
const activeRow = () => document.querySelector('[role="option"].is-active .lf-ref')?.textContent

describe('the unit and the position pickers of the HR screens', () => {
  it('shows a unit as CODE - Title with its parents, a position with the name first, and no id', async () => {
    renderForm()
    expect(await optionTexts(UNIT, 'HQ–Head office')).toContain('ACC–Учёт')
    await choose(UNIT, U2)
    expect(pickerInput(UNIT).value).toBe('ACC – Учёт')
    await choose('hr-org-position', P1)
    expect(pickerInput('hr-org-position').value).toBe('Accountant – ACT')
    fireEvent.focus(pickerInput(UNIT))
    expect(screen.getByTestId(`${UNIT}-option-${U2}`)).toHaveTextContent('Head office')
    expect(noUuidOnScreen(document.body)).toBe(true)
  })

  it('narrows the list by the name (the Russian yo read as ye) and by the code', () => {
    renderForm()
    const input = pickerInput(UNIT)
    fireEvent.focus(input)
    fireEvent.change(input, { target: { value: ' учет ' } })
    expect(screen.queryByTestId(`${UNIT}-option-${U1}`)).toBeNull()
    expect(screen.getByTestId(`${UNIT}-option-${U2}`)).toBeInTheDocument()
    fireEvent.change(input, { target: { value: 'hq' } })
    expect(screen.getByTestId(`${UNIT}-option-${U1}`)).toBeInTheDocument()
    expect(screen.queryByTestId(`${UNIT}-option-${U2}`)).toBeNull()
  })

  it('drives the unit with the keyboard: arrows, Enter, Escape and Tab', () => {
    renderForm()
    const input = pickerInput(UNIT)
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(screen.getByRole('listbox')).toBeInTheDocument()
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    expect(activeRow()).toBe('ACC–Учёт')
    fireEvent.keyDown(input, { key: 'ArrowUp' })
    expect(activeRow()).toBe('HQ–Head office')
    fireEvent.keyDown(input, { key: 'Enter' })
    expect(input.value).toBe('HQ – Head office')
    // Escape closes the list and keeps the value
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(screen.queryByRole('listbox')).toBeNull()
    expect(input.placeholder).toBe('HQ – Head office')
    // a second Escape on the closed list leaves the field with its value
    fireEvent.keyDown(input, { key: 'Escape' })
    expect(input.value).toBe('HQ – Head office')
    fireEvent.keyDown(input, { key: 'ArrowDown' })
    fireEvent.keyDown(input, { key: 'Tab' })
    expect(screen.queryByRole('listbox')).toBeNull()
  })

  it('marks the unit as required and gives it no clear cross; the position may be cleared', async () => {
    renderForm()
    await choose(UNIT, U2)
    expect(pickerInput(UNIT)).toHaveAttribute('aria-required', 'true')
    expect(screen.queryByTestId(`${UNIT}-clear`)).toBeNull()
    await choose('hr-org-position', P1)
    fireEvent.click(screen.getByTestId('hr-org-position-clear'))
    expect(pickerInput('hr-org-position').value).toBe('')
  })

  it('says that there is no unit and links to the units screen only for a person who may create one', () => {
    renderForm([], [], ['OrgStructureWrite'])
    expect(screen.getByTestId(`${UNIT}-empty`)).toHaveTextContent('There are no departments yet.')
    expect(screen.getByRole('link', { name: 'Add a department' })).toHaveAttribute('href', '/admin/org/units')
    // the positions: the atom of the units does not create one
    expect(screen.getByTestId('hr-org-position-empty')).toHaveTextContent('There is no position to choose.')
    expect(screen.queryByRole('link', { name: 'Add a position' })).toBeNull()
  })

  it('links to the positions screen for a person who may create a position', () => {
    renderForm(UNITS, [], ['OrgEmployeesWrite'])
    expect(screen.getByRole('link', { name: 'Add a position' })).toHaveAttribute('href', '/admin/org/positions')
    expect(screen.queryByRole('link', { name: 'Add a department' })).toBeNull()
  })
})
