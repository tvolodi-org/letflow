// @vitest-environment jsdom
/**
 * T-4774 page tests of the Dictionaries settings screen (reference dictionaries, slice 2; BP-PLATFORM-69).
 * IDs: DI-P1 the four dictionaries and the values, DI-P2 system values are read-only, DI-P3 add a tenant value,
 * DI-P4 refusals (duplicate code, system value) under the field / in a banner, DI-P5 rename, hide and show,
 * DI-P6 the preview picker shows the new value, DI-P7 tenant isolation, DI-P8 route and menu entry, DI-P9 load error.
 * T-5116 (GUI audit F14): DI-P10 the toolbar with the Add button stands above the table and the form opens there,
 * DI-P11 the search over the values, DI-P12 a dictionary without a system value, DI-P13 the Russian texts.
 * Fake window.fetch; the real page, the real router and the real react-query.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/auth/AuthContext')>()
  return {
    ...actual,
    useAuth: () => ({
      session: { token: 'h.' + btoa(JSON.stringify({ sub: 'admin-id' })) + '.s', display_name: 'Admin', loginSource: 'oidc' as const, tenant_slug: null, tenant_display_name: null, tenant_id: 'tenant-1', tenant_type: null },
      isAuthenticated: true, isLoading: false, loginSource: 'oidc' as const, login: vi.fn(), logout: vi.fn(), setSession: vi.fn(),
    }),
  }
})

import { router } from '@/router'
import { NAV_ITEMS } from '@/components/layout/AppShell'
import { P } from '@/auth/access'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState, type AccessFixtureName } from '@/auth/access/fixtures'
import { NAV_ROLE_PERMISSIONS } from '@/dev/harness/navRoleAccess'
import { renderWithAccess } from '@/auth/access/testing'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { dismissToast, getToastSnapshot } from '@/hooks/useToast'
import DictionariesPage from '../DictionariesPage'
import type { DictionaryValue } from '@/api/dictionaries'

const V = (code: string, en: string, origin: 'system' | 'tenant', active = true): DictionaryValue => ({
  dictionary: 'countries', code, names: { kk: `${en} kk`, ru: `${en} ru`, en }, origin, active, sort: 10, version: origin === 'system' ? 1 : null,
})

interface Call { method: string; url: string; body: unknown }
let calls: Call[]
let values: DictionaryValue[]
let postReply: (() => Response) | null
let putReply: (() => Response) | null

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  calls = []
  values = [V('KZ', 'Kazakhstan', 'system'), V('MY', 'Mytown', 'tenant'), V('OLD', 'Old land', 'tenant', false)]
  postReply = null
  putReply = null
  useUiLocaleStore.getState().setLocale('en')
  vi.spyOn(window, 'fetch').mockImplementation(async (input, init) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    const method = (init?.method ?? 'GET').toUpperCase()
    const body = init?.body ? (JSON.parse(init.body as string) as Record<string, unknown>) : undefined
    calls.push({ method, url, body })
    const all = url.includes('all=true')
    if (method === 'GET' && url.includes('/dictionaries/countries')) {
      return json(200, { items: values.filter((v) => all || v.active) })
    }
    if (method === 'GET') return json(200, { items: [] })
    if (method === 'POST') {
      if (postReply) return postReply()
      const created = { ...V(String(body?.code), (body?.names as { en: string }).en, 'tenant'), names: body?.names as DictionaryValue['names'] }
      values = [...values, created]
      return json(201, created)
    }
    if (method === 'PUT') {
      if (putReply) return putReply()
      const code = decodeURIComponent(url.split('/').pop() ?? '')
      values = values.map((v) => (v.code === code ? { ...v, ...(body as object) } : v))
      return json(200, values.find((v) => v.code === code))
    }
    return json(404, { status: 404 })
  })
})
afterEach(() => {
  for (const e of getToastSnapshot()) dismissToast(e.id)
  cleanup()
  vi.restoreAllMocks()
})

function renderPage() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const utils = renderWithAccess(
    <QueryClientProvider client={qc}>
      <MemoryRouter>
        <DictionariesPage />
      </MemoryRouter>
    </QueryClientProvider>,
    'tenantAdmin',
  )
  return { ...utils, qc }
}
/** Opens the Countries dictionary (the default selection needs a wide work area, which jsdom does not have). */
async function openCountries() {
  fireEvent.click(await screen.findByTestId('dictionary-row-countries'))
}
/** Opens the add form with the button that sits above the table (T-5116). */
async function openAddForm() {
  fireEvent.click(await screen.findByTestId('dict-add-open'))
  return screen.findByTestId('dict-add-form')
}
const writes = (m: string) => calls.filter((c) => c.method === m)

