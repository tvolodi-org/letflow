/** REQ-958: the first-steps checklist of the home screen. Nine master records a new company creates first, in the
 *  order of the setup; the done-state of each is one POST /entities/query (active, not deleted, page_size 1) of its
 *  own type. A step of a module the company has not installed is not drawn (its type would answer an empty
 *  envelope, which reads as "not done"). A step is done, not done or unknown (loading or a failed read); only a
 *  step that was read as not done can be the next one, and the optional step (the position) never is. */
import { useState } from 'react'
import { useQueries } from '@tanstack/react-query'
import { Link } from 'react-router-dom'
import { Button } from '@/components/ui/Button'
import { P, useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { entitiesApi } from '@/api/entities'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { EntityQueryFilterClause } from '@/types/api'
import { firstStepsMessages, type FirstStepsMessages } from './firstStepsMessages'

type StepWords = Exclude<keyof FirstStepsMessages, 'title' | 'done' | 'next' | 'notDone' | 'unknown' | 'adminOnly' | 'optional' | 'hide' | 'show' | 'goal' | 'collapsed'>

interface Step {
  type: string
  module: string
  route: string
  /** Every atom listed is needed to create the record. */
  needs: string[]
  label: StepWords
  optional?: boolean
}

/** The order of the table of REQ-958. */
export const FIRST_STEPS: readonly Step[] = [
  { type: 'org_legal_entity', module: 'org', route: '/admin/org/legal-entities', needs: ['OrgStructureWrite'], label: 'stepLegalEntity' },
  { type: 'org_site', module: 'org', route: '/admin/org/sites', needs: ['OrgStructureWrite'], label: 'stepSite' },
  { type: 'org_unit', module: 'org', route: '/admin/org/units', needs: ['OrgStructureWrite'], label: 'stepUnit' },
  { type: 'org_position', module: 'org', route: '/admin/org/positions', needs: ['OrgEmployeesWrite'], label: 'stepPosition', optional: true },
  { type: 'org_employee', module: 'org', route: '/admin/org/employees', needs: ['OrgEmployeesWrite'], label: 'stepEmployee' },
  { type: 'location_node', module: 'locations', route: '/admin/locations', needs: ['LocationsWrite'], label: 'stepLocation' },
  { type: 'location_org_unit_link', module: 'locations', route: '/admin/locations/links', needs: ['LocationsWrite'], label: 'stepLink' },
  { type: 'catalog_uom', module: 'catalog_items', route: '/admin/import', needs: [P.EntitiesRecordsImport, 'CatalogLotsWrite'], label: 'stepUom' },
  { type: 'catalog_item', module: 'catalog_items', route: '/admin/import', needs: [P.EntitiesRecordsImport, 'CatalogLotsWrite'], label: 'stepItem' },
]

/** The filters the list screens of the types use. */
const ACTIVE_TRUE: EntityQueryFilterClause = { field: 'active', op: 'eq', value: true }
const DELETED_FALSE: EntityQueryFilterClause = { field: 'deleted', op: 'eq', value: false }

const GOAL_ROUTE = '/admin/stock/documents/new'
const STORAGE_PREFIX = 'letflow.firstStepsHidden.'

type StepState = 'done' | 'notDone' | 'unknown'

function loadHidden(userKey: string): boolean {
  try {
    return window.sessionStorage.getItem(STORAGE_PREFIX + userKey) === '1'
  } catch {
    return false
  }
}

function saveHidden(userKey: string, hidden: boolean): void {
  try {
    if (hidden) window.sessionStorage.setItem(STORAGE_PREFIX + userKey, '1')
    else window.sessionStorage.removeItem(STORAGE_PREFIX + userKey)
  } catch {
    // storage refused (private mode): the choice lasts for this page load only
  }
}

const STATE_GLYPH: Record<StepState | 'next', string> = { done: '✓', notDone: '○', unknown: '?', next: '→' }

export function FirstStepsChecklist(): JSX.Element | null {
  const t = firstStepsMessages[useUiLocale()]
  const access = useAccess()
  const { session } = useAuth()
  const userKey = `${session?.tenant_slug ?? ''}.${session?.display_name ?? ''}`
  const tenantKeys = useTenantScopedQueryKeys()
  const { data: installed } = useInstalledModules()
  const [hidden, setHidden] = useState(() => loadHidden(userKey))
  const [expanded, setExpanded] = useState(false)

  const modules = installed ? installed.map((m) => m.module_id) : []
  const steps = FIRST_STEPS.filter((s) => modules.includes(s.module))
  const stockInstalled = modules.includes('stock')
  const ready = access.isReady
  const can = (p: string) => ready && access.can(p)
  const canSee = ready && (FIRST_STEPS.some((s) => s.needs.every(can)) || (stockInstalled && can('StockRead')))

  const reads = useQueries({
    queries: steps.map((s) => ({
      queryKey: tenantKeys.entities.records(s.type, { page_size: 1, filters: [ACTIVE_TRUE, DELETED_FALSE] }),
      queryFn: () => entitiesApi.queryRecords(s.type, { filters: [ACTIVE_TRUE, DELETED_FALSE], page_size: 1 }),
      enabled: canSee,
    })),
  })

  if (!canSee || steps.length === 0) return null

  const states: StepState[] = reads.map((q) =>
    q.status === 'success' ? (q.data.items.length > 0 ? 'done' : 'notDone') : 'unknown',
  )
  const firstOpen = steps.findIndex((s, i) => !s.optional && states[i] !== 'done')
  const nextIndex = firstOpen >= 0 && states[firstOpen] === 'notDone' ? firstOpen : -1
  const allRequiredDone = firstOpen < 0

  const hide = () => {
    saveHidden(userKey, true)
    setHidden(true)
  }
  const reveal = () => {
    saveHidden(userKey, false)
    setHidden(false)
    setExpanded(true)
  }

  if (hidden) {
    return (
      <div data-testid="first-steps-hidden" style={{ marginBottom: '1.5rem' }}>
        <Button variant="ghost" size="sm" onClick={reveal} data-testid="first-steps-show">
          {t.title}: {t.show}
        </Button>
      </div>
    )
  }

  const boxStyle = {
    marginBottom: '1.5rem',
    padding: '1rem 1.25rem',
    background: 'var(--surface-card)',
    border: '1px solid var(--border-default)',
    borderRadius: '8px',
  } as const

  if (allRequiredDone && !expanded) {
    return (
      <div data-testid="first-steps-collapsed" style={{ ...boxStyle, display: 'flex', gap: '.75rem', alignItems: 'center', flexWrap: 'wrap' }}>
        <span>
          {t.collapsed}
          {stockInstalled && can('StockRead') && (
            <>
              {' '}
              <Link to={GOAL_ROUTE} data-testid="first-steps-goal-link">{t.goal}</Link>
            </>
          )}
        </span>
        <Button variant="ghost" size="sm" onClick={() => setExpanded(true)} data-testid="first-steps-open">
          {t.show}
        </Button>
      </div>
    )
  }

  return (
    <section data-testid="first-steps-checklist" aria-label={t.title} style={boxStyle}>
      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: '.5rem' }}>
        <h2 style={{ fontSize: '1.125rem', fontWeight: 600, margin: 0 }}>{t.title}</h2>
        <Button variant="ghost" size="sm" onClick={hide} data-testid="first-steps-hide">
          {t.hide}
        </Button>
      </div>
      <ol style={{ listStyle: 'none', margin: 0, padding: 0 }}>
        {steps.map((s, i) => {
          const isNext = i === nextIndex
          const state = states[i] as StepState
          const canCreate = s.needs.every(can)
          const stateWord = state === 'done' ? t.done : state === 'unknown' ? t.unknown : isNext ? t.next : t.notDone
          const glyph = STATE_GLYPH[isNext ? 'next' : state]
          return (
            <li
              key={s.type}
              data-testid={`first-steps-step-${s.type}`}
              data-state={state}
              data-next={isNext ? 'true' : 'false'}
              style={{ display: 'flex', gap: '.5rem', alignItems: 'baseline', flexWrap: 'wrap', padding: '.25rem 0' }}
            >
              <span aria-hidden="true">{glyph}</span>
              {canCreate && state !== 'unknown' ? (
                <Link to={s.route} data-testid={`first-steps-link-${s.type}`}>{t[s.label]}</Link>
              ) : (
                <span>{t[s.label]}</span>
              )}
              {s.optional && <span data-testid={`first-steps-optional-${s.type}`}>({t.optional})</span>}
              <span style={{ color: 'var(--text-secondary)', fontSize: '.875rem' }}>{stateWord}</span>
              {!canCreate && state !== 'done' && (
                <span style={{ color: 'var(--text-secondary)', fontSize: '.875rem' }}>{t.adminOnly}</span>
              )}
            </li>
          )
        })}
      </ol>
      {stockInstalled && (
        <p data-testid="first-steps-goal" style={{ margin: '.75rem 0 0' }}>
          {can('StockRead') ? <Link to={GOAL_ROUTE} data-testid="first-steps-goal-link">{t.goal}</Link> : t.goal}
        </p>
      )}
    </section>
  )
}
