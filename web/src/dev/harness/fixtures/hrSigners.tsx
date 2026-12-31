/** Harness fixtures of the Company signer tab (REQ-948) with a write the server refuses: the add of an
 *  overlapping period and the change that would overlap. The refusal has the shape of the server
 *  (`reason` member of the problem). Invented people only (D-261). Own file (one registry line). */
import { useEffect } from 'react'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { HrSignersPanel } from '@/modules/hr/HrSignersPanel'
import type { FixtureRoute, HarnessLang, HarnessScreen } from '../types'

const PERIOD = {
  record_id: 's-1',
  legal_entity_id: 'le-1',
  name: 'Invented Director',
  title: 'Директор',
  valid_from: '2026-06-01',
  main: true,
}

const REFUSED = { status: 422, title: 'Unprocessable Entity', detail: 'request refused', reason: 'signer_period_overlap' }

const routes: FixtureRoute[] = [
  {
    match: (path, method) => path.split('?')[0] === '/api/v1/modules/hr/signers' && method === 'GET',
    reply: () => ({ status: 200, body: { items: [PERIOD] } }),
  },
  {
    match: (path, method) =>
      (path === '/api/v1/modules/hr/signers' && method === 'POST') ||
      (path === '/api/v1/modules/hr/signers/s-1' && method === 'PATCH'),
    reply: () => ({ status: 422, body: REFUSED }),
  },
  {
    match: (path, method) => path.split('?')[0] === '/api/v1/modules/hr/employees' && method === 'GET',
    reply: () => ({ status: 200, body: { items: [], next_cursor: null } }),
  },
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: () => ({ status: 200, body: { items: [], next_cursor: null } }),
  },
]

const type = (selector: string, value: string): void => {
  const input = document.querySelector<HTMLInputElement>(selector)
  if (!input) return
  Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, value)
  input.dispatchEvent(new Event('input', { bubbles: true }))
}

/** The shot tool presses nothing, so the fixture does: it fills the add form (or opens the period of the
 *  table) and presses the save, then brings the refusal into view. */
function Refuse({ mode, lang }: { mode: 'add' | 'change'; lang: HarnessLang }): null {
  useEffect(() => {
    let prepared = false
    const timer = window.setInterval(() => {
      if (!prepared) {
        const row = document.querySelector<HTMLElement>('[data-testid="hr-signer-row-s-1"]')
        if (!row) return
        if (mode === 'change') row.click()
        else {
          type('[data-testid="hr-signer-name"]', 'Invented Successor')
          type('[data-testid="hr-signer-title"]', 'Директор')
          type('[data-testid="hr-signer-from"] input', lang === 'en' ? '2026-04-15' : '15-04-2026')
        }
        prepared = true
        return
      }
      const save = document.querySelector<HTMLButtonElement>('[data-testid="hr-signer-save"]')
      if (save && !save.disabled) {
        save.click()
        window.clearInterval(timer)
      }
    }, 100)
    return () => window.clearInterval(timer)
  }, [mode, lang])
  return null
}

const screen = (name: string, mode: 'add' | 'change'): HarnessScreen => ({
  name,
  routes,
  render: ({ lang }) => (
    <AccessStateProvider state={{ status: 'ready', info: { roles: [], platform_tenant: false, permissions: ['HrAccess'] } }}>
      <HrSignersPanel recordId="le-1" />
      <Refuse mode={mode} lang={lang} />
    </AccessStateProvider>
  ),
})

export const hrSignersScreens: HarnessScreen[] = [
  screen('hr-signers-add-overlap', 'add'),
  screen('hr-signers-change-overlap', 'change'),
]
