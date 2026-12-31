// @vitest-environment jsdom
/**
 * T-1983 page tests. IDs: W1 list and state pills, W2 starter download, W3 upload (FormData, accepted), W4 refusal list,
 * W5 preview, W6 activate with reason, W7 rollback, W8 version history, W9 retire / discard, W10 ru and kk,
 * W11 load states. Fake window.fetch; real react-query and the real page.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, screen, waitFor, within } from '@testing-library/react'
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
        display_name: 'Admin', loginSource: 'oidc' as const, tenant_slug: null, tenant_display_name: null,
        tenant_id: 'tenant-1', tenant_type: null,
      },
      isAuthenticated: true, isLoading: false, loginSource: 'oidc' as const,
      login: vi.fn(), logout: vi.fn(), setSession: vi.fn(),
    }),
  }
})

const saveBlob = vi.fn()
vi.mock('@/lib/saveBlob', () => ({ saveBlob: (...a: unknown[]) => saveBlob(...a) }))

import OfficialFormTemplatesPage from '../OfficialFormTemplatesPage'
import { renderWithAccess } from '@/auth/access/testing'
import type { OfficialFormTemplateMeta } from '@/api/officialFormTemplates'
import { dismissToast, getToastSnapshot } from '@/hooks/useToast'
import { officialFormsMessages } from '../officialFormsMessages'
import { OFFICIAL_TEMPLATE_FORMS } from '../officialFormsModel'

const ID = (n: number) => `00000000-0000-4000-8000-0000000000${String(n).padStart(2, '0')}`
const UUID_RE = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i

function tpl(n: number, over: Partial<OfficialFormTemplateMeta>): OfficialFormTemplateMeta {
  return {
    id: ID(n), form: 'z1', locale: 'ru', version_no: n, status: 'retired', byte_size: 100, sha256: 'a'.repeat(64),
    rollback_of: null, created_by: null, activated_by: null, activated_at: null, retired_at: null, reason_code: null,
    inserted_at: '2026-11-01T09:00:00Z', updated_at: '2026-11-01T09:00:00Z',
    standard_version: 'a'.repeat(64), standard_outdated: false, ...over,
  }
}
const FIELDS = {
  form: 'z1',
  groups: [
    { group: 'company', table: null, entries: [{ name: 'org_name', placeholder: '{{org_name}}', localized: ['{{org_name.kk}}', '{{org_name.ru}}'], caption: { ru: 'Организация', kk: 'Ұйым' } }] },
    { group: 'legal', table: null, entries: [{ name: 'legal.title', placeholder: '{{legal.title}}', localized: ['{{legal.title.kk}}', '{{legal.title.ru}}'], caption: null }] },
  ],
}
const V4 = tpl(4, { status: 'draft' })
const V3 = tpl(3, { status: 'active', activated_at: '2026-11-10T09:00:00Z', reason_code: 'layout_change' })
const V2 = tpl(2, { activated_at: '2026-11-05T09:00:00Z', retired_at: '2026-11-10T09:00:00Z', reason_code: 'superseded' })
const V1 = tpl(1, { activated_at: '2026-11-02T09:00:00Z', retired_at: '2026-11-05T09:00:00Z', reason_code: 'go_live' })
const NEVER = tpl(5, { locale: 'kk', status: 'retired', reason_code: 'draft_not_needed' })
const COPY = tpl(6, { locale: 'default', status: 'draft', rollback_of: ID(1) })
const KK_ACTIVE = tpl(7, { form: 'da3', locale: 'kk', status: 'active', activated_at: '2026-11-03T09:00:00Z', version_no: 2 })

interface Call { method: string; url: string; body: unknown; form?: FormData }
let calls: Call[]
let rows: OfficialFormTemplateMeta[]
let postReply: (() => Response) | null
/** A reply that depends on the route of the call (the copy and the retire of one click). */
let postRoute: ((url: string, method: string) => Response | Promise<Response> | null) | null
let getReply: (() => Response) | null
/** T-5464: the languages of every form that come out of ONE file (the labour contract is one Word
 *  file with a Kazakh and a Russian column). The server says it. */
let printLanguages: Record<string, string[]>
let widthSpy: ReturnType<typeof vi.spyOn> | null = null

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}
function docx(name: string): Response {
  return new Response(new Uint8Array([80, 75]), {
    status: 200,
    headers: { 'Content-Type': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'Content-Disposition': `attachment; filename="${name}"` },
  })
}

beforeEach(() => {
  widthSpy = vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1400)
  calls = []
  rows = [V4, V3, V2, V1, COPY]
  postReply = null
  postRoute = null
  getReply = null
  printLanguages = {}
  saveBlob.mockClear()
  vi.spyOn(window, 'fetch').mockImplementation(async (input, init) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    const method = (init?.method ?? 'GET').toUpperCase()
    const isForm = init?.body instanceof FormData
    const body = init?.body && !isForm ? (JSON.parse(init.body as string) as unknown) : undefined
    calls.push({ method, url, body, form: isForm ? (init!.body as FormData) : undefined })
    if (method === 'GET' && url.endsWith('/official-form-templates'))
      return getReply ? getReply() : json(200, { templates: rows, print_languages: printLanguages })
    if (method === 'GET' && url.includes('/fields/')) return json(200, FIELDS)
    if (method === 'GET') {
      const name = url.includes('/starter/') ? 'z1-starter.docx' : url.includes('/preview') ? 'z1-ru-v3-preview-ru.docx' : 'z1-ru-v3.docx'
      return docx(name)
    }
    if (postRoute) {
      const routed = postRoute(url, method)
      if (routed) return routed
    }
    if (postReply) return postReply()
    return json(200, { ...V4, status: 'active' })
  })
})
afterEach(() => {
  widthSpy?.mockRestore()
  for (const e of getToastSnapshot()) dismissToast(e.id)
  cleanup()
  vi.restoreAllMocks()
})

function render(props: Parameters<typeof OfficialFormTemplatesPage>[0] = {}) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <OfficialFormTemplatesPage {...props} />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
}
const posts = () => calls.filter((c) => c.method === 'POST')
const gets = () => calls.filter((c) => c.method === 'GET')
async function ready(form = 'z1') {
  render({ initialSelectedKey: form })
  await screen.findByTestId('official-forms-current')
  await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).toBeNull())
}
const tableOf = (name: RegExp) => screen.getAllByRole('table').find((t) => name.test(t.textContent ?? ''))!
const btn = (name: string | RegExp, within_?: HTMLElement) => (within_ ? within(within_) : screen).getByRole('button', { name })

