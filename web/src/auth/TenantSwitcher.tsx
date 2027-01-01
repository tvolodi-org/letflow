/** REQ-384 §6.1 — in-app tenant switcher, rendered inside AppShell's sidebar.
 *
 *  Render-gated on `memberships.length > 1`: a single-membership user sees
 *  no control at all (AC1). Selecting a membership calls `switchTenant`, which
 *  redirects the whole page to the target tenant's realm (T-3410); on `'error'`
 *  (the redirect did not start) it renders a plain-language retry message and the
 *  current tenant's session is left untouched.
 */
import { useState } from 'react'
import { useAuth } from './AuthContext'
import { useMemberships } from '@/hooks/useMemberships'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { UiLocale } from '@/i18n/uiLocaleStore'

const MESSAGES: Record<UiLocale, { trigger: string; failed: string; retry: string }> = {
  en: { trigger: 'Switch company', failed: 'Could not switch company.', retry: 'Retry' },
  ru: { trigger: 'Сменить организацию', failed: 'Не удалось сменить организацию.', retry: 'Повторить' },
  kk: { trigger: 'Ұйымды ауыстыру', failed: 'Ұйымды ауыстыру мүмкін болмады.', retry: 'Қайталау' },
}

export function TenantSwitcher(): JSX.Element | null {
  const { session, switchTenant } = useAuth()
  const m = MESSAGES[useUiLocale()]
  const { data: memberships } = useMemberships()
  const [open, setOpen] = useState(false)
  const [errorSlug, setErrorSlug] = useState<string | null>(null)
  const [pending, setPending] = useState(false)

  if (!memberships || memberships.length <= 1) return null

  const otherMemberships = memberships.filter((m) => m.tenant_id !== session?.tenant_id)

  const onSelect = async (targetSlug: string) => {
    if (pending) return
    setPending(true)
    setErrorSlug(null)
    setOpen(false)
    try {
      const outcome = await switchTenant(targetSlug)
      if (outcome === 'error') setErrorSlug(targetSlug)
    } finally {
      setPending(false)
    }
  }

  return (
    <div data-testid="tenant-switcher" style={{ padding: '0 1.25rem', marginBottom: '.5rem', position: 'relative' }}>
      <button
        data-testid="tenant-switcher-trigger"
        onClick={() => setOpen((o) => !o)}
        disabled={pending}
        style={{
          width: '100%',
          textAlign: 'left',
          background: 'none',
          border: '1px solid var(--color-sidebar-active)',
          borderRadius: 'var(--radius-sm)',
          color: 'var(--on-night)',
          padding: '.35rem .6rem',
          fontSize: '.75rem',
          cursor: pending ? 'default' : 'pointer',
          opacity: pending ? 0.6 : 1,
        }}
        aria-haspopup="listbox"
        aria-expanded={open}
      >
        {m.trigger}
      </button>

      {open && (
        <ul
          data-testid="tenant-switcher-menu"
          role="listbox"
          style={{
            listStyle: 'none',
            margin: '.25rem 0 0',
            padding: '.25rem',
            position: 'absolute',
            left: '1.25rem',
            right: '1.25rem',
            background: 'var(--surface-card)',
            border: '1px solid var(--border-default)',
            borderRadius: 'var(--radius-sm)',
            zIndex: 40,
          }}
        >
          {otherMemberships.map((o) => (
            <li key={o.tenant_id}>
              <button
                data-testid={`tenant-switcher-option-${o.tenant_slug}`}
                onClick={() => void onSelect(o.tenant_slug)}
                disabled={pending}
                style={{
                  width: '100%',
                  textAlign: 'left',
                  background: 'none',
                  border: 'none',
                  padding: '.4rem .5rem',
                  fontSize: '.85rem',
                  cursor: pending ? 'default' : 'pointer',
                  color: 'var(--text-primary)',
                  opacity: pending ? 0.6 : 1,
                }}
              >
                {o.display_label ?? o.tenant_display_name}
              </button>
            </li>
          ))}
        </ul>
      )}

      {errorSlug && (
        <div data-testid="tenant-switcher-error" style={{ marginTop: '.4rem', fontSize: '.75rem', color: 'var(--on-night)' }}>
          {m.failed}{' '}
          <button
            data-testid="tenant-switcher-retry"
            onClick={() => void onSelect(errorSlug)}
            disabled={pending}
            style={{
              background: 'none',
              border: 'none',
              color: 'var(--on-night)',
              cursor: pending ? 'default' : 'pointer',
              padding: 0,
              textDecoration: 'underline',
              opacity: pending ? 0.6 : 1,
            }}
          >
            {m.retry}
          </button>
        </div>
      )}
    </div>
  )
}
