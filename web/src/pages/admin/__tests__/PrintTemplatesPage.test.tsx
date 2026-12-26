// @vitest-environment jsdom
/**
 * REQ-614 page tests: P1 (list, open, save, refetch), E4/E5 (transitions), V5 (only the
 * print-overrides routes are called), S1-S4 (server errors shown safely).
 * T-5109 (GUI audit F31): the screen and the editor speak the UI language — the ru and kk cases
 * hold that none of the old English texts is left, the en case holds that the English texts stayed.
 * Only window.fetch is stubbed (a URL router); the real client and react-query run.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: {
        token: 'header.' + btoa(JSON.stringify({ sub: 'admin-id' })) + '.sig',
        display_name: 'Admin',
        loginSource: 'oidc' as const,
        tenant_slug: null,
        tenant_display_name: null,
        tenant_id: 'tenant-1',
        tenant_type: null,
      },
      isAuthenticated: true,
      isLoading: false,
      loginSource: 'oidc' as const,
      login: vi.fn(),
      logout: vi.fn(),
      setSession: vi.fn(),
    }),
  }
})

import PrintTemplatesPage from '@/pages/admin/PrintTemplatesPage'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { GLOSSARY } from '@/i18n/glossary'
import { fillPrintTemplates, printTemplatesMessages } from '../printTemplatesMessages'
import { renderWithAccess } from '@/auth/access/testing'
import type { AccessState } from '@/auth/access/types'
import { accessState } from '@/auth/access/fixtures'
import { navMessages } from '@/components/layout/navMessages'

const BASE = '/api/v1/documents/print-overrides'

function meta(id: string, status: string) {
  return {
    id,
    type_key: 'invoice',
    locale: 'ru',
    version_no: 1,
    status,
    layout_hash: 'hash-' + id,
    layout_schema_version: 1,
    created_by: 'u1',
    activated_by: null,
    activated_at: null,
    retired_at: null,
    reason_code: null,
    inserted_at: '2026-10-01T00:00:00Z',
    updated_at: '2026-10-01T00:00:00Z',
  }
}

const LAYOUT = { layout_schema_version: 1, blocks: [{ type: 'text', text: 'SECRET-LAYOUT-TEXT' }] }
const ROWS = [meta('o-draft', 'draft'), meta('o-active', 'active'), meta('o-retired', 'retired')]

interface Call {
  method: string
  url: string
  body: unknown
}
let calls: Call[]
let override: ((c: Call) => Response | undefined) | null

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  calls = []
  override = null
  vi.stubGlobal(
    'fetch',
    vi.fn(async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = String(input)
      const call: Call = {
        method: init?.method ?? 'GET',
        url,
        body: typeof init?.body === 'string' ? JSON.parse(init.body) : undefined,
      }
      calls.push(call)
      const o = override?.(call)
      if (o) return o
      const path = url.split('?')[0]
      if (call.method === 'GET' && path === BASE) return json(200, { overrides: ROWS })
      const m = path.match(/print-overrides\/([^/]+)$/)
      if (call.method === 'GET' && m) {
        const row = ROWS.find((r) => r.id === m[1])
        return row ? json(200, { ...row, layout: LAYOUT }) : json(404, { title: 'not found', status: 404 })
      }
      if (call.method === 'POST' && path === BASE) return json(201, { ...meta('o-new', 'draft'), layout: LAYOUT })
      if (call.method === 'POST') return json(200, { ...ROWS[0], layout: LAYOUT })
      return json(500, {})
    }),
  )
})

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
})

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <PrintTemplatesPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}

/** The layout editor sits behind the Advanced toggle, collapsed on every visit (T-5121). */
async function openAdvanced() {
  fireEvent.click(await screen.findByTestId('print-advanced-toggle'))
  await screen.findByTestId('print-advanced-body')
}

async function openRow(id: string) {
  fireEvent.click(await screen.findByTestId(`override-row-${id}`))
  await screen.findByTestId('override-detail')
}

