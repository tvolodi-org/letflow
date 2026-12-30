/** InstallHint — the "Install on your phone" guide of the home screen (owner finding O-003, checklist item 19).
 *  T-5430: phones only, one closed line that opens on a tap; not drawn in the installed app. */
import { useEffect, useState } from 'react'
import { Smartphone } from 'lucide-react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { installHintMessages } from './installHintMessages'

const PHONE_QUERY = '(max-width: 600px)'
const INSTALLED_QUERY = '(display-mode: standalone)'

function matches(query: string): boolean {
  return typeof window.matchMedia === 'function' && window.matchMedia(query).matches
}

/** A phone browser that does not already run the installed app (`standalone` is the iOS flag). */
function onPhoneBrowser(): boolean {
  const iosInstalled = (window.navigator as Navigator & { standalone?: boolean }).standalone === true
  return matches(PHONE_QUERY) && !matches(INSTALLED_QUERY) && !iosInstalled
}

export function InstallHint(): JSX.Element | null {
  const t = installHintMessages[useUiLocale()]
  const [shown, setShown] = useState(onPhoneBrowser)
  const [open, setOpen] = useState(false)

  useEffect(() => {
    if (typeof window.matchMedia !== 'function') return
    const mq = window.matchMedia(PHONE_QUERY)
    const update = () => setShown(onPhoneBrowser())
    mq.addEventListener?.('change', update)
    return () => mq.removeEventListener?.('change', update)
  }, [])

  if (!shown) return null

  if (!open) {
    return (
      <div className="lf-install-hint" data-testid="install-hint-entry">
        <Button variant="ghost" size="sm" icon={<Smartphone className="lf-icon" />} onClick={() => setOpen(true)} data-testid="install-hint-open">
          {t.title}
        </Button>
      </div>
    )
  }

  return (
    <div className="lf-install-hint" data-testid="install-hint">
      <Banner
        tone="info"
        title={t.title}
        action={
          <Button variant="secondary" size="sm" onClick={() => setOpen(false)} data-testid="install-hint-read">
            {t.read}
          </Button>
        }
      >
        <p>{t.intro}</p>
        <strong>{t.iphoneTitle}</strong>
        <ol>
          {t.iphoneSteps.map((s) => (
            <li key={s}>{s}</li>
          ))}
        </ol>
        <strong>{t.androidTitle}</strong>
        <ol>
          {t.androidSteps.map((s) => (
            <li key={s}>{s}</li>
          ))}
        </ol>
      </Banner>
    </div>
  )
}
