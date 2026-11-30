/** REQ-384 §7.3.2/§7.3.3 — wraps the authenticated shell.
 *
 *  1. While `switchingToTenantSlug` is set (the redirect to another tenant's realm
 *     is in flight, T-3410), `TenantSwitchTransitionScreen` covers the shell. The
 *     shell stays mounted under it, so `TenantSwitcher` can still show an error if
 *     the redirect does not start. No tenant-B data can render here: the session
 *     only changes through the page load that follows.
 *  2. `<ErrorBoundary key={session?.tenant_id}>` — a changed `key` unmounts and
 *     remounts the subtree, so no component-local state can outlive a tenant change.
 *
 *  T-1950: a crash shows the localised `ShellCrashPanel` (with "Report this problem"), passed as the boundary's `fallback`.
 */
import { useAuth } from '@/auth/AuthContext'
import { TenantSwitchTransitionScreen } from '@/auth/TenantSwitchTransitionScreen'
import { AppShell } from './AppShell'
import { ErrorBoundary } from './ErrorBoundary'
import { ShellCrashPanel } from './ShellCrashPanel'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'

export function AuthenticatedShellRoot(): JSX.Element {
  const { session, switchingToTenantSlug } = useAuth()

  return (
    <>
      <ErrorBoundary key={session?.tenant_id ?? 'anonymous'} fallback={(error, reset) => <ShellCrashPanel error={error} reset={reset} />}>
        <LayoutPrefsProvider>
          <AppShell />
        </LayoutPrefsProvider>
      </ErrorBoundary>
      {switchingToTenantSlug && <TenantSwitchTransitionScreen targetSlug={switchingToTenantSlug} />}
    </>
  )
}