const listGets = () => calls.filter((c) => c.method === 'GET' && c.url.split('?')[0] === BASE).length

function withOfficialForms(): AccessState {
  const base = accessState('tenantAdmin')
  if (base.status !== 'ready') throw new Error('access fixture is not ready')
  return { ...base, info: { ...base.info, permissions: [...base.info.permissions, 'OfficialFormTemplatesManage'] } }
}

describe('REQ-614 P1 list, open, save', () => {
  it('shows metadata only, opens a row, saves a new draft and refetches', async () => {
    renderPage()
    await screen.findByTestId('override-row-o-draft')
    await openAdvanced()
    expect(screen.getByText('hash-o-draft')).toBeInTheDocument()
    expect(document.body.textContent).not.toContain('SECRET-LAYOUT-TEXT')

    await openRow('o-draft')
    await waitFor(() => expect((screen.getByTestId('editor-layout') as HTMLTextAreaElement).value).toContain('SECRET-LAYOUT-TEXT'))
    expect(screen.getAllByTestId('preview-text')[0].textContent).toBe('SECRET-LAYOUT-TEXT')

    const before = listGets()
    fireEvent.click(screen.getByTestId('editor-save'))
    await waitFor(() => expect(listGets()).toBeGreaterThan(before))
    const writes = calls.filter((c) => c.method !== 'GET')
    expect(writes).toHaveLength(1)
    expect(writes[0].method).toBe('POST')
    expect(writes[0].url).toBe(BASE)
    expect(writes[0].body).toEqual({ type_key: 'invoice', locale: 'ru', layout: LAYOUT })
  })

  it('refetches the list after activate and after retire', async () => {
    renderPage()
    await openRow('o-draft')
    fireEvent.click(screen.getByTestId('activate-btn'))
    fireEvent.change(screen.getByTestId('reason-code'), { target: { value: 'ok_code1' } })
    let before = listGets()
    fireEvent.click(screen.getByTestId('reason-submit'))
    await waitFor(() => expect(listGets()).toBeGreaterThan(before))
    expect(calls.some((c) => c.method === 'POST' && c.url === `${BASE}/o-draft/activate`)).toBe(true)

    await openRow('o-active')
    fireEvent.click(screen.getByTestId('retire-btn'))
    fireEvent.change(screen.getByTestId('reason-code'), { target: { value: 'done_1' } })
    before = listGets()
    fireEvent.click(screen.getByTestId('reason-submit'))
    await waitFor(() => expect(listGets()).toBeGreaterThan(before))
    expect(calls.some((c) => c.method === 'POST' && c.url === `${BASE}/o-active/retire`)).toBe(true)
  })
})

describe('REQ-614 E4/E5 transitions', () => {
  it('E4 Activate only on a draft, Retire only on an active row', async () => {
    renderPage()
    await openRow('o-draft')
    expect(screen.getByTestId('activate-btn')).toBeInTheDocument()
    expect(screen.queryByTestId('retire-btn')).toBeNull()
    await openRow('o-active')
    await waitFor(() => expect(screen.getByTestId('retire-btn')).toBeInTheDocument())
    expect(screen.queryByTestId('activate-btn')).toBeNull()
    await openRow('o-retired')
    await waitFor(() => expect(screen.queryByTestId('retire-btn')).toBeNull())
    expect(screen.queryByTestId('activate-btn')).toBeNull()
  })

  it.each(['Bad', '1x', '', 'a'.repeat(65)])('E5 rejects reason_code %j without a request', async (bad) => {
    renderPage()
    await openRow('o-draft')
    fireEvent.click(screen.getByTestId('activate-btn'))
    fireEvent.change(screen.getByTestId('reason-code'), { target: { value: bad } })
    fireEvent.click(screen.getByTestId('reason-submit'))
    expect(screen.getByTestId('reason-error').textContent).toMatch(/reason_code must start/)
    expect(calls.filter((c) => c.method !== 'GET')).toHaveLength(0)
  })
})

