// @vitest-environment jsdom
/** F1–F5 — REQ-766 (the web of the count freeze, stock counts): the freeze switch of the count order form, the
 *  freeze banner of the count screen, the text of the posting panel and the three languages. Network mocked. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { countsEn, countsKk, countsRu } from '../counts/countsMessages'
import { BASE, LIST, fakeCounts, order, renderCounts, writes } from './countsTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-counts' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), put: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => cleanup())

/** The end of the freeze, as the count screen shows a time (the tenant zone). */
const UNTIL = 'Nov 10, 2026 09:00'
const COUNTING = { status: 'counting' } as const

async function openForm() {
  fakeCounts(clientMock)
  renderCounts(LIST)
  await userEvent.click(await screen.findByTestId('count-new'))
  const form = await screen.findByTestId('count-order-form')
  await waitFor(() => expect(within(form).getByRole('option', { name: 'Main store' })).toBeInTheDocument())
  await userEvent.selectOptions(within(form).getByLabelText('Department'), 'u1')
  // the shared date-time field takes a date and a time under one label (GUI audit F23)
  fireEvent.change(within(form).getByLabelText('Planned start, date'), { target: { value: '2026-11-10' } })
  fireEvent.change(within(form).getByLabelText('Planned start, time'), { target: { value: '09:00' } })
  fireEvent.change(within(form).getByLabelText('Planned end, date'), { target: { value: '2026-11-11' } })
  fireEvent.change(within(form).getByLabelText('Planned end, time'), { target: { value: '18:30' } })
  await userEvent.selectOptions(within(form).getByLabelText('Chair of the commission'), 'e1')
  await userEvent.click(await within(screen.getByTestId('locations')).findByLabelText('Shelf A'))
  return form
}

describe('F1 the freeze switch of the order form', () => {
  it('is off for a new order and the create body carries freeze_locations false', async () => {
    const form = await openForm()
    expect(within(form).getByTestId('count-freeze')).not.toBeChecked()
    await userEvent.click(screen.getByTestId('count-save'))
    await waitFor(() => expect(writes(clientMock)).toHaveLength(1))
    expect(writes(clientMock)[0]).toEqual(['POST', BASE, {
      org_unit_id: 'u1', kind: 'full', planned_start: '2026-11-10T09:00:00+05:00', planned_end: '2026-11-11T18:30:00+05:00',
      chair_employee_id: 'e1', member_employee_ids: [], location_ids: ['l1'], note: null, freeze_locations: false,
    }])
  })

  it('sends freeze_locations true when the switch is on', async () => {
    const form = await openForm()
    await userEvent.click(within(form).getByTestId('count-freeze'))
    expect(within(form).getByTestId('count-freeze')).toBeChecked()
    await userEvent.click(screen.getByTestId('count-save'))
    await waitFor(() => expect(writes(clientMock)).toHaveLength(1))
    const body = writes(clientMock)[0][2] as Record<string, unknown>
    expect(body.freeze_locations).toBe(true)
  })

  it('shows the flag of the order and an edit that turns it off sends false', async () => {
    fakeCounts(clientMock, { orders: [order({ freeze_locations: true })] })
    renderCounts(`${LIST}/c1`)
    await userEvent.click(await screen.findByTestId('count-edit'))
    const form = await screen.findByTestId('count-order-form')
    expect(within(form).getByTestId('count-freeze')).toBeChecked()
    await userEvent.click(within(form).getByTestId('count-freeze'))
    await userEvent.click(screen.getByTestId('count-save'))
    await waitFor(() => expect(writes(clientMock)).toHaveLength(1))
    const [method, path, body] = writes(clientMock)[0]
    expect(method).toBe('PUT')
    expect(path).toBe(`${BASE}/c1`)
    expect((body as Record<string, unknown>).freeze_locations).toBe(false)
  })

  it('names the switch and its help text', async () => {
    const form = await openForm()
    expect(within(form).getByLabelText(countsEn['counts.form.freeze'])).toBeInTheDocument()
    expect(within(form).getByText(countsEn['counts.form.freezeHint'])).toBeInTheDocument()
  })

  it('is read-only after the issue: an issued order is not edited any more, so the switch is not offered', async () => {
    fakeCounts(clientMock, { orders: [order({ ...COUNTING, freeze_locations: true, freeze_state: 'active' })] })
    renderCounts(`${LIST}/c1`)
    await screen.findByTestId('count-facts')
    expect(screen.queryByTestId('count-edit')).toBeNull()
    expect(screen.queryByTestId('count-freeze')).toBeNull()
  })
})