describe('DI-P1 the dictionaries and their values', () => {
  it('lists the four dictionaries and opens the first with all its values, hidden ones too', async () => {
    renderPage()
    await openCountries()
    for (const n of ['countries', 'legal_document_types', 'state_organizations', 'education_levels']) {
      expect(await screen.findByTestId(`dictionary-row-${n}`)).toBeInTheDocument()
    }
    expect(await screen.findByTestId('dict-name-KZ')).toHaveTextContent('Kazakhstan')
    expect(screen.getByTestId('dict-name-OLD')).toBeInTheDocument()
    expect(screen.getByTestId('dict-status-OLD')).toHaveTextContent('Hidden')
    expect(calls.some((c) => c.method === 'GET' && c.url.includes('/api/v1/dictionaries/countries?all=true'))).toBe(true)
  })
})

describe('DI-P2 system values are read-only', () => {
  it('has no rename and no hide on a system value, and says why once', async () => {
    renderPage()
    await openCountries()
    expect(await screen.findByTestId('dict-origin-KZ')).toHaveTextContent('System, read-only')
    expect(screen.queryByTestId('dict-edit-KZ')).toBeNull()
    expect(screen.queryByTestId('dict-toggle-KZ')).toBeNull()
    // The rule is said ONCE, under the toolbar (T-5116): the caption of the row is gone.
    expect(screen.queryByTestId('dict-system-note-KZ')).toBeNull()
    expect(screen.getAllByTestId('dict-system-note')).toHaveLength(1)
    expect(screen.getByTestId('dict-system-note')).toHaveTextContent('A system value cannot be changed')
    expect(screen.getByTestId('dict-edit-MY')).toBeInTheDocument()
  })
})

describe('DI-P3 add a tenant value', () => {
  it('opens the form with the button and posts the code and the three names', async () => {
    renderPage()
    await openCountries()
    // The form is not on the screen until the button opens it (T-5116).
    expect(screen.queryByTestId('dict-add-form')).toBeNull()
    await openAddForm()
    fireEvent.change(screen.getByTestId('dict-add-code'), { target: { value: 'NEW' } })
    fireEvent.change(screen.getByTestId('dict-add-name-kk'), { target: { value: 'Жаңа' } })
    fireEvent.change(screen.getByTestId('dict-add-name-ru'), { target: { value: 'Новая' } })
    fireEvent.change(screen.getByTestId('dict-add-name-en'), { target: { value: 'Newland' } })
    fireEvent.click(screen.getByTestId('dict-add-submit'))
    await waitFor(() => expect(writes('POST')).toHaveLength(1))
    expect(writes('POST')[0].url).toContain('/api/v1/dictionaries/countries')
    expect(writes('POST')[0].body).toEqual({ code: 'NEW', names: { kk: 'Жаңа', ru: 'Новая', en: 'Newland' } })
    expect(await screen.findByTestId('dict-name-NEW')).toHaveTextContent('Newland')
    expect(screen.getByTestId('dict-origin-NEW')).toHaveTextContent('Your own')
    await waitFor(() => expect(getToastSnapshot()[0]?.message).toBe('The value is added.'))
  })
})

describe('DI-P4 refusals', () => {
  it('shows a duplicate code under the code field', async () => {
    postReply = () => json(422, { type: 'about:blank', title: 'Unprocessable Entity', status: 422, detail: 'value_code_taken', field: 'code' })
    renderPage()
    await openCountries()
    await openAddForm()
    fireEvent.change(screen.getByTestId('dict-add-code'), { target: { value: 'KZ' } })
    fireEvent.click(screen.getByTestId('dict-add-submit'))
    expect(await screen.findByText('This code is already used in the dictionary.')).toBeInTheDocument()
  })

  it('shows the refusal of a system value in a banner', async () => {
    putReply = () => json(409, { type: 'about:blank', title: 'Conflict', status: 409, detail: 'system_value_read_only' })
    renderPage()
    await openCountries()
    fireEvent.click(await screen.findByTestId('dict-toggle-MY'))
    expect(await screen.findByTestId('dict-update-error')).toHaveTextContent('A system value cannot be changed.')
  })

  it('shows one message for a refused write (403)', async () => {
    postReply = () => json(403, { type: 'about:blank', title: 'Forbidden', status: 403 })
    renderPage()
    await openCountries()
    await openAddForm()
    fireEvent.change(screen.getByTestId('dict-add-code'), { target: { value: 'ZZ' } })
    fireEvent.click(screen.getByTestId('dict-add-submit'))
    expect(await screen.findByTestId('dict-add-error')).toHaveTextContent('You are not allowed to change dictionaries.')
  })
})