describe('REQ-614 V5 only print-overrides routes', () => {
  it('every fetched URL is a print-overrides route', async () => {
    renderPage()
    await openAdvanced()
    await openRow('o-draft')
    await waitFor(() => expect(screen.getByTestId('editor-layout')).toBeInTheDocument())
    expect(calls.length).toBeGreaterThan(0)
    for (const c of calls) expect(c.url).toMatch(/\/api\/v1\/documents\/print-overrides/)
  })
})

describe('REQ-614 S1-S4 server errors', () => {
  async function saveWith(res: Response) {
    renderPage()
    await openAdvanced()
    await openRow('o-draft')
    await waitFor(() => expect((screen.getByTestId('editor-layout') as HTMLTextAreaElement).value).toContain('SECRET'))
    override = (c) => (c.method === 'POST' ? res : undefined)
    fireEvent.click(screen.getByTestId('editor-save'))
    return await screen.findByTestId('editor-server-errors')
  }

  it('S1 422 shows rule and path only', async () => {
    const box = await saveWith(
      json(422, {
        title: 'Unprocessable',
        status: 422,
        detail: 'layout failed validation',
        errors: [{ rule: 'field_not_projected', path: ['blocks', 1, 'field_name'] }],
      }),
    )
    expect(box.textContent).toBe('field_not_projected at blocks[1].field_name')
    expect(box.textContent).not.toContain('layout failed validation')
    expect(box.textContent).not.toContain('SECRET-LAYOUT-TEXT')
  })

  it('S2 409 shows the server detail', async () => {
    const box = await saveWith(json(409, { title: 'Conflict', status: 409, detail: 'activation needs a second administrator' }))
    expect(box.textContent).toBe('activation needs a second administrator')
  })

  it('S3 404 shows a generic not found', async () => {
    const box = await saveWith(json(404, { title: 'not found', status: 404, detail: 'internal-detail' }))
    expect(box.textContent).toBe('Not found')
  })

  it('S4 500 shows a generic error and not the body', async () => {
    const box = await saveWith(json(500, { title: 'boom', detail: 'SECRET-MARKER', status: 500 }))
    expect(box.textContent).toBe('Something went wrong. Try again.')
    expect(document.body.textContent).not.toContain('SECRET-MARKER')
  })
})

describe('T-1926 title and scope note in three languages', () => {
  afterEach(() => useUiLocaleStore.getState().setLocaleTransient('en'))
  it.each([
    ['en', 'Print templates', 'official forms'],
    ['ru', 'Шаблоны печати', 'официальные формы'],
    ['kk', 'Басып шығару үлгілері', 'ресми нысандар'],
  ] as const)('%s', async (loc, title, fragment) => {
    useUiLocaleStore.getState().setLocaleTransient(loc)
    renderPage()
    await screen.findByTestId('override-row-o-draft')
    expect(screen.getByRole('heading', { level: 1, name: title })).toBeInTheDocument()
    expect(screen.getByTestId('print-templates-scope-note').textContent).toContain(fragment)
  })
})

/** The English texts the screen and the editor carried before T-5109 (GUI audit F31). The status words of the
 *  table (draft, active, retired) are not here: they are the raw values of the server and part 5 of the audit
 *  (the status badge) owns them. */
const OLD_ENGLISH = [
  'Advanced',
  'Official forms',
  'All',
  'Type key',
  'Locale',
  'Version',
  'Status',
  'Layout hash',
  'Created by',
  'Activated by',
  'Activated at',
  'Retired at',
  'Activate',
  'Retire',
  'Reason code',
  'Confirm activate',
  'Confirm retire',
  'Cancel',
  'Type key is required',
  'Layout (JSON)',
  'Layout JSON',
  'Layout is not valid JSON',
  'Layout must be a JSON object',
  'Save as new draft',
  'Page: ',
  'Unsupported block',
  ' (hidden when empty)',
  'Layout cannot be previewed',
  'Not found',
  'Something went wrong. Try again.',
  'reason_code must start with a lower-case letter',
]