/** T-5434: download, retire and roll back stand in the row menu (rendered into the body). */
const menuOf = (row: HTMLElement) => fireEvent.click(within(row).getByRole('button', { name: /^Actions: / }))
const pick = (name: string | RegExp, row: HTMLElement) => {
  menuOf(row)
  fireEvent.click(screen.getByRole('menuitem', { name }))
}

describe('W1 list and state pills', () => {
  it('shows every shipped form in order, the notice, and a pill per state', async () => {
    rows = [V3, V4, KK_ACTIVE, NEVER]
    render()
    const list = (await screen.findAllByRole('table'))[0]
    await waitFor(() => expect(within(list).getByText('Own template ru v3')).toBeInTheDocument())
    expect(within(list).getAllByRole('row')).toHaveLength(OFFICIAL_TEMPLATE_FORMS.length + 1)
    expect(within(list).getByText('Draft v4')).toBeInTheDocument()
    expect(within(list).getByText('Own template kk v2')).toBeInTheDocument()
    // The forms that carry an active or a draft row in the fixture are the ones that are not Standard;
    // the count is derived from the fixture, so a form added to the registry does not move the pin.
    const ownTemplateForms = new Set(rows.filter((r) => r.status === 'active' || r.status === 'draft').map((r) => r.form)).size
    expect(within(list).getAllByText('Standard')).toHaveLength(OFFICIAL_TEMPLATE_FORMS.length - ownTemplateForms)
    expect(screen.getByTestId('official-forms-notice')).toHaveTextContent(/own active template prints as Word \(\.docx\) only/)
    expect(screen.getByTestId('detail-header')).toHaveTextContent('DA-1')
  })

  it('first use: every row Standard, empty versions with both buttons', async () => {
    rows = []
    render()
    await screen.findByText('No own templates yet')
    expect(screen.getByTestId('official-forms-starter')).toBeEnabled()
    expect(screen.getByTestId('official-forms-upload-toggle')).toBeEnabled()
  })
})

describe('W2 starter download', () => {
  it('fetches the starter of the form and saves it under the header name', async () => {
    await ready()
    fireEvent.click(screen.getByTestId('official-forms-starter'))
    await waitFor(() => expect(saveBlob).toHaveBeenCalledTimes(1))
    expect(gets().some((c) => c.url.endsWith('/api/v1/documents/official-form-templates/starter/z1'))).toBe(true)
    expect(saveBlob.mock.calls[0][1]).toBe('z1-starter.docx')
  })
})

describe('W3 upload', () => {
  it('posts form, locale and file only; on 201 closes the section, toasts and keeps the form selected', async () => {
    postReply = () => json(201, tpl(8, { status: 'draft' }))
    await ready()
    fireEvent.click(screen.getByTestId('official-forms-upload-toggle'))
    const input = screen.getByTestId('dropzone-input')
    const file = new File([new Uint8Array([1, 2, 3])], 'my-z1.docx')
    fireEvent.change(input, { target: { files: [file] } })
    fireEvent.change(screen.getByLabelText('Language of the template'), { target: { value: 'kk' } })
    fireEvent.click(screen.getByTestId('official-forms-upload-submit'))
    await waitFor(() => expect(posts()).toHaveLength(1))
    const form = posts()[0].form!
    expect([...form.keys()].sort()).toEqual(['file', 'form', 'locale'])
    expect(form.get('form')).toBe('z1')
    expect(form.get('locale')).toBe('kk')
    expect((form.get('file') as File).name).toBe('my-z1.docx')
    await waitFor(() => expect(screen.queryByTestId('official-forms-upload')).toBeNull())
    expect(getToastSnapshot().some((e) => /Accepted as draft v8/.test(e.message))).toBe(true)
    expect(screen.getByTestId('detail-header')).toHaveTextContent('Z-1')
  })

  it('refuses a file that is not .docx before any request', async () => {
    await ready()
    fireEvent.click(screen.getByTestId('official-forms-upload-toggle'))
    fireEvent.change(screen.getByTestId('dropzone-input'), { target: { files: [new File(['x'], 'a.pdf')] } })
    expect(screen.getByText('Choose a .docx file of up to 1 MB.')).toBeInTheDocument()
    expect(posts()).toHaveLength(0)
  })
})

describe('W4 refusal list', () => {
  it('shows a hint, a place and a name per refusal; an unknown code gets the generic hint; no other field is read', async () => {
    postReply = () =>
      json(422, {
        status: 422, detail: 'template refused',
        refusals: [
          { code: 'tracked_change', rule: 'D4', place: { table: 1, row: 2, cell: 5, company_text: 'SECRET' }, name: 'annex_line', category: null, free_text: 'SECRET' },
          { code: 'future_rule', rule: 'D9', place: null, name: null, category: null },
        ],
      })
    await ready()
    fireEvent.click(screen.getByTestId('official-forms-upload-toggle'))
    fireEvent.change(screen.getByTestId('dropzone-input'), { target: { files: [new File(['x'], 'my.docx')] } })
    fireEvent.click(screen.getByTestId('official-forms-upload-submit'))
    const items = await screen.findAllByTestId('official-forms-refusal')
    expect(items).toHaveLength(2)
    expect(items[0]).toHaveTextContent(officialFormsMessages.en['officialForms.refusal.tracked_change'])
    expect(items[0]).toHaveTextContent('table 1, row 2, cell 5')
    expect(items[0]).toHaveTextContent('annex_line')
    expect(items[1]).toHaveTextContent('rule this screen has no text for')
    expect(items[1]).toHaveTextContent('future_rule')
    expect(screen.getByTestId('official-forms-refusals')).not.toHaveTextContent('SECRET')
    expect(screen.getByTestId('official-forms-upload')).toBeInTheDocument()
  })

  it('a 500 shows the generic upload error, not a refusal list', async () => {
    postReply = () => json(500, { status: 500 })
    await ready()
    fireEvent.click(screen.getByTestId('official-forms-upload-toggle'))
    fireEvent.change(screen.getByTestId('dropzone-input'), { target: { files: [new File(['x'], 'my.docx')] } })
    fireEvent.click(screen.getByTestId('official-forms-upload-submit'))
    expect(await screen.findByTestId('official-forms-upload-error')).toHaveTextContent('The action failed')
    expect(screen.queryByTestId('official-forms-refusals')).toBeNull()
  })
})

