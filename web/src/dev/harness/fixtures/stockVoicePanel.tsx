/** Harness fixtures of the web voice panel states that need a microphone or a server answer (T-3563): the blocked
 *  state with the fix text, and the problem banner after a typed phrase the server did not answer. Invented data. */
import { useEffect, type ReactElement } from 'react'
import DocumentPage from '@/modules/stock/documents/DocumentPage'
import type { HarnessScreen } from '../types'
import { OpenInEdit, routes, withAuth } from './stockDocuments'

/** Harness only: the microphone permission answers "denied" before the panel asks. */
function MicDenied({ children }: { children: ReactElement }): ReactElement {
  Object.defineProperty(navigator, 'permissions', { configurable: true, value: { query: async () => ({ state: 'denied' }) } })
  return children
}

/** Harness only: types a phrase and presses its send button once (bounded to 6 s). */
function TypeAndSend({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const started = Date.now()
    const id = window.setInterval(() => {
      if (Date.now() - started > 6000) return window.clearInterval(id)
      const input = document.querySelector<HTMLInputElement>('[data-testid="voice-typed"]')
      const send = document.querySelector<HTMLButtonElement>('[data-testid="voice-typed-send"]')
      if (!input || !send) return
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, 'oprihodovat tri nozha')
      input.dispatchEvent(new Event('input', { bubbles: true }))
      window.setTimeout(() => send.click(), 50)
      window.clearInterval(id)
    }, 100)
    return () => window.clearInterval(id)
  }, [])
  return children
}

export const stockVoicePanelScreens: HarnessScreen[] = [
  { name: 'stock-voice-ready', routes, initialPath: '/doc-draft', routePattern: '/:id', render: () => withAuth(<OpenInEdit><DocumentPage /></OpenInEdit>) },
  { name: 'stock-voice-blocked', routes, initialPath: '/doc-draft', routePattern: '/:id', render: () => withAuth(<MicDenied><OpenInEdit><DocumentPage /></OpenInEdit></MicDenied>) },
  { name: 'stock-voice-problem', routes, initialPath: '/doc-draft', routePattern: '/:id', render: () => withAuth(<OpenInEdit><TypeAndSend><DocumentPage /></TypeAndSend></OpenInEdit>) },
]