/** Nothing of the old English texts is left on the screen, in any of its parts. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
}

/** Opens a draft row and starts its activation, so the transition row (the reason code and its buttons) shows. */
async function openTransition() {
  await openRow('o-draft')
  fireEvent.click(screen.getByTestId('activate-btn'))
  await screen.findByTestId('reason-code')
}

describe('T-5109 the Print templates screen speaks the UI language', () => {
  afterEach(() => useUiLocaleStore.getState().setLocaleTransient('en'))

  it('ru: no English literal on the page and in the editor', async () => {
    const m = printTemplatesMessages.ru
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPage()
    await screen.findByTestId('override-row-o-draft')
    await openAdvanced()

    // the defect of the audit: the screen was English on a ru screen.
    expectNoEnglish()

    // the filters and the table
    expect(screen.getByRole('heading', { level: 1, name: m.title })).toBeInTheDocument()
    expect(screen.getAllByText(GLOSSARY['admin.typeKey'].ru).length).toBeGreaterThan(0)
    expect(screen.getAllByText(GLOSSARY['admin.locale'].ru).length).toBeGreaterThan(0)
    expect(screen.getByRole('option', { name: m.filterAll })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: GLOSSARY['admin.version'].ru })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.statusHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.layoutHashHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.createdByHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.activatedByHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.activatedAtHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.retiredAtHeader })).toBeInTheDocument()

    // the editor
    expect(screen.getByTestId('editor-save')).toHaveTextContent(fillPrintTemplates(m.saveAsNewDraft, { save: GLOSSARY['action.save'].ru }))
    expect(screen.getByTestId('editor-layout')).toHaveAttribute('aria-label', `${GLOSSARY['admin.layout'].ru} JSON`)
    expectNoEnglish()

    // the transition of a draft row
    await openTransition()
    expect(screen.getByTestId('activate-btn')).toHaveTextContent(m.activate)
    expect(screen.getByText(m.reasonCodeLabel)).toBeInTheDocument()
    expect(screen.getByTestId('reason-submit')).toHaveTextContent(m.confirmActivate)
    expect(screen.getByRole('button', { name: GLOSSARY['action.cancel'].ru })).toBeInTheDocument()

    // the error of the reason code
    fireEvent.click(screen.getByTestId('reason-submit'))
    expect(screen.getByTestId('reason-error')).toHaveTextContent(m.reasonCodeInvalid)
    expectNoEnglish()
  })

  it('kk: same', async () => {
    const m = printTemplatesMessages.kk
    useUiLocaleStore.getState().setLocaleTransient('kk')
    renderPage()
    await screen.findByTestId('override-row-o-draft')
    await openAdvanced()

    expectNoEnglish()

    expect(screen.getByRole('heading', { level: 1, name: m.title })).toBeInTheDocument()
    expect(screen.getAllByText(GLOSSARY['admin.typeKey'].kk).length).toBeGreaterThan(0)
    expect(screen.getAllByText(GLOSSARY['admin.locale'].kk).length).toBeGreaterThan(0)
    expect(screen.getByRole('option', { name: m.filterAll })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: GLOSSARY['admin.version'].kk })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.statusHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.layoutHashHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.createdByHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.activatedByHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.activatedAtHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.retiredAtHeader })).toBeInTheDocument()

    expect(screen.getByTestId('editor-save')).toHaveTextContent(fillPrintTemplates(m.saveAsNewDraft, { save: GLOSSARY['action.save'].kk }))
    expect(screen.getByTestId('editor-layout')).toHaveAttribute('aria-label', `${GLOSSARY['admin.layout'].kk} JSON`)
    expectNoEnglish()

    await openTransition()
    expect(screen.getByTestId('activate-btn')).toHaveTextContent(m.activate)
    expect(screen.getByText(m.reasonCodeLabel)).toBeInTheDocument()
    expect(screen.getByTestId('reason-submit')).toHaveTextContent(m.confirmActivate)
    expect(screen.getByRole('button', { name: GLOSSARY['action.cancel'].kk })).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('reason-submit'))
    expect(screen.getByTestId('reason-error')).toHaveTextContent(m.reasonCodeInvalid)
    expectNoEnglish()
  })

  it('kk: the editor says "жарамды JSON емес" and the save button is Kazakh', async () => {
    useUiLocaleStore.getState().setLocaleTransient('kk')
    renderPage()
    await screen.findByTestId('override-row-o-draft')
    await openAdvanced()

    // the word of "valid" is "жарамды" (the wording the platform already uses);
    // "жаратыс" is not a word and the error was unreadable.
    fireEvent.change(screen.getByTestId('editor-layout'), { target: { value: '{"blocks": [oops' } })
    const error = screen.getByTestId('editor-json-error')
    expect(error.textContent).toBe('Беттесу жарамды JSON емес')
    expect(error.textContent).not.toContain('жаратыс')

    // the word of Save stands mid-sentence in Kazakh, so it is written in lower case there
    expect(screen.getByTestId('editor-save').textContent).toBe('Жаңа жоба ретінде сақтау')
  })

  it('en unchanged', async () => {
    useUiLocaleStore.getState().setLocaleTransient('en')
    renderPage()
    await screen.findByTestId('override-row-o-draft')
    await openAdvanced()

    expect(screen.getByRole('heading', { level: 1, name: 'Print templates' })).toBeInTheDocument()
    expect(screen.getByRole('option', { name: 'All' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Type key' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Locale' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Version' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Status' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Layout hash' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Created by' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Activated by' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Activated at' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Retired at' })).toBeInTheDocument()
    expect(screen.getByTestId('editor-save')).toHaveTextContent('Save as new draft')
    expect(screen.getByTestId('editor-layout')).toHaveAttribute('aria-label', 'Layout JSON')

    await openTransition()
    expect(screen.getByTestId('activate-btn')).toHaveTextContent('Activate')
    expect(screen.getByText('Reason code')).toBeInTheDocument()
    expect(screen.getByTestId('reason-submit')).toHaveTextContent('Confirm activate')
    expect(screen.getByRole('button', { name: 'Cancel' })).toBeInTheDocument()

    fireEvent.click(screen.getByTestId('reason-submit'))
    expect(screen.getByTestId('reason-error')).toHaveTextContent(
      'reason_code must start with a lower-case letter and use lower-case letters, digits or underscore, at most 64 characters',
    )
  })

  it('Save as new draft button keeps data-testid editor-save', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    renderPage()
    await openAdvanced()
    await screen.findByTestId('editor-save')
    const save = screen.getByTestId('editor-save')
    expect(save.tagName).toBe('BUTTON')
    expect(save).toHaveTextContent('Сохранить как новый черновик')
    // the button still saves: the type key and the locale of the editor reach the server
    fireEvent.change(screen.getByTestId('editor-type-key'), { target: { value: 'invoice' } })
    fireEvent.click(save)
    await waitFor(() => expect(calls.filter((c) => c.method !== 'GET')).toHaveLength(1))
    expect(calls.find((c) => c.method === 'POST')?.body).toEqual({
      type_key: 'invoice',
      locale: 'default',
      layout: { layout_schema_version: 1, blocks: [] },
    })
  })
})

