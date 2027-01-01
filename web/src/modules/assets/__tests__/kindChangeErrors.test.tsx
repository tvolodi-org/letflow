// @vitest-environment jsdom
/** REQ-761 criterion 3 — the refusals of a change of kind: every reason of REQ-759 and REQ-760 has its own message in
 *  en, ru and kk; a reason with a line number marks that line, a reason with a field name or a side marks that field.
 *  Network mocked. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { assetsMessages } from '../assetsMessages'
import { placeError } from '../documents/documentForm'
import { kindChangeRefusalField } from '../documents/kindChangeForm'
import { DOCS, LIST, MASTERS, assetDoc, fakeDocument, fakeMasters, rec, refusal, renderAssets, withAll } from './registerTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-assets' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const DATA = {
  ...MASTERS,
  catalog_item: [rec('i1', 'catalog_item', { code: 'CH', name: 'Chair', base_uom_id: 'm1', tracking_policy: 'none' })],
  catalog_uom: [rec('m1', 'catalog_uom', { code: 'pcs' })],
  catalog_lot: [],
}

/** The refusals of REQ-759 (the issue checks) and of REQ-760 (the posting). */
const REASONS = [
  'item_not_active', 'unit_not_valid', 'lot_not_valid', 'lot_required', 'lot_not_allowed', 'lot_expiry_missing',
  'tracking_policy_not_supported', 'tracking_invalid', 'location_not_active', 'not_linked', 'inventory_number_taken',
  'insufficient_stock', 'posting_is_paired',
] as const

const SAVED = assetDoc({
  kind: 'kind_change', location_id: undefined, material_responsible_id: undefined, actual_user_id: undefined, reason_text: 'r', note: null,
  lines: [{
    line_id: 'x1', line_no: 1, quantity: '5.000000000', catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: null, stock_location_id: 'l1',
    stock_responsible_id: 'e1', target_kind: 'low_value', asset_org_unit_id: 'u2', asset_location_id: 'l1', material_responsible_id: 'e2',
    actual_user_id: 'e1', inventory_number: 'LV-1', asset_name: 'Chair',
  }],
})

function serve() {
  fakeMasters(clientMock, DATA)
  fakeDocument(clientMock, SAVED)
}

