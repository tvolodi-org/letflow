// @vitest-environment jsdom
/**
 * T-5365 — the Constants tab of Official forms. TC1 the table and the mark, TC2 create (body, clash toast),
 * TC3 a refusal at its field, TC4 clearing a cell sends null, TC5 delete asks first, TC6 empty state and the
 * Forms tab, TC7 load error, TC8 every constants message has en, ru and kk, TC9 the value hint wording and the one-line mark.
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

import OfficialFormTemplatesPage from '../OfficialFormTemplatesPage'
import { renderWithAccess } from '@/auth/access/testing'
import type { TemplateConstant } from '@/api/officialFormTemplates'
import { dismissToast, getToastSnapshot } from '@/hooks/useToast'
import { officialFormsMessages } from '../officialFormsMessages'

const PREAMBLE: TemplateConstant = {
  id: 'c-1', name: 'signer_preamble', value: null, value_kk: 'Директор', value_ru: 'в лице директора',
  replaces_system_value: true,
}
const SCHEDULE: TemplateConstant = {
  id: 'c-2', name: 'work_schedule', value: '5/2', value_kk: null, value_ru: null, replaces_system_value: false,
}

interface Call { method: string; url: string; body: unknown }
let calls: Call[]
let rows: TemplateConstant[]
let write: (() => Response) | null
let listStatus: number

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), { status, headers: { 'Content-Type': 'application/json' } })
}

beforeEach(() => {
  vi.spyOn(HTMLElement.prototype, 'clientWidth', 'get').mockReturnValue(1400)
  calls = []
  rows = [PREAMBLE, SCHEDULE]
  write = null
  listStatus = 200
  vi.spyOn(window, 'fetch').mockImplementation(async (input, init) => {
    const url = typeof input === 'string' ? input : (input as Request).url
    const method = (init?.method ?? 'GET').toUpperCase()
    const body = init?.body ? (JSON.parse(init.body as string) as unknown) : undefined
    calls.push({ method, url, body })
    if (url.endsWith('/official-form-templates')) return json(200, { templates: [] })
    if (method === 'GET') return json(listStatus, { constants: rows })
    if (write) return write()
    if (method === 'DELETE') return new Response(null, { status: 204 })
    return json(method === 'POST' ? 201 : 200, { ...SCHEDULE, id: 'c-9', ...(body as object) })
  })
})

afterEach(() => {
  cleanup()
  for (const toast of getToastSnapshot()) dismissToast(toast.id)
  vi.restoreAllMocks()
})

function show(tab: 'forms' | 'constants' = 'constants') {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } })
  renderWithAccess(
    <QueryClientProvider client={client}>
      <MemoryRouter>
        <OfficialFormTemplatesPage locale="en" initialTab={tab} />
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

const writes = () => calls.filter((c) => c.method !== 'GET')
const input = (name: RegExp) => screen.getByRole('textbox', { name })

describe('Official forms — Constants tab', () => {
  it('TC1 shows the hint, the rows and the lasting mark on a system name', async () => {
    show()
    const row = await screen.findByTestId('constant-row-signer_preamble')
    expect(within(row).getByText('Replaces a system value')).toBeInTheDocument()
    expect(within(row).getByText('в лице директора')).toBeInTheDocument()
    expect(within(screen.getByTestId('constant-row-work_schedule')).queryByText('Replaces a system value')).toBeNull()
    expect(screen.getByTestId('constants-hint')).toHaveTextContent('Do not enter data of one employee here.')
  })

  it('TC2 adds a constant with blank cells as null and warns on a clash', async () => {
    write = () => json(201, { ...PREAMBLE, id: 'c-9' })
    show()
    fireEvent.click(await screen.findByTestId('constants-add'))
    fireEvent.change(input(/^Name/), { target: { value: 'org_name' } })
    fireEvent.change(input(/^In Kazakh/), { target: { value: 'Ұйым' } })
    fireEvent.click(screen.getByTestId('constant-save'))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0].body).toEqual({ name: 'org_name', value: null, value_kk: 'Ұйым', value_ru: null })
    await waitFor(() =>
      expect(getToastSnapshot().map((t) => t.message).join(' ')).toContain('replaces a system value'),
    )
  })

  it('TC3 shows a server refusal at its field', async () => {
    write = () => json(422, { detail: 'constant refused', errors: [{ field: 'name', code: 'name_taken' }] })
    show()
    fireEvent.click(await screen.findByTestId('constants-add'))
    fireEvent.change(input(/^Name/), { target: { value: 'work_schedule' } })
    fireEvent.click(screen.getByTestId('constant-save'))
    expect(await screen.findByText('This name is already used.')).toBeInTheDocument()
    expect(input(/^Name/)).toHaveAttribute('aria-invalid', 'true')
  })

  it('TC4 clearing a cell sends null, so the system value comes back', async () => {
    show()
    fireEvent.click(await screen.findByTestId('constant-row-signer_preamble'))
    fireEvent.change(input(/^In Russian/), { target: { value: '' } })
    fireEvent.click(screen.getByTestId('constant-save'))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0]).toMatchObject({ method: 'PUT', body: { name: 'signer_preamble', value_kk: 'Директор', value_ru: null } })
    expect(writes()[0].url).toContain('/official-form-constants/c-1')
  })

  it('TC5 delete asks first and says what forms will print', async () => {
    show()
    fireEvent.click(await screen.findByTestId('constant-row-work_schedule'))
    fireEvent.click(screen.getByTestId('constant-delete'))
    const dialog = await screen.findByRole('dialog')
    expect(dialog).toHaveTextContent('Forms that use the name work_schedule will then print the system value or a blank.')
    expect(writes()).toHaveLength(0)
    fireEvent.click(within(dialog).getByRole('button', { name: 'Delete' }))
    await waitFor(() => expect(writes()).toHaveLength(1))
    expect(writes()[0].method).toBe('DELETE')
  })

  it('TC6 the empty state gives the example and the button; the Forms tab is one click away', async () => {
    rows = []
    show()
    const empty = await screen.findByTestId('constants-empty')
    expect(empty).toHaveTextContent('signer_preamble')
    expect(within(empty).getByRole('button', { name: 'Add constant' })).toBeInTheDocument()
    fireEvent.click(screen.getByRole('tab', { name: 'Forms' }))
    expect(screen.queryByTestId('constants-empty')).toBeNull()
    expect(screen.getByRole('tab', { name: 'Forms' })).toHaveAttribute('aria-selected', 'true')
  })

  it('TC7 a failed load offers a retry, not an empty list', async () => {
    listStatus = 500
    show()
    expect(await screen.findByRole('button', { name: /retry|try again/i })).toBeInTheDocument()
    expect(screen.queryByTestId('constants-empty')).toBeNull()
  })

  it('TC9 the value hint says in ru and kk when the space stays blank, and the mark is not set to wrap', async () => {
    expect(officialFormsMessages.ru['officialForms.constants.value.hint']).toBe(
      'Если поле пустое, печатается значение системы, а если его нет, остаётся пустое место.',
    )
    expect(officialFormsMessages.kk['officialForms.constants.value.hint']).toBe(
      'Өріс бос болса, жүйе мәні басылады, ол да жоқ болса, бос орын қалады.',
    )
    show()
    const row = await screen.findByTestId('constant-row-signer_preamble')
    const mark = within(row).getByText('Replaces a system value')
    expect(mark.closest('.lf-const-mark')).not.toBeNull()
    expect(mark.closest('.lf-pill-wrap')).toBeNull()
  })

  it('TC8 every message of the tab exists in en, ru and kk', () => {
    const keys = Object.keys(officialFormsMessages.en).filter((k) => /officialForms\.(tabs|constants)\./.test(k))
    expect(keys.length).toBeGreaterThan(20)
    for (const locale of ['ru', 'kk'] as const) {
      for (const k of keys) {
        expect(officialFormsMessages[locale][k], `${locale} ${k}`).toBeTruthy()
        expect(officialFormsMessages[locale][k], `${locale} ${k}`).not.toBe(officialFormsMessages.en[k])
      }
    }
  })
})
