// @vitest-environment jsdom
/** REQ-822 (K7c): the count result (the differences, the decisions and the signing texts) against a fake API.
 *  Criterion 2: the not-set-up text and the text of a person outside the role, with no sign button.
 *  Criterion 3: the decision choice offers only the alternatives of the line's difference kind and asks for a reason
 *  for "no change in the register".
 *  The seven points of the design (the look at the first screens): a decision that is not saved is never lost at the
 *  signing, the save action appears only when the choice or the reason was changed, a line with one possible
 *  decision carries the same label as the others, the sentence about who signs stands on the left and names the role
 *  as the list of roles names it, the facts of the order are folded in the result, and the signed result says who
 *  signed and when and names the drafts. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, screen, waitFor, within } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { AccessState } from '@/auth/access/types'
import type { CountResult, CountResultLine, CountResultSigner } from '../counts/assetCounts.api'
import { draftCount } from '../counts/countResultModel'
import { COUNTS, COUNT_MASTERS, FULL, LIST, READ_ONLY, order } from './assetCountsTestKit'
import { fakeMasters, refusal, renderAssets } from './registerTestKit'

expect.extend(jestDomMatchers)
afterEach(() => cleanup())

const clientMock = vi.hoisted(() => ({ post: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn(), getBlob: vi.fn() }))
vi.mock('@/api/client', () => ({ client: clientMock }))
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { tenant_id: 't1', display_name: 'Dana S.' } }) }))

const SIGNER: CountResultSigner = { name: 'accountant', configured: true, held: true }

const resultLine = (n: number, over: Partial<CountResultLine> = {}): CountResultLine => ({
  line_no: n,
  difference: 'shortage',
  proposed_decision: 'writeoff',
  decision: 'writeoff',
  reason_text: null,
  decided_by: null,
  decided_at: null,
  asset_id: `a${n}`,
  asset_kind: 'fixed',
  inventory_number: `FA-000${n}`,
  name: `Asset ${n}`,
  description: null,
  book_quantity: '1',
  counted_quantity: '0',
  condition: null,
  quantity: '1',
  from: { org_unit_id: 'u1', location_id: 'l1', material_responsible_id: 'e1', actual_user_id: null },
  to: null,
  document_kind: null,
  document_id: null,
  document_state: null,
  ...over,
})

interface Fake {
  status?: string
  signer?: Partial<CountResultSigner>
  lines?: CountResultLine[]
  fail?: Record<string, unknown>
  signedAt?: string | null
}

function resultOf(f: Fake): CountResult {
  const lines = f.lines ?? [resultLine(1)]
  return {
    count_id: 'c1',
    status: f.status ?? 'sheet_signed',
    sheet_document_id: 'sd1',
    sheet_number: 'AC-0001',
    signer_role: { ...SIGNER, ...(f.signer ?? {}) },
    result_document_id: f.status === 'signed' ? 'rd1' : null,
    result_number: f.status === 'signed' ? 'ACR-2026-000001' : null,
    signed_at: f.signedAt ?? (f.status === 'signed' ? '2026-11-20T09:00:00Z' : null),
    signed_by: f.status === 'signed' ? 'user-2' : null,
    line_count: lines.length,
    too_large: false,
    lines,
  }
}

function fake(f: Fake = {}) {
  const current = order({ status: f.status ?? 'sheet_signed', sheet_document_id: 'sd1', sheet_number: 'AC-0001' })
  fakeMasters(clientMock, COUNT_MASTERS)
  const masters = clientMock.post.getMockImplementation()!
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === `${COUNTS}/c1/result`) return resultOf(f)
    if (path === `${COUNTS}/c1`) return current
    if (path === COUNTS) return { rows: [current], next_cursor: null }
    return { rows: [], next_cursor: null }
  })
  clientMock.post.mockImplementation(async (path: string) => {
    if (path === '/api/v1/entities/query') return masters(path)
    const key = `POST ${path.replace(`${COUNTS}/c1`, '')}`
    if (f.fail && key in f.fail) throw f.fail[key]
    return current
  })
  clientMock.put.mockImplementation(async (path: string) => {
    const key = `PUT ${path.replace(`${COUNTS}/c1`, '')}`
    if (f.fail && key in f.fail) throw f.fail[key]
    return resultLine(1)
  })
}

const puts = () => clientMock.put.mock.calls.map(([p, b]) => [String(p), b])
const posts = () => clientMock.post.mock.calls.filter(([p]) => String(p).startsWith(COUNTS)).map(([p, b]) => [String(p), b])

const open = async (access: AccessState = FULL) => {
  renderAssets(`${LIST}/c1`, access)
  await screen.findByTestId('count-facts')
}

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.get.mockReset()
  clientMock.put.mockReset()
  clientMock.getBlob.mockReset()
  act(() => useUiLocaleStore.getState().setLocale('en'))
})

describe('count result: who signs (criterion 2)', () => {
  it('shows the not-set-up text with the role name and no sign button', async () => {
    fake({ signer: { name: 'accountant', configured: false, held: false } })
    await open()
    await waitFor(() =>
      expect(screen.getByTestId('result-sign-text')).toHaveTextContent(
        'The signing role Accountant is not set up in this company. Ask your administrator.',
      ),
    )
    expect(screen.queryByTestId('result-sign-button')).toBeNull()
  })

  it('shows the role that signs and no sign button for a person outside the role', async () => {
    fake({ signer: { name: 'accountant', configured: true, held: false } })
    await open()
    await waitFor(() => expect(screen.getByTestId('result-sign-text')).toHaveTextContent('The result is signed by the role Accountant.'))
    expect(screen.queryByTestId('result-sign-button')).toBeNull()
  })

  it('names the person of the approval route when the route names one', async () => {
    fake({ signer: { name: '', configured: true, held: false } })
    await open()
    await waitFor(() =>
      expect(screen.getByTestId('result-sign-text')).toHaveTextContent('The result is signed by the person named in the approval route.'),
    )
    expect(screen.queryByTestId('result-sign-button')).toBeNull()
  })

  it('offers the sign action to the signer and says how many drafts it makes', async () => {
    fake({ lines: [resultLine(1), resultLine(2, { difference: 'location_mismatch', proposed_decision: 'handover', decision: 'handover' })] })
    await open()
    const button = await screen.findByTestId('result-sign-button')
    await userEvent.click(button)
    const dialog = await screen.findByRole('dialog')
    expect(within(dialog).getByText('2 draft documents will be created. The register changes only when they are posted.')).toBeInTheDocument()
  })
})

describe('count result: the decision of a line (criterion 3)', () => {
  it('offers only the alternatives of the difference kind and asks for a reason for "no change"', async () => {
    fake({ lines: [resultLine(1)] })
    await open()
    const choice = await screen.findByTestId('result-choice-select-1')
    expect(within(choice).getAllByRole('option').map((o) => (o as HTMLOptionElement).value)).toEqual([
      'writeoff',
      'no_register_change',
    ])
    await userEvent.selectOptions(choice, 'no_register_change')
    const reason = await screen.findByTestId('result-reason-1')
    expect(reason).toBeInTheDocument()
    // The decision is saved only with the reason: the field says what is missing and is in the error state.
    await userEvent.click(screen.getByTestId('result-save-1'))
    expect(within(screen.getByTestId('result-decision-1')).getByText('A reason is required.')).toBeInTheDocument()
    expect(screen.getByTestId('result-decision-1').querySelector('.lf-field--error')).not.toBeNull()
    expect(puts()).toEqual([])
    await userEvent.type(reason, 'The asset was lent to another branch')
    await userEvent.click(screen.getByTestId('result-save-1'))
    await waitFor(() =>
      expect(puts()).toEqual([
        [`${COUNTS}/c1/result/lines/1`, { decision: 'no_register_change', reason_text: 'The asset was lent to another branch' }],
      ]),
    )
  })

  it('saves a decision that is not "no change" without a reason', async () => {
    fake({ lines: [resultLine(1, { difference: 'condition', proposed_decision: 'no_register_change', decision: 'no_register_change' })] })
    await open()
    const choice = await screen.findByTestId('result-choice-select-1')
    expect(within(choice).getAllByRole('option').map((o) => (o as HTMLOptionElement).value)).toEqual([
      'no_register_change',
      'writeoff',
    ])
    await userEvent.selectOptions(choice, 'writeoff')
    expect(screen.queryByTestId('result-reason-1')).toBeNull()
    await userEvent.click(screen.getByTestId('result-save-1'))
    await waitFor(() => expect(puts()).toEqual([[`${COUNTS}/c1/result/lines/1`, { decision: 'writeoff' }]]))
  })

  it('asks for a reason when a saved decision is changed back to "no change"', async () => {
    // The server holds a write off; the proposal of the line is "no change". Whoever saves "no change" gives a
    // reason: the server asks for one with every "no change" decision, also when it is chosen again.
    fake({ lines: [resultLine(1, { difference: 'condition', proposed_decision: 'no_register_change', decision: 'writeoff' })] })
    await open()
    const choice = await screen.findByTestId('result-choice-select-1')
    await userEvent.selectOptions(choice, 'no_register_change')
    const reason = await screen.findByTestId('result-reason-1')
    await userEvent.type(reason, 'The asset was lent to another branch')
    await userEvent.click(screen.getByTestId('result-save-1'))
    await waitFor(() =>
      expect(puts()).toEqual([
        [`${COUNTS}/c1/result/lines/1`, { decision: 'no_register_change', reason_text: 'The asset was lent to another branch' }],
      ]),
    )
  })

  it('shows one decision as plain text when the difference kind has no alternative', async () => {
    fake({ lines: [resultLine(1, { difference: 'surplus_no_card', proposed_decision: 'no_register_change', decision: 'no_register_change' })] })
    await open()
    await screen.findByTestId('result-line-1')
    expect(screen.queryByTestId('result-choice-select-1')).toBeNull()
    // The same label as the lines with a choice: "Decision: No change in the register".
    expect(screen.getByTestId('result-decision-1')).toHaveTextContent('Decision: No change in the register')
  })

  it('shows the refusal of the server at the line and keeps the decisions', async () => {
    fake({ lines: [resultLine(1)], fail: { 'PUT /result/lines/1': refusal(422, 'decision_invalid') } })
    await open()
    const choice = await screen.findByTestId('result-choice-select-1')
    await userEvent.selectOptions(choice, 'no_register_change')
    await userEvent.type(screen.getByTestId('result-reason-1'), 'because')
    await userEvent.click(screen.getByTestId('result-save-1'))
    await waitFor(() =>
      expect(screen.getByTestId('result-line-error-1')).toHaveTextContent('This decision cannot be chosen for this difference.'),
    )
  })

  it('names the reason the server gives for a refused save', async () => {
    // The server refuses the draft of the line because it is busy; the line says what the server says.
    fake({ lines: [resultLine(1)], fail: { 'PUT /result/lines/1': refusal(503, 'busy') } })
    await open()
    const choice = await screen.findByTestId('result-choice-select-1')
    await userEvent.selectOptions(choice, 'no_register_change')
    await userEvent.type(screen.getByTestId('result-reason-1'), 'because')
    await userEvent.click(screen.getByTestId('result-save-1'))
    await waitFor(() =>
      expect(screen.getByTestId('result-line-error-1')).toHaveTextContent('The system is busy. Try again in a moment.'),
    )
  })

  it('says that the decision was not saved when the server refuses without a reason', async () => {
    fake({ lines: [resultLine(1)], fail: { 'PUT /result/lines/1': refusal(500, 'a_reason_this_client_does_not_know') } })
    await open()
    const choice = await screen.findByTestId('result-choice-select-1')
    await userEvent.selectOptions(choice, 'no_register_change')
    await userEvent.type(screen.getByTestId('result-reason-1'), 'because')
    await userEvent.click(screen.getByTestId('result-save-1'))
    await waitFor(() =>
      expect(screen.getByTestId('result-line-error-1')).toHaveTextContent('The decision was not saved.'),
    )
  })
})

describe('count result: the whole panel', () => {
  it('says that everything matches the book and still offers the signature', async () => {
    fake({ lines: [] })
    await open()
    await waitFor(() => expect(screen.getByText('Everything matches the book.')).toBeInTheDocument())
    expect(screen.getByTestId('result-sign-button')).toBeInTheDocument()
  })

  it('names the line a refusal at signing refused and keeps every decision', async () => {
    fake({ fail: { 'POST /result/sign': refusal(422, 'field_required', { line_no: 1 }) } })
    await open()
    await userEvent.click(await screen.findByTestId('result-sign-button'))
    await userEvent.click(await screen.findByTestId('confirm-dialog-confirm'))
    await waitFor(() =>
      expect(screen.getByTestId('result-sign-error')).toHaveTextContent('Line 1 was refused: A value of the line is missing.'),
    )
    expect(screen.getByTestId('result-line-1')).toBeInTheDocument()
    expect(posts().some(([p]) => String(p).endsWith('/result/sign'))).toBe(true)
  })

  it('shows the panel to a reader without the count record, and reads the decisions', async () => {
    fake({ signer: { held: false } })
    await open(READ_ONLY)
    await waitFor(() => expect(screen.getByTestId('result-lines')).toBeInTheDocument())
    // The reader is outside the signing role: the server refuses its decision, so the line is read only.
    expect(screen.queryByTestId('result-choice-select-1')).toBeNull()
    expect(screen.getByTestId('result-decision-1')).toHaveTextContent('Decision: Write off')
  })

  it('reads the decisions for a person who does not hold the signing role', async () => {
    fake({ signer: { held: false } })
    await open()
    await screen.findByTestId('result-line-1')
    // Only the person who may sign decides: the choice is not offered, the decision stands as it is.
    expect(screen.queryByTestId('result-choice-select-1')).toBeNull()
    expect(screen.getByTestId('result-decision-1')).toHaveTextContent('Decision: Write off')
    expect(screen.queryByTestId('result-save-1')).toBeNull()
  })

  it('reads the decisions when the signing role is not set up', async () => {
    fake({ signer: { configured: false, held: false } })
    await open()
    await screen.findByTestId('result-line-1')
    // Nobody may sign, so nobody may decide.
    expect(screen.queryByTestId('result-choice-select-1')).toBeNull()
    expect(screen.getByTestId('result-decision-1')).toHaveTextContent('Decision: Write off')
  })

  it('names the live state of a reversed document', async () => {
    fake({
      status: 'signed',
      lines: [
        resultLine(1, {
          decision: 'writeoff',
          document_id: 'd1',
          document_kind: 'writeoff',
          document_state: 'reversed',
        }),
      ],
    })
    await open()
    await waitFor(() => expect(screen.getByTestId('result-signed')).toBeInTheDocument())
    // The link of the draft carries the state the document has now.
    expect(screen.getByTestId('result-document-1')).toHaveTextContent('Write off, Reversed')
  })
})

/** The seven points of the design (the look at the first screens of the result). */
describe('count result: the seven points of the design', () => {
  it('1: a decision that is not saved is never lost at the signing', async () => {
    fake({ lines: [resultLine(1)] })
    await open()
    await userEvent.selectOptions(await screen.findByTestId('result-choice-select-1'), 'no_register_change')
    await userEvent.click(screen.getByTestId('result-sign-button'))
    // The question does not open and nothing is sent.
    expect(screen.queryByRole('dialog')).toBeNull()
    expect(posts().some(([p]) => String(p).endsWith('/result/sign'))).toBe(false)
    // The line is marked and says what to do.
    await waitFor(() =>
      expect(screen.getByTestId('result-line-unsaved-1')).toHaveTextContent('Save this decision or take the proposed one'),
    )
    expect(screen.getByTestId('result-line-1')).toHaveAttribute('data-marked', 'unsaved')
  })

  it('2: the save action appears only when the choice or the reason was changed', async () => {
    fake({ lines: [resultLine(1), resultLine(2, { difference: 'location_mismatch', proposed_decision: 'handover', decision: 'handover' })] })
    await open()
    await screen.findByTestId('result-choice-select-1')
    // A line that keeps the proposal has no button and no divider.
    expect(screen.queryByTestId('result-save-1')).toBeNull()
    expect(screen.queryByTestId('result-save-2')).toBeNull()
    expect(screen.getByTestId('result-decision-1').querySelector('.lf-form__actions')).toBeNull()
    // The changed line has the button.
    await userEvent.selectOptions(screen.getByTestId('result-choice-select-1'), 'no_register_change')
    expect(screen.getByTestId('result-save-1')).toBeInTheDocument()
    expect(screen.queryByTestId('result-save-2')).toBeNull()
  })

  it('2: a saved line says who decided, or "Saved" as the server gives it', async () => {
    fake({ lines: [resultLine(1, { decided_by: 'user-2', decided_at: '2026-11-20T09:00:00Z' })] })
    await open()
    await screen.findByTestId('result-line-1')
    // The server gives no name for another person: the line says that it is saved.
    expect(screen.getByTestId('result-decided-1')).toHaveTextContent('Saved')
  })

  it('4: the sentence about who signs stands on the left, as normal text', async () => {
    fake({ signer: { name: 'accountant', configured: true, held: false } })
    await open()
    const text = await screen.findByTestId('result-sign-text')
    expect(text.className).not.toContain('lf-hint')
    expect(text).toHaveTextContent('The result is signed by the role Accountant.')
  })

  it('5: the facts of the order are folded under "Order details" in the result', async () => {
    fake()
    await open()
    expect(screen.getByTestId('count-facts-fold')).toBeInTheDocument()
  })

  it('7: the signed result says who signed and when and names the drafts', async () => {
    fake({
      status: 'signed',
      lines: [
        resultLine(1, {
          decision: 'writeoff',
          decided_by: 'user-2',
          decided_at: '2026-11-20T09:00:00Z',
          document_id: 'd1',
          document_kind: 'writeoff',
          document_state: 'draft',
        }),
        resultLine(2, { decision: 'handover', proposed_decision: 'handover' }),
      ],
    })
    await open()
    await waitFor(() => expect(screen.getByTestId('result-signed')).toBeInTheDocument())
    // The line is decided now: the same label as the lines with a choice.
    expect(screen.getByTestId('result-decision-1')).toHaveTextContent('Decision: Write off')
    // One sentence: the role, the time. The server gives no name for another person.
    expect(screen.getByTestId('result-signed-by')).toHaveTextContent('Signed:')
    expect(screen.getByTestId('result-signed-by')).toHaveTextContent('Accountant')
    // The number of the result gets its word.
    expect(screen.getByTestId('result-number')).toHaveTextContent('Result number: ACR-2026-000001')
    // The link of the draft names it; the line whose decision makes a document and gets none says so.
    expect(screen.getByTestId('result-document-1')).toHaveTextContent('Write off, Draft')
    expect(screen.getByTestId('result-document-2')).toHaveTextContent('No document')
  })
})

describe('count result: the drafts of a signing', () => {
  it('counts the lines whose decision makes a draft', () => {
    expect(
      draftCount([
        resultLine(1),
        resultLine(2, { decision: 'no_register_change', proposed_decision: 'writeoff' }),
        resultLine(3, { decision: 'handover', proposed_decision: 'handover' }),
      ]),
    ).toBe(2)
  })
})
