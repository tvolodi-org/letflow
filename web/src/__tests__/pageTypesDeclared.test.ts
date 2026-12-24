// @vitest-environment jsdom
/** T-5101: the core form, settings and reading screens declare their page type (design rule 16 of
 *  the platform design system, owner 23 Dec 2026). Part 2 of 4: the core screens of `web/src/pages`.
 *
 *  The table below is the list of the screens and of the type each of them declares. Part 3 (the
 *  module screens) appends its own rows to the same table; part 4 makes `data` the default and
 *  deletes the legacy list of the fluid paths.
 *
 *  The declaration is read from the SOURCE of the screen: a screen that is renamed, or that loses
 *  the line, fails the row that names it. The runtime cases below then prove that the declaration
 *  reaches the shell: the column of `<main>` is the column of the declared type.
 *
 *  The file is a `.ts` and not a `.tsx`: the tree parses JSX only in a `.tsx`, so the two runtime
 *  cases build their tree with `React.createElement` (the shape of `useLinesMode.test.ts`). */
import { readFileSync } from 'node:fs'
import { dirname, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'
import { createElement, type ReactNode } from 'react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import type { UserSession } from '@/types/api'
import type { PageType } from '@/components/layout/pageType'

expect.extend(jestDomMatchers)

vi.mock('@tanstack/react-query', async (importOriginal) => ({
  ...(await importOriginal<object>()),
  // The shell reads its own data with `useQuery`; the pages under test read theirs with the same
  // hook, so one stub answers both. `useMutation` and `useQueryClient` stay real: the settings
  // page saves through them.
  useQuery: vi.fn(() => ({ data: undefined })),
}))
vi.mock('@/auth/AuthContext', () => ({ useAuth: vi.fn() }))

const SESSION: UserSession = {
  token: 'tok',
  display_name: 'Test User',
  loginSource: null,
  tenant_slug: 'known-co',
  tenant_display_name: 'Known Co',
  tenant_id: 'tid-known',
  tenant_type: 'production',
}

/** The screens of this part and the type each of them declares. The path is relative to `web/src`. */
const DECLARED: { file: string; type: PageType }[] = [
  { file: 'pages/start/StartEntryPage.tsx', type: 'form' },
  { file: 'pages/admin/usersImport/UsersImportPage.tsx', type: 'form' },
  { file: 'pages/admin/UserDetailPage.tsx', type: 'form' },
  { file: 'pages/me/MySettingsPage.tsx', type: 'form' },
  { file: 'pages/admin/AppearanceSettingsPage.tsx', type: 'form' },
  { file: 'pages/admin/ledger-settings/LedgerSettingsPage.tsx', type: 'form' },
  { file: 'pages/admin/import/MasterDataImportPage.tsx', type: 'form' },
  { file: 'pages/admin/onboarding/RegisterTenantPage.tsx', type: 'form' },
  { file: 'pages/admin/onboarding/OnboardingProgressPage.tsx', type: 'form' },
  { file: 'pages/admin/onboarding/OnboardingResultPage.tsx', type: 'form' },
  { file: 'pages/admin/tenants/EditTenantPage.tsx', type: 'form' },
  { file: 'pages/definitions/DefinitionRollbackPage.tsx', type: 'form' },
  { file: 'pages/help/CoreHelpPage.tsx', type: 'reading' },
  { file: 'pages/NotFoundPage.tsx', type: 'reading' },
  // T-5102 (part 3 of 4): the module screens — the single-record forms, the settings pages and
  // the help pages of stock, maintenance, assets and exam. They keep their narrow column when
  // part 4 makes `data` the default.
  { file: 'modules/stock/quickCount/QuickCountPage.tsx', type: 'form' },
  { file: 'modules/stock/workbook/WorkbookImportPage.tsx', type: 'form' },
  { file: 'modules/maintenance/MaintenanceSettingsPage.tsx', type: 'form' },
  { file: 'modules/assets/settings/AssetsSettingsPage.tsx', type: 'form' },
  { file: 'modules/exam/ExamSessionPage.tsx', type: 'form' },
  { file: 'modules/exam/QuestionEditorPage.tsx', type: 'form' },
  { file: 'modules/exam/ExamGradingAnswerPage.tsx', type: 'form' },
  { file: 'modules/stock/help/StockHelpPage.tsx', type: 'reading' },
  { file: 'modules/assets/help/AssetsHelpPage.tsx', type: 'reading' },
]

/** Does the source of a screen declare the given type of page?
 *
 *  Two forms declare it: the `pageType` prop of the page header, and the `PageTypeDeclaration`
 *  component of a screen whose header is conditional (or which has no header of its own). */
export function declaresPageType(source: string, type: PageType): boolean {
  const header = new RegExp(`\\bpageType\\s*=\\s*["']${type}["']`)
  const declaration = new RegExp(`<PageTypeDeclaration\\b[^>]*\\btype\\s*=\\s*["']${type}["']`)
  return header.test(source) || declaration.test(source)
}

/** The folder of this file. `new URL(rel, import.meta.url)` does not work here: the jsdom URL resolves
 *  a relative path against the document of the test, so the file URL of the module is lost. */
const HERE = dirname(fileURLToPath(import.meta.url))

function sourceOf(file: string): string {
  return readFileSync(resolve(HERE, '..', file), 'utf8')
}

afterEach(cleanup)

async function renderShell(initialPath: string, routes: { path: string; element: ReactNode }[]) {
  const { useAuth } = await import('@/auth/AuthContext')
  vi.mocked(useAuth).mockReturnValue({
    session: SESSION,
    isAuthenticated: true,
    isLoading: false,
    loginSource: null,
    login: vi.fn(),
    logout: vi.fn(),
    setSession: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
  })
  const { BrandingProvider } = await import('@/theming/BrandingProvider')
  const { AppShell } = await import('@/components/layout/AppShell')
  const { AccessStateProvider } = await import('@/auth/access/AccessContext')
  const { accessState } = await import('@/auth/access/fixtures')
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  const tree = createElement(
    Routes,
    null,
    createElement(
      Route,
      { element: createElement(AppShell) },
      ...routes.map((route) =>
        createElement(Route, { key: route.path, path: route.path, element: route.element }),
      ),
    ),
  )
  render(
    createElement(QueryClientProvider, {
      client: qc,
      children: createElement(MemoryRouter, {
        initialEntries: [initialPath],
        children: createElement(BrandingProvider, {
          children: createElement(AccessStateProvider, {
            state: accessState('platformAdmin'),
            children: tree,
          }),
        }),
      }),
    }),
  )
}

const main = () => screen.getByRole('main')

describe('T-5101/T-5102 the core and the module screens declare their page type', () => {
  // One named case per screen: a screen that is renamed, or that loses the line, fails the case
  // that names it.
  for (const { file, type } of DECLARED) {
    it(`${file} declares the page type "${type}"`, () => {
      expect(
        declaresPageType(sourceOf(file), type),
        `${file} does not declare the page type "${type}"`,
      ).toBe(true)
    })
  }

  it('a screen that declares nothing fails the check', () => {
    // The same function, a source that is not a file of the tree: the check has to say no.
    const invented = 'export default function InventedPage() {\n  return <div>invented</div>\n}\n'
    expect(declaresPageType(invented, 'form')).toBe(false)
  })

  it('a screen that declares another type fails the check', () => {
    const invented =
      'export default function InventedPage() {\n  return <PageTypeDeclaration type="reading" />\n}\n'
    expect(declaresPageType(invented, 'form')).toBe(false)
  })
})

// The first test pays the cold import of the whole AppShell, which passes the 5 s default on a loaded host.
describe('T-5101 the declaration reaches the shell', { timeout: 30_000 }, () => {
  it('the settings page is the narrow column of one record', async () => {
    const { default: MySettingsPage } = await import('@/pages/me/MySettingsPage')
    await renderShell('/me/settings', [
      { path: '/me/settings', element: createElement(MySettingsPage) },
    ])
    expect(main()).toHaveClass('lf-content')
    expect(main()).not.toHaveClass('lf-content--fluid')
    expect(main()).not.toHaveClass('lf-content--reading')
  })

  it('the help page is the measure column', async () => {
    const { default: CoreHelpPage } = await import('@/pages/help/CoreHelpPage')
    await renderShell('/help/x', [{ path: '/help/:topic', element: createElement(CoreHelpPage) }])
    expect(main()).toHaveClass('lf-content')
    expect(main()).toHaveClass('lf-content--reading')
    expect(main()).not.toHaveClass('lf-content--fluid')
  })

  it('the help page of a known topic is the measure column too', async () => {
    const { default: CoreHelpPage } = await import('@/pages/help/CoreHelpPage')
    await renderShell('/help/longLists', [
      { path: '/help/:topic', element: createElement(CoreHelpPage) },
    ])
    expect(main()).toHaveClass('lf-content--reading')
  })
})
