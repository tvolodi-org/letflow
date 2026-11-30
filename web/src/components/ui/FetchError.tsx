/** FetchError — load error state (NOTES.md §2): a danger Banner with a Retry action.
 *  `busy` (T-3465): the server refused the read because it is busy; a warning that says so, with the same Retry.
 *  Strings come from the ui message catalog (en, ru, kk); no inline styles. */
import React from 'react'
import { Banner } from './Banner'
import { Button } from './Button'
import { useUiMessages } from './uiMessages'

interface FetchErrorProps {
  onRetry: () => void
  busy?: boolean
}

export function FetchError({ onRetry, busy = false }: FetchErrorProps): React.ReactElement {
  const m = useUiMessages()
  return (
    <Banner
      tone={busy ? 'warning' : 'danger'}
      action={
        <Button variant="secondary" size="sm" onClick={onRetry}>
          {m.retry}
        </Button>
      }
    >
      {busy ? m.serverBusy : m.loadError}
    </Banner>
  )
}
