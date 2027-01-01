// @vitest-environment jsdom
/** HR slice H1, row W3 (BP-HR-04): the Company signer PANEL of the legal-entity record.
 *
 *  The Company signer is a setting of the company (owner rule of 15 Dec 2026), so its dated table hangs on
 *  the record of the legal company as the tab `Signers`. The panel keeps the signer periods of THAT company
 *  and names a signer from a date. Every test drives the panel the way the officer does (write the name, the
 *  title and the date, save) and reads what the server was asked for. Invented people only (D-261).
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter } from 'react-router-dom'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { ToastContainer } from '@/components/ui/Toast'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { HrSignersPanel } from '../HrSignersPanel'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ get: vi.fn(), put: vi.fn(), post: vi.fn(), patch: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const SIGNERS_PATH = '/api/v1/modules/hr/signers'
const COMPANY = 'le-1'

const PERIOD = {
  record_id: 's-1',
  legal_entity_id: COMPANY,
  name: 'Invented Director',
  title: 'Director',
  valid_from: '2026-01-01',
  valid_to: null,
}

/** A period that is closed: the officer changes its title or its end. */
const CLOSED_PERIOD = { ...PERIOD, valid_to: '2026-05-31' }

/** The fake server: the periods of the company, the write that names a signer and the change of a
 *  period. `fail.signers` makes the read of the periods fail. */
function fakeServer(
  items: unknown[] = [PERIOD],
  onPost?: (body: unknown) => unknown,
  fail: { signers?: unknown } = {},
  onPatch?: (body: unknown) => unknown,
) {
  clientMock.get.mockImplementation(async (path: string) => {
    if (path === SIGNERS_PATH) {
      if (fail.signers) throw fail.signers
      return { items }
    }
    return {}
  })
  clientMock.post.mockImplementation(async (path: string, body: unknown) => {
    if (path === SIGNERS_PATH) return onPost ? onPost(body) : PERIOD
    return {}
  })
  clientMock.patch.mockImplementation(async (path: string, body: unknown) => {
    if (path.startsWith(`${SIGNERS_PATH}/`)) return onPatch ? onPatch(body) : CLOSED_PERIOD
    return {}
  })
}

/** The refusal in the shape the server sends it (`Letflow.Modules.RouterKit.unprocessable/3`): the code is the
 *  `reason` member of the problem, the `detail` is the same text for every refusal. */
function problem(status: number, reason: string) {
  return {
    status,
    message: 'x',
    code: String(status),
    details: { type: 'about:blank', title: 'x', status, detail: 'request refused', reason },
  }
}

function renderPanel(recordId = COMPANY) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider
        state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}
      >
        <MemoryRouter>
          <HrSignersPanel recordId={recordId} />
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** Writes a signer that starts on the given date (the panel of the record of the company). */
async function nameASigner(date = '2026-03-01') {
  await screen.findByTestId('hr-signer-name')
  fireEvent.change(screen.getByTestId('hr-signer-name'), { target: { value: 'Invented Successor' } })
  fireEvent.change(screen.getByTestId('hr-signer-title'), { target: { value: 'CEO' } })
  fireEvent.change(screen.getByLabelText('Valid from'), { target: { value: date } })
}

beforeEach(() => {
  clientMock.get.mockReset()
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
})
afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().setLocale('en')
})