describe('DI-P5 rename, hide and show', () => {
  it('renames a tenant value with the three names', async () => {
    renderPage()
    await openCountries()
    fireEvent.click(await screen.findByTestId('dict-edit-MY'))
    fireEvent.change(screen.getByTestId('dict-rename-en-MY'), { target: { value: 'Myville' } })
    fireEvent.click(screen.getByTestId('dict-save-MY'))
    await waitFor(() => expect(writes('PUT')).toHaveLength(1))
    expect(writes('PUT')[0].url).toContain('/api/v1/dictionaries/countries/MY')
    expect(writes('PUT')[0].body).toEqual({ names: { kk: 'Mytown kk', ru: 'Mytown ru', en: 'Myville' } })
    await waitFor(() => expect(screen.getByTestId('dict-name-MY')).toHaveTextContent('Myville'))
  })

  it('shows the label of every name of the rename row, not only in the accessibility tree', async () => {
    // The gui_review of round 2: the three name fields of the rename row carried `hideLabel`, so the cell of
    // the table held three unlabelled boxes and a name could be saved into the wrong language.
    renderPage()
    await openCountries()
    fireEvent.click(await screen.findByTestId('dict-edit-MY'))
    // The add form below carries the same labels, so the row of the table is the scope of the search.
    const row = within(screen.getByTestId('dict-rename-MY'))
    for (const [lang, label] of [['kk', 'Name in Kazakh'], ['ru', 'Name in Russian'], ['en', 'Name in English']]) {
      const text = row.getByText(label)
      expect(text.className).not.toContain('sr-only')
      expect(row.getByLabelText(label)).toBe(screen.getByTestId(`dict-rename-${lang}-MY`))
    }
    // The names of the value are in the fields of the row.
    expect((screen.getByTestId('dict-rename-kk-MY') as HTMLInputElement).value).toBe('Mytown kk')
    expect((screen.getByTestId('dict-rename-ru-MY') as HTMLInputElement).value).toBe('Mytown ru')
    expect((screen.getByTestId('dict-rename-en-MY') as HTMLInputElement).value).toBe('Mytown')
  })

  it('hides an active value and shows a hidden one again', async () => {
    renderPage()
    await openCountries()
    fireEvent.click(await screen.findByTestId('dict-toggle-MY'))
    await waitFor(() => expect(writes('PUT')[0]?.body).toEqual({ active: false }))
    await waitFor(() => expect(screen.getByTestId('dict-status-MY')).toHaveTextContent('Hidden'))
    fireEvent.click(screen.getByTestId('dict-toggle-OLD'))
    await waitFor(() => expect(writes('PUT')[1]?.body).toEqual({ active: true }))
    await waitFor(() => expect(screen.getByTestId('dict-status-OLD')).toHaveTextContent('In use'))
  })
})

describe('DI-P6 the preview picker', () => {
  it('shows a value that was just added', async () => {
    renderPage()
    await openCountries()
    await openAddForm()
    fireEvent.change(screen.getByTestId('dict-add-code'), { target: { value: 'NEW' } })
    for (const [l, v] of [['kk', 'Жаңа'], ['ru', 'Новая'], ['en', 'Newland']]) {
      fireEvent.change(screen.getByTestId(`dict-add-name-${l}`), { target: { value: v } })
    }
    fireEvent.click(screen.getByTestId('dict-add-submit'))
    await screen.findByTestId('dict-name-NEW')
    fireEvent.focus(screen.getByTestId('dict-preview-input'))
    expect(await screen.findByTestId('dict-preview-option-NEW')).toHaveTextContent('Newland')
  })
})

