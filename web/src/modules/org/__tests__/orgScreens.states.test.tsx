// @vitest-environment jsdom
/** S1 (style) — GH 3609 / REQ-669: the page states and the panel rules of the three org-structure screens
 *  (loading skeleton, empty with action, load error with retry, write error next to the field, success toast,
 *  no permission hides the actions, Escape and the close button, the panel stays open across rows). */
import { ToastContainer } from '@/components/ui/Toast'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { clearAllToasts } from '@/hooks/useToast'
import LegalEntitiesPage from '../LegalEntitiesPage'
import SitesPage from '../SitesPage'
import UnitsPage from '../UnitsPage'
import { fakeServer, problem, rec, renderOrg, typeSearch, withAtom, withoutAtom, writeCalls } from './orgTestKit'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-org' }, isAuthenticated: true }),
}))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

const LE1 = rec('le-1', 'org_legal_entity', { code: 'LE1', name: 'Alpha LLP', bin: '123456789012' })
const LE2 = rec('le-2', 'org_legal_entity', { code: 'LE2', name: 'Beta LLP', bin: '210987654321' })
const DATA = { org_legal_entity: [LE1, LE2], org_site: [], org_unit: [] }

beforeEach(() => {
  clientMock.post.mockReset()
  clientMock.patch.mockReset()
  clearAllToasts()
})
afterEach(() => cleanup())

function renderPage(page: React.ReactElement, access = withAtom) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={access}>{page}<ToastContainer /></AccessStateProvider>
    </QueryClientProvider>,
  )
}

describe('S1 states', () => {
  it('shows skeleton rows while the list loads', async () => {
    clientMock.post.mockImplementation(() => new Promise(() => undefined))
    renderOrg('/admin/org/legal-entities')
    expect(await screen.findByTestId('org-skeleton')).toHaveAttribute('aria-busy', 'true')
    expect(screen.getAllByTestId('skeleton').length).toBeGreaterThan(0)
  })

  it('shows the empty state with a create action that opens the panel', async () => {
    fakeServer(clientMock, { org_legal_entity: [], org_site: [], org_unit: [] })
    renderOrg('/admin/org/sites')
    const empty = await screen.findByTestId('org-empty')
    fireEvent.click(within(empty).getByRole('button', { name: 'Create site' }))
    expect(screen.getByRole('form')).toBeInTheDocument()
    expect(screen.getByTestId('detail-header')).toHaveTextContent('New site')
  })

  it('shows a banner with Retry when the load fails, and loads on retry', async () => {
    let fail = true
    clientMock.post.mockImplementation(async () => {
      if (fail) throw { status: 500, message: 'x', code: '500' }
      return { items: [LE1], next_cursor: null }
    })
    renderOrg('/admin/org/legal-entities')
    const retry = await screen.findByTestId('org-retry')
    expect(screen.getByRole('alert')).toHaveTextContent('The list could not be loaded.')
    fail = false
    fireEvent.click(retry)
    expect(await screen.findByText('Alpha LLP')).toBeInTheDocument()
    expect(screen.queryByTestId('org-retry')).not.toBeInTheDocument()
  })

  it('shows a write error next to the field and in the banner', async () => {
    fakeServer(clientMock, DATA, () => {
      throw problem(422, { reason: 'field_invalid', field: 'name' })
    })
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    fireEvent.click(screen.getByTestId('org-save'))
    const name = await screen.findByLabelText(/^Name/)
    await waitFor(() => expect(name).toHaveAttribute('aria-invalid', 'true'))
    expect(name.closest('.lf-field')).toHaveTextContent('this value is not accepted.')
    // T-5435: the banner says where to look, it does not repeat the reason of the field.
    expect(screen.getByRole('alert')).toHaveTextContent('Check the marked fields.')
  })

  it('shows a success toast after a save', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    fireEvent.change(screen.getByLabelText(/^Name/), { target: { value: 'Alpha 2' } })
    expect(screen.getByTestId('form-actions-hint')).toHaveTextContent('Unsaved changes')
    fireEvent.click(screen.getByTestId('org-save'))
    expect(await screen.findByTestId('toast-message')).toHaveTextContent('Saved')
  })

  it('hides every write action without the permission', async () => {
    fakeServer(clientMock, { ...DATA, org_site: [rec('s-1', 'org_site', { code: 'S1', name: 'Main site', legal_entity_id: 'le-1' })] })
    renderPage(<SitesPage />, withoutAtom)
    fireEvent.click(await screen.findByText('Main site'))
    expect(screen.queryByTestId('org-create')).not.toBeInTheDocument()
    expect(screen.queryByTestId('org-retire')).not.toBeInTheDocument()
    expect(screen.queryByTestId('org-save')).not.toBeInTheDocument()
    expect(screen.getByLabelText(/^Name/)).toHaveAttribute('readonly')
  })

  it('hides the unit actions and the empty-state action without the permission', async () => {
    fakeServer(clientMock, { org_legal_entity: [], org_site: [], org_unit: [] })
    renderPage(<UnitsPage />, withoutAtom)
    const empty = await screen.findByTestId('org-empty')
    expect(within(empty).queryByRole('button')).not.toBeInTheDocument()
    expect(screen.queryByTestId('org-create')).not.toBeInTheDocument()
  })

  it('keeps retired companies behind Show retired and marks them with a word', async () => {
    const old = { ...LE2, field_values: { ...LE2.field_values, active: false } }
    fakeServer(clientMock, { org_legal_entity: [LE1, old], org_site: [], org_unit: [] })
    renderPage(<LegalEntitiesPage />)
    await screen.findByText('Alpha LLP')
    expect(screen.queryByText('Beta LLP')).not.toBeInTheDocument()
    fireEvent.click(screen.getByRole('checkbox', { name: 'Show retired' }))
    const item = (await screen.findByText('Beta LLP')).closest('[role="treeitem"]') as HTMLElement
    expect(within(item).getByText('Retired')).toBeInTheDocument()
  })

  // S-final (T-1177): the 'Show retired' + count row pushes the count right with the design-system class, not an
  // inline style.
  it('builds the Show retired row with lf-btn-row--between and no inline style', async () => {
    fakeServer(clientMock, DATA)
    renderPage(<LegalEntitiesPage />)
    await screen.findByText('Alpha LLP')
    const row = screen.getByTestId('org-retired-row')
    expect(row).toHaveClass('lf-btn-row', 'lf-btn-row--between')
    expect(row).not.toHaveAttribute('style')
    expect(within(row).getByRole('checkbox', { name: 'Show retired' })).toBeInTheDocument()
    expect(within(row).getByTestId('org-count')).toBeInTheDocument()
  })
})