describe('W4b accepted with warnings', () => {
  it('lists the unknown name and the mark that prints as typed after an accepted upload', async () => {
    postReply = () =>
      json(201, {
        ...tpl(9, { status: 'draft' }),
        summary: {
          warnings: [
            { code: 'unknown_name', name: 'emploee_name', place: { part: 'word/document.xml' } },
            { code: 'placeholder_not_filled', name: null, place: { part: 'word/header1.xml' } },
          ],
        },
      })
    await ready()
    fireEvent.click(screen.getByTestId('official-forms-upload-toggle'))
    fireEvent.change(screen.getByTestId('dropzone-input'), { target: { files: [new File(['x'], 'my.docx')] } })
    fireEvent.click(screen.getByTestId('official-forms-upload-submit'))
    const items = await screen.findAllByTestId('official-forms-warning')
    expect(items).toHaveLength(2)
    expect(items[0]).toHaveTextContent('{{emploee_name}}')
    expect(items[1]).toHaveTextContent(officialFormsMessages.en['officialForms.warning.placeholder_not_filled'])
    expect(screen.queryByTestId('official-forms-upload')).toBeNull()
  })
})

describe('W5 preview', () => {
  it('a ru row previews in ru; a default row offers ru and kk', async () => {
    await ready()
    const versions = tableOf(/Actions/)
    const rowsEl = within(versions).getAllByRole('row')
    const v3 = rowsEl.find((r) => /v3/.test(r.textContent ?? ''))!
    fireEvent.click(btn('Preview', v3))
    await waitFor(() => expect(saveBlob).toHaveBeenCalledTimes(1))
    expect(gets().some((c) => c.url.includes(`/${ID(3)}/preview`) && c.url.includes('lang=ru'))).toBe(true)
    const copy = rowsEl.find((r) => /Copy of v1/.test(r.textContent ?? ''))!
    expect(within(copy).getByRole('button', { name: 'Preview ru' })).toBeInTheDocument()
    // the other language of the language-free row stands in the menu
    expect(within(copy).queryByRole('button', { name: 'Preview kk' })).toBeNull()
    pick('Preview kk', copy)
    await waitFor(() => expect(gets().some((c) => c.url.includes(`/${ID(6)}/preview`) && c.url.includes('lang=kk'))).toBe(true))
  })
})

describe('W6 activate with reason', () => {
  it('confirm is disabled until a reason is chosen, then posts the code and toasts', async () => {
    postReply = () => json(200, { ...V4, status: 'active' })
    await ready()
    const row = within(tableOf(/Actions/)).getAllByRole('row').find((r) => /v4/.test(r.textContent ?? ''))!
    fireEvent.click(btn('Activate', row))
    const dialog = await screen.findByTestId('official-forms-dialog')
    expect(screen.getByTestId('official-forms-effect')).toHaveTextContent('v4 becomes the template of this form for Russian; the current v3 is retired.')
    const confirm = within(dialog).getByRole('button', { name: 'Activate' })
    expect(confirm).toBeDisabled()
    fireEvent.change(within(dialog).getByLabelText('Reason'), { target: { value: 'layout_change' } })
    expect(confirm).toBeEnabled()
    fireEvent.click(confirm)
    await waitFor(() => expect(posts()).toHaveLength(1))
    expect(posts()[0].url).toContain(`/official-form-templates/${ID(4)}/activate`)
    expect(posts()[0].body).toEqual({ reason_code: 'layout_change' })
    await waitFor(() => expect(screen.queryByTestId('official-forms-dialog')).toBeNull())
    expect(getToastSnapshot().some((e) => /Activated v4/.test(e.message))).toBe(true)
  })

  it('a 422 shows the refusal list inside the dialog', async () => {
    postReply = () => json(422, { status: 422, refusals: [{ code: 'field_code', rule: 'D4', place: { table: 2 }, name: null, category: null }] })
    render({ initialSelectedKey: 'z1', initialDialog: { action: 'activate', id: ID(4) }, initialReason: 'correction' })
    const dialog = await screen.findByTestId('official-forms-dialog')
    await waitFor(() => expect(within(dialog).getByRole('button', { name: 'Activate' })).toBeEnabled())
    fireEvent.click(within(dialog).getByRole('button', { name: 'Activate' }))
    expect(await within(dialog).findByText(/no longer passes the check/)).toBeInTheDocument()
    expect(within(dialog).getByTestId('official-forms-refusal')).toHaveTextContent(officialFormsMessages.en['officialForms.refusal.field_code'])
  })
})

