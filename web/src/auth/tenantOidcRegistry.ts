/** REQ-384 §5.2 — per-tenant OIDC manager registry.
 *
 *  Holds at most one live `UserManager` instance per tenant the app has
 *  resolved this page load, keyed by tenant slug — not a single mutable
 *  singleton like `OidcManager.ts`'s own `_resolvedManager`. Retained
 *  separately from that file: a user's *first* sign-in and a
 *  single-membership user (no switcher renders) keep using
 *  `getOidcManager()` unchanged (§5.1).
 */
import { UserManager } from 'oidc-client-ts'
import type { UserManagerSettings } from 'oidc-client-ts'
import { buildOidcSettings } from './OidcManager'
import { buildRedirectArgs } from './oidcRedirectArgs'
import { fetchTenantConfigForSlug, isTenantConfigCachedForSlug } from './tenantConfig'

const _managersBySlug = new Map<string, UserManager>()

/** Returns the cached `UserManager` for `slug`, building one (from
 *  `fetchTenantConfigForSlug`'s own per-slug-keyed config cache — never
 *  `tenantConfig.ts`'s single-value `_cachedConfig`) if none exists yet. A
 *  manager built from the default-realm fallback (failed config read) is not
 *  cached, so the next call reads the config again. */
export async function getOrCreateManagerForTenant(slug: string): Promise<UserManager> {
  const cached = _managersBySlug.get(slug)
  if (cached) return cached

  const config = await fetchTenantConfigForSlug(slug)
  const settings: UserManagerSettings = buildOidcSettings(config.oidc_authority, config.client_id)
  const manager = new UserManager(settings)
  if (isTenantConfigCachedForSlug(slug)) _managersBySlug.set(slug, manager)
  return manager
}

/**
 * The tenant switch (T-3410): a full-page sign-in redirect to `targetSlug`'s realm
 * that comes back to `returnPath`. Never an iframe. Throws, without navigating,
 * when the target's config cannot be read (the default realm is not a substitute)
 * or the redirect cannot start. `onRedirectStart` runs just before the browser
 * leaves; the returned promise settles only if this page is shown again (the back
 * button from the identity provider).
 */
export async function redirectToTenant(
  targetSlug: string,
  returnPath: string,
  onRedirectStart: () => void,
): Promise<void> {
  const manager = await getOrCreateManagerForTenant(targetSlug)
  if (!isTenantConfigCachedForSlug(targetSlug)) {
    throw new Error('tenant configuration unavailable')
  }
  onRedirectStart()
  await manager.signinRedirect(buildRedirectArgs(returnPath, { realmSlug: targetSlug }))
}