// REQ-959 (design rule 25, the GUI audit N4 and N5): the empty list of the Organization screens is the
// shared EmptyState with a kind, drawn in the LIST pane, and the empty right pane is drawn only when the
// list holds a record: a screen with an empty list reads ONE state, not two.
describe('REQ-959 the empty states', () => {
  const LISTS = [
    { path: '/admin/org/legal-entities', empty: 'No legal companies yet', create: 'Create legal company' },
    { path: '/admin/org/sites', empty: 'No sites yet', create: 'Create site' },
    { path: '/admin/org/units', empty: 'No departments yet', create: 'Create department' },
  ]

  it.each(LISTS)('draws the kind none with the title of the list: $path', async ({ path, empty, create }) => {
    fakeServer(clientMock, { org_legal_entity: [], org_site: [], org_unit: [] })
    renderOrg(path)
    const state = await screen.findByTestId('org-empty')
    expect(state).toHaveAttribute('data-kind', 'none')
    expect(state).toHaveTextContent(empty)
    expect(within(state).getByRole('button', { name: create })).toBeInTheDocument()
  })

  it.each(LISTS)('draws ONE state and no empty right pane while the list is empty: $path', async ({ path }) => {
    fakeServer(clientMock, { org_legal_entity: [], org_site: [], org_unit: [] })
    renderOrg(path)
    await screen.findByTestId('org-empty')
    expect(screen.getAllByTestId('org-empty')).toHaveLength(1)
    expect(screen.queryByTestId('org-pick')).not.toBeInTheDocument()
    expect(screen.queryByTestId('list-detail-empty')).not.toBeInTheDocument()
  })

  it.each(LISTS)('keeps the filter area drawn while the list is empty: $path', async ({ path }) => {
    fakeServer(clientMock, { org_legal_entity: [], org_site: [], org_unit: [] })
    renderOrg(path)
    await screen.findByTestId('org-empty')
    expect(screen.getByTestId('org-search')).toBeInTheDocument()
    expect(screen.getByRole('checkbox', { name: 'Show retired' })).toBeInTheDocument()
    expect(screen.getByTestId('org-count')).toBeInTheDocument()
  })

  it('draws the kind noMatch with the action that clears the search when the search matched nothing', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    await screen.findByText('Alpha LLP')
    typeSearch('zzz')
    const noMatch = await screen.findByTestId('org-no-match')
    expect(noMatch).toHaveAttribute('data-kind', 'noMatch')
    expect(noMatch).toHaveTextContent('No record matches "zzz".')
    fireEvent.click(within(noMatch).getByRole('button', { name: 'Clear search' }))
    expect(await screen.findByText('Alpha LLP')).toBeInTheDocument()
  })

  it('draws the empty right pane only when the list holds a record', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    fireEvent.click(screen.getByRole('button', { name: 'Close panel' }))
    const pick = screen.getByTestId('org-pick')
    expect(pick).toHaveAttribute('data-kind', 'nothingSelected')
    expect(pick).toHaveTextContent('Nothing selected')
  })

  it('draws the state of the empty list with the Show retired checkbox drawn when only retired records exist', async () => {
    const old = { ...LE2, field_values: { ...LE2.field_values, active: false } }
    fakeServer(clientMock, { org_legal_entity: [old], org_site: [], org_unit: [] })
    renderOrg('/admin/org/legal-entities')
    const state = await screen.findByTestId('org-empty')
    expect(state).toHaveTextContent('No legal companies yet')
    expect(screen.getByRole('checkbox', { name: 'Show retired' })).toBeInTheDocument()
    expect(screen.queryByTestId('org-pick')).not.toBeInTheDocument()
  })
})

