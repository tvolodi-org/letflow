/** Harness fixtures of the Dictionaries settings screen and the DictionaryPicker (reference dictionaries, slice 2,
 *  T-4774; BP-PLATFORM-69): the screen with the values of Countries (system read-only, the tenant's own, a hidden
 *  one), the screen with no values, the screen in the REAL AppShell (the side nav with the new menu entry), the
 *  screen without a forced selection (the list alone on a phone), the screen with the rename row of a tenant
 *  value open (the three name fields with their labels), the screen with the add form open above the table, the
 *  screen with the search active (the count of the rows it shows) and the screen whose search finds nothing, the
 *  picker in its states (empty, chosen, open list, nothing found, a hidden value, an unmatched old text).
 *  Invented values only. Own file (one registry line). */
import { lazy, Suspense, useState, type ReactElement } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import { RequirePermission } from '@/auth/access'
import { BrandingProvider } from '@/theming/BrandingProvider'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'
import DictionariesPage from '@/pages/admin/dictionaries/DictionariesPage'
import { DictionaryPicker } from '@/components/ui/DictionaryPicker'
import type { DictionaryValue } from '@/api/dictionaries'
import type { UserSession } from '@/types/api'
import type { FixtureRoute, HarnessLang, HarnessScreen } from '../types'
import { AUTH as SHELL_AUTH, makeRoutes } from './layoutBase'

// Lazy: the real shell pulls the OIDC manager, which reads `window` at import (the harness registry is also
// imported in node-environment tests).
const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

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
/** The "Used by" read (slice 3, T-4788): `used` = some module fields use the dictionary, else none yet. */
const usageRoute = (used: boolean): FixtureRoute => ({
  match: (path, method) => path.startsWith('/api/v1/dictionaries/usage/') && method === 'GET',
  reply: (state) =>
    state === 'error'
      ? { status: 500, body: { type: 'about:blank', title: 'Fixture error', status: 500 } }
      : {
          status: 200,
          body: {
            fields: used
              ? [
                  { module: 'hr', entity_type: 'employee', field: 'citizenship' },
                  { module: 'hr', entity_type: 'employee_document', field: 'issuing_country' },
                ]
              : [],
            countries: ['KZ', 'RU', 'TR'],
          },
        },
})
const writeRoute: FixtureRoute = {
  match: (_path, method) => method === 'POST' || method === 'PUT',
  reply: () => ({ status: 200, body: VALUES[3] }),
}

const page = (lang: HarnessLang, initialEditingCode?: string, initialAddOpen?: boolean, initialSearch?: string): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="TenantSettingsManage">
            <DictionariesPage
              locale={lang}
              initialSelectedKey="countries"
              initialEditingCode={initialEditingCode}
              initialAddOpen={initialAddOpen}
              initialSearch={initialSearch}
            />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** The screen without a forced selection: on a phone the list stays first (the record is not open). */
const listPage = (lang: HarnessLang): ReactElement => (
  <AuthContext.Provider value={AUTH}>
    <AccessStateProvider state={ACCESS}>
      <div className="lf-main">
        <main className="lf-content">
          <RequirePermission permission="TenantSettingsManage">
            <DictionariesPage locale={lang} />
          </RequirePermission>
        </main>
      </div>
    </AccessStateProvider>
  </AuthContext.Provider>
)

/** The screen in the REAL AppShell: the side nav carries the new "Dictionaries" entry (the menu the owner
 *  reaches the screen from), the work area shows the screen the entry opens. */
const navPage = (lang: HarnessLang): ReactElement => (
  <AuthContext.Provider value={SHELL_AUTH}>
    <BrandingProvider>
      <AccessStateProvider state={accessState('tenantAdmin')}>
        <LayoutPrefsProvider>
          <Suspense fallback={null}>
            <Routes>
              <Route element={<AppShell />}>
                <Route
                  path="*"
                  element={
                    <RequirePermission permission="TenantSettingsManage">
                      <DictionariesPage locale={lang} />
                    </RequirePermission>
                  }
                />
              </Route>
            </Routes>
          </Suspense>
        </LayoutPrefsProvider>
      </AccessStateProvider>
    </BrandingProvider>
  </AuthContext.Provider>
)

/** The routes the real shell reads besides the dictionaries. */
const shellRoutes: FixtureRoute[] = [
  ...makeRoutes(null),
  { match: (path, method) => path === '/api/v1/me/modules' && method === 'GET', reply: () => ({ status: 200, body: { installed_modules: [] } }) },
  { match: (path) => path === '/api/v1/definitions/startable', reply: () => ({ status: 200, body: { items: [] } }) },
]

function Demo({ initial, open, term }: { initial: string | null; open?: boolean; term?: string }): ReactElement {
  const [value, setValue] = useState<string | null>(initial)
  return (
    <div className="lf-main">
      <main className="lf-content">
        <DictionaryPicker dictionary="countries" label="Country" value={value} onChange={setValue} initialOpen={open} initialTerm={term} allowUnmatched width="m" />
      </main>
    </div>
  )
}

const pickerScreen = (name: string, initial: string | null, open = false, term?: string): HarnessScreen => ({
  name,
  routes: [dictionaryRoute(VALUES, true)],
  render: () => (
    <AuthContext.Provider value={AUTH}>
      <AccessStateProvider state={ACCESS}>
        <Demo initial={initial} open={open} term={term} />
      </AccessStateProvider>
    </AuthContext.Provider>
  ),
})

export const dictionariesScreens: HarnessScreen[] = [
  { name: 'dictionaries', routes: [usageRoute(true), dictionaryRoute(VALUES), writeRoute], render: ({ lang }) => page(lang) },
  { name: 'dictionaries-empty', routes: [usageRoute(false), dictionaryRoute([]), writeRoute], render: ({ lang }) => page(lang) },
  { name: 'dictionaries-list', routes: [dictionaryRoute(VALUES), writeRoute], render: ({ lang }) => listPage(lang) },
  { name: 'dictionaries-nav', routes: [...shellRoutes, usageRoute(true), dictionaryRoute(VALUES), writeRoute], render: ({ lang }) => navPage(lang) },
  // The rename row of a tenant value open (the shot tool cannot click "Rename").
  { name: 'dictionaries-rename', routes: [usageRoute(true), dictionaryRoute(VALUES), writeRoute], render: ({ lang }) => page(lang, 'ATL') },
  // The add form open above the table (the shot tool cannot click "Add a value").
  { name: 'dictionaries-add', routes: [usageRoute(true), dictionaryRoute(VALUES), writeRoute], render: ({ lang }) => page(lang, undefined, true) },
  // The search active: the toolbar counts the rows it shows.
  { name: 'dictionaries-search', routes: [usageRoute(true), dictionaryRoute(VALUES), writeRoute], render: ({ lang }) => page(lang, undefined, false, 'atl') },
  // The search that finds nothing: the empty result and the action that clears it.
  { name: 'dictionaries-nomatch', routes: [usageRoute(true), dictionaryRoute(VALUES), writeRoute], render: ({ lang }) => page(lang, undefined, false, 'zzz') },
  pickerScreen('dictionary-picker', null),
  pickerScreen('dictionary-picker-open', null, true),
  pickerScreen('dictionary-picker-chosen', 'KZ'),
  pickerScreen('dictionary-picker-hidden', 'OLD'),
  pickerScreen('dictionary-picker-unmatched', 'Kazakhstan (free text)'),
  // The empty result of the search (a term that matches no value).
  pickerScreen('dictionary-picker-nothing', null, true, 'zzz'),
]
