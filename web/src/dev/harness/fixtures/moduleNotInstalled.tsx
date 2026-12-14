/** T-4553 — a save that answers 404: each screen is driven (fill the form, press Save) against a fake server whose
 *  module writes answer 404, so the screenshot shows the banner over the kept form. */
import { useEffect } from 'react'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

/** `[selector]` presses it; `[selector, value]` types the value ('*' = the first real option of a select). */
type Step = [string] | [string, string]

const WRITE_404: FixtureRoute = {
  match: (path, method) => method !== 'GET' && path.startsWith('/api/v1/modules/'),
  reply: () => ({ status: 404, body: { type: '/problems/not-found', title: 'Not Found', status: 404 } }),
}

function apply([selector, value]: Step): boolean {
  const el = document.querySelector<HTMLElement>(selector)
  if (!el || (el as HTMLButtonElement).disabled) return false
  if (value === undefined) {
    el.click()
  } else if (el instanceof HTMLSelectElement) {
    const chosen = value === '*' ? el.options[1]?.value : value
    if (!chosen) return false
    Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value')?.set?.call(el, chosen)
    el.dispatchEvent(new Event('change', { bubbles: true }))
  } else {
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(el, value)
    el.dispatchEvent(new Event('input', { bubbles: true }))
  }
  return true
}

function Drive({ steps }: { steps: Step[] }) {
  useEffect(() => {
    const release = holdHarnessReady()
    let next = 0
    let tries = 0
    const timer = window.setInterval(() => {
      const step = steps[next]
      if (step && apply(step)) next += 1
      if (next >= steps.length || tries++ > 80) {
        window.clearInterval(timer)
        window.setTimeout(release, 200)
      }
    }, 30)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [steps])
  return null
}

const field = (name: string, value: string): Step => [`[name="${name}"]`, value]
const press = (testid: string): Step => [`[data-testid="${testid}"]`]

const CASES: [name: string, base: string, steps: Step[]][] = [
  ['org-units-404', 'org-units-list', [press('org-create'), field('code', 'OU-NEW'), field('name', 'New department'), field('legal_entity_id', '*'), field('site_id', '*'), press('org-save')]],
  ['org-units-404-gone', 'org-units', [field('name', 'Accounting and audit'), press('org-save')]],
  ['org-legal-404', 'org-legal-list', [press('org-create'), field('code', 'LE-NEW'), field('name', 'New LLP'), field('bin', '123456789012'), press('org-save')]],
  ['org-sites-404', 'org-sites-list', [press('org-create'), field('code', 'S-NEW'), field('name', 'North depot'), field('legal_entity_id', '*'), press('org-save')]],
  ['org-positions-404', 'org-positions-list', [press('org-create'), field('code', 'P-NEW'), field('name', 'Auditor'), field('org_unit_id', '*'), press('org-save')]],
  ['org-employees-404', 'org-employees-list', [press('org-create'), field('code', 'E-NEW'), field('full_name', 'Aliya Nurova'), field('org_unit_id', '*'), press('org-save')]],
  ['assets-404', 'asset-cards', [press('asset-create'), field('inventory_number', 'FA-900'), field('name', 'Cordless drill'), press('asset-save')]],
  ['locations-404', 'locations', [press('loc-create'), field('code', 'Z-NEW'), field('name', 'Cold room'), field('node_kind', 'zone'), press('loc-save')]],
  ['lots-404', 'catalog-items-lots-create', [field('create-item', '*'), field('create-code', 'LOT-NEW'), press('create-submit')]],
]

export function moduleNotInstalledScreens(screens: HarnessScreen[]): HarnessScreen[] {
  return CASES.flatMap(([name, baseName, steps]) => {
    const base = screens.find((s) => s.name === baseName)
    if (!base) return []
    return [
      {
        ...base,
        name,
        routes: [WRITE_404, ...base.routes],
        render: (ctx) => (
          <>
            {base.render(ctx)}
            {ctx.state === 'default' && <Drive steps={steps} />}
          </>
        ),
      } satisfies HarnessScreen,
    ]
  })
}
