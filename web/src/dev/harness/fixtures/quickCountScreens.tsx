/** REQ-855 harness screens: quick count screen states for screenshots. */
import { useEffect } from 'react'
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { QuickCountPageHarness } from '@/modules/stock/quickCount/QuickCountPage'
import type { UserSession } from '@/types/api'
import type { EntityRecord } from '@/types/api'
import type { FixtureRoute, HarnessScreen } from '../types'

const rec = (id: string, type: string, fields: Record<string, unknown>): EntityRecord => ({
  record_id: id,
  entity_type: type,
  field_values: { active: true, ...fields },
  deleted: false,
  entity_def_version: '1',
  last_event_global_seq: 1,
})

const MASTERS: Record<string, EntityRecord[]> = {
  catalog_item: [
    rec('i1', 'catalog_item', { code: 'GLV-L', name: 'Safety gloves (L)', base_uom_id: 'm1', tracking_policy: 'none' }),
    rec('i2', 'catalog_item', { code: 'BOX-A4', name: 'Cardboard box A4', base_uom_id: 'm1', tracking_policy: 'lot' }),
  ],
  location_node: [
    rec('l1', 'location_node', { code: 'WH-A', name: 'Warehouse A' }),
    rec('l2', 'location_node', { code: 'DOCK-1', name: 'Receiving dock', parent_id: 'l1' }),
  ],
  org_unit: [rec('u1', 'org_unit', { code: 'PRC', name: 'Procurement' })],
  catalog_lot: [
    rec('lot1', 'catalog_lot', { code: 'LOT-2026-001', item_id: 'i2' }),
    rec('lot2', 'catalog_lot', { code: 'LOT-2026-002', item_id: 'i2' }),
  ],
  org_employee: [rec('e1', 'org_employee', { code: 'EMP-1', full_name: 'Aigul B.' })],
  catalog_uom: [rec('m1', 'catalog_uom', { name: 'pcs' })],
}

const DOC_ID = 'qct-harness-1'
const TASK_ID = 'task-harness-1'

const quickCountDoc = {
  id: DOC_ID, kind: 'quick_count', state: 'issued', number: 'QCT-2026-000042',
  org_unit_id: 'u1', location_id: 'l1', responsible_id: null, counterparty_id: null,
  event_time: '2026-11-18T02:00:00Z',
  reason_code: 'recount',
  reason_text: null,
  lines: [{ line_no: 1, catalog_item_id: 'i1', catalog_uom_id: 'm1', catalog_lot_id: null, quantity: '7', book_quantity: '10', counted_quantity: '7', difference: '-3' }],
  posted_at: null, posted_by: null, reversed_at: null, reversed_by: null, posting_check: null,
}

/** REQ-854: a quick count whose counted quantity equals the book posts nothing and reads `confirmed`. */
const confirmedDoc = {
  ...quickCountDoc,
  state: 'confirmed',
  lines: [{ ...quickCountDoc.lines[0], quantity: '10', counted_quantity: '10', difference: '0' }],
}

const baseTask = {
  id: TASK_ID, instance_id: DOC_ID, token_id: 't1', node_id: 'approve', node_name: 'Approve',
  status: 'PENDING', assignee_type: 'USER', assignee_ref: 'u1', created_at: '2026-11-18T02:00:00Z',
}

function entitiesRoute(): FixtureRoute {
  return {
    match: (p, m) => p === '/api/v1/entities/query' && m === 'POST',
    reply: (_s, _p, body) => {
      const b = (body ?? {}) as { entity_type?: string; filters?: { field: string; op: string; value?: unknown }[] }
      const ids = b.filters?.find((f) => f.field === 'record_id')?.value
      const itemId = b.filters?.find((f) => f.field === 'item_id')?.value
      let items = MASTERS[b.entity_type ?? ''] ?? []
      if (Array.isArray(ids)) items = items.filter((r) => ids.includes(r.record_id))
      if (itemId) items = items.filter((r) => r.field_values['item_id'] === itemId)
      return { status: 200, body: { items, next_cursor: null } }
    },
  }
}

