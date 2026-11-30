/** RegisterTenantRoute — T-3403 (START-5b, the web half of P5 part 2): the element of the route
 *  `/admin/onboarding/new`.
 *
 *  The web decides by what the SERVER shows, never by a build flag. When the platform's menu carries the
 *  server-driven entry of `platform.register_tenant` (the definition v4 writes it; the seed writes v4 only when
 *  `LETFLOW_SEED_REGISTER_TENANT_V4=true`, off by default), the old URL goes to that entry: the process starts and
 *  its first task opens, exactly as a click on the entry does. The static nav item "Register Tenant" is then gone
 *  (the server-driven entry replaces it).
 *
 *  When the menu does not carry the entry (the switch is off: v3 is seeded), the page, the route and the static nav
 *  item stay exactly as they are -- nothing changes.
 *
 *  Fail safe: a menu that cannot be read (the read failed, or the caller may not start processes, so the list is
 *  never asked for) shows the old page. The page itself is NOT deleted here: a later task deletes it after the
 *  switch-on. */
import { Navigate } from 'react-router-dom'
import { REGISTER_TENANT_PROCESS, START_REQUEST, startPath } from '@/components/layout/startableNav'
import { useHasRegisterTenantEntry } from '@/hooks/useStartableEntries'
import RegisterTenantPage from './RegisterTenantPage'

export default function RegisterTenantRoute() {
  const serverDriven = useHasRegisterTenantEntry()
  if (!serverDriven) return <RegisterTenantPage />
  // The start request is the state the server-driven nav entry carries: the process starts and its first task
  // opens (T-3300). A load of the address starts nothing else.
  return <Navigate to={startPath(REGISTER_TENANT_PROCESS)} replace state={START_REQUEST} />
}
