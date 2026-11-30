/** Auth provider — OIDC-based login via Keycloak, in-memory session, role-aware navigation */

import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import type { ReactNode } from 'react'
import { clearToken, setToken, tryRestoreE2eSession } from '@/api/client'
import { decodeTokenPayload, resolveDisplayName, resolveTenantSlug } from './tokenUtils'
import type { UserSession } from '@/types/api'
import { AuthContext, type AuthContextValue, type SwitchTenantOutcome } from './AuthContext'
import { getOidcManager, resetOidcManager } from './OidcManager'
import { ErrorResponse } from 'oidc-client-ts'
import type { UserManager } from 'oidc-client-ts'
import { registerRenewer, renewSession } from './sessionRenewal'
import type { RenewOutcome } from './sessionRenewal'
import { redirectToTenant } from './tenantOidcRegistry'
import { tenantsApi } from '@/api/tenants'
import { meApi } from '@/api/me'
import { canManageTenants } from './access/access'
import { resetTenantConfigCache, resolveRealmFromUrl } from './tenantConfig'
import { fetchTenantTypeForSlug } from './tenantType'
import { resolveOwnTenantDisplayName } from './tenantDisplayName'
import { isEmailFirstLoginEnabled } from './emailFirstFlag'
import { buildRedirectArgs, returnPathWithoutRealm } from './oidcRedirectArgs'

/** sessionStorage key of the one-shot "your session expired" flag (read by SessionNotice). */
const SESSION_NOTICE_KEY = 'bpm_session_notice'

/** Builds the `UserSession` that `login()` installs from a raw access token. */
export async function buildSessionFromToken(token: string): Promise<UserSession> {
  const payload = decodeTokenPayload(token)
  if (payload === null) {
    throw { status: 400, message: 'Token format is invalid.', code: 'TOKEN_DECODE_INVALID', details: undefined }
  }
  if (!payload.roles || payload.roles.length === 0) {
    throw { status: 400, message: 'Token does not contain role assignments. Contact your administrator.', code: 'TOKEN_MISSING_ROLES', details: undefined }
  }

  const tenantSlug = resolveTenantSlug(payload)
  let tenantDisplayName: string | null = null
  let tenantId: string | null = null
  // Q-1074 / GH 2431: GET /api/v1/tenants/:slug is TENANTS_MANAGE (platform-only).
  // Only a session whose /me/access (not the token) grants platform tenant management asks
  // for the record; every other session skips the call and shows the slug as its display
  // name (same rule as OidcCallbackPage). A failed access call counts as no access: the
  // AccessProvider shows its own error state.
  const access = await meApi
    .getAccessWithToken(token)
    .then(info => ({ status: 'ready' as const, info }))
    .catch(() => ({ status: 'loading' as const }))
  if (tenantSlug && canManageTenants(access)) {
    try {
      const tenant = await tenantsApi.getBySlug(tenantSlug)
      tenantDisplayName = tenant.display_name
      tenantId = tenant.tenant_id ?? null
    } catch {
      console.error('[AuthProvider] Could not resolve tenant display name', tenantSlug)
      // a failed lookup leaves tenantDisplayName null, so the slug is shown below
    }
  } else if (tenantSlug) {
    // T-2291: any other session reads its own tenant's display name from its own memberships.
    tenantDisplayName = await resolveOwnTenantDisplayName(token, tenantSlug)
  }

  // REQ-470: tenant_type comes from the public tenant-config for every session.
  const tenantType = await fetchTenantTypeForSlug(tenantSlug)

  return {
    token,
    display_name: resolveDisplayName(payload),
    loginSource: 'oidc',
    tenant_slug: tenantSlug,
    tenant_display_name: tenantDisplayName ?? tenantSlug,
    tenant_id: tenantId,
    tenant_type: tenantType,
  }
}


/** Refresh errors that mean the refresh token / SSO session is really gone. Everything
 *  else (network failure, timeout, 5xx, non-JSON body) is transient: keep the credential. */
const TERMINAL_ERRORS = new Set([
  'invalid_grant',
  'invalid_token',
  'unauthorized_client',
  'login_required',
  'interaction_required',
])
function isTerminalRenewError(err: unknown): boolean {
  return err instanceof ErrorResponse && err.error !== null && TERMINAL_ERRORS.has(err.error)
}

const RETRY_BACKOFF_MS = [5_000, 10_000, 20_000, 30_000]
const RETRY_GRACE_MS = 5 * 60_000
const WAKE_RENEW_WITHIN_S = 90