describe('F2 the freeze banner of the count screen', () => {
  it('shows the end time while the freeze is in force', async () => {
    fakeCounts(clientMock, {
      orders: [order({ ...COUNTING, freeze_locations: true, freeze_state: 'active', freeze_until: '2026-11-10T04:00:00Z' })],
    })
    renderCounts(`${LIST}/c1`)
    const banner = await screen.findByTestId('count-freeze-banner')
    expect(banner).toHaveTextContent(countsEn['counts.detail.freeze'])
    expect(banner).toHaveTextContent(countsEn['counts.freeze.banner.active'].replace('{time}', UNTIL))
  })

  it('shows the expired text with its time', async () => {
    fakeCounts(clientMock, {
      orders: [order({ ...COUNTING, freeze_locations: true, freeze_state: 'expired', freeze_until: '2026-11-10T04:00:00Z' })],
    })
    renderCounts(`${LIST}/c1`)
    const banner = await screen.findByTestId('count-freeze-banner')
    expect(banner).toHaveTextContent(countsEn['counts.freeze.banner.expired'].replace('{time}', UNTIL))
  })

  it('shows the reason when the freeze is over', async () => {
    fakeCounts(clientMock, {
      orders: [order({ ...COUNTING, freeze_locations: true, freeze_state: 'ended', freeze_end_reason: 'cancelled' })],
    })
    renderCounts(`${LIST}/c1`)
    const banner = await screen.findByTestId('count-freeze-banner')
    expect(banner).toHaveTextContent(countsEn['counts.freeze.banner.ended'].replace('{reason}', countsEn['counts.freeze.reason.cancelled']))
  })

  it('shows the expired reason when the freeze ran out', async () => {
    fakeCounts(clientMock, {
      orders: [order({ ...COUNTING, freeze_locations: true, freeze_state: 'ended', freeze_end_reason: 'expired' })],
    })
    renderCounts(`${LIST}/c1`)
    const banner = await screen.findByTestId('count-freeze-banner')
    expect(banner).toHaveTextContent(countsEn['counts.freeze.banner.ended'].replace('{reason}', countsEn['counts.freeze.reason.expired']))
    // the reason of the order, not the reason the screen would fall back to
    expect(banner).not.toHaveTextContent(countsEn['counts.freeze.reason.posted'])
  })

  it('shows no banner without the freeze', async () => {
    fakeCounts(clientMock, { orders: [order({ ...COUNTING })] })
    renderCounts(`${LIST}/c1`)
    await screen.findByTestId('count-facts')
    expect(screen.queryByTestId('count-freeze-banner')).toBeNull()
  })

  it('shows no banner when the freeze has not started yet', async () => {
    fakeCounts(clientMock, { orders: [order({ ...COUNTING, freeze_locations: true, freeze_state: 'none' })] })
    renderCounts(`${LIST}/c1`)
    await screen.findByTestId('count-facts')
    expect(screen.queryByTestId('count-freeze-banner')).toBeNull()
  })
})

describe('F3 the three languages', () => {
  it('shows the banner in ru and kk', async () => {
    fakeCounts(clientMock, {
      orders: [order({ ...COUNTING, freeze_locations: true, freeze_state: 'active', freeze_until: '2026-11-10T04:00:00Z' })],
    })
    renderCounts(`${LIST}/c1`)
    await screen.findByTestId('count-freeze-banner')
    for (const [l, cat] of [['ru', countsRu], ['kk', countsKk]] as const) {
      act(() => useUiLocaleStore.getState().setLocaleTransient(l))
      const banner = screen.getByTestId('count-freeze-banner')
      expect(banner).toHaveTextContent(cat['counts.detail.freeze'])
      // the time is written in the language of the screen, so only the words around it are compared
      expect(banner).toHaveTextContent(cat['counts.freeze.banner.active'].split('{time}')[0])
    }
  })

  it('shows the switch and its help text in ru and kk', async () => {
    const form = await openForm()
    for (const [l, cat] of [['ru', countsRu], ['kk', countsKk]] as const) {
      act(() => useUiLocaleStore.getState().setLocaleTransient(l))
      expect(within(form).getByLabelText(cat['counts.form.freeze'])).toBeInTheDocument()
      expect(within(form).getByText(cat['counts.form.freezeHint'])).toBeInTheDocument()
    }
  })
})

describe('F4 the posting panel', () => {
  /** What the panel must say: a count ordered with the freeze option refuses stock documents into its locations
   *  (REQ-766). The sentences are written out here on purpose and not taken from the catalogue - the case must
   *  turn red when the catalogue falls back to the old wording, which only said that movements "are blocked". */
  const REFUSES = {
    en: 'refuses stock documents into its locations and into the locations below them',
    ru: 'отклоняет документы по движениям товара',
    kk: 'тауар қозғалыстарының құжаттарын',
  } as const
  /** The name of the option, as the screen writes it. */
  const OPTION = { en: '"freeze locations"', ru: '«заморозить места»', kk: '«орындарды мұздату»' } as const

  it('names the freeze option of the order and what it refuses', async () => {
    fakeCounts(clientMock, {
      orders: [order({ status: 'signed', sheet_document_id: 's1', differences_document_id: 'd2', differences_signed_at: '2026-11-10T10:00:00Z', posting_state: 'none' })],
    })
    renderCounts(`${LIST}/c1`)
    const panel = await screen.findByTestId('posting-panel')
    expect(panel).toHaveTextContent(OPTION.en)
    expect(panel).toHaveTextContent(REFUSES.en)
    for (const l of ['ru', 'kk'] as const) {
      act(() => useUiLocaleStore.getState().setLocaleTransient(l))
      const text = screen.getByTestId('posting-panel')
      expect(text).toHaveTextContent(OPTION[l])
      expect(text).toHaveTextContent(REFUSES[l])
    }
  })
})
