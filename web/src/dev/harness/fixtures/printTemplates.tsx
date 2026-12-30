/** Harness fixture of the print templates screen (T-1926). Dev only, invented data.
 *  `print-templates-shell`: the list with the scope note; the list answers `empty` and `error` states. */
import React, { useEffect } from 'react'
import type { AccessState } from '@/auth/access/types'
import PrintTemplatesPage from '@/pages/admin/PrintTemplatesPage'
import type { FixtureRoute, HarnessScreen } from '../types'
import { inShell } from './listDetailSlice5'

const ACCESS: AccessState = { status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['TenantAdmin', 'OfficialFormTemplatesManage'] } }

const row = (id: string, status: string, version: number) => ({
  id, type_key: 'invoice', locale: 'ru', version_no: version, status, layout_hash: `hash-${id}`, layout_schema_version: 1,
  created_by: 'Aida Nurova', activated_by: null, activated_at: status === 'draft' ? null : '2026-10-03T09:15:00Z',
  retired_at: status === 'retired' ? '2026-10-20T16:40:00Z' : null, reason_code: null,
  inserted_at: '2026-10-01T00:00:00Z', updated_at: '2026-10-01T00:00:00Z',
})

const routes: FixtureRoute[] = [
  {
    match: (p, m) => m === 'GET' && p === '/api/v1/documents/print-overrides',
    reply: (s) => {
      if (s === 'error') return { status: 500, body: { title: 'internal_error', status: 500 } }
      if (s === 'empty') return { status: 200, body: { overrides: [] } }
      return { status: 200, body: { overrides: [row('o1', 'active', 2), row('o2', 'draft', 3)] } }
    },
  },
]

/** Opens the Advanced disclosure once the page has mounted: the harness cannot click. */
function OpenAdvanced(): React.ReactElement {
  useEffect(() => {
    const t = setInterval(() => {
      const btn = document.querySelector<HTMLButtonElement>('[data-testid="print-advanced-toggle"]')
      if (btn === null) return
      clearInterval(t)
      if (btn.getAttribute('aria-expanded') === 'false') btn.click()
    }, 50)
    return () => clearInterval(t)
  }, [])
  return <PrintTemplatesPage />
}

export const printTemplatesScreens: HarnessScreen[] = [
  { name: 'print-templates-shell', initialPath: '/admin/print-templates', routes, render: inShell(ACCESS, <PrintTemplatesPage />) },
  { name: 'print-templates-advanced', initialPath: '/admin/print-templates', routes, render: inShell(ACCESS, <OpenAdvanced />) },
]