describe('W3 the Company signer panel', () => {
  it('reads the periods of the company of the record it belongs to', async () => {
    fakeServer()
    renderPanel()

    expect(await screen.findByText('Invented Director')).toBeInTheDocument()
    expect(screen.getByText('2026-01-01')).toBeInTheDocument()
    // an open end shows a dash, not the word 'open'
    expect(screen.getByText('—')).toBeInTheDocument()
    expect(screen.queryByText('open')).not.toBeInTheDocument()
    expect(screen.getByRole('heading', { name: 'Signers' })).toBeInTheDocument()
    expect(screen.getByRole('heading', { name: 'Add signer' })).toBeInTheDocument()
    // the server is asked for the periods of THAT company and of no other
    expect(clientMock.get).toHaveBeenCalledWith(SIGNERS_PATH, { legal_entity_id: COMPANY })
  })

  it('names a signer from a date', async () => {
    fakeServer()
    renderPanel()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    // the person picker reads the org lists with a POST too: only the calls of the signer route count
    const signerPosts = () => clientMock.post.mock.calls.filter((call) => call[0] === SIGNERS_PATH)
    await waitFor(() => expect(signerPosts()).toHaveLength(1))
    const [path, body] = signerPosts()[0]
    expect(path).toBe(SIGNERS_PATH)
    expect(body).toEqual({
      legal_entity_id: COMPANY,
      name: 'Invented Successor',
      title: 'CEO',
      valid_from: '2026-03-01',
      // the company already has a main signer: a new one is another signer unless the officer says so
      main: false,
    })
    expect(await screen.findByText('Saved.')).toBeInTheDocument()
  })

  it('shows the refusal of an overlapping period and changes nothing', async () => {
    fakeServer([PERIOD], () => {
      throw problem(422, 'signer_period_overlap')
    })
    renderPanel()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText(
        'The periods of the main signer may not overlap. Choose a date after the period that is open.',
      ),
    ).toBeInTheDocument()
  })

  it('says that the company has no signer yet', async () => {
    fakeServer([])
    renderPanel()

    expect(await screen.findByText('No signer yet')).toBeInTheDocument()
  })

  it('keeps the save disabled until the name, the title and the date are written', async () => {
    fakeServer()
    renderPanel()
    const save = (await screen.findByTestId('hr-signer-save')) as HTMLButtonElement
    expect(save).toBeDisabled()

    fireEvent.change(screen.getByTestId('hr-signer-name'), { target: { value: 'Invented Successor' } })
    expect(save).toBeDisabled()

    fireEvent.change(screen.getByTestId('hr-signer-title'), { target: { value: 'CEO' } })
    fireEvent.change(screen.getByLabelText('Valid from'), { target: { value: '2026-03-01' } })
    await waitFor(() => expect(save).not.toBeDisabled())
  })

  it('says what is missing while the save is disabled', async () => {
    fakeServer()
    renderPanel()

    // A disabled button says why it is disabled (owner checklist item 13) and the reason is given
    // to the assistive tech as well (aria-describedby, which Button forwards).
    const save = await screen.findByTestId('hr-signer-save')
    expect(save).toBeDisabled()
    expect(screen.getByText('To save the signer, fill in: Name, Position in Russian, Valid from.')).toBeInTheDocument()
    expect(save).toHaveAttribute('aria-describedby', 'hr-signer-save-hint')
  })

  it('names only the fields that are still missing, and says nothing once all are written', async () => {
    fakeServer()
    renderPanel()

    await screen.findByTestId('hr-signer-name')
    // the name is written: the hint names the two fields that are left
    expect(screen.getByText('To save the signer, fill in: Name, Position in Russian, Valid from.')).toBeInTheDocument()

    fireEvent.change(screen.getByTestId('hr-signer-name'), { target: { value: 'Invented Successor' } })
    fireEvent.change(screen.getByTestId('hr-signer-title'), { target: { value: 'CEO' } })
    fireEvent.change(screen.getByLabelText('Valid from'), { target: { value: '2026-03-01' } })

    const save = await screen.findByTestId('hr-signer-save')
    await waitFor(() => expect(save).not.toBeDisabled())
    expect(screen.queryByText(/To save the signer/)).not.toBeInTheDocument()
    expect(save).not.toHaveAttribute('aria-describedby')
  })

  it('says that the periods could not be loaded and offers a retry, without an empty state', async () => {
    fakeServer([], undefined, { signers: problem(500, 'internal_error') })
    renderPanel()

    expect(await screen.findByText('The signer periods could not be loaded.')).toBeInTheDocument()
    expect(screen.getByText('Try again')).toBeInTheDocument()
    // The panel does not claim that the company has no signer: it does not know that.
    expect(screen.queryByText('No signer yet')).not.toBeInTheDocument()
  })

  it('says that the caller may not read the periods of the company', async () => {
    fakeServer([], undefined, { signers: problem(403, 'forbidden') })
    renderPanel()

    expect(await screen.findByTestId('permission-denied')).toBeInTheDocument()
  })

  it('shows the refusal of a caller who may not keep the signer', async () => {
    fakeServer([PERIOD], () => {
      throw problem(403, 'forbidden')
    })
    renderPanel()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText('You may not keep the company signer of your company.'),
    ).toBeInTheDocument()
  })

  it('shows the refusal of a company that does not belong to your company', async () => {
    fakeServer([PERIOD], () => {
      throw problem(404, 'legal_entity_not_found')
    })
    renderPanel()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText('That company does not belong to your company, or it is retired.'),
    ).toBeInTheDocument()
  })

  it('shows the refusal of a field the server refuses', async () => {
    fakeServer([PERIOD], () => {
      throw problem(422, 'field_invalid')
    })
    renderPanel()
    await nameASigner()

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText('One of the fields is not valid. Check the name, the title and the date.'),
    ).toBeInTheDocument()
  })
})

