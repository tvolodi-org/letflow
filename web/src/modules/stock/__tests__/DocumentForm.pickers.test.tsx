// @vitest-environment jsdom
/** T-1804 P6/P7 — the stock document form says so when a picker list was cut at the cap, and stays quiet otherwise.
 *  REQ-959 — the three empty pickers of the stock document form (the department, the place, the responsible) say
 *  what is missing, why the document needs it and link to the screen that creates it; the link is drawn only for
 *  a person who may create the record, and the text never changes with the role. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen, within } from '@testing-library/react'
import type { AccessState } from '@/auth/access/types'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import { LIST, MASTERS, fakeMasters, renderStock, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock-trunc' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const NEW = `${LIST}/new`
/** The three lists of the header of a document are empty: nothing to choose. */
const NO_RECORDS = { ...MASTERS, org_unit: [], location_node: [], org_employee: [] }
/** A person who may create every record the three pickers ask for. */
const withWriters: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: false,
    permissions: ['StockRead', 'StockPost', 'OrgStructureWrite', 'LocationsWrite', 'OrgEmployeesWrite'],
  },
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  fakeMasters(clientMock)
  localStorage.clear()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

/** REQ-965: the empty state of a picker of the family is the one of the shared picker (REQ-959's prop). */
const emptyStates = async () =>
  Promise.all([
    screen.findByTestId('stock-picker-org-unit-empty'),
    screen.findByTestId('stock-picker-location-empty'),
    screen.findByTestId('stock-picker-responsible-empty'),
  ])

describe('picker truncated notice', () => {
  it('shows the notice when a picker list reaches the cap', async () => {
    const masters = clientMock.post.getMockImplementation()!
    let n = 0
    clientMock.post.mockImplementation(async (p: string, b: Record<string, unknown>) => {
      const res = (await masters(p, b)) as { items: unknown[]; next_cursor: string | null }
      return b['entity_type'] === 'org_unit' ? { ...res, next_cursor: `more${(n += 1)}` } : res
    })
    renderStock(NEW, withPost)
    expect((await screen.findAllByTestId('list-truncated'))[0]).toHaveTextContent(/only the first 10000 records/)
  })

  it('shows no notice when every list is complete', async () => {
    renderStock(NEW, withPost)
    await screen.findByTestId('document-form')
    fireEvent.focus(within(screen.getByTestId('document-form')).getByLabelText('Department'))
    await screen.findByRole('option', { name: /Main store/ })
    expect(screen.queryByTestId('list-truncated')).not.toBeInTheDocument()
  })
})