describe('W7 rollback', () => {
  it('the button exists only on a retired row that was once active', async () => {
    rows = [V4, V3, V2, V1, NEVER]
    await ready()
    const all = within(tableOf(/Actions/)).getAllByRole('row')
    const restore = (v: RegExp) => {
      menuOf(all.find((r) => v.test(r.textContent ?? ''))!)
      const item = screen.getByTestId('official-form-rollback')
      const locked = item.getAttribute('aria-disabled') === 'true'
      if (locked) expect(item).toHaveTextContent(officialFormsMessages.en['officialForms.lock.rollback'])
      fireEvent.keyDown(item, { key: 'Escape' })
      return !locked
    }
    expect(restore(/v2/)).toBe(true)
    expect(restore(/v1/)).toBe(true)
    expect(restore(/v3/)).toBe(false)
    expect(restore(/v4/)).toBe(false)
  })

  // T-5434: the approved table of the form versions - "the other language of the preview, Download,
  // Retire, Restore" - and the rule of the design system: the destructive acts stand last, after a
  // line, in red.
  it('the menu of a draft version holds the other language and Download first, the destructive acts after the line', async () => {
    await ready()
    const all = within(tableOf(/Actions/)).getAllByRole('row')
    const draft = all.find((r) => /v6/.test(r.textContent ?? ''))!
    menuOf(draft)
    const menu = screen.getByRole('menu')
    const entries = [...menu.children].map((c) =>
      c.getAttribute('role') === 'separator' ? '-' : (c.querySelector('span')?.textContent ?? ''),
    )
    expect(entries).toEqual(['Preview kk', 'Download', '-', 'Discard', 'Restore'])
    expect(screen.getByTestId('official-form-retire')).toHaveClass('lf-rowmenu__item--danger')
    expect(screen.getByTestId('official-form-rollback')).toHaveClass('lf-rowmenu__item--danger')
  })

  it('the active version: the retire act and the restore stand last, after the line', async () => {
    await ready()
    const all = within(tableOf(/Actions/)).getAllByRole('row')
    const active = all.find((r) => /v3/.test(r.textContent ?? ''))!
    menuOf(active)
    const menu = screen.getByRole('menu')
    const entries = [...menu.children].map((c) =>
      c.getAttribute('role') === 'separator' ? '-' : (c.querySelector('span')?.textContent ?? ''),
    )
    // The order of the approved table: the usual acts first, the two destructive acts after the
    // line. "Switch back to standard" IS the retire act (the product asks before it with the
    // danger variant of the dialog), so it stands in the danger group with the restore.
    expect(entries).toEqual(['Download', '-', 'Switch back to standard', 'Restore'])
    expect(screen.getByTestId('official-form-retire')).toHaveClass('lf-rowmenu__item--danger')
    expect(screen.getByTestId('official-form-rollback')).toHaveClass('lf-rowmenu__item--danger')
  })

  it('posts the reason, toasts the new active version; a 409 shows the mapped text', async () => {
    postReply = () => json(201, tpl(9, { status: 'active' }))
    await ready()
    const v2 = within(tableOf(/Actions/)).getAllByRole('row').find((r) => /v2/.test(r.textContent ?? ''))!
    pick('Restore', v2)
    const dialog = await screen.findByTestId('official-forms-dialog')
    fireEvent.change(within(dialog).getByLabelText('Reason'), { target: { value: 'new_version_wrong' } })
    fireEvent.click(within(dialog).getByRole('button', { name: 'Roll back' }))
    await waitFor(() => expect(posts()).toHaveLength(1))
    expect(posts()[0].url).toContain(`/${ID(2)}/rollback`)
    await waitFor(() => expect(getToastSnapshot().some((e) => /v9 is active/.test(e.message))).toBe(true))

    cleanup()
    postReply = () => json(409, { status: 409, detail: 'only a retired template that was once active can be rolled back to' })
    render({ initialSelectedKey: 'z1', initialDialog: { action: 'rollback', id: ID(2) }, initialReason: 'other' })
    const d2 = await screen.findByTestId('official-forms-dialog')
    await waitFor(() => expect(within(d2).getByRole('button', { name: 'Roll back' })).toBeEnabled())
    fireEvent.click(within(d2).getByRole('button', { name: 'Roll back' }))
    expect(await within(d2).findByText(/Only a version that was once active/)).toBeInTheDocument()
  })
})

describe('W8 version history', () => {
  it('shows this form only, status pills, translated reasons, raw unknown reason, copy-of note, no UUID', async () => {
    rows = [V4, V3, V2, V1, COPY, KK_ACTIVE]
    const { container } = render({ initialSelectedKey: 'z1' })
    await screen.findByTestId('official-forms-current')
    await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).toBeNull())
    const versions = tableOf(/Actions/)
    const text = versions.textContent ?? ''
    expect(text).toContain('Draft')
    expect(text).toContain('Active')
    expect(text).toContain('Replaced by a newer version')
    expect(text).toContain('Layout changed')
    expect(text).toContain('go_live')
    expect(text).toContain('Copy of v1')
    const body = within(versions).getAllByRole('row').slice(1)
    expect(body).toHaveLength(5)
    expect(container.textContent).not.toMatch(UUID_RE)
    const first = body.map((r) => r.textContent ?? '')
    expect(first[0]).toContain('Both languages')
    expect(first[1]).toMatch(/v4/)
  })

  it('the Current section names each language', async () => {
    await ready()
    expect(screen.getByTestId('official-forms-current')).toHaveTextContent('Russian: own template v3, active since')
    expect(screen.getByTestId('official-forms-current')).toHaveTextContent('Kazakh: standard layout')
  })
})

// T-5464 (the follow-up of T-5358): the labour contract is ONE Word file with a Kazakh and a
// Russian column, so its "Current" line is ONE line naming the two languages. A form that prints
// a file per language keeps one line per language.
describe('T-5464 a form whose languages share one file', () => {
  it('the Current section has ONE line naming the two languages', async () => {
    printLanguages = { hr_contract: ['ru', 'kk'] }
    rows = []
    render({ initialSelectedKey: 'hr_contract' })
    await screen.findByTestId('official-forms-current')
    await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).toBeNull())
    const lines = within(screen.getByTestId('official-forms-current')).getAllByRole('listitem')
    expect(lines).toHaveLength(1)
    expect(lines[0]).toHaveTextContent('Kazakh and Russian: standard form')
  })

  it('a form that prints a file per language keeps one line per language', async () => {
    printLanguages = {}
    rows = []
    render({ initialSelectedKey: 'hr_contract' })
    await screen.findByTestId('official-forms-current')
    await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).toBeNull())
    const current = screen.getByTestId('official-forms-current')
    const lines = within(current).getAllByRole('listitem')
    expect(lines).toHaveLength(2)
    expect(current).toHaveTextContent('Russian: standard form')
    expect(current).toHaveTextContent('Kazakh: standard form')
  })
})

// The chief designer's list (30 Dec 2026): the steps of a SHIPPED Word form speak about the
// template that was downloaded ("Скачайте шаблон" -- masculine), so the Russian pronoun is "его";
// the steps of a form with a JSON layout speak about the copy that was downloaded ("Скачайте
// копию" -- feminine), so those keep "её". The kk has no gender in the pronoun, so one wording
// serves both flows there.
describe('T-5464 the Russian steps of the two flows', () => {
  it('a shipped form says "его" (the template), a form with a layout says "её" (the copy)', async () => {
    render({ locale: 'ru', initialSelectedKey: 'hr_contract' })
    await screen.findByTestId('official-forms-current')
    await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).toBeNull())
    const shipped = screen.getByTestId('official-forms-howto')
    expect(shipped).toHaveTextContent('Измените его в Word')
    expect(shipped).toHaveTextContent('Загрузите его как новый черновик')
    expect(shipped).not.toHaveTextContent('Измените её')
    expect(shipped).not.toHaveTextContent('Загрузите её')

    cleanup()
    render({ locale: 'ru', initialSelectedKey: 'z1' })
    await screen.findByTestId('official-forms-current')
    await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).toBeNull())
    const copy = screen.getByTestId('official-forms-howto')
    expect(copy).toHaveTextContent('Измените её в Word')
    expect(copy).toHaveTextContent('Загрузите её как новый черновик')
    expect(copy).not.toHaveTextContent('Измените его')
    expect(copy).not.toHaveTextContent('Загрузите его')
  })
})

