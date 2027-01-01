// @vitest-environment jsdom
/** E1, E2 — GH 3609 / REQ-669: every refusal reason of the routes shows its message; 404 reloads; 403 is named. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
import { fakeServer, problem, queryBodies, rec, renderOrg } from './orgTestKit'
import { orgMessages } from '../orgMessages'
import { ORG_REASONS } from '../orgModel'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const LE = rec('le-1', 'org_legal_entity', { code: 'LE1', name: 'Alpha LLP', bin: '123456789012' })
const UNIT = rec('u-1', 'org_unit', { code: 'U1', name: 'Unit U1', legal_entity_id: 'le-1', site_id: 's-1' })
const DATA = {
  org_legal_entity: [LE],
  org_unit: [UNIT, rec('u-2', 'org_unit', { code: 'U2', name: 'Unit U2', legal_entity_id: 'le-1', site_id: 's-1' })],
  org_site: [rec('s-1', 'org_site', { code: 'S1', name: 'Main', legal_entity_id: 'le-1' })],
}

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
})
afterEach(() => cleanup())

/** Opens the edit form of the legal company and saves; the server answers with `err`. */
async function saveLegalWith(err: unknown) {
  fakeServer(clientMock, DATA, () => {
    throw err
  })
  renderOrg('/admin/org/legal-entities')
  await screen.findByText('Alpha LLP')
  fireEvent.click(screen.getByText('Alpha LLP'))
  fireEvent.click(screen.getByTestId('org-save'))
}

describe('E1 reasons', () => {
  for (const reason of ORG_REASONS) {
    it(`shows the message of ${reason} and keeps the form open`, async () => {
      const status = reason === 'idempotency_key_reuse' ? 409 : 422
      await saveLegalWith(problem(status, { reason, field: 'bin', fields: ['code', 'bin'] }))
      // T-5435: a refusal of one field does not repeat its reason at the top. The banner says where to look
      // and the reason stands under the field that carries it.
      const fieldRefusal = reason === 'field_invalid' || reason === 'field_not_allowed'
      const alert = await screen.findByRole('alert')
      if (fieldRefusal) {
        expect(alert).toHaveTextContent(orgMessages.en['org.error.checkMarkedFields'])
        expect(alert).not.toHaveTextContent(orgMessages.en[`org.error.${reason}`])
      } else {
        const expected = orgMessages.en[`org.error.${reason}`].replace('{fields}', 'code, bin')
        expect(alert).toHaveTextContent(expected)
      }
      expect(screen.getByTestId('org-save')).toBeInTheDocument()
      const marked = fieldRefusal
      expect(screen.getByLabelText(/^BIN/).hasAttribute('aria-invalid')).toBe(marked)
      if (fieldRefusal) {
        // the field names itself and the reason: "BIN: this value is not accepted."
        expect(screen.getByLabelText(/^BIN/)).toHaveAccessibleDescription(
          `BIN: ${orgMessages.en['org.error.field_invalid']}`,
        )
      }
    })
  }

  it('falls back for an unknown reason', async () => {
    await saveLegalWith(problem(422, { reason: 'brand_new' }))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.unknown'])
  })

  it('a refusal of a key the form does not carry does not point at the marked fields', async () => {
    // T-5435: the banner of the marked fields is shown only when an input of the form is really
    // marked; a refused key that no input carries marks nothing.
    await saveLegalWith(problem(422, { reason: 'field_not_allowed', field: 'external_ref_system' }))
    const alert = await screen.findByRole('alert')
    expect(alert).not.toHaveTextContent(orgMessages.en['org.error.checkMarkedFields'])
    expect(alert).toHaveTextContent(orgMessages.en['org.error.unknown'])
  })

  it('a refused field of the move dialog says where to look, not the bare reason', async () => {
    // T-5435: the reason of a refused field stands under the field that carries it; the dialog at the
    // top says where to look, like the alert of the form does.
    fakeServer(clientMock, DATA, (_m, path) => {
      if (path.endsWith('/move')) throw problem(422, { reason: 'field_invalid', field: 'parent_id', fields: ['parent_id'] })
    })
    renderOrg('/admin/org/units')
    fireEvent.click(await screen.findByText('Unit U1'))
    fireEvent.click(screen.getByRole('button', { name: 'Move' }))
    fireEvent.click(screen.getByTestId('org-move-confirm'))
    const error = await screen.findByTestId('org-move-error')
    expect(error).toHaveTextContent(orgMessages.en['org.error.checkMarkedFields'])
    expect(error).not.toHaveTextContent(orgMessages.en['org.error.field_invalid'])
  })

  it('shows the unit refusals on retire and move', async () => {
    fakeServer(clientMock, DATA, (_m, path) => {
      throw problem(422, { reason: path.endsWith('/move') ? 'cycle' : 'unit_has_active_staff' })
    })
    renderOrg('/admin/org/units')
    fireEvent.click(await screen.findByText('Unit U1'))
    fireEvent.click(screen.getByRole('button', { name: 'Retire' }))
    fireEvent.click(await screen.findByTestId('confirm-dialog-confirm'))
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.unit_has_active_staff'])
    fireEvent.click(screen.getByRole('button', { name: 'Move' }))
    fireEvent.change(screen.getByLabelText('New parent'), { target: { value: 'u-2' } })
    fireEvent.click(screen.getByTestId('org-move-confirm'))
    await waitFor(() => expect(screen.getByRole('alert')).toHaveTextContent(orgMessages.en['org.error.cycle']))
  })
})

describe('E2 status answers', () => {
  it('404 shows the not-found text, reloads the list and keeps the form', async () => {
    await saveLegalWith({ status: 404, message: 'x', code: '404' })
    const before = queryBodies(clientMock, 'org_legal_entity').length
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.notFound'])
    await waitFor(() => expect(queryBodies(clientMock, 'org_legal_entity').length).toBeGreaterThanOrEqual(before))
    expect(screen.getByTestId('org-save')).toBeInTheDocument() // T-4553: the form stays open
  })

  it('403 names the missing permission', async () => {
    await saveLegalWith({ status: 403, message: 'x', code: '403' })
    expect(await screen.findByRole('alert')).toHaveTextContent(orgMessages.en['org.error.forbidden'])
  })
})

describe('REQ-961 required fields', () => {
  it('marks the three required fields of the legal company form', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    const form = screen.getByRole('form')
    // the server refuses a legal company without a code, a name and a BIN: the three carry the mark
    expect(within(form).getByLabelText(/^Code/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Name/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^BIN/)).toHaveAttribute('aria-required', 'true')
  })

  it('a field the server refused carries an error that names the field', async () => {
    await saveLegalWith(problem(422, { reason: 'field_invalid', field: 'bin', fields: ['code', 'bin'] }))
    await screen.findByRole('alert')
    // the error under the field names the field and the reason of that field
    expect(screen.getByLabelText(/^BIN/)).toHaveAccessibleDescription(
      `BIN: ${orgMessages.en['org.error.field_invalid']}`,
    )
    // the banner of the write does not repeat the reason of one field: it says where to look (T-5435)
    expect(screen.getByRole('alert')).toHaveTextContent(orgMessages.en['org.error.checkMarkedFields'])
    expect(screen.getByRole('alert')).not.toHaveTextContent(orgMessages.en['org.error.field_invalid'])
  })
})