describe('F10 search field', () => {  it('shows the search field above the tools row once the list is loaded', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    await screen.findByText('Alpha LLP')
    const field = screen.getByTestId('org-search')
    expect(field).toHaveAttribute('type', 'search')
    expect(screen.getByLabelText('Search')).toBe(field)
    const tools = field.closest('.lf-reg__tools') as HTMLElement
    expect(tools).not.toBeNull()
    // the field comes first, the retired row stays under it
    expect([...tools.children][0]).toBe(field.closest('.lf-field'))
    expect([...tools.children][1]).toBe(screen.getByTestId('org-retired-row'))
  })

  it('shows no search field while the list loads', async () => {
    clientMock.post.mockImplementation(() => new Promise(() => undefined))
    renderOrg('/admin/org/legal-entities')
    expect(await screen.findByTestId('org-skeleton')).toHaveAttribute('aria-busy', 'true')
    expect(screen.queryByTestId('org-search')).not.toBeInTheDocument()
  })

  it('shows no search field when the load fails', async () => {
    clientMock.post.mockImplementation(async () => {
      throw { status: 500, message: 'x', code: '500' }
    })
    renderOrg('/admin/org/legal-entities')
    expect(await screen.findByTestId('org-retry')).toBeInTheDocument()
    expect(screen.queryByTestId('org-search')).not.toBeInTheDocument()
  })
})

describe('S1 panel', () => {
  it('stays open across rows, closes with the close button and with Escape', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    const tree = await screen.findByRole('tree')
    fireEvent.click(within(tree).getByText('Alpha LLP'))
    expect(screen.getByTestId('detail-header')).toHaveTextContent('Alpha LLP')
    fireEvent.click(within(tree).getByText('Beta LLP'))
    expect(screen.getByTestId('detail-header')).toHaveTextContent('Beta LLP')
    expect((screen.getByLabelText(/^BIN/) as HTMLInputElement).value).toBe('210987654321')

    fireEvent.click(screen.getByRole('button', { name: 'Close panel' }))
    expect(screen.queryByRole('form')).not.toBeInTheDocument()
    expect(screen.getByTestId('org-pick')).toBeInTheDocument()

    fireEvent.click(within(tree).getByText('Alpha LLP'))
    fireEvent.keyDown(screen.getByLabelText(/^Name/), { key: 'Escape' })
    expect(screen.queryByRole('form')).not.toBeInTheDocument()
  })

  it('does not close the panel when Escape closes the retire dialog', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    fireEvent.click(await screen.findByText('Alpha LLP'))
    fireEvent.click(screen.getByTestId('org-retire'))
    const confirm = await screen.findByTestId('confirm-dialog-confirm')
    fireEvent.keyDown(confirm, { key: 'Escape' })
    await waitFor(() => expect(screen.queryByTestId('confirm-dialog-confirm')).not.toBeInTheDocument())
    expect(screen.getByRole('form')).toBeInTheDocument()
  })

  it('moves tree focus with the arrow keys', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    const first = (await screen.findByText('Alpha LLP')).closest('.lf-tree__row') as HTMLElement
    first.focus()
    fireEvent.keyDown(first, { key: 'ArrowDown' })
    const second = screen.getByText('Beta LLP').closest('.lf-tree__row') as HTMLElement
    await waitFor(() => expect(second).toHaveFocus())
    fireEvent.keyDown(second, { key: 'Enter' })
    expect(screen.getByTestId('detail-header')).toHaveTextContent('Beta LLP')
  })
})

describe('REQ-961 required fields', () => {
  it('marks the required fields of the create form and never leaves the Save inert', async () => {
    fakeServer(clientMock, DATA)
    renderOrg('/admin/org/legal-entities')
    await screen.findByText('Alpha LLP')
    fireEvent.click(screen.getByTestId('org-create'))
    const form = screen.getByRole('form')
    // the server refuses a legal company without a code, a name and a BIN: the three carry the mark
    expect(within(form).getByLabelText(/^Code/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^Name/)).toHaveAttribute('aria-required', 'true')
    expect(within(form).getByLabelText(/^BIN/)).toHaveAttribute('aria-required', 'true')
    // the Save is not disabled on an empty form, and a press on it writes nothing
    expect(screen.getByTestId('org-save')).not.toBeDisabled()
    fireEvent.click(screen.getByTestId('org-save'))
    expect(writeCalls(clientMock)).toHaveLength(0)
    // the error of the first wrong field names it
    const code = within(form).getByLabelText(/^Code/)
    const describedBy = code.getAttribute('aria-describedby')
    expect(document.getElementById(describedBy ?? '')?.textContent).toContain('Code: enter a value')
    // the form declares seven fields, so the summary of the long form stands at its top
    expect(await screen.findByTestId('form-error-summary')).toHaveTextContent('Fix 3 fields to save')
  })
})