describe('DI-P7 tenant isolation', () => {
  it('sends no tenant identifier and keeps the cache under the session tenant', async () => {
    const { qc } = renderPage()
    await openCountries()
    await screen.findByTestId('dict-name-KZ')
    expect(calls.every((c) => !/tenant/i.test(c.url) && !JSON.stringify(c.body ?? '').includes('tenant-1'))).toBe(true)
    const keys = qc.getQueryCache().getAll().map((q) => q.queryKey)
    expect(keys.length).toBeGreaterThan(0)
    expect(keys.every((k) => k[0] === 'tenant' && k[1] === 'tenant-1' && k[2] === 'dictionaries')).toBe(true)
  })
})

describe('DI-P8 route and menu entry', () => {
  const PATH = 'admin/dictionaries'

  function renderRoute(fixture: AccessFixtureName) {
    const base = accessState(fixture)
    const state =
      fixture === 'tenantAdmin' && base.status === 'ready'
        ? ({ ...base, info: { ...base.info, permissions: [...NAV_ROLE_PERMISSIONS.admin] } } as typeof base)
        : base
    const element = router.routes.find((r) => r.path === '/')?.children?.find((c) => c.path === PATH)?.element
    if (!element) throw new Error('route not found: ' + PATH)
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    return render(
      <QueryClientProvider client={qc}>
        <AccessStateProvider state={state}>
          <MemoryRouter initialEntries={['/' + PATH]}>
            <Routes>
              <Route path={'/' + PATH} element={element} />
            </Routes>
          </MemoryRouter>
        </AccessStateProvider>
      </QueryClientProvider>,
    )
  }

  it('has a nav entry gated by TenantSettingsManage', () => {
    const item = NAV_ITEMS.find((n) => n.to === '/admin/dictionaries')
    expect(item?.label).toBe('Dictionaries')
    expect(item?.permission).toBe(P.TenantSettingsManage)
  })

  it('a user without the permission gets the no-access text and no request', () => {
    renderRoute('storekeeper')
    expect(screen.getByText(/do not have access to this area/)).toBeInTheDocument()
    expect(calls).toHaveLength(0)
  })

  it('the tenant administrator reaches the screen', async () => {
    renderRoute('tenantAdmin')
    expect(await screen.findByTestId('dictionary-row-countries')).toBeInTheDocument()
  })
})

describe('DI-P9 load error', () => {
  it('shows the retry state when the values cannot be read', async () => {
    vi.spyOn(window, 'fetch').mockImplementation(async () => json(500, { status: 500, title: 'Boom' }))
    renderPage()
    await openCountries()
    expect(await screen.findByRole('button', { name: /retry/i })).toBeInTheDocument()
    expect(within(document.body).queryByTestId('dict-add-form')).toBeNull()
  })
})