describe('W9 retire and discard', () => {
  it('Discard on a draft and Switch back on the active one post retire with a reason', async () => {
    postReply = () => json(200, { ...V4, status: 'retired' })
    await ready()
    const all = within(tableOf(/Actions/)).getAllByRole('row')
    const v4 = all.find((r) => /v4/.test(r.textContent ?? ''))!
    const v3 = all.find((r) => /v3/.test(r.textContent ?? ''))!
    // dangerous actions are not visible in the row
    expect(within(v4).queryByRole('button', { name: 'Discard' })).toBeNull()
    expect(within(v3).queryByRole('button', { name: 'Switch back to standard' })).toBeNull()
    menuOf(v4)
    expect(screen.queryByRole('menuitem', { name: 'Switch back to standard' })).toBeNull()
    fireEvent.click(screen.getByRole('menuitem', { name: 'Discard' }))
    let dialog = await screen.findByTestId('official-forms-dialog')
    fireEvent.change(within(dialog).getByLabelText('Reason'), { target: { value: 'draft_not_needed' } })
    fireEvent.click(within(dialog).getByRole('button', { name: 'Retire' }))
    await waitFor(() => expect(posts()).toHaveLength(1))
    expect(posts()[0].url).toContain(`/${ID(4)}/retire`)
    expect(posts()[0].body).toEqual({ reason_code: 'draft_not_needed' })
    await waitFor(() => expect(screen.queryByTestId('official-forms-dialog')).toBeNull())

    pick('Switch back to standard', v3)
    dialog = await screen.findByTestId('official-forms-dialog')
    expect(screen.getByTestId('official-forms-effect')).toHaveTextContent('standard layout for Russian')
  })
})

describe('W10 ru and kk', () => {
  it.each(['ru', 'kk'] as const)('renders the %s title, form names and notice with no English catalog text', async (locale) => {
    render({ locale, initialSelectedKey: 'z1' })
    await screen.findByTestId('official-forms-current')
    await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).toBeNull())
    const m = officialFormsMessages[locale]
    expect(screen.getByRole('heading', { level: 1 })).toHaveTextContent(m['officialForms.title'])
    expect(screen.getByTestId('official-forms-notice')).toHaveTextContent(m['officialForms.notice.printsPending'])
    expect(screen.getByTestId('detail-header')).toHaveTextContent(m['officialForms.form.z1.name'])
    expect(screen.queryByText('Download starter')).toBeNull()
    expect(screen.getByTestId('official-forms-starter')).toHaveTextContent(m['officialForms.action.downloadStarter'])
  })
})

describe('W11 load states', () => {
  it('a 500 shows the error banner and Try again refetches', async () => {
    getReply = () => json(500, { status: 500, message: 'error' })
    render()
    const retry = await screen.findByRole('button', { name: /try again|retry/i })
    const before = gets().length
    getReply = null
    fireEvent.click(retry)
    await waitFor(() => expect(gets().length).toBeGreaterThan(before))
    await waitFor(() => expect(screen.getAllByRole('table').length).toBeGreaterThan(0))
  })

  it('shows a skeleton while the list is pending', async () => {
    getReply = () => new Promise<Response>(() => undefined) as unknown as Response
    vi.mocked(window.fetch).mockImplementationOnce(() => new Promise<Response>(() => undefined))
    render()
    await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).not.toBeNull())
  })
})

describe('W-1 field picker (T-4258)', () => {
  it('groups render, search filters, Copy writes the placeholder and toasts', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined)
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true })
    await ready()
    const picker = await screen.findByTestId('official-forms-fields')
    await within(picker).findByText('{{org_name}}')
    expect(within(picker).getByText('{{legal.title}}')).toBeInTheDocument()
    expect(within(picker).getByText(/A name that is not on this list prints blank/)).toBeInTheDocument()
    fireEvent.change(within(picker).getByLabelText('Search'), { target: { value: 'org_' } })
    expect(within(picker).queryByText('{{legal.title}}')).toBeNull()
    fireEvent.click(screen.getByTestId('official-forms-field-copy-org_name'))
    await waitFor(() => expect(writeText).toHaveBeenCalledWith('{{org_name}}'))
    fireEvent.click(screen.getByTestId('official-forms-field-copy-org_name.kk'))
    await waitFor(() => expect(writeText).toHaveBeenCalledWith('{{org_name.kk}}'))
    fireEvent.change(within(picker).getByLabelText('Search'), { target: { value: 'zzzz' } })
    expect(within(picker).getByText('No field matches')).toBeInTheDocument()
  })

  it('a rejecting clipboard shows the manual text', async () => {
    Object.defineProperty(navigator, 'clipboard', { value: { writeText: vi.fn().mockRejectedValue(new Error('no')) }, configurable: true })
    await ready()
    await screen.findByText('{{org_name}}')
    fireEvent.click(screen.getByTestId('official-forms-field-copy-org_name'))
    await waitFor(() => expect(getToastSnapshot().some((e) => /by hand/.test(JSON.stringify(e)))).toBe(true))
  })
})

describe('T-5364 one line per name', () => {
  it('a name has its caption and three buttons Copy, kk, ru on one line', async () => {
    await ready()
    const picker = await screen.findByTestId('official-forms-fields')
    const line = (await within(picker).findByText('{{org_name}}')).closest('li') as HTMLElement
    expect(within(line).getAllByRole('button').map((b) => b.textContent)).toEqual([
      'Copy org_name',
      'kk org_name.kk',
      'ru org_name.ru',
    ])
    // the three buttons are one group, so a narrow screen moves them to the next line together
    const groups = new Set(within(line).getAllByRole('button').map((b) => b.closest('.lf-of-name__copy')))
    expect(groups.size).toBe(1)
    expect(groups.has(null)).toBe(false)
  })
})

describe('W-1b copy button name (T-4258)', () => {
  it('each Copy button names its placeholder for a screen reader', async () => {
    await ready()
    const picker = await screen.findByTestId('official-forms-fields')
    await within(picker).findByText('{{org_name}}')
    expect(within(picker).getByRole('button', { name: 'Copy org_name' })).toBeInTheDocument()
  })
})