// The fixture router sees no query string, so the screen's slot (item, lot) is given here.
function balanceRoute(quantity: string, sku = 'i1', lot: string | null = null, responsible: string | null = null): FixtureRoute {
  return {
    match: (p, m) => p === '/api/v1/modules/stock/balances' && m === 'GET',
    reply: () => ({
      status: 200,
      body: { rows: [{ sku, location: 'l1', org_unit: 'u1', responsible, lot, unit_ref: 'm1', quantity }], next_cursor: null },
    }),
  }
}

function balanceLoadingRoute(): FixtureRoute {
  return {
    match: (p, m) => p === '/api/v1/modules/stock/balances' && m === 'GET',
    pending: true,
    reply: () => ({ status: 200, body: { rows: [], next_cursor: null } }),
  }
}

function balanceErrorRoute(): FixtureRoute {
  return {
    match: (p, m) => p === '/api/v1/modules/stock/balances' && m === 'GET',
    reply: () => ({ status: 500, body: { type: 'about:blank', title: 'Internal error', status: 500 } }),
  }
}

function taskDetailRoute(selfApprovalAllowed: boolean): FixtureRoute {
  return {
    match: (p, m) => p === `/api/v1/tasks/${TASK_ID}` && m === 'GET',
    reply: () => ({ status: 200, body: { ...baseTask, self_approval_allowed: selfApprovalAllowed } }),
  }
}

function tasksListRoute(items: unknown[] = [baseTask]): FixtureRoute {
  return {
    match: (p, m) => p === '/api/v1/tasks' && m === 'GET',
    reply: () => ({ status: 200, body: { items, next_cursor: null } }),
  }
}

const HARNESS_SESSION = {
  session: { token: 'harness', tenant_id: 'harness-tenant', tenant_slug: 'demo', display_name: 'Aigerim S.', tenant_display_name: 'Demo Holding', tenant_type: 'production' } as unknown as UserSession,
  isAuthenticated: true,
  isLoading: false,
  loginSource: null,
  login: () => {},
  logout: () => {},
  setSession: () => {},
} as unknown as AuthContextValue

const QC_ACCESS = {
  status: 'ready' as const,
  info: { roles: [], platform_tenant: false, permissions: ['StockQuickCount', 'StockRead'] },
}

function withQCAuth(element: React.ReactElement) {
  return (
    <AuthContext.Provider value={HARNESS_SESSION}>
      <AccessStateProvider state={QC_ACCESS}>
        {element}
      </AccessStateProvider>
    </AuthContext.Provider>
  )
}

// Pre-filled form values for states that need item/location/org selected
const FILLED_FORM = {
  itemId: 'i1',
  locationId: 'l1',
  orgUnitId: 'u1',
  lotId: '',
  countedQuantity: '7',
  reasonCode: 'recount',
  reasonText: '',
}

// Form with lot-tracked item selected
const LOT_FORM = {
  itemId: 'i2',
  locationId: 'l1',
  orgUnitId: 'u1',
  lotId: 'lot1',
  countedQuantity: '5',
  reasonCode: 'recount',
  reasonText: '',
}

function tasksListLoadingRoute(): FixtureRoute {
  return {
    match: (p, m) => p === '/api/v1/tasks' && m === 'GET',
    pending: true,
    reply: () => ({ status: 200, body: { items: [], next_cursor: null } }),
  }
}

function tasksListErrorRoute(): FixtureRoute {
  return {
    match: (p, m) => p === '/api/v1/tasks' && m === 'GET',
    reply: () => ({ status: 500, body: { type: 'about:blank', title: 'Internal error', status: 500 } }),
  }
}

