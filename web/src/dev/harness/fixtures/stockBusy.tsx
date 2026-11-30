/** Harness fixtures of the busy server on the balances screen (T-3465): the balances read waiting for its retry
 *  (skeleton rows) and refused after the last retry (the busy message with Retry). Invented data only. */
import { useEffect } from 'react'
import BalancesPage from '@/modules/stock/register/BalancesPage'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'
import { routes, withAuth } from './stockBalanceHistory'

const balances = (over: Partial<FixtureRoute>): FixtureRoute[] =>
  routes.map((r) => (r.match('/api/v1/modules/stock/balances', 'GET') ? { ...r, ...over } : r))

const busyRoutes = balances({
  reply: () => ({ status: 503, body: { type: 'problems/service-unavailable', title: 'Service Unavailable' }, headers: { 'Retry-After': '0' } }),
})

/** Holds the ready signal past the two retries (each waits only its jitter here). */
function AfterRetries() {
  useEffect(() => {
    const release = holdHarnessReady()
    const timer = window.setTimeout(release, 1500)
    return () => {
      window.clearTimeout(timer)
      release()
    }
  }, [])
  return <BalancesPage />
}

export const stockBusyScreens: HarnessScreen[] = [
  { name: 'stock-balances-retrying', routes: balances({ pending: true }), render: () => withAuth(<BalancesPage />) },
  { name: 'stock-balances-busy', routes: busyRoutes, render: () => withAuth(<AfterRetries />) },
]