describe('W-3 copy the standard form (T-4258)', () => {
  it('posts the locale to defaults/z1/copy and toasts the new draft', async () => {
    postReply = () => json(201, tpl(9, { status: 'draft', locale: 'default' }))
    await ready()
    fireEvent.click(screen.getByTestId('official-forms-copy-default'))
    const dialog = await screen.findByTestId('official-forms-copy-dialog')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Copy' }))
    await waitFor(() => expect(posts()).toHaveLength(1))
    expect(posts()[0].url).toMatch(/defaults\/z1\/copy$/)
    expect(posts()[0].body).toEqual({ locale: 'default' })
    await waitFor(() => expect(screen.queryByTestId('official-forms-copy-dialog')).toBeNull())
  })

  it('a 404 shows the no-default banner inside the dialog', async () => {
    postReply = () => json(404, { detail: 'not found' })
    await ready()
    fireEvent.click(screen.getByTestId('official-forms-copy-default'))
    const dialog = await screen.findByTestId('official-forms-copy-dialog')
    fireEvent.click(within(dialog).getByRole('button', { name: 'Copy' }))
    await within(dialog).findByText(/has no default for this form/)
  })
})

describe('W-4 edit steps and the docx-only line (T-4258)', () => {
  it('renders the how-to list and states the Word only rule once', async () => {
    await ready()
    expect(screen.getByTestId('official-forms-howto').querySelectorAll('li')).toHaveLength(6)
    expect(screen.getAllByText(/prints as Word \(\.docx\) only/)).toHaveLength(1)
  })
})

describe('W-5 the month sheet has no template action (T-4415)', () => {
  it('offers no starter, no copy and no upload, and says that the platform prints the form', async () => {
    await ready('hr_timesheet')
    expect(screen.queryByTestId('official-forms-starter')).toBeNull()
    expect(screen.queryByTestId('official-forms-copy-default')).toBeNull()
    expect(screen.queryByTestId('official-forms-upload-toggle')).toBeNull()
    expect(screen.getByTestId('official-forms-platform-rendered')).toHaveTextContent(
      'The platform prints this form in the standard layout. A company template is not used for it yet.',
    )
    expect(screen.getByTestId('official-forms-notice')).toHaveTextContent('This form is printed by the platform itself.')
    // The template workflow is not described either: there is nothing to copy, to edit and to upload.
    expect(screen.queryByTestId('official-forms-howto')).toBeNull()
    expect(screen.queryByText('Fields you can insert')).toBeNull()
    // And the empty state of the version history does not tell the user to download and upload.
    expect(screen.queryByText('No own templates yet')).toBeNull()
    expect(screen.queryByText(/Download the starter, edit it in Word and upload it/)).toBeNull()
    // The print itself is the standard layout, so the state of the panel says so.
    expect(screen.getByTestId('official-forms-current')).toHaveTextContent('Russian: standard layout')
    expect(screen.getByTestId('official-forms-current')).toHaveTextContent('Kazakh: standard layout')
  })

  it.each(['ru', 'kk'] as const)('the reason is in %s and no English is left', async (locale) => {
    render({ locale, initialSelectedKey: 'hr_timesheet' })
    await screen.findByTestId('official-forms-current')
    await waitFor(() => expect(document.querySelector('[aria-busy="true"]')).toBeNull())
    const m = officialFormsMessages[locale]
    expect(screen.getByTestId('official-forms-platform-rendered')).toHaveTextContent(m['officialForms.notice.platformRendered'])
    expect(screen.getByTestId('official-forms-notice')).toHaveTextContent(m['officialForms.notice.platformRenderedShort'])
    expect(screen.queryByTestId('official-forms-starter')).toBeNull()
    expect(screen.queryByTestId('official-forms-upload-toggle')).toBeNull()
  })
})

// REQ-944 (T-5163): the line of the standard of the current copy, in the state column of the list.
describe('P1 the line of the standard (REQ-944)', () => {
  it('says the changed line for an outdated copy, the unknown line for an unknown one, and nothing for a current one', async () => {
    rows = [
      tpl(1, { form: 'da1', locale: 'default', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true }),
      tpl(2, { form: 'da2', locale: 'default', status: 'active', standard_version: 'unknown' }),
      tpl(3, { form: 'da3', locale: 'default', status: 'active' }),
      // A form whose copies are all retired has no current copy: the screen says nothing about a standard.
      tpl(4, { form: 'da4', locale: 'default', status: 'retired', standard_version: 'b'.repeat(64), standard_outdated: true }),
      // A form the platform prints itself has no copy either.
      tpl(5, { form: 'hr_timesheet', locale: 'default', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true }),
    ]
    render({ locale: 'en' })
    const list = (await screen.findAllByRole('table'))[0]
    await waitFor(() => expect(within(list).getByTestId('official-form-standard-changed-da1')).toBeInTheDocument())
    expect(within(list).getByTestId('official-form-standard-changed-da1')).toHaveTextContent('The standard changed since your copy.')
    expect(within(list).getByTestId('official-form-standard-unknown-da2')).toHaveTextContent('The standard of this copy is not known.')
    expect(within(list).queryByTestId('official-form-standard-changed-da3')).toBeNull()
    expect(within(list).queryByTestId('official-form-standard-unknown-da3')).toBeNull()
    expect(within(list).queryByTestId('official-form-standard-changed-da4')).toBeNull()
    expect(within(list).queryByTestId('official-form-standard-unknown-da4')).toBeNull()
    expect(within(list).queryByTestId('official-form-standard-changed-hr_timesheet')).toBeNull()
    expect(within(list).queryByTestId('official-form-standard-unknown-hr_timesheet')).toBeNull()
  })
})

describe('P2 a retired row keeps its flag to itself (REQ-944)', () => {
  it('shows no line when the current copy of the form is up to date', async () => {
    rows = [
      tpl(1, { form: 'da1', locale: 'default', status: 'retired', standard_version: 'b'.repeat(64), standard_outdated: true }),
      tpl(2, { form: 'da1', locale: 'default', status: 'active', version_no: 2 }),
    ]
    render({ locale: 'en' })
    const list = (await screen.findAllByRole('table'))[0]
    await waitFor(() => expect(within(list).getByText('Own template v2')).toBeInTheDocument())
    expect(within(list).queryByTestId('official-form-standard-changed-da1')).toBeNull()
    expect(within(list).queryByTestId('official-form-standard-unknown-da1')).toBeNull()
  })
})

