/** OIDC Callback Page — processes the authorization code callback from Keycloak */

import { useEffect, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { getOidcManager } from '@/auth/OidcManager'
import { useAuth } from '@/auth/AuthContext'
import { setToken } from '@/api/client'
import { decodeTokenPayload, resolveDisplayName, resolveTenantSlug } from '@/auth/tokenUtils'
import { clearRealmSlug, resolveRealmFromUrl } from '@/auth/tenantConfig'
import { CompanyNotFound } from '@/auth/CompanyNotFound'
import { fetchTenantTypeForSlug } from '@/auth/tenantType'
import { tenantsApi } from '@/api/tenants'
import { meApi } from '@/api/me'
import { resolveOwnTenantDisplayName } from '@/auth/tenantDisplayName'
import { canManageTenants } from '@/auth/access'
import { isSafeRestorePath } from '@/auth/safeRestorePath'
import { usePublicPageText } from './publicPagesMessages'

/**
 * Module-level guard: prevent double-invocation of signinRedirectCallback().
 *
 * In development, React StrictMode fires useEffect twice (mount → unmount → remount).
 * An PKCE authorization code is single-use — the second call would receive
 * "Code not valid" from Keycloak and erroneously trigger a re-login attempt.
 *
 * This flag is set before the async call begins. Because it lives at module scope it
 * survives the StrictMode remount. It is reset to false on each full page load (the
 * module is re-imported when Keycloak redirects back to /auth/callback).
 */
let _callbackStarted = false

export default function OidcCallbackPage() {
  const t = usePublicPageText()
  const { setSession } = useAuth()
  const navigate = useNavigate()
  const [refused, setRefused] = useState(false)

  useEffect(() => {
    if (_callbackStarted) return
    _callbackStarted = true

    void (async () => {
      try {
        const m = await getOidcManager()
        const user = await m.signinRedirectCallback()
        const token = user.access_token
        const payload = decodeTokenPayload(token)
        if (!payload || !payload.roles || payload.roles.length === 0) {
          // Invalid token — redirect to root which triggers Keycloak login
          window.location.replace('/')
          return
        }
        setToken(token)
        // GH 4732: on a bare host (no ?realm=, nothing remembered) the token's own claims name
        // the tenant; without this the session had no slug and the shell read 'Unknown workspace'.
        const realmSlug =
          resolveRealmFromUrl() ?? sessionStorage.getItem('bpm_realm_slug') ?? resolveTenantSlug(payload)
        let tenantDisplayName: string | null = null
        let tenantId: string | null = null
        // Q-1074 / GH 2431: GET /api/v1/tenants/:slug is TENANTS_MANAGE (platform-only).
        // Only a login whose /me/access (never the token's role claims) grants platform
        // tenant management asks for the record; every other login skips the call and shows
        // the slug as its display name. A failed access call counts as no access.
        const access = await meApi
          .getAccessWithToken(token)
          .then(info => ({ status: 'ready' as const, info }))
          .catch(() => ({ status: 'loading' as const }))
        const isPlatformAdmin = canManageTenants(access)
        if (realmSlug && isPlatformAdmin) {
          try {
            const tenantData = await tenantsApi.getBySlug(realmSlug)
            tenantDisplayName = tenantData?.display_name ?? null
            tenantId = tenantData?.tenant_id ?? null
          } catch {
            // non-fatal: a failed lookup leaves tenantDisplayName null, so the slug is shown below
          }
        } else if (realmSlug) {
          // T-2291: a non-platform login reads its own tenant's display name from its memberships.
          tenantDisplayName = await resolveOwnTenantDisplayName(token, realmSlug)
        }
        // REQ-470: tenant_type comes from the public tenant-config for every login.
        const tenantType = await fetchTenantTypeForSlug(realmSlug)
        setSession({
          token,
          display_name: resolveDisplayName(payload),
          loginSource: 'oidc',
          tenant_slug: realmSlug,
          tenant_display_name: tenantDisplayName ?? realmSlug,
          tenant_id: tenantId,
          tenant_type: tenantType,
        })
        const restoredPath = isSafeRestorePath(user.state) ? user.state : null
        const destination =
          restoredPath ?? (isPlatformAdmin ? '/platform-dashboard' : '/')
        navigate(destination, { replace: true })
      } catch (err) {
        // T-2350: a refusal from the identity provider (error=...) or a return with no matching
        // state shows the same "Company not found" page as an unknown code; nothing says which.
        const hasError = new URLSearchParams(window.location.search).has('error')
        const noState = err instanceof Error && /state/i.test(err.message)
        if (hasError || noState) {
          clearRealmSlug()
          setRefused(true)
          return
        }
        // OIDC callback failed — redirect to root which triggers Keycloak login
        window.location.replace('/')
      }
    })()
  }, [navigate, setSession])

  if (refused) return <CompanyNotFound />

  return (
    <div data-testid="page-oidc-callback">
      <span data-testid="oidc-callback-status">{t('oidc.completing')}</span>
    </div>
  )
}