export function AuthProvider({ children }: { children: ReactNode }) {
  const [session, setSessionState] = useState<UserSession | null>(() => {
    // E2E support: restore session from sessionStorage if present (written by test runner)
    const e2e = tryRestoreE2eSession()
    if (e2e) {
      return {
        token: e2e.token,
        display_name: e2e.display_name,
        loginSource: 'oidc',
        tenant_slug: e2e.tenant_slug ?? null,
        tenant_display_name: e2e.tenant_display_name ?? null,
        tenant_id: (e2e as Record<string, unknown>).tenant_id as string | null ?? null,
        tenant_type: (e2e as Record<string, unknown>).tenant_type as 'production' | 'test' | null ?? null,
      }
    }
    return null
  })
  const isLoading = false
  const [switchingToTenantSlug, setSwitchingToTenantSlug] = useState<string | null>(null)

  /** The one attached renewal handler (see attachRenewal below). */
  const renewalRef = useRef<{ manager: UserManager; off: () => void } | null>(null)

  // React to session-expired events (API client 401 path, or a renewal that cannot
  // succeed any more). Sign out locally and redirect to the login, keeping the path.
  useEffect(() => {
    const handle = (e: Event) => {
      // A real expiry (refresh refused / replay still 401) leaves a one-shot,
      // non-secret flag that SessionNotice shows after the sign-in redirect.
      const reason = (e as CustomEvent<{ reason?: string } | undefined>).detail?.reason
      if (reason === 'refresh_failed' || reason === 'replay_unauthorized') {
        try {
          sessionStorage.setItem(SESSION_NOTICE_KEY, 'expired')
        } catch {
          /* storage unavailable: no notice */
        }
      }
      // A signed-out page renews nothing: a late answer must not put a token back.
      renewalRef.current?.off()
      renewalRef.current = null
      clearToken()
      setSessionState(null)
      // REQ-438 (design req434 D4): with the email-first flag on and NO realm
      // known, do not sign in against the default realm. Clearing the session
      // above is the whole job: ProtectedRoute (which owns router context,
      // unlike this provider that sits above the router) re-renders
      // unauthenticated, finds no realm and navigates to /login, carrying the
      // current path. With a realm stored or in the URL -- or the flag off --
      // the behaviour is unchanged: re-login into that same realm.
      if (isEmailFirstLoginEnabled() && resolveRealmFromUrl() === null) return
      void getOidcManager().then(m => {
        void m.signinRedirect(buildRedirectArgs(window.location.pathname + window.location.search))
      })
    }
    window.addEventListener('auth:session-expired', handle)
    return () => window.removeEventListener('auth:session-expired', handle)
  }, [])

  // Renew the access token before it expires. oidc-client-ts raises
  // accessTokenExpiring (60 s before expiry) for the user the callback stored in
  // the manager that issued the session's token; we renew in that handler with the
  // refresh token only (T-3410: never a hidden iframe). We deliberately do not use
  // the library's automatic renew service: it also renews on that event, which would
  // send two refresh requests per expiry. When renewal cannot succeed (no refresh
  // token, a terminal answer, or retries exhausted on an expired token) the user is
  // sent to the login through 'auth:session-expired', the only redirect path.
  const attachRenewal = useCallback((manager: UserManager) => {
    if (renewalRef.current?.manager === manager) return
    renewalRef.current?.off()
    const isActive = () => renewalRef.current?.manager === manager
    const applyUser = (newToken: string | undefined) => {
      if (!newToken || !isActive()) return
      setToken(newToken)
      setSessionState(prev => (prev ? { ...prev, token: newToken } : null))
    }
    const warn = (kind: string, err: unknown) => {
      // Never the token: only the kind and the error message.
      console.warn('[auth] silent renew failed', kind, err instanceof Error ? err.message : String(err))
    }
    // One refresh attempt, classified. Registered with sessionRenewal so the timer, the
    // wake-up triggers and the API client's 401 path share one in-flight refresh.
    const renewOnce = async (): Promise<RenewOutcome> => {
      const stored = await manager.getUser()
      // Without a refresh token there is nothing to renew with.
      if (!stored?.refresh_token) return { kind: 'terminal' }
      try {
        const token = (await manager.signinSilent())?.access_token
        if (!token || !isActive()) return { kind: 'transient' }
        applyUser(token)
        return { kind: 'ok', token }
      } catch (err) {
        if (!isTerminalRenewError(err)) {
          // Transient: the stored refresh token is NOT touched.
          warn('transient', err)
          return { kind: 'transient' }
        }
        warn('terminal', err)
        return { kind: 'terminal' }
      }
    }
    const unregister = registerRenewer(renewOnce)

    // oidc-client-ts re-arms its expiring timer on every manager.getUser() (1 s when the
    // token is already inside the 60 s window), so the event can fire every second while
    // a renewal is failing. One retry cycle at a time owns the backoff.
    let retryTimer: ReturnType<typeof setTimeout> | null = null
    let cycleActive = false
    // Fail safe: never leave a half-signed-in screen behind.
    const sendToLogin = () => {
      window.dispatchEvent(new CustomEvent('auth:session-expired', { detail: { reason: 'refresh_failed' } }))
    }
    const renewWithRetry = async (attempt: number): Promise<void> => {
      const outcome = await renewSession()
      // Not active: signed out meanwhile (logout, or the API client's 401 path).
      if (outcome.kind === 'ok' || !isActive()) {
        cycleActive = false
        return
      }
      if (outcome.kind === 'terminal') {
        cycleActive = false
        sendToLogin()
        return
      }
      const user = await manager.getUser()
      const expiresAtMs = (user?.expires_at ?? 0) * 1000
      // Give up only after the whole backoff ladder, so one failure right after a
      // wake-up (network not back yet) does not navigate away.
      if (attempt >= RETRY_BACKOFF_MS.length && Date.now() > expiresAtMs + RETRY_GRACE_MS) {
        cycleActive = false
        // Offline there is no login to go to: the 'online' wake-up starts a new cycle.
        if (navigator.onLine) sendToLogin()
        return
      }
      retryTimer = setTimeout(
        () => void renewWithRetry(attempt + 1).catch(() => { cycleActive = false }),
        RETRY_BACKOFF_MS[Math.min(attempt, RETRY_BACKOFF_MS.length - 1)],
      )
    }
    const startCycle = (force: boolean) => {
      if (cycleActive && !force) return
      if (retryTimer) clearTimeout(retryTimer)
      retryTimer = null
      cycleActive = true
      void renewWithRetry(0).catch(() => { cycleActive = false })
    }
    const onExpiring = () => startCycle(false)
    // Sleep / background tab: timers run late, so renew when the page wakes up and the
    // token is close to (or past) its end of life.
    const onWake = () => {
      if (document.visibilityState === 'hidden' || !isActive()) return
      void manager
        .getUser()
        .then(user => {
          if (!user || !isActive()) return
          if ((user.expires_at ?? 0) - Date.now() / 1000 < WAKE_RENEW_WITHIN_S) startCycle(true)
        })
        .catch(() => {})
    }
    manager.events.addAccessTokenExpiring(onExpiring)
    document.addEventListener('visibilitychange', onWake)
    window.addEventListener('online', onWake)
    window.addEventListener('focus', onWake)
    renewalRef.current = {
      manager,
      off: () => {
        manager.events.removeAccessTokenExpiring(onExpiring)
        document.removeEventListener('visibilitychange', onWake)
        window.removeEventListener('online', onWake)
        window.removeEventListener('focus', onWake)
        if (retryTimer) clearTimeout(retryTimer)
        unregister()
      },
    }
  }, [])

  useEffect(() => {
    let cancelled = false
    void getOidcManager().then(m => {
      if (!cancelled && !renewalRef.current) attachRenewal(m)
    })
    return () => {
      cancelled = true
      renewalRef.current?.off()
      renewalRef.current = null
    }
  }, [attachRenewal])

  const login = useCallback(async (token: string) => {
    const newSession = await buildSessionFromToken(token)
    setToken(token)
    setSessionState(newSession)
  }, [])

  const logout = useCallback(() => {
    // Take the manager BEFORE the reset: signout must use the session's own manager.
    const managerPromise = getOidcManager()
    renewalRef.current?.off()
    renewalRef.current = null
    clearToken()
    setSessionState(null)
    // Security: clear same-tab tenant-selection residue (bpm_realm_slug in
    // sessionStorage, plus the in-memory TenantConfig cache) so the next
    // person to sign in on this browser tab resolves tenant-config fresh
    // from the URL/hostname rather than inheriting this session's company.
    // See tenantConfig.ts's resetTenantConfigCache moduledoc.
    resetTenantConfigCache()
    resetOidcManager()
    void managerPromise.then(m => m.signoutRedirect())
  }, [])

  const setSession = useCallback((s: UserSession) => {
    setSessionState(s)
  }, [])

  /**
   * Tenant switch (T-3410): a full-page sign-in redirect to the target tenant's
   * realm that comes back to the current path. Nothing of the current tenant (token,
   * query cache, component state) survives the page load. If the redirect cannot
   * start, the current session stays as it is.
   *
   * `switchingToTenantSlug` is set only once the redirect is about to start, so a
   * config failure keeps `TenantSwitcher` mounted and able to show its error.
   */
  const switchTenant = useCallback(async (targetSlug: string): Promise<SwitchTenantOutcome> => {
    try {
      await redirectToTenant(targetSlug, returnPathWithoutRealm(), () =>
        setSwitchingToTenantSlug(targetSlug),
      )
      return 'ok'
    } catch {
      return 'error'
    } finally {
      setSwitchingToTenantSlug(null)
    }
  }, [])

  const value: AuthContextValue = useMemo(
    () => ({
      session,
      isAuthenticated: session !== null,
      isLoading,
      loginSource: session?.loginSource ?? null,
      login,
      logout,
      setSession,
      switchTenant,
      switchingToTenantSlug,
    }),
    [session, isLoading, login, logout, setSession, switchTenant, switchingToTenantSlug],
  )

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}