describe('P3 the texts of the lines (REQ-944)', () => {
  it.each(['en', 'ru', 'kk'] as const)('says the line in %s', async (locale) => {
    rows = [
      tpl(1, { form: 'da1', locale: 'default', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true }),
      tpl(2, { form: 'da2', locale: 'default', status: 'active', standard_version: 'unknown' }),
    ]
    render({ locale })
    const list = (await screen.findAllByRole('table'))[0]
    const m = officialFormsMessages[locale]
    await waitFor(() =>
      expect(within(list).getByTestId('official-form-standard-changed-da1')).toHaveTextContent(m['officialForms.standard.changed']),
    )
    expect(within(list).getByTestId('official-form-standard-unknown-da2')).toHaveTextContent(m['officialForms.standard.unknown'])
  })

  it('the Kazakh text is not the Russian one', () => {
    expect(officialFormsMessages.kk['officialForms.standard.changed']).not.toBe(officialFormsMessages.ru['officialForms.standard.changed'])
    expect(officialFormsMessages.kk['officialForms.standard.unknown']).not.toBe(officialFormsMessages.ru['officialForms.standard.unknown'])
  })
})

// REQ-944 part 5 (T-5164): the one click that takes the new standard: it copies the standard as a
// draft and retires the copy that is behind. Nothing is activated.
const NEW_STANDARD_IDS = ['officialForms.standard.copyNew', 'officialForms.standard.printBetween', 'officialForms.standard.retireFailed']

describe('Q1 the button and the line of the new standard (REQ-944)', () => {
  it('shows the button and the line for an outdated and for an unknown current copy, and neither for an up-to-date one', async () => {
    rows = [
      tpl(1, { form: 'da1', locale: 'default', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true }),
      tpl(2, { form: 'da2', locale: 'default', status: 'active', standard_version: 'unknown' }),
      tpl(3, { form: 'da3', locale: 'default', status: 'active' }),
    ]
    render({ locale: 'en', initialSelectedKey: 'da1' })
    await screen.findByTestId('official-forms-current')
    expect(await screen.findByTestId('official-form-copy-new-standard')).toHaveTextContent('Copy the new standard')
    expect(screen.getByTestId('official-form-new-standard-note')).toHaveTextContent(
      'Until you activate the new draft, printing uses the standard layout.',
    )
    // The line is muted text: the design system forbids the faint ink for readable text.
    expect(screen.getByTestId('official-form-new-standard-note')).toHaveClass('lf-muted')
    expect(screen.getByTestId('official-form-new-standard-note')).not.toHaveClass('lf-faint')
    // The button names the line, so a screen reader reads it with the button.
    expect(screen.getByTestId('official-form-copy-new-standard')).toHaveAttribute(
      'aria-describedby',
      'official-form-new-standard-note',
    )
    // The standard of the copy of the second form is not known: the same button and the same line.
    const list = (await screen.findAllByRole('table'))[0]
    fireEvent.click(within(list).getByText('DA-2'))
    await waitFor(() => expect(screen.getByTestId('official-form-copy-new-standard')).toBeInTheDocument())
    expect(screen.getByTestId('official-form-new-standard-note')).toBeInTheDocument()
    // The copy of the third form is up to date: neither the button nor the line.
    fireEvent.click(within(list).getByText('DA-3'))
    await waitFor(() => expect(screen.queryByTestId('official-form-copy-new-standard')).toBeNull())
    expect(screen.queryByTestId('official-form-new-standard-note')).toBeNull()
  })

  it('offers no button for a form the platform prints itself', async () => {
    rows = [tpl(1, { form: 'hr_timesheet', locale: 'default', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true })]
    render({ locale: 'en', initialSelectedKey: 'hr_timesheet' })
    await screen.findByTestId('official-forms-current')
    expect(screen.queryByTestId('official-form-copy-new-standard')).toBeNull()
  })
})

