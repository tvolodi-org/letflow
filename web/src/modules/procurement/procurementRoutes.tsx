/** procurementRoutes — BP-PROCUREMENT-14 (the list and the record) and BP-PROCUREMENT-15 (the form a requester raises a
 *  request with). Route objects of the procurement module; registry.ts wraps them in ModuleGuard.
 *
 *  The three addresses are the panes of ONE screen (the rule 2a of the design system: one record is read and
 *  written in the pane of the list, never on a page of its own): the list, the record that is open (`:id`) and
 *  the form of a new request (`new`) render the same element, so the screen stays mounted when the address
 *  changes (the list, its filter and its rows survive the click on a row). */
import type { RouteObject } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import { PROCUREMENT_REQUEST_READ, PROCUREMENT_REQUEST_WRITE } from './procurementPermissions'
import PurchaseRequestsPage from './PurchaseRequestsPage'

const page = (
  <RequirePermission permission={PROCUREMENT_REQUEST_READ}>
    <PurchaseRequestsPage />
  </RequirePermission>
)
// The form of a new request is the pane of the list (the rule 2a): the same screen, with the form open.
const form = (
  <RequirePermission permission={PROCUREMENT_REQUEST_WRITE}>
    <PurchaseRequestsPage newRequest />
  </RequirePermission>
)

export const procurementRouteObjects: RouteObject[] = [
  {
    path: 'admin/procurement/requests',
    children: [
      { index: true, element: page },
      { path: 'new', element: form },
      { path: ':id', element: page },
    ],
  },
]