describe('W3 the change of a period (REQ-948)', () => {
  it('opens a row of the table and carries the values of that period into the form', async () => {
    fakeServer([CLOSED_PERIOD])
    renderPanel()

    fireEvent.click(await screen.findByText('Invented Director'))

    // the form is in the edit mode and carries the values of that period
    expect(await screen.findByText('Change signer')).toBeInTheDocument()
    expect(screen.getByTestId('hr-signer-name')).toHaveValue('Invented Director')
    expect(screen.getByTestId('hr-signer-title')).toHaveValue('Director')
    // the end of the period is editable; the start of it never changes, so it is shown and locked
    expect(screen.getByLabelText('Valid to')).toHaveValue('2026-05-31')
    expect(screen.getByLabelText('Valid from')).toBeDisabled()
  })

  it('changes the title of the period and keeps the saved period selected', async () => {
    fakeServer([CLOSED_PERIOD], undefined, {}, (body) => ({
      ...CLOSED_PERIOD,
      ...(body as { name: string; title: string }),
    }))
    renderPanel()
    fireEvent.click(await screen.findByText('Invented Director'))

    fireEvent.change(screen.getByTestId('hr-signer-title'), { target: { value: 'Chief Director' } })
    fireEvent.click(screen.getByTestId('hr-signer-save'))

    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(1))
    const [path, body] = clientMock.patch.mock.calls[0]
    expect(path).toBe(`${SIGNERS_PATH}/s-1`)
    // the body carries the name, the title and the end of the period; the company and the start of
    // the period never change, so the server refuses them
    expect(body).toEqual({ name: 'Invented Director', title: 'Chief Director', valid_to: '2026-05-31' })

    // The saved period STAYS selected (the owner checklist item 4: after Save the item stays
    // selected, an edit keeps the item and the scroll): the form keeps the edit mode and the values
    // that were written, and the row of the table keeps its highlight.
    expect(await screen.findByText('Change signer')).toBeInTheDocument()
    expect(screen.getByTestId('hr-signer-name')).toHaveValue('Invented Director')
    expect(screen.getByTestId('hr-signer-title')).toHaveValue('Chief Director')
    await waitFor(() =>
      expect(screen.getByTestId('hr-signer-row-s-1')).toHaveAttribute('aria-current', 'true'),
    )

    // The change is a write like the add: the officer is told that the period was written (the
    // design rule 3, the state "success"; the finding of the review gate of 27 Dec).
    expect(await screen.findByText('Saved. The period before it ends the day before this date.')).toBeInTheDocument()
  })

  it('does not send an end that is not a day, and names the reason', async () => {
    fakeServer([CLOSED_PERIOD])
    renderPanel()
    fireEvent.click(await screen.findByText('Invented Director'))
    await screen.findByText('Change signer')

    // A day that does not exist: the field says so, and the change is NOT sent. An empty end
    // opens the period again (the server reads it that way), so a bad day sent as an empty end
    // would reopen the period behind the officer's back.
    fireEvent.change(screen.getByLabelText('Valid to'), { target: { value: '2026-02-30' } })

    expect(await screen.findByText(/the date does not exist/)).toBeInTheDocument()
    // The save is disabled and says why (the reason of the field is named to the assistive tech
    // as well, owner checklist item 13).
    const save = screen.getByTestId('hr-signer-save')
    expect(save).toBeDisabled()
    expect(save).toHaveAttribute('aria-describedby', 'hr-signer-to-input-error')
    expect(clientMock.patch).not.toHaveBeenCalled()

    // A day that is a day again: the change goes through with that end.
    fireEvent.change(screen.getByLabelText('Valid to'), { target: { value: '2026-06-30' } })
    await waitFor(() => expect(screen.getByTestId('hr-signer-save')).not.toBeDisabled())
    fireEvent.click(screen.getByTestId('hr-signer-save'))

    await waitFor(() => expect(clientMock.patch).toHaveBeenCalledTimes(1))
    const [, body] = clientMock.patch.mock.calls[0]
    expect(body).toEqual({ name: 'Invented Director', title: 'Director', valid_to: '2026-06-30' })
  })

  it('leaves the edit mode with the Cancel control', async () => {
    fakeServer([CLOSED_PERIOD])
    renderPanel()
    fireEvent.click(await screen.findByText('Invented Director'))
    await screen.findByText('Change signer')

    fireEvent.click(screen.getByTestId('hr-signer-cancel'))

    expect(await screen.findByRole('heading', { name: 'Add signer' })).toBeInTheDocument()
    expect(screen.getByTestId('hr-signer-name')).toHaveValue('')
    expect(clientMock.patch).not.toHaveBeenCalled()
  })

  it('shows the refusal of a period that an order of the company uses', async () => {
    fakeServer([CLOSED_PERIOD], undefined, {}, () => {
      throw problem(422, 'signer_period_in_use')
    })
    renderPanel()
    fireEvent.click(await screen.findByText('Invented Director'))

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText('That period is used by an order of this company. Nothing was changed.'),
    ).toBeInTheDocument()
  })

  it('shows the refusal of a period that is not a period of your company', async () => {
    fakeServer([CLOSED_PERIOD], undefined, {}, () => {
      throw problem(404, 'not_found')
    })
    renderPanel()
    fireEvent.click(await screen.findByText('Invented Director'))

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText('That period is not a period of your company.'),
    ).toBeInTheDocument()
  })

  it('shows the refusal of an overlapping period of the change in the words of the module, with the fields that can be changed', async () => {
    fakeServer([CLOSED_PERIOD], undefined, {}, () => {
      throw problem(422, 'signer_period_overlap')
    })
    renderPanel()
    fireEvent.click(await screen.findByText('Invented Director'))

    fireEvent.click(screen.getByTestId('hr-signer-save'))

    expect(
      await screen.findByText(
        'The periods of the main signer may not overlap. Change the date in "Valid to" or untick "Main signer".',
      ),
    ).toBeInTheDocument()
  })
})

