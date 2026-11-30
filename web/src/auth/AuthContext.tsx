/** Auth context — adapted from ai-dala-forge/frontend/src/core/auth/AuthContext.tsx */

import { createContext, useContext } from 'react'
import type { UserSession } from '@/types/api'

/** Outcome of a tenant switch (T-3410). `'ok'`: the browser was sent to the target
 *  realm (the value arrives only if this page is shown again). `'error'`: nothing was
 *  navigated and the current session is untouched. */
export type SwitchTenantOutcome = 'ok' | 'error'

export interface AuthContextValue {
  session: UserSession | null
  isAuthenticated: boolean
  isLoading: boolean
  loginSource: 'oidc' | null
  login: (token: string) => Promise<void>
  logout: () => void
  setSession: (s: UserSession) => void
  /** Switches to `targetSlug` by a full-page sign-in redirect to that tenant's realm,
   *  keeping the current path (T-3410). */
  switchTenant: (targetSlug: string) => Promise<SwitchTenantOutcome>
  /** The switch whose redirect is in flight, or null. Drives
   *  `TenantSwitchTransitionScreen` (REQ-384 §7.3.3). */
  switchingToTenantSlug: string | null
}

export const AuthContext = createContext<AuthContextValue | undefined>(undefined)

export function useAuth(): AuthContextValue {
  const ctx = useContext(AuthContext)
  if (!ctx) throw new Error('useAuth must be used inside <AuthProvider>')
  return ctx
}
