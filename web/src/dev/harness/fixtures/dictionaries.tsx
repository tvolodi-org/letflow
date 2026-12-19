/** Harness fixtures of the Dictionaries settings screen and the DictionaryPicker (reference dictionaries, slice 2,
 *  T-4774; BP-PLATFORM-69): the screen with the values of Countries (system read-only, the tenant's own, a hidden
 *  one), the screen with no values, the picker in its states (empty, chosen, open list, nothing found, a hidden
 *  value, an unmatched old text). Invented values only. Own file (one registry line). */
import { useState, type ReactElement } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { RequirePermission } from '@/auth/access'
import DictionariesPage from '@/pages/admin/dictionaries/DictionariesPage'
import { DictionaryPicker } from '@/components/ui/DictionaryPicker'
import type { DictionaryValue } from '@/api/dictionaries'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessLang, HarnessScreen } from '../types'

const v = (code: string, kk: string, ru: string, en: string, origin: 'system' | 'tenant', active = true, sort = 10): DictionaryValue => ({
  dictionary: 'countries', code, names: { kk, ru, en }, origin, active, sort, version: origin === 'system' ? 1 : null,
})

const VALUES: DictionaryValue[] = [
  v('KZ', 'Қазақстан', 'Казахстан', 'Kazakhstan', 'system', true, 10),
  v('RU', 'Ресей', 'Россия', 'Russia', 'system', true, 20),
  v('TR', 'Түркия', 'Турция', 'Turkey', 'system', true, 30),
  v('ATL', 'Атлантида', 'Атлантида', 'Atlantis', 'tenant', true, 900),
  v('OLD', 'Ескі аймақ', 'Старый край', 'Old territory', 'tenant', false, 910),
]

const AUTH = { session: { token: 'harness', tenant_id: 'harness-tenant' } as unknown as UserSession, isAuthenticated: true } as unknown as AuthContextValue
const ACCESS = { status: 'ready' as const, info: { roles: [], platform_tenant: false, permissions: ['TenantSettingsManage'] } }

/** `activeOnly`: the list answers the active values (the picker's read); a value is still readable by code. */
const dictionaryRoute = (items: DictionaryValue[], activeOnly = false): FixtureRoute => ({
  match: (path, method) => path.startsWith('/api/v1/dictionaries/') && method === 'GET',
  reply: (state, path) => {
    if (state === 'error') return { status: 500, body: { type: 'about:blank', title: 'Fixture error', status: 500 } }
    const code = path.split('/').slice(5)[0]
    if (code) {
      const hit = items.find((i) => i.code === code)
      return hit ? { status: 200, body: hit } : { status: 404, body: { type: 'about:blank', title: 'Not Found', status: 404 } }
    }
    return { status: 200, body: { items: activeOnly ? items.filter((i) => i.active) : items } }
  },
})
const writeRoute: FixtureRoute = {
  match: (_path, method) => method === 'POST' || method === 'PUT',
  reply: () => ({ status: 200, body: VALUES[3] }),
}

const page = (lang: HarnessLang): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="TenantSettingsManage">
            <DictionariesPage locale={lang} initialSelectedKey="countries" />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

function Demo({ initial, open }: { initial: string | null; open?: boolean }): ReactElement {
  const [value, setValue] = useState<string | null>(initial)
  return (
    <div className="lf-main">
      <main className="lf-content">
        <DictionaryPicker dictionary="countries" label="Country" value={value} onChange={setValue} initialOpen={open} allowUnmatched width="m" />
      </main>
    </div>
  )
}

const pickerScreen = (name: string, initial: string | null, open = false): HarnessScreen => ({
  name,
  routes: [dictionaryRoute(VALUES, true)],
  render: () => (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>
        <Demo initial={initial} open={open} />
      </AccessStateProvider>
    </AuthContext.Provider>
  ),
})

export const dictionariesScreens: HarnessScreen[] = [
  { name: 'dictionaries', routes: [dictionaryRoute(VALUES), writeRoute], render: ({ lang }) => page(lang) },
  { name: 'dictionaries-empty', routes: [dictionaryRoute([]), writeRoute], render: ({ lang }) => page(lang) },
  pickerScreen('dictionary-picker', null),
  pickerScreen('dictionary-picker-open', null, true),
  pickerScreen('dictionary-picker-chosen', 'KZ'),
  pickerScreen('dictionary-picker-hidden', 'OLD'),
  pickerScreen('dictionary-picker-unmatched', 'Kazakhstan (free text)'),
]
