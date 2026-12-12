/** Harness fixtures of the Tenants screen (SR-12, T-4478): the list of the tenants with the status filter and the
 *  sortable column headers, the same list sorted by a column (the arrow of the direction), the same list with a
 *  status chosen in the filter, and the empty list. Invented data only (D-261). Own file (one registry line).
 *
 *  The filter and the sort are read from the address bar, so the screens that show a chosen filter or a chosen
 *  sort carry them in `initialPath`: the harness renders the screen under that location, and the page reads the
 *  query of it. */
import type { ReactElement } from 'react'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import TenantsPage from '@/pages/admin/tenants/TenantsPage'
import type { Tenant } from '@/api/tenants'
import type { FixtureRoute, HarnessLang, HarnessScreen } from '../types'

/** Four invented tenants of a platform (D-261): two active, one inactive, one of the test kind. */
const TENANTS: Tenant[] = [
  {
    slug: 'known-co',
    display_name: 'Known Co',
    idp_realm_id: 'known-co-realm',
    status: 'active',
    inserted_at: '2026-02-11T09:00:00Z',
    tenant_type: 'production',
  },
  {
    slug: 'nordic-co',
    display_name: 'Nordic Company',
    idp_realm_id: 'nordic-co-realm',
    status: 'active',
    inserted_at: '2026-03-04T09:00:00Z',
    tenant_type: 'production',
  },
  {
    slug: 'quiet-co',
    display_name: 'Quiet Co',
    idp_realm_id: 'quiet-co-realm',
    status: 'inactive',
    inserted_at: '2026-01-19T09:00:00Z',
    tenant_type: 'production',
  },
  {
    slug: 'trial-co',
    display_name: 'Trial Co',
    idp_realm_id: 'trial-co-realm',
    status: 'active',
    inserted_at: '2026-04-22T09:00:00Z',
    tenant_type: 'test',
  },
]

const listRoute = (items: Tenant[]): FixtureRoute => ({
  match: (path, method) => path === '/api/v1/tenants' && method === 'GET',
  reply: () => ({
    status: 200,
    body: {
      items,
      next_cursor: null,
      count: items.length,
      applied: { status: null, sort: null, direction: null },
    },
  }),
})

const page = (lang: HarnessLang): ReactElement => (
  <AccessStateProvider state={accessState('platformAdmin')}>
    <TenantsPage locale={lang} />
  </AccessStateProvider>
)

export const tenantsPageScreens: HarnessScreen[] = [
  {
    name: 'tenants-list',
    initialPath: '/admin/tenants',
    routes: [listRoute(TENANTS)],
    render: ({ lang }) => page(lang),
  },
  {
    // The list sorted by the display name, descending: the header shows the direction.
    name: 'tenants-list-sorted',
    initialPath: '/admin/tenants?sort=display_name&direction=desc',
    routes: [listRoute([...TENANTS].reverse())],
    render: ({ lang }) => page(lang),
  },
  {
    // The list with the status filter on "inactive": the filter shows its choice.
    name: 'tenants-list-filtered',
    initialPath: '/admin/tenants?status=inactive',
    routes: [listRoute(TENANTS.filter((t) => t.status === 'inactive'))],
    render: ({ lang }) => page(lang),
  },
  {
    name: 'tenants-list-empty',
    initialPath: '/admin/tenants',
    routes: [listRoute([])],
    render: ({ lang }) => page(lang),
  },
]
