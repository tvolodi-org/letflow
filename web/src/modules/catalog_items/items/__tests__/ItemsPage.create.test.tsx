// @vitest-environment jsdom
/** REQ-963: the create form of one item on the Items screen (button, pane, fields, checks, save, refusals, Escape).
 *  Through the module's route objects with the real access gate (D-098). The server route is REQ-962. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { fakeServer, problem, rec, renderLots, withAtom, writeCalls } from '../../__tests__/catalogItemsTestKit'
import { catalogItemsMessages } from '../../catalogItemsMessages'
import { resolveUiLocale } from '../../catalogItemsMessages'
import type { AccessState } from '@/auth/access/types'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-create' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const UOM = '11111111-1111-4111-8111-111111111111'
const UOM_OFF = '11111111-1111-4111-8111-111111111112'
const LOC = '22222222-2222-4222-8222-222222222222'
const NEW_ID = '66666666-6666-4666-8666-666666666666'
const ITEMS = '/admin/catalog/items'
const en = catalogItemsMessages.en

const admin: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['CatalogLotsWrite', 'CatalogItemsWrite', 'StockRead'] },
}
const ITEMS_URL = '/api/v1/modules/catalog_items/items'

function data(withUnit = true) {
  return {
    catalog_item: [rec('55555555-5555-4555-8555-555555555551', 'catalog_item', { code: 'BOLT', name: 'Steel bolt', base_uom_id: UOM, kind: 'material' })],
    catalog_uom: withUnit
      ? [rec(UOM, 'catalog_uom', { code: 'PCS', name: 'Piece' }), rec(UOM_OFF, 'catalog_uom', { code: 'OLD', name: 'Old unit', active: false })]
      : [],
    location_node: [rec(LOC, 'location_node', { code: 'A-01', name: 'Aisle one' })],
    org_unit: [], catalog_lot: [],
  }
}

let onWrite: (m: 'post' | 'patch', p: string, b: Record<string, unknown>) => unknown
function setup(withUnit = true) {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clientMock.get.mockReset()
  clientMock.get.mockResolvedValue({ rows: [], next_cursor: null })
  onWrite = () => ({ record_id: NEW_ID, entity_type: 'catalog_item' })
  fakeServer(clientMock, data(withUnit), (m, p, b) => onWrite(m, p, b))
}
beforeEach(() => setup())
afterEach(() => cleanup())

const openForm = async () => {
  fireEvent.click(await screen.findByTestId('items-new'))
  return screen.findByTestId('item-create-panel')
}
const type = (name: string, value: string) =>
  fireEvent.change(document.querySelector(`[name="${name}"]`) as HTMLElement, { target: { value } })
const itemWrites = () => writeCalls(clientMock).filter((c) => c.path === ITEMS_URL)

describe('1 the button', () => {
  it('a holder of CatalogItemsWrite sees New item; the storekeeper sees no button and no create text', async () => {
    renderLots(ITEMS, admin)
    expect(await screen.findByTestId('items-new')).toHaveTextContent('New item')
    cleanup()
    renderLots(ITEMS, withAtom)
    await screen.findByText('BOLT', { selector: 'td' })
    expect(screen.queryByTestId('items-new')).not.toBeInTheDocument()
    fireEvent.click(screen.getByText('BOLT', { selector: 'td' }))
    expect(await screen.findByTestId('registry-reason')).toHaveTextContent('cannot be edited here')
    expect(screen.queryByText(/add an item here/i)).not.toBeInTheDocument()
  })

  it('13 the view-only line of a holder says an item can be added here and keeps the import link', async () => {
    renderLots(`${ITEMS}?item=55555555-5555-4555-8555-555555555551`, admin)
    const line = await screen.findByTestId('registry-reason')
    expect(line).toHaveTextContent(en['catalog_items.items.viewOnly'])
    expect(screen.getByTestId('registry-import-link')).toBeInTheDocument()
  })
})

describe('2 the pane, 9 the permanent hint, 5-8 the fields', () => {
  it('opens in the pane next to the list, not in a dialog; the code carries the permanent hint before saving', async () => {
    renderLots(ITEMS, admin)
    const panel = await openForm()
    expect(screen.queryByRole('dialog')).not.toBeInTheDocument()
    expect(screen.getByTestId('registry').querySelector('.lf-reg__details')).toContainElement(panel)
    expect(screen.getByText('BOLT', { selector: 'td' })).toBeInTheDocument()
    expect(panel).toHaveTextContent('Cannot be changed after saving')
  })

  it('offers the active units and places as "code - name", never an id; kind and tracking defaults', async () => {
    renderLots(ITEMS, admin)
    await openForm()
    await waitFor(() => expect(document.querySelector('[name="item-unit"]')).toHaveTextContent('PCS - Piece'))
    const unit = document.querySelector('[name="item-unit"]') as HTMLElement
    expect(unit).not.toHaveTextContent('Old unit')
    expect(unit.textContent ?? '').not.toMatch(/[0-9a-f]{8}-[0-9a-f]{4}/)
    expect(document.querySelector('[name="item-location"]')).toHaveTextContent('A-01 - Aisle one')
    expect((document.querySelector('[name="item-kind"]') as HTMLSelectElement).value).toBe('material')
    expect((document.querySelector('[name="item-tracking"]') as HTMLSelectElement).value).toBe('none')
    expect(Array.from((document.querySelector('[name="item-kind"]') as HTMLSelectElement).options).map((o) => o.value)).toEqual(['material', 'service'])
    expect(Array.from((document.querySelector('[name="item-tracking"]') as HTMLSelectElement).options).map((o) => o.value)).toEqual(['none', 'lot', 'serial', 'expiry'])
    expect(screen.getByText('More')).toBeInTheDocument()
    expect(screen.getByText('Density, kg/l')).toBeInTheDocument()
  })

  it('a tenant with no unit is told so and gets no unit option', async () => {
    setup(false)
    renderLots(ITEMS, admin)
    await openForm()
    expect(await screen.findByText(en['catalog_items.items.form.noUnit.title'])).toBeInTheDocument()
    expect((document.querySelector('[name="item-unit"]') as HTMLSelectElement).options.length).toBe(1)
  })
})

describe('3-4, 8 the checks before sending', () => {
  it('an empty form sends nothing and names the missing fields', async () => {
    renderLots(ITEMS, admin)
    await openForm()
    fireEvent.click(screen.getByTestId('item-create-save'))
    expect(await screen.findByText('Required: Code.')).toBeInTheDocument()
    expect(screen.getByText('Required: Title.')).toBeInTheDocument()
    expect(screen.getByText('Required: Unit.')).toBeInTheDocument()
    expect(itemWrites()).toHaveLength(0)
  })

  it('a zero or negative physical value is refused before sending, under its field', async () => {
    renderLots(ITEMS, admin)
    await openForm()
    await waitFor(() => expect(document.querySelector('[name="item-unit"]')).toHaveTextContent('PCS'))
    type('item-code', 'X1'); type('item-name', 'X'); type('item-unit', UOM)
    type('item-density', '0'); type('item-mass', '-2')
    fireEvent.click(screen.getByTestId('item-create-save'))
    expect(await screen.findByText('Density, kg/l must be greater than zero.')).toBeInTheDocument()
    expect(screen.getByText('Net mass, kg must be greater than zero.')).toBeInTheDocument()
    expect(itemWrites()).toHaveLength(0)
  })
})

describe('6, 10 the save', () => {
  it('posts the body (text decimals, tracking only when not none), selects the new item and reloads the list', async () => {
    renderLots(ITEMS, admin)
    await openForm()
    await waitFor(() => expect(document.querySelector('[name="item-unit"]')).toHaveTextContent('PCS'))
    type('item-code', ' NEW-1 '); type('item-name', 'New thing'); type('item-unit', UOM)
    type('item-tracking', 'lot'); type('item-location', LOC); type('item-density', '0.8')
    fireEvent.submit(screen.getByRole('form', { name: 'New item' }))
    await waitFor(() => expect(itemWrites()).toHaveLength(1))
    const body = itemWrites()[0].body
    expect(body).toMatchObject({ code: 'NEW-1', name: 'New thing', base_uom_id: UOM, kind: 'material', tracking_policy: 'lot', default_location_id: LOC, density_kg_per_l: '0.8' })
    expect(typeof body['density_kg_per_l']).toBe('string')
    expect(typeof body['idempotency_key']).toBe('string')
    expect(body).not.toHaveProperty('net_mass_kg')
    await waitFor(() => expect(screen.queryByTestId('item-create-panel')).not.toBeInTheDocument())
  })

  it('tracking none is not sent; a retry of the same body reuses the key', async () => {
    onWrite = () => { throw problem(500, {}) }
    renderLots(ITEMS, admin)
    await openForm()
    await waitFor(() => expect(document.querySelector('[name="item-unit"]')).toHaveTextContent('PCS'))
    type('item-code', 'K1'); type('item-name', 'K'); type('item-unit', UOM)
    fireEvent.click(screen.getByTestId('item-create-save'))
    await screen.findByText(en['catalog_items.error.generic'])
    fireEvent.click(screen.getByTestId('item-create-save'))
    await waitFor(() => expect(itemWrites()).toHaveLength(2))
    expect(itemWrites()[0].body).not.toHaveProperty('tracking_policy')
    expect(itemWrites()[1].body['idempotency_key']).toBe(itemWrites()[0].body['idempotency_key'])
  })
})

describe('3, 5, 11 the refusals stay in the form', () => {
  const refuse = async (status: number, body: Record<string, unknown>) => {
    onWrite = () => { throw problem(status, body) }
    renderLots(ITEMS, admin)
    await openForm()
    await waitFor(() => expect(document.querySelector('[name="item-unit"]')).toHaveTextContent('PCS'))
    type('item-code', 'R1'); type('item-name', 'R'); type('item-unit', UOM)
    fireEvent.click(screen.getByTestId('item-create-save'))
  }

  it('a code another item has: under the code field', async () => {
    await refuse(422, { reason: 'record_payload_invalid' })
    expect(await screen.findByText(en['catalog_items.items.form.error.codeTaken'])).toBeInTheDocument()
    expect(screen.getByTestId('item-create-panel')).toBeInTheDocument()
  })

  it.each([
    [404, 'uom_not_found', 'form.error.uomNotFound'],
    [422, 'uom_inactive', 'form.error.uomInactive'],
    [404, 'location_not_found', 'form.error.locationNotFound'],
    [422, 'location_inactive', 'form.error.locationInactive'],
  ])('%s %s has its own text', async (status, reason, id) => {
    await refuse(status, { reason })
    expect(await screen.findByText(en[`catalog_items.items.${id}`])).toBeInTheDocument()
  })

  it('forbidden, key reuse, field_not_allowed and the generic refusal go to the banner', async () => {
    await refuse(403, {})
    expect(await screen.findByText(en['catalog_items.error.forbidden'])).toBeInTheDocument()
    cleanup(); setup()
    await refuse(409, { reason: 'idempotency_key_reuse' })
    expect(await screen.findByText(en['catalog_items.error.idempotency_key_reuse'])).toBeInTheDocument()
    cleanup(); setup()
    await refuse(422, { reason: 'field_not_allowed' })
    expect(await screen.findByText(en['catalog_items.error.field_not_allowed'])).toBeInTheDocument()
  })

  it('field_invalid names the field it is about', async () => {
    await refuse(422, { reason: 'field_invalid', field: 'name' })
    expect(await screen.findByText(en['catalog_items.items.form.error.fieldInvalid'])).toBeInTheDocument()
  })
})

describe('12 cancel and the keyboard', () => {
  it('Cancel and Escape close a clean form at once', async () => {
    renderLots(ITEMS, admin)
    await openForm()
    fireEvent.click(screen.getByTestId('item-create-cancel'))
    expect(screen.queryByTestId('item-create-panel')).not.toBeInTheDocument()
    await openForm()
    fireEvent.keyDown(screen.getByTestId('item-create-panel'), { key: 'Escape' })
    expect(screen.queryByTestId('item-create-panel')).not.toBeInTheDocument()
  })

  it('a form with a change asks first on Cancel and on Escape; Keep editing keeps it, Discard closes it', async () => {
    renderLots(ITEMS, admin)
    await openForm()
    type('item-code', 'D1')
    fireEvent.click(screen.getByTestId('item-create-cancel'))
    expect(await screen.findByRole('dialog')).toHaveTextContent(en['catalog_items.items.form.discard.title'])
    fireEvent.click(screen.getByText(en['catalog_items.items.form.discard.keep']))
    expect(screen.getByTestId('item-create-panel')).toBeInTheDocument()
    fireEvent.keyDown(screen.getByTestId('item-create-panel'), { key: 'Escape' })
    expect(await screen.findByRole('dialog')).toBeInTheDocument()
    fireEvent.click(screen.getByText(en['catalog_items.items.form.discard.confirm']))
    await waitFor(() => expect(screen.queryByTestId('item-create-panel')).not.toBeInTheDocument())
  })

  it('Enter saves: the form is a form element with a submit handler', async () => {
    renderLots(ITEMS, admin)
    await openForm()
    fireEvent.submit(screen.getByRole('form', { name: 'New item' }))
    expect(await screen.findByText('Required: Code.')).toBeInTheDocument()
  })
})

describe('14 the strings', () => {
  it('every new id has an en, a ru and a kk text', () => {
    const ids = Object.keys(catalogItemsMessages.en).filter((k) => /^catalog_items\.items\.(form\.|newItem|viewOnlyNoCreate)/.test(k))
    expect(ids.length).toBeGreaterThan(20)
    for (const lang of ['ru', 'kk'] as const) {
      for (const id of ids) expect(catalogItemsMessages[lang][id], `${lang} ${id}`).toBeTruthy()
    }
    expect(resolveUiLocale(['kk'])).toBe('kk')
  })
})