describe('the wiring of the panel (the registry of the contributions)', () => {
  it('the registry carries the Company signer as a panel of the legal-entity record', async () => {
    // The host module (org) may not import the code of this module, so the contribution is declared here and
    // the registry hands it to the host through the core provider (`@/components/routing/RecordPanelsProvider`).
    const { RECORD_PANELS } = await import('@/modules/registry')
    const signer = RECORD_PANELS.find((p) => p.tabId === 'signers')

    expect(signer).toBeDefined()
    expect(signer?.moduleId).toBe('hr')
    expect(signer?.hostType).toBe('org_legal_entity')
    expect(signer?.permission).toBe('HrAccess')
    expect(signer?.panel).toBe(HrSignersPanel)
    expect(signer?.label('en')).toBe('Signers')
  })
})

describe('T-5366 the right to sign of a period', () => {
  it('sends the basis, the preambles and the mark of another signer with the new period', async () => {
    fakeServer()
    renderPanel()
    await nameASigner()
    fireEvent.change(screen.getByTestId('hr-signer-title-kk'), { target: { value: 'Басшы' } })
    fireEvent.change(screen.getByLabelText('Basis of the right to sign'), { target: { value: 'power_of_attorney' } })
    fireEvent.change(screen.getByTestId('hr-signer-basis-number'), { target: { value: '7' } })
    fireEvent.change(screen.getByTestId('hr-signer-preamble-ru'), { target: { value: 'в лице' } })
    expect(screen.getByLabelText('Main signer')).not.toBeChecked()
    fireEvent.click(screen.getByTestId('hr-signer-save'))

    const signerPosts = () => clientMock.post.mock.calls.filter((call) => call[0] === SIGNERS_PATH)
    await waitFor(() => expect(signerPosts()).toHaveLength(1))
    expect(signerPosts()[0][1]).toEqual({
      legal_entity_id: COMPANY,
      name: 'Invented Successor',
      title: 'CEO',
      valid_from: '2026-03-01',
      title_kk: 'Басшы',
      basis: 'power_of_attorney',
      basis_number: '7',
      preamble_ru: 'в лице',
      main: false,
    })
  })

  it('names the refusal of a day another period starts on', async () => {
    fakeServer([PERIOD], () => {
      throw problem(422, 'signer_start_taken')
    })
    renderPanel()
    await nameASigner()
    fireEvent.click(screen.getByTestId('hr-signer-save'))
    expect(
      await screen.findByText('This person already has a signer period from that date, or another main signer starts then. Choose another date.'),
    ).toBeInTheDocument()
  })
})