describe('T-5121 the layout editor is behind an Advanced control', () => {
  afterEach(() => useUiLocaleStore.getState().setLocaleTransient('en'))

  it('collapsed by default: no editor in the document, the list and Activate/Retire stay', async () => {
    renderPage()
    await screen.findByTestId('override-row-o-draft')
    const toggle = screen.getByTestId('print-advanced-toggle')
    expect(toggle).toHaveAttribute('aria-expanded', 'false')
    expect(toggle).toHaveAttribute('aria-controls', 'print-advanced-body')
    expect(screen.queryByTestId('print-advanced-body')).toBeNull()
    expect(screen.queryByTestId('editor-layout')).toBeNull()
    expect(screen.queryByTestId('editor-type-key')).toBeNull()
    expect(screen.queryByTestId('editor-save')).toBeNull()
    await openRow('o-draft')
    expect(screen.getByTestId('activate-btn')).toBeInTheDocument()
    await openRow('o-active')
    expect(screen.getByTestId('retire-btn')).toBeInTheDocument()
    expect(screen.queryByTestId('editor-layout')).toBeNull()
  })

  it('the toggle opens and closes the editor and sets aria-expanded', async () => {
    renderPage()
    await screen.findByTestId('override-row-o-draft')
    await openAdvanced()
    const toggle = screen.getByTestId('print-advanced-toggle')
    expect(toggle).toHaveAttribute('aria-expanded', 'true')
    expect(toggle).toHaveTextContent('Hide advanced')
    expect(screen.getByTestId('print-advanced-caution')).toHaveTextContent(printTemplatesMessages.en.advancedCaution)
    expect(screen.getByTestId('editor-layout')).toBeInTheDocument()
    fireEvent.click(toggle)
    expect(screen.queryByTestId('editor-layout')).toBeNull()
    expect(screen.getByTestId('print-advanced-toggle')).toHaveAttribute('aria-expanded', 'false')
    expect(screen.getByTestId('print-advanced-toggle')).toHaveTextContent('Advanced')
  })

  it('the Official forms link is shown with OfficialFormTemplatesManage and absent without it', async () => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const ui = (
      <QueryClientProvider client={qc}>
        <MemoryRouter>
          <PrintTemplatesPage />
        </MemoryRouter>
      </QueryClientProvider>
    )
    const withIt = renderWithAccess(ui, withOfficialForms())
    await screen.findByTestId('override-row-o-draft')
    const link = screen.getByTestId('print-official-forms-link')
    expect(link).toHaveAttribute('href', '/admin/official-forms')
    expect(screen.getByTestId('print-official-forms-note')).toHaveTextContent(
      'To change how a printed form looks, use Official forms.',
    )
    withIt.unmount()
    renderWithAccess(ui, 'tenantAdmin')
    await screen.findByTestId('override-row-o-draft')
    expect(screen.queryByTestId('print-official-forms-link')).toBeNull()
    expect(screen.getByTestId('print-official-forms-note')).toHaveTextContent(
      'To change how a printed form looks, use Official forms.',
    )
  })

  it.each(['ru', 'kk'] as const)('%s: the new texts are not English', async (lang) => {
    useUiLocaleStore.getState().setLocaleTransient(lang)
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    renderWithAccess(
      <QueryClientProvider client={qc}>
        <MemoryRouter>
          <PrintTemplatesPage />
        </MemoryRouter>
      </QueryClientProvider>,
      withOfficialForms(),
    )
    await screen.findByTestId('override-row-o-draft')
    expect(screen.getByTestId('print-advanced-toggle')).toHaveTextContent(GLOSSARY['action.advanced'][lang])
    expect(screen.getByTestId('print-official-forms-note').textContent).not.toContain('Official forms')
    expect(screen.getByTestId('print-official-forms-link')).toHaveTextContent(navMessages[lang].items['/admin/official-forms'])
    expectNoEnglish()
    await openAdvanced()
    expect(screen.getByTestId('print-advanced-toggle')).toHaveTextContent(printTemplatesMessages[lang].advancedHide)
    expect(screen.getByTestId('print-advanced-caution')).toHaveTextContent(printTemplatesMessages[lang].advancedCaution)
    expectNoEnglish()
  })
})