beforeEach(() => {
  for (const m of Object.values(clientMock)) m.mockReset()
  serve()
  window.localStorage.clear()
  useUiLocaleStore.getState().setLocaleTransient('en')
})
afterEach(() => {
  cleanup()
  window.localStorage.clear()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

const err = (details: Record<string, unknown>) => ({ status: 422, details })

describe('REQ-761 criterion 3: every refusal has its own text in three languages', () => {
  it('the catalogue holds a text for every reason, and ru and kk are not the English one', () => {
    for (const r of REASONS) {
      const id = `assets.doc.error.${r}`
      for (const l of ['en', 'ru', 'kk'] as const) {
        expect(assetsMessages[l][id], `${l} ${id}`).toBeTruthy()
        expect(assetsMessages[l][id]!.trim(), `${l} ${id}`).not.toBe('')
      }
      expect(assetsMessages.ru[id], `ru ${id}`).not.toBe(assetsMessages.en[id])
      expect(assetsMessages.kk[id], `kk ${id}`).not.toBe(assetsMessages.en[id])
    }
  })
  it('the two texts of REQ-756 criterion 5 keep their own messages', () => {
    for (const r of ['not_linked_stock', 'not_linked_asset']) {
      for (const l of ['en', 'ru', 'kk'] as const) expect(assetsMessages[l][`assets.doc.error.${r}`], `${l} ${r}`).toBeTruthy()
    }
  })
})

describe('REQ-761 criterion 3: where a refusal is shown', () => {
  it('a reason with a line number marks that line; a field or a side marks that field', () => {
    expect(placeError(err({ reason: 'item_not_active', line_no: 2 }), 'kind_change').key).toBe('lines.1.itemId')
    expect(placeError(err({ reason: 'unit_not_valid', line_no: 1 }), 'kind_change').key).toBe('lines.0.uomId')
    expect(placeError(err({ reason: 'lot_not_valid', line_no: 1 }), 'kind_change').key).toBe('lines.0.lotId')
    expect(placeError(err({ reason: 'lot_required', line_no: 1 }), 'kind_change').key).toBe('lines.0.lotId')
    expect(placeError(err({ reason: 'lot_not_allowed', line_no: 1 }), 'kind_change').key).toBe('lines.0.lotId')
    expect(placeError(err({ reason: 'lot_expiry_missing', line_no: 1 }), 'kind_change').key).toBe('lines.0.lotId')
    expect(placeError(err({ reason: 'tracking_policy_not_supported', line_no: 1 }), 'kind_change').key).toBe('lines.0.itemId')
    expect(placeError(err({ reason: 'tracking_invalid', line_no: 1 }), 'kind_change').key).toBe('lines.0.lotId')
    expect(placeError(err({ reason: 'location_not_active', line_no: 1 }), 'kind_change').key).toBe('lines.0.stockLocationId')
    expect(placeError(err({ reason: 'not_linked', line_no: 1, side: 'stock' }), 'kind_change').key).toBe('lines.0.stockLocationId')
    expect(placeError(err({ reason: 'not_linked', line_no: 1, side: 'asset' }), 'kind_change').key).toBe('lines.0.assetLocationId')
    expect(placeError(err({ reason: 'inventory_number_taken', line_no: 1 }), 'kind_change').key).toBe('lines.0.inventoryNumber')
    expect(placeError(err({ reason: 'insufficient_stock', line_no: 1 }), 'kind_change').key).toBe('lines.0.quantity')
    // the pair of the registers stands over the document: no line, no field
    expect(placeError(err({ reason: 'posting_is_paired' }), 'kind_change')).toEqual({ key: null, messageId: 'assets.doc.error.posting_is_paired' })
    expect(kindChangeRefusalField('posting_is_paired', undefined, undefined)).toBeUndefined()
  })
})

describe('REQ-761 criterion 3: the refusal is shown in the language of the screen', () => {
  async function saveAndRefuse(reason: string, extra: Record<string, unknown> = {}, locale?: 'ru' | 'kk') {
    // the refusal waits for the language of the screen: the answer is written in the language that is active then
    let rejectPut: (e: unknown) => void = () => undefined
    clientMock.put.mockImplementation(() => new Promise((_res, rej) => { rejectPut = rej }))
    renderAssets(`${LIST}/d1`, withAll)
    fireEvent.click(await screen.findByRole('button', { name: 'Edit' }))
    await waitFor(() => expect(screen.getByTestId('document-form')).toBeInTheDocument())
    fireEvent.click(screen.getByRole('button', { name: 'Save' }))
    await waitFor(() => expect(clientMock.put).toHaveBeenCalled())
    if (locale !== undefined) act(() => useUiLocaleStore.getState().setLocaleTransient(locale))
    rejectPut(refusal(422, reason, extra))
  }

  it('the tracking of the item marks the item of the line (en)', async () => {
    await saveAndRefuse('tracking_policy_not_supported', { line_no: 1 })
    const row = await screen.findByTestId('line-editor-row')
    await waitFor(() => expect(row).toHaveClass('is-error'))
    expect(within(row).getByText('This item is tracked by serial number. A change of kind cannot take it yet.')).toBeInTheDocument()
  })
  it('the missing stock marks the quantity of the line (en)', async () => {
    await saveAndRefuse('insufficient_stock', { line_no: 1 })
    const row = await screen.findByTestId('line-editor-row')
    await waitFor(() => expect(row).toHaveClass('is-error'))
    expect(within(row).getByText('There is not enough of this item in stock at this place. Reduce the quantity or choose another place.')).toBeInTheDocument()
  })
  it('the pair of the registers stands over the document (en)', async () => {
    await saveAndRefuse('posting_is_paired')
    expect(await screen.findByText('The stock side and the asset side are reversed only together. Reverse the document itself.')).toBeInTheDocument()
  })
  it('the same refusals speak Russian', async () => {
    await saveAndRefuse('tracking_policy_not_supported', { line_no: 1 }, 'ru')
    const row = await screen.findByTestId('line-editor-row')
    await waitFor(() => expect(row).toHaveClass('is-error'))
    expect(within(row).getByText('Позиция учитывается по серийным номерам. Сменить её вид учёта пока нельзя.')).toBeInTheDocument()
  })
  it('the same refusals speak Kazakh', async () => {
    await saveAndRefuse('insufficient_stock', { line_no: 1 }, 'kk')
    const row = await screen.findByTestId('line-editor-row')
    await waitFor(() => expect(row).toHaveClass('is-error'))
    expect(within(row).getByText('Бұл орында позицияның қоры жеткіліксіз. Санын азайтыңыз немесе басқа орынды таңдаңыз.')).toBeInTheDocument()
  })
})

describe('REQ-761: the reverse of a change of kind is open and says what it does', () => {
  it('the dialog of the reverse carries the sentence of the two registers', async () => {
    const posted = { ...SAVED, state: 'posted', number: 'AKC-1', posted_at: '2026-11-04T06:00:00Z' }
    fakeDocument(clientMock, posted)
    renderAssets(`${LIST}/d1`, withAll)
    fireEvent.click(await screen.findByRole('button', { name: 'Reverse' }))
    expect(await screen.findByTestId('reverse-kind-change-note')).toHaveTextContent(
      'The goods return to stock and the asset cards made by this document are retired.',
    )
    expect(screen.getByTestId('reason-dialog')).toBeInTheDocument()
    expect(clientMock.get.mock.calls.some(([p]) => p === `${DOCS}/d1`)).toBe(true)
  })
})