describe('Q2 the one click (REQ-944)', () => {
  it('copies the standard in the locale of the outdated copy and then retires that copy; nothing is activated', async () => {
    rows = [tpl(1, { form: 'da1', locale: 'ru', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true })]
    let release: (() => void) | null = null
    const gate = new Promise<Response>((resolve) => {
      release = () => resolve(json(201, tpl(9, { form: 'da1', locale: 'ru', status: 'draft', version_no: 9 })))
    })
    postRoute = (url) => (url.includes('/defaults/') ? gate : json(200, { ...tpl(1, { status: 'retired', reason_code: 'back_to_standard' }) }))
    render({ locale: 'ru', initialSelectedKey: 'da1' })
    await screen.findByTestId('official-forms-current')
    const button = await screen.findByTestId('official-form-copy-new-standard')
    expect(button).toHaveTextContent('Скопировать новый стандарт')
    fireEvent.click(button)
    // One flight: the button is disabled while the call runs.
    await waitFor(() => expect(screen.getByTestId('official-form-copy-new-standard')).toBeDisabled())
    release!()
    await waitFor(() => expect(posts()).toHaveLength(2))
    expect(posts()[0].url).toMatch(/defaults\/da1\/copy$/)
    expect(posts()[0].body).toEqual({ locale: 'ru' })
    expect(posts()[1].url).toContain(`/official-form-templates/${ID(1)}/retire`)
    expect(posts()[1].body).toEqual({ reason_code: 'back_to_standard' })
    // Nothing is activated: the new row stays a draft.
    expect(posts().some((c) => c.url.includes('/activate'))).toBe(false)
  })

  it('the new draft stands and is selected after the two calls', async () => {
    rows = [tpl(1, { form: 'da1', locale: 'default', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true })]
    postRoute = (url) => {
      if (url.includes('/defaults/')) {
        const draft = tpl(9, { form: 'da1', locale: 'default', status: 'draft', version_no: 9 })
        rows = [...rows, draft]
        return json(201, draft)
      }
      return json(200, { ...tpl(1, { status: 'retired', reason_code: 'back_to_standard' }) })
    }
    render({ locale: 'en', initialSelectedKey: 'da1' })
    await screen.findByTestId('official-forms-current')
    fireEvent.click(await screen.findByTestId('official-form-copy-new-standard'))
    await waitFor(() => expect(posts()).toHaveLength(2))
    const versions = tableOf(/Actions/)
    const draftRow = await waitFor(() => {
      const row = within(versions).getAllByRole('row').find((r) => /v9/.test(r.textContent ?? ''))
      expect(row).toBeTruthy()
      return row!
    })
    // The new draft is the selected row of the version history.
    await waitFor(() => expect(draftRow).toHaveAttribute('aria-current', 'true'))
    expect(draftRow).toHaveTextContent('Draft')
  })

  it('a retire that fails keeps the new draft, leaves the old copy alone and says so in one line', async () => {
    rows = [tpl(1, { form: 'da1', locale: 'default', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true })]
    postRoute = (url) => {
      if (url.includes('/defaults/')) {
        const draft = tpl(9, { form: 'da1', locale: 'default', status: 'draft', version_no: 9 })
        rows = [...rows, draft]
        return json(201, draft)
      }
      return json(409, { status: 409, detail: 'template is already retired' })
    }
    render({ locale: 'en', initialSelectedKey: 'da1' })
    await screen.findByTestId('official-forms-current')
    fireEvent.click(await screen.findByTestId('official-form-copy-new-standard'))
    await waitFor(() =>
      expect(screen.getByTestId('official-form-new-standard-error')).toHaveTextContent(
        'The new draft was created, but your old copy could not be retired. Retire it by hand.',
      ),
    )
    // The refusal of the write is a danger banner in a live region: a screen reader is told.
    const alert = screen.getAllByTestId('banner').find((b) => b.getAttribute('data-tone') === 'danger')
    expect(alert).toHaveAttribute('role', 'alert')
    // The line of the print stays: the print still uses the standard layout.
    expect(screen.getByTestId('official-form-new-standard-note')).toHaveTextContent(
      'Until you activate the new draft, printing uses the standard layout.',
    )
    // Two calls only: the screen neither copies again nor undoes anything.
    expect(posts()).toHaveLength(2)
    expect(posts().filter((c) => c.url.includes('/defaults/'))).toHaveLength(1)
    const versions = tableOf(/Actions/)
    const oldRow = within(versions).getAllByRole('row').find((r) => /v1/.test(r.textContent ?? ''))!
    // The old copy is untouched: it is still the active one.
    expect(oldRow).toHaveTextContent('Active')
    const draftRow = within(versions).getAllByRole('row').find((r) => /v9/.test(r.textContent ?? ''))!
    expect(draftRow).toHaveTextContent('Draft')
  })

  it('a copy that fails writes nothing, retires nothing and shows the mapped refusal', async () => {
    rows = [tpl(1, { form: 'da1', locale: 'default', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true })]
    postRoute = (url) => (url.includes('/defaults/') ? json(403, { status: 403, detail: 'forbidden' }) : json(200, {}))
    render({ locale: 'en', initialSelectedKey: 'da1' })
    await screen.findByTestId('official-forms-current')
    fireEvent.click(await screen.findByTestId('official-form-copy-new-standard'))
    await waitFor(() =>
      expect(screen.getByTestId('official-form-new-standard-error')).toHaveTextContent(
        'You are not allowed to change official form templates.',
      ),
    )
    expect(posts()).toHaveLength(1)
    expect(posts()[0].url).toMatch(/defaults\/da1\/copy$/)
  })

  it('the current copy is a draft: the same two calls, and the draft is retired', async () => {
    rows = [tpl(1, { form: 'da1', locale: 'default', status: 'draft', standard_version: 'b'.repeat(64), standard_outdated: true })]
    postRoute = (url) =>
      url.includes('/defaults/')
        ? json(201, tpl(9, { form: 'da1', locale: 'default', status: 'draft', version_no: 9 }))
        : json(200, { ...tpl(1, { status: 'retired', reason_code: 'back_to_standard' }) })
    render({ locale: 'en', initialSelectedKey: 'da1' })
    await screen.findByTestId('official-forms-current')
    fireEvent.click(await screen.findByTestId('official-form-copy-new-standard'))
    await waitFor(() => expect(posts()).toHaveLength(2))
    expect(posts()[0].body).toEqual({ locale: 'default' })
    expect(posts()[1].url).toContain(`/official-form-templates/${ID(1)}/retire`)
    expect(posts()[1].body).toEqual({ reason_code: 'back_to_standard' })
  })
})

describe('Q3 the texts of the new standard (REQ-944)', () => {
  it.each(['en', 'ru', 'kk'] as const)('has the three texts in %s', (locale) => {
    const m = officialFormsMessages[locale]
    for (const id of NEW_STANDARD_IDS) expect(m[id]).toBeTruthy()
    expect(m['officialForms.standard.copyNew']).not.toBe(m['officialForms.standard.printBetween'])
  })

  it('the Kazakh text is not the Russian one', () => {
    for (const id of NEW_STANDARD_IDS) {
      expect(officialFormsMessages.kk[id]).not.toBe(officialFormsMessages.ru[id])
      expect(officialFormsMessages.ru[id]).not.toBe(officialFormsMessages.en[id])
    }
  })

  it('the button and the line carry the text of the language of the screen', async () => {
    rows = [tpl(1, { form: 'da1', locale: 'kk', status: 'active', standard_version: 'b'.repeat(64), standard_outdated: true })]
    render({ locale: 'kk', initialSelectedKey: 'da1' })
    await screen.findByTestId('official-forms-current')
    const m = officialFormsMessages.kk
    expect(await screen.findByTestId('official-form-copy-new-standard')).toHaveTextContent(m['officialForms.standard.copyNew'])
    expect(screen.getByTestId('official-form-new-standard-note')).toHaveTextContent(m['officialForms.standard.printBetween'])
  })
})

describe('T-5358 the form shipped as a Word file', () => {
  it('offers one download, the template, and no copy of a layout', async () => {
    render({ initialSelectedKey: 'hr_contract' })
    await screen.findByTestId('official-forms-current')
    const m = officialFormsMessages.en
    expect(screen.getByTestId('official-forms-starter')).toHaveTextContent(m['officialForms.action.downloadTemplate'])
    expect(screen.queryByTestId('official-forms-copy-default')).toBeNull()
    // The standard of this form is a Word template, not a layout.
    const current = screen.getByTestId('official-forms-current')
    await waitFor(() => expect(current).toHaveTextContent('Kazakh: standard form'))
    expect(current).not.toHaveTextContent('standard layout')
  })

  it.each(['en', 'ru', 'kk'] as const)('says Word only and promises no PDF (%s)', async (locale) => {
    render({ locale, initialSelectedKey: 'hr_contract' })
    await screen.findByTestId('official-forms-current')
    const m = officialFormsMessages[locale]
    expect(screen.getByTestId('official-forms-notice')).toHaveTextContent(m['officialForms.notice.wordOnly'])
    expect(screen.getByTestId('official-forms-notice')).not.toHaveTextContent('PDF')
  })
})

describe('T-5472 the Word-to-PDF converter is on', () => {
  it.each(['z1', 'hr_contract'])('does not say "Word only" (%s); nothing replaces it', async (key) => {
    getReply = () => json(200, { templates: rows, word_pdf: true })
    render({ initialSelectedKey: key })
    await screen.findByTestId('official-forms-current')
    await waitFor(() => expect(screen.queryByTestId('official-forms-notice')).toBeNull())
  })
})
