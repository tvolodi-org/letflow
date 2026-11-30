/** REQ-384 §7.3.3 — transition placeholder laid over the shell while the browser
 *  leaves for the target tenant's sign-in page (`AuthContext`'s
 *  `switchingToTenantSlug`, T-3410).
 */
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { UiLocale } from '@/i18n/uiLocaleStore'

const SWITCHING: Record<UiLocale, (slug: string) => string> = {
  en: slug => `Switching to ${slug}…`,
  ru: slug => `Переход в организацию ${slug}…`,
  kk: slug => `${slug} ұйымына ауысу…`,
}

export function TenantSwitchTransitionScreen({ targetSlug }: { targetSlug: string }): JSX.Element {
  const switching = SWITCHING[useUiLocale()]
  return (
    <div
      data-testid="tenant-switch-transition"
      style={{
        position: 'fixed',
        inset: 0,
        zIndex: 1000,
        background: 'var(--paper)',
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        justifyContent: 'center',
        gap: '.75rem',
        color: 'var(--text-secondary)',
      }}
    >
      <div>{switching(targetSlug)}</div>
    </div>
  )
}