describe('REQ-959 the empty pickers of the stock document form', () => {
  beforeEach(() => {
    fakeMasters(clientMock, NO_RECORDS)
  })

  it('each of the three pickers says what is missing, why it is needed and links to the screen that creates it', async () => {
    renderStock(NEW, withWriters)
    const states = await emptyStates()
    expect(states).toHaveLength(3)
    expect(states[0]).toHaveTextContent('There is no active department to choose.')
    expect(states[0]).toHaveTextContent('A stock document names the department it moves in.')
    expect(within(states[0]).getByRole('link', { name: 'Create a department' })).toHaveAttribute('href', '/admin/org/units')
    expect(states[1]).toHaveTextContent('There is no active storage place to choose.')
    expect(states[1]).toHaveTextContent('A stock document names the storage place the goods move in.')
    expect(within(states[1]).getByRole('link', { name: 'Create a storage place' })).toHaveAttribute('href', '/admin/locations')
    expect(states[2]).toHaveTextContent('There is no active employee to choose.')
    expect(states[2]).toHaveTextContent('A stock document names the employee responsible for it.')
    expect(within(states[2]).getByRole('link', { name: 'Create an employee' })).toHaveAttribute('href', '/admin/org/employees')
  })

  it('the link is drawn only for a person who may create the record, and the text never changes with the role', async () => {
    // The words of the empty state: what is missing and why it is needed (the link is not a word of the state).
    const wordsOf = (states: HTMLElement[]) =>
      states.map((s) => ({
        title: s.querySelector('.lf-empty__title')?.textContent ?? '',
        text: s.querySelector('.lf-empty__text')?.textContent ?? '',
      }))
    renderStock(NEW, withWriters)
    const withLink = await emptyStates()
    expect(within(withLink[0]).getByRole('link')).toBeInTheDocument()
    cleanup()
    renderStock(NEW, withPost)
    const withoutLink = await emptyStates()
    for (const state of withoutLink) {
      expect(within(state).queryByRole('link')).not.toBeInTheDocument()
    }
    expect(wordsOf(withoutLink)).toEqual(wordsOf(withLink))
  })

  it('the picker of the two-side form says the same', async () => {
    renderStock(`${NEW}?kind=transfer`, withWriters)
    const states = await screen.findAllByTestId('stock-picker-org-unit-from-empty')
    expect(states.length).toBeGreaterThan(0)
    expect(states[0]).toHaveTextContent('There is no active department to choose.')
    expect(within(states[0]).getByRole('link', { name: 'Create a department' })).toHaveAttribute('href', '/admin/org/units')
  })

  it('the words of the three pickers are the ones of the requirement in en, ru and kk', () => {
    expect(stockMessages.en['stock.doc.default.noOrgUnit']).toBe('There is no active department to choose.')
    expect(stockMessages.en['stock.doc.picker.orgUnitReason']).toBe('A stock document names the department it moves in.')
    expect(stockMessages.en['stock.doc.picker.createOrgUnit']).toBe('Create a department')
    expect(stockMessages.en['stock.doc.picker.noPlace']).toBe('There is no active storage place to choose.')
    expect(stockMessages.en['stock.doc.picker.noPlaceReason']).toBe('A stock document names the storage place the goods move in.')
    expect(stockMessages.en['stock.doc.picker.createPlace']).toBe('Create a storage place')
    expect(stockMessages.en['stock.doc.picker.noEmployee']).toBe('There is no active employee to choose.')
    expect(stockMessages.en['stock.doc.picker.noEmployeeReason']).toBe('A stock document names the employee responsible for it.')
    expect(stockMessages.en['stock.doc.picker.createEmployee']).toBe('Create an employee')
    expect(stockMessages.ru['stock.doc.default.noOrgUnit']).toBe('Нет действующего подразделения.')
    expect(stockMessages.ru['stock.doc.picker.orgUnitReason']).toBe('Складской документ указывает подразделение, в котором он движется.')
    expect(stockMessages.ru['stock.doc.picker.createOrgUnit']).toBe('Создать подразделение')
    expect(stockMessages.ru['stock.doc.picker.noPlace']).toBe('Нет действующего места хранения.')
    expect(stockMessages.ru['stock.doc.picker.noPlaceReason']).toBe('Складской документ указывает место хранения, куда движется товар.')
    expect(stockMessages.ru['stock.doc.picker.createPlace']).toBe('Создать место хранения')
    expect(stockMessages.ru['stock.doc.picker.noEmployee']).toBe('Нет действующего сотрудника.')
    expect(stockMessages.ru['stock.doc.picker.noEmployeeReason']).toBe('Складской документ указывает ответственного.')
    expect(stockMessages.ru['stock.doc.picker.createEmployee']).toBe('Создать сотрудника')
    expect(stockMessages.kk['stock.doc.default.noOrgUnit']).toBe('Таңдайтын белсенді бөлімше жоқ.')
    expect(stockMessages.kk['stock.doc.picker.orgUnitReason']).toBe('Қойма құжаты өзгерген бөлімшені көрсетеді.')
    expect(stockMessages.kk['stock.doc.picker.createOrgUnit']).toBe('Бөлімше құру')
    expect(stockMessages.kk['stock.doc.picker.noPlace']).toBe('Таңдайтын белсенді сақтау орны жоқ.')
    expect(stockMessages.kk['stock.doc.picker.noPlaceReason']).toBe('Қойма құжаты тауар жылжитын сақтау орынын көрсетеді.')
    expect(stockMessages.kk['stock.doc.picker.createPlace']).toBe('Сақтау орынын құру')
    expect(stockMessages.kk['stock.doc.picker.noEmployee']).toBe('Таңдайтын белсенді қызметкер жоқ.')
    expect(stockMessages.kk['stock.doc.picker.noEmployeeReason']).toBe('Қойма құжаты жауапты қызметкерді көрсетеді.')
    expect(stockMessages.kk['stock.doc.picker.createEmployee']).toBe('Қызметкер құру')
  })

  it('the screen says it in Russian and in Kazakh too', async () => {
    renderStock(NEW, withWriters)
    await emptyStates()
    await act(async () => useUiLocaleStore.getState().setLocaleTransient('ru'))
    expect(await screen.findByText('Нет действующего подразделения.')).toBeInTheDocument()
    expect(await screen.findByText('Нет действующего места хранения.')).toBeInTheDocument()
    expect(await screen.findByText('Нет действующего сотрудника.')).toBeInTheDocument()
    await act(async () => useUiLocaleStore.getState().setLocaleTransient('kk'))
    expect(await screen.findByText('Таңдайтын белсенді бөлімше жоқ.')).toBeInTheDocument()
    expect(await screen.findByText('Таңдайтын белсенді сақтау орны жоқ.')).toBeInTheDocument()
    expect(await screen.findByText('Таңдайтын белсенді қызметкер жоқ.')).toBeInTheDocument()
  })
})