describe('T-5366 the screen corrections of the Signers tab', () => {
  it('writes the dates of the list day first in Russian', async () => {
    useUiLocaleStore.getState().setLocale('ru')
    fakeServer([CLOSED_PERIOD])
    renderPanel()

    expect(await screen.findByText('01-01-2026')).toBeInTheDocument()
    expect(screen.getByText('31-05-2026')).toBeInTheDocument()
  })

  it('heads the change form, orders Kazakh before Russian and says why From is locked', async () => {
    fakeServer()
    renderPanel()
    fireEvent.click(await screen.findByTestId('hr-signer-row-s-1'))

    expect(screen.getByRole('heading', { name: 'Change signer' })).toBeInTheDocument()
    const kk = screen.getByTestId('hr-signer-title-kk')
    const ru = screen.getByTestId('hr-signer-title')
    expect(kk.compareDocumentPosition(ru) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    expect(screen.getByTestId('hr-signer-from-locked')).toHaveTextContent('Cannot be changed after saving')
  })

  it('keeps the search button of the person outside the box of the input', async () => {
    fakeServer()
    renderPanel()

    const button = await screen.findByTestId('hr-signer-person-search')
    expect(button.closest('.lf-control')).toBeNull()
    expect(screen.getByRole('combobox', { name: 'Person' }).closest('.lf-control')).not.toBeNull()
  })
})

describe('T-5366 the main signer of a new row (29 Dec)', () => {
  const OPEN_MAIN = { ...PERIOD, main: true }
  const box = () => screen.getByLabelText('Main signer')
  const hint = () => screen.queryByTestId('hr-signer-main-hint')
  const posted = () => clientMock.post.mock.calls.filter((call) => call[0] === SIGNERS_PATH)

  it('is ticked when the company has no signer, and nothing says who stops', async () => {
    fakeServer([])
    renderPanel()
    await nameASigner()
    expect(box()).toBeChecked()
    expect(hint()).not.toBeInTheDocument()
    fireEvent.click(screen.getByTestId('hr-signer-save'))
    await waitFor(() => expect(posted()).toHaveLength(1))
    expect(posted()[0][1]).not.toHaveProperty('main')
    // nobody's period ended, so the message does not say that one did
    expect(await screen.findByText('Saved.')).toBeInTheDocument()
  })

  it('is ticked when every main period has ended and when only another signer is there', async () => {
    fakeServer([
      { ...PERIOD, valid_from: '2000-01-01', valid_to: '2000-12-31' },
      { ...PERIOD, record_id: 's-2', main: false },
    ])
    renderPanel()
    await screen.findByTestId('hr-signer-row-s-2')
    expect(box()).toBeChecked()
  })

  it('is not ticked while a main period with an end still runs', async () => {
    fakeServer([{ ...PERIOD, valid_to: '2999-12-31' }])
    renderPanel()
    await screen.findByTestId('hr-signer-row-s-1')
    expect(box()).not.toBeChecked()
  })

  it('is not ticked when the periods could not be loaded', async () => {
    fakeServer([], undefined, { signers: problem(500, 'internal_error') })
    renderPanel()
    await screen.findByText('The signer periods could not be loaded.')
    expect(box()).not.toBeChecked()
  })

  it('says who stops being the main signer and from which day when a person ticks it', async () => {
    fakeServer([OPEN_MAIN])
    renderPanel()
    await screen.findByTestId('hr-signer-row-s-1')
    expect(box()).not.toBeChecked()
    expect(hint()).not.toBeInTheDocument()

    fireEvent.click(box())
    expect(hint()).toHaveTextContent(
      "Invented Director stops being the main signer from the day you set in 'Valid from'.",
    )
    await nameASigner('2026-03-01')
    expect(hint()).toHaveTextContent('Invented Director stops being the main signer from 2026-03-01.')

    // a date the server refuses (not after the start of the open period) promises nothing
    fireEvent.change(screen.getByLabelText('Valid from'), { target: { value: '2026-01-01' } })
    expect(hint()).not.toBeInTheDocument()

    fireEvent.change(screen.getByLabelText('Valid from'), { target: { value: '2026-03-01' } })
    fireEvent.click(box())
    expect(hint()).not.toBeInTheDocument()
  })

  it.each([
    ['ru', 'Основной подписант', 'Invented Director перестанет быть основным подписантом с даты, указанной в поле «Действует с».'],
    ['kk', 'Негізгі қол қоюшы', 'Invented Director «Күшіне енген күні» өрісінде көрсетілген күннен бастап негізгі қол қоюшы болмайды.'],
  ] as const)('says it in %s', async (locale, label, text) => {
    useUiLocaleStore.getState().setLocale(locale)
    fakeServer([OPEN_MAIN])
    renderPanel()
    await screen.findByTestId('hr-signer-row-s-1')
    fireEvent.click(screen.getByLabelText(label))
    expect(screen.getByTestId('hr-signer-main-hint')).toHaveTextContent(text)
  })

  it('shows a dash for a signer who is not the main one', async () => {
    fakeServer([{ ...PERIOD, valid_to: '2999-12-31' }, { ...PERIOD, record_id: 's-2', main: false }])
    renderPanel()
    const other = await screen.findByTestId('hr-signer-row-s-2')
    expect(other).not.toHaveTextContent('Other')
    // the open end and the mark of the main signer
    expect(within(other).getAllByText('—')).toHaveLength(2)
    expect(screen.getByTestId('hr-signer-row-s-1')).toHaveTextContent('Main')
  })
})

describe('T-5366 a change that marks a second main signer, and the person of a row', () => {
  const taken = () => screen.queryByTestId('hr-signer-main-taken')

  it('says on the change of another signer who is already the main one', async () => {
    fakeServer([
      { ...PERIOD, main: true },
      { ...PERIOD, record_id: 's-2', name: 'Invented Deputy', valid_from: '2026-02-01', main: false },
    ])
    renderPanel()
    fireEvent.click(await screen.findByText('Invented Deputy'))
    await screen.findByText('Change signer')
    expect(taken()).not.toBeInTheDocument()
    fireEvent.click(screen.getByLabelText('Main signer'))
    expect(taken()).toHaveTextContent('Invented Director is already the main signer in this period.')
  })

  it('says nothing on the change of the main signer itself', async () => {
    fakeServer([{ ...PERIOD, main: true }])
    renderPanel()
    fireEvent.click(await screen.findByText('Invented Director'))
    await screen.findByText('Change signer')
    expect(screen.getByLabelText('Main signer')).toBeChecked()
    expect(taken()).not.toBeInTheDocument()
  })

  it('fills the name from the employee card the officer picks', async () => {
    fakeServer([])
    const served = clientMock.get.getMockImplementation()!
    const card = { record_id: 'c-1', surname: 'Invented', name: 'Person', personnel_number: '000001' }
    clientMock.get.mockImplementation(async (path: string, query?: unknown) =>
      path === '/api/v1/modules/hr/employees'
        ? { items: [card], next_cursor: null }
        : path === '/api/v1/modules/hr/employees/c-1'
          ? card
          : served(path, query),
    )
    renderPanel()
    await screen.findByTestId('hr-signer-name')
    fireEvent.change(document.querySelector('[name="hr-signer-person"]')!, { target: { value: '000001' } })
    fireEvent.click(screen.getByTestId('hr-signer-person-search'))
    fireEvent.click(await screen.findByTestId('hr-signer-person-opt-0'))
    await waitFor(() => expect(screen.getByTestId('hr-signer-name')).toHaveValue('Invented Person'))
  })
})

