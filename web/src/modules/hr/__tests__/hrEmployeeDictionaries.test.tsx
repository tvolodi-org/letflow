// @vitest-environment jsdom
/** T-5085 (SR-19): the four fields of the employee card that the platform dictionaries serve.
 *
 *  The citizenship, the kind of the identity document, its issuer and the education are picked from the
 *  dictionaries `countries`, `legal_document_types`, `state_organizations` and `education_levels`. The card
 *  stores the CODE of the value (the same text column as before); the picker shows the name of the code in
 *  the language of the screen. An old free-text value that matches no code stays as it is and is marked as
 *  unmatched: nothing is rewritten silently.
 *
 *  Invented data only (D-261). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { useState } from 'react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import type { DictionaryValue } from '@/api/dictionaries'
import HrEmployeeForm, { type HrEmployeeValues } from '../HrEmployeeForm'
import { HrIntlProvider } from '../hrMessages'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-hr' }, isAuthenticated: true }),
}))

const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), put: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

/** One value of every dictionary the card uses (the codes and the names are those of the seed of the
 *  platform: `priv/dictionaries/seed.json`). */
function V(dictionary: string, code: string, kk: string, ru: string, en: string): DictionaryValue {
  return { dictionary, code, names: { kk, ru, en }, origin: 'system', active: true, sort: 10, version: 1 }
}

const DICTIONARIES: Record<string, DictionaryValue[]> = {
  countries: [V('countries', 'KZ', 'Қазақстан', 'Казахстан', 'Kazakhstan')],
  legal_document_types: [V('legal_document_types', 'passport', 'Азаматтың төлқұжаты', 'Паспорт гражданина', 'Passport of a citizen')],
  state_organizations: [V('state_organizations', 'mia', 'Ішкі істер министрлігі', 'Министерство внутренних дел', 'Ministry of Internal Affairs')],
  education_levels: [V('education_levels', 'higher', 'Жоғары білім', 'Высшее', 'Higher')],
}

/** The four fields of the card, the dictionary of each and one value of it. */
const FIELDS: [string, string, string, string][] = [
  ['citizenship', 'countries', 'KZ', 'Kazakhstan'],
  ['id_doc_kind', 'legal_document_types', 'passport', 'Passport of a citizen'],
  ['id_doc_issuer', 'state_organizations', 'mia', 'Ministry of Internal Affairs'],
  ['education', 'education_levels', 'higher', 'Higher'],
]

beforeEach(() => {
  useUiLocaleStore.getState().setLocaleTransient('en')
  clientMock.get.mockImplementation(async (path: string) => {
    const p = String(path)
    const list = p.match(/^\/api\/v1\/dictionaries\/([^/?]+)$/)
    if (list) return { items: DICTIONARIES[list[1]] ?? [] }
    // A code no dictionary holds: the server answers 404, so the picker knows the value is unmatched.
    const one = p.match(/^\/api\/v1\/dictionaries\/([^/?]+)\/(.+)$/)
    if (one) throw Object.assign(new Error('not found'), { status: 404 })
    return {}
  })
})
afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
})

function mount(values: HrEmployeeValues, onChange = vi.fn()) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={qc}>
      <HrIntlProvider>
        <Harness initial={values} onChange={onChange} />
      </HrIntlProvider>
    </QueryClientProvider>,
  )
  return onChange
}

/** The form is a controlled form: the screen holds the values and writes them back. The harness does the same,
 *  so a picked value shows as the value of the field. */
function Harness({
  initial,
  onChange,
}: {
  initial: HrEmployeeValues
  onChange: (key: string, value: string | boolean) => void
}) {
  const [values, setValues] = useState<HrEmployeeValues>(initial)
  return (
    <HrEmployeeForm
      values={values}
      onChange={(key, value) => {
        setValues(prev => ({ ...prev, [key]: value }))
        onChange(key, value)
      }}
    />
  )
}

const input = (key: string) => screen.getByTestId(`hr-dict-${key}-input`) as HTMLInputElement

describe('T-5085 the four fields of the card that the platform dictionaries serve', () => {
  it('offers a picker for each of them, not a free text field', () => {
    mount({})
    for (const [key] of FIELDS) {
      expect(screen.getByTestId(`hr-dict-${key}`)).toBeInTheDocument()
      expect(input(key)).toHaveAttribute('role', 'combobox')
    }
    // the other fields of the sheet stay plain text fields
    expect(screen.getByTestId('hr-dict-citizenship')).toBeInTheDocument()
    expect(document.querySelector('input[name="birth_place"]')).not.toBeNull()
  })

  it('shows the name of the stored code in the language of the screen', async () => {
    mount({ citizenship: 'KZ', id_doc_kind: 'passport', id_doc_issuer: 'mia', education: 'higher' })
    await waitFor(() => expect(input('citizenship').value).toBe('KZ – Kazakhstan'))
    expect(input('id_doc_kind').value).toBe('passport – Passport of a citizen')
    expect(input('id_doc_issuer').value).toBe('mia – Ministry of Internal Affairs')
    expect(input('education').value).toBe('higher – Higher')
  })

  it('shows the name in Russian and in Kazakh', async () => {
    useUiLocaleStore.getState().setLocaleTransient('ru')
    mount({ citizenship: 'KZ' })
    await waitFor(() => expect(input('citizenship').value).toBe('KZ – Казахстан'))
    cleanup()
    useUiLocaleStore.getState().setLocaleTransient('kk')
    mount({ citizenship: 'KZ' })
    await waitFor(() => expect(input('citizenship').value).toBe('KZ – Қазақстан'))
  })

  it('stores the code of the picked value, never the name', async () => {
    const onChange = mount({ citizenship: '' })
    fireEvent.focus(input('citizenship'))
    fireEvent.click(await screen.findByTestId('hr-dict-citizenship-option-KZ'))
    expect(onChange).toHaveBeenCalledWith('citizenship', 'KZ')
    await waitFor(() => expect(input('citizenship').value).toBe('KZ – Kazakhstan'))
  })

  it('shows an old free-text value that matches no code as it is, marked as unmatched', async () => {
    mount({ citizenship: 'Kazakhstan, old text' })
    await waitFor(() => expect(input('citizenship').value).toBe('unmatched: Kazakhstan, old text'))
    expect(input('citizenship')).toHaveAttribute('data-unmatched', 'true')
  })

  it('lets the officer replace an old free-text value with a value of the list', async () => {
    const onChange = mount({ citizenship: 'Kazakhstan, old text' })
    await waitFor(() => expect(input('citizenship').value).toBe('unmatched: Kazakhstan, old text'))
    fireEvent.focus(input('citizenship'))
    fireEvent.click(await screen.findByTestId('hr-dict-citizenship-option-KZ'))
    expect(onChange).toHaveBeenCalledWith('citizenship', 'KZ')
  })
})