describe('DI-P10 the toolbar above the table (T-5116)', () => {
  it('puts the Add button above the table and opens the form there', async () => {
    renderPage()
    await openCountries()
    const button = await screen.findByTestId('dict-add-open')
    const table = (await screen.findByTestId('dict-origin-KZ')).closest('table') as HTMLElement
    // the button stands before the table in the document
    expect(button.compareDocumentPosition(table) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    // the form is not on the screen until the button opens it
    expect(screen.queryByTestId('dict-add-form')).toBeNull()
    await openAddForm()
    const form = screen.getByTestId('dict-add-form')
    expect(form.compareDocumentPosition(table) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
    // the focus goes to the first field of the form
    await waitFor(() => expect(document.activeElement).toBe(screen.getByTestId('dict-add-code')))
  })

  it('closes the form after a successful add', async () => {
    renderPage()
    await openCountries()
    await openAddForm()
    fireEvent.change(screen.getByTestId('dict-add-code'), { target: { value: 'NEW' } })
    fireEvent.change(screen.getByTestId('dict-add-name-kk'), { target: { value: 'Жаңа' } })
    fireEvent.change(screen.getByTestId('dict-add-name-ru'), { target: { value: 'Новая' } })
    fireEvent.change(screen.getByTestId('dict-add-name-en'), { target: { value: 'Newland' } })
    fireEvent.click(screen.getByTestId('dict-add-submit'))
    await waitFor(() => expect(screen.queryByTestId('dict-add-form')).toBeNull())
    expect(await screen.findByTestId('dict-name-NEW')).toHaveTextContent('Newland')
  })

  it('closes the form on Cancel and on Escape', async () => {
    renderPage()
    await openCountries()
    await openAddForm()
    fireEvent.click(screen.getByTestId('dict-add-cancel'))
    expect(screen.queryByTestId('dict-add-form')).toBeNull()
    await openAddForm()
    fireEvent.keyDown(screen.getByTestId('dict-add-code'), { key: 'Escape' })
    expect(screen.queryByTestId('dict-add-form')).toBeNull()
  })
})

describe('DI-P11 the search over the values (T-5116)', () => {
  it('finds a value by its code and by a name in each language', async () => {
    renderPage()
    await openCountries()
    await screen.findByTestId('dict-name-MY')
    const search = screen.getByTestId('dict-search')
    // by the code, in any case
    fireEvent.change(search, { target: { value: 'my' } })
    expect(screen.getByTestId('dict-name-MY')).toBeInTheDocument()
    expect(screen.queryByTestId('dict-name-KZ')).toBeNull()
    // by a name in each language
    for (const term of ['Mytown', 'Mytown ru', 'Mytown kk']) {
      fireEvent.change(search, { target: { value: term } })
      expect(screen.getByTestId('dict-name-MY')).toBeInTheDocument()
      expect(screen.queryByTestId('dict-name-KZ')).toBeNull()
    }
  })

  it('counts the rows it shows and keeps a hidden value searchable', async () => {
    renderPage()
    await openCountries()
    await screen.findByTestId('dict-name-OLD')
    fireEvent.change(screen.getByTestId('dict-search'), { target: { value: 'old' } })
    // a hidden value stays searchable
    expect(screen.getByTestId('dict-name-OLD')).toBeInTheDocument()
    expect(screen.getByTestId('dict-search-count')).toHaveTextContent('1 of 3 values shown')
  })

  it('says that nothing was found and offers to clear the search', async () => {
    renderPage()
    await openCountries()
    await screen.findByTestId('dict-name-KZ')
    fireEvent.change(screen.getByTestId('dict-search'), { target: { value: 'zzz' } })
    // The dictionary holds values: the table says that the SEARCH found nothing, not that the dictionary is empty.
    expect(screen.getByText('Nothing found for this search.')).toBeInTheDocument()
    expect(screen.queryByText('This dictionary has no values yet.')).toBeNull()
    expect(screen.getByTestId('dict-search-clear')).toBeInTheDocument()
    expect(screen.queryByTestId('dict-name-KZ')).toBeNull()
    fireEvent.click(screen.getByTestId('dict-search-clear'))
    expect((screen.getByTestId('dict-search') as HTMLInputElement).value).toBe('')
    expect(screen.getByTestId('dict-name-KZ')).toBeInTheDocument()
  })
})

describe('DI-P12 a dictionary without a system value (T-5116)', () => {
  it('shows no caption about the system values', async () => {
    values = [V('MY', 'Mytown', 'tenant')]
    renderPage()
    await openCountries()
    expect(await screen.findByTestId('dict-name-MY')).toBeInTheDocument()
    expect(screen.queryByTestId('dict-system-note')).toBeNull()
  })
})

describe('DI-P13 the Russian texts (T-5116)', () => {
  it('shows the toolbar, the count and the caption in Russian', async () => {
    useUiLocaleStore.getState().setLocale('ru')
    renderPage()
    await openCountries()
    expect(await screen.findByTestId('dict-search')).toBeInTheDocument()
    expect(screen.getByLabelText('Поиск по значениям')).toBe(screen.getByTestId('dict-search'))
    expect(screen.getByTestId('dict-search')).toHaveAttribute('placeholder', 'Код или название')
    expect(screen.getByTestId('dict-add-open')).toHaveTextContent('Добавить значение')
    await screen.findByTestId('dict-name-KZ')
    expect(screen.getByTestId('dict-system-note')).toHaveTextContent('Системное значение изменить нельзя')
    fireEvent.change(screen.getByTestId('dict-search'), { target: { value: 'my' } })
    expect(screen.getByTestId('dict-search-count')).toHaveTextContent('Показано 1 из 3 значений')
    useUiLocaleStore.getState().setLocale('en')
  })
})