/** REQ-968: opens the list of a picker the way a person does, by its focus (the screenshot tool cannot click). */
function OpenPicker({ name }: { name: string }) {
  useEffect(() => {
    let frame = 0
    let tries = 0
    const tick = () => {
      const input = document.querySelector<HTMLInputElement>(`[data-testid="qc-field-${name}-input"]`)
      // The options of the picker have arrived when the chosen name stands in the field.
      if (input && input.value !== '') {
        input.focus()
        input.click()
        return
      }
      if (tries++ < 600) frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [name])
  return null
}

export const quickCountScreens: HarnessScreen[] = [
  // REQ-968: the list of the place picker open (the parents of a place stand on a second line).
  {
    name: 'stock-quick-count-picker-place',
    routes: [entitiesRoute(), balanceRoute('10')],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<><QuickCountPageHarness initialForm={FILLED_FORM} /><OpenPicker name="location" /></>),
  },
  // REQ-968: the required place and department are empty after a submit.
  {
    name: 'stock-quick-count-picker-required',
    routes: [entitiesRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness
      initialForm={{ ...FILLED_FORM, locationId: '', orgUnitId: '' }}
      initialFieldErrors={{ locationId: 'stock.qc.error.field_required', orgUnitId: 'stock.qc.error.field_required' }}
    />),
  },
  {
    name: 'stock-quick-count-responsible',
    routes: [entitiesRoute(), balanceRoute('96.500000000', 'i1', null, 'e1')],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialForm={{ ...FILLED_FORM, responsibleId: 'e1', countedQuantity: '97.5' }} />),
  },

  {
    name: 'stock-quick-count-upgrade-required',
    routes: [entitiesRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialSubmitError={{ reason: 'definition_not_active' }} />),
  },
  // 1. Empty form (default state, no selections)
  {
    name: 'stock-quick-count-empty',
    routes: [entitiesRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness />),
  },
  // 2. Filled form with item/location/org selected and balance shown
  {
    name: 'stock-quick-count-filled',
    routes: [entitiesRoute(), balanceRoute('10')],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialForm={FILLED_FORM} />),
  },
  // 3. Filled form with balance loading (QueryStateBoundary loading skeleton)
  {
    name: 'stock-quick-count-balance-loading',
    routes: [entitiesRoute(), balanceLoadingRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialForm={FILLED_FORM} />),
  },
  // 4. Filled form with balance load error (QueryStateBoundary error state)
  {
    name: 'stock-quick-count-balance-error',
    routes: [entitiesRoute(), balanceErrorRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialForm={FILLED_FORM} />),
  },
  // 5. Lot-tracked item: Lot select visible
  {
    name: 'stock-quick-count-lot',
    routes: [entitiesRoute(), balanceRoute('5', 'i2', 'lot1')],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialForm={LOT_FORM} />),
  },
  // 6. Reason 'other' with the reason text area visible
  {
    name: 'stock-quick-count-other',
    routes: [entitiesRoute(), balanceRoute('10')],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialForm={{ ...FILLED_FORM, reasonCode: 'other', reasonText: 'Found during annual audit.' }} />),
  },
  // 7. Validation errors: required fields empty + invalid quantity
  {
    name: 'stock-quick-count-validation',
    routes: [entitiesRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness
      initialForm={{ ...FILLED_FORM, itemId: '', countedQuantity: '-1' }}
      initialFieldErrors={{ itemId: 'stock.qc.error.field_required', countedQuantity: 'stock.qc.err.quantity_negative' }}
    />),
  },
  // 8. Result after successful submit (four-eyes on = Approve button shown)
  {
    name: 'stock-quick-count-result',
    routes: [entitiesRoute(), tasksListRoute(), taskDetailRoute(true)],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialResult={quickCountDoc} />),
  },
  // 9. Approve error: result shown with approve-error banner
  {
    name: 'stock-quick-count-approve-error',
    routes: [entitiesRoute(), tasksListRoute(), taskDetailRoute(true)],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness
      initialResult={quickCountDoc}
      initialApproveError="stock.qc.error.approve_failed"
    />),
  },
  // 10. Post-approval: "New count" button shown (approve already done, toast fired)
  {
    name: 'stock-quick-count-approved',
    routes: [entitiesRoute(), tasksListRoute(), taskDetailRoute(true)],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialResult={quickCountDoc} initialApproved={true} />),
  },
  // 11. Refusal: count_in_progress error shown as banner
  {
    name: 'stock-quick-count-refusal',
    routes: [entitiesRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialSubmitError={{ reason: 'count_in_progress', heldBy: 'QCT-2026-000001' }} />),
  },
  // 12. Four-eyes hint: result shown but self_approval_allowed = false
  {
    name: 'stock-quick-count-four-eyes',
    routes: [entitiesRoute(), tasksListRoute(), taskDetailRoute(false)],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialResult={quickCountDoc} />),
  },
  // 13. Result with tasks query loading (QueryStateBoundary loading state)
  {
    name: 'stock-quick-count-result-task-loading',
    routes: [entitiesRoute(), tasksListLoadingRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialResult={quickCountDoc} />),
  },
  // 14. Result with tasks query error (QueryStateBoundary error state)
  {
    name: 'stock-quick-count-result-task-error',
    routes: [entitiesRoute(), tasksListErrorRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialResult={quickCountDoc} />),
  },
  // 15. Result with no pending approve task found (tasks list answers empty): the approval hint and My Tasks link
  {
    name: 'stock-quick-count-result-no-task',
    routes: [entitiesRoute(), tasksListRoute([])],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialResult={quickCountDoc} />),
  },
  // 16. Refusal: unknown_kind shown as its own banner message
  {
    name: 'stock-quick-count-refusal-unknown-kind',
    routes: [entitiesRoute()],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialSubmitError={{ reason: 'unknown_kind' }} />),
  },
  // 17. Result of a count equal to the book (difference 0): the server derives state 'confirmed', no approval
  {
    name: 'stock-quick-count-result-confirmed',
    routes: [entitiesRoute(), tasksListRoute([])],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialResult={confirmedDoc} />),
  },
  // 20. GH 4874: the header has no location, only the line carries it; the panel must show the chosen place
  {
    name: 'stock-quick-count-result-line-location',
    routes: [entitiesRoute(), tasksListRoute(), taskDetailRoute(true)],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness
      initialForm={FILLED_FORM}
      initialResult={{ ...quickCountDoc, location_id: null, lines: [{ ...quickCountDoc.lines[0], location_id: 'l1' }] }}
    />),
  },
  // 18. Refusal: balance_in_other_rows (GH 4872), filled form so the banner sits under real fields
  {
    name: 'stock-quick-count-refusal-other-rows',
    routes: [entitiesRoute(), balanceRoute('96.500000000')],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialForm={FILLED_FORM} initialSubmitError={{ reason: 'balance_in_other_rows' }} />),
  },
  // 19. Generic refusal (a reason the screen does not know): the "could not be submitted" banner, for comparison
  {
    name: 'stock-quick-count-refusal-generic',
    routes: [entitiesRoute(), balanceRoute('96.500000000')],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness initialForm={FILLED_FORM} initialSubmitError={{ reason: 'not_a_known_reason' }} />),
  },
  // 21. GH 5327: ids the loaded lists do not know: the panel says "Unknown", never prints the id
  {
    name: 'stock-quick-count-result-unknown-names',
    routes: [entitiesRoute(), tasksListRoute(), taskDetailRoute(true)],
    initialPath: '/admin/stock/quick-count',
    routePattern: '/admin/stock/quick-count',
    render: () => withQCAuth(<QuickCountPageHarness
      initialResult={{
        ...quickCountDoc,
        org_unit_id: 'ghost-org-0000',
        location_id: 'ghost-loc-0000',
        lines: [{ ...quickCountDoc.lines[0], catalog_item_id: 'ghost-item-0000', catalog_lot_id: 'ghost-lot-0000' }],
      }}
    />),
  },
]
