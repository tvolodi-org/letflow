/** Harness only (REQ-970): a shot cannot click, so this drives the shared picker of a screen: it opens the filter
 *  sheet of a phone when the field stands behind it, focuses the field and types the term, and holds the ready
 *  signal until the list (or the line of its state) is on the screen. */
import { useEffect, type ReactElement } from 'react'
import { holdHarnessReady } from '../fixtureFetch'

export function OpenPicker({ testId, term, first, children }: { testId: string; term?: string; first?: string; children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let tries = 0
    let driven = false
    const id = window.setInterval(() => {
      tries += 1
      const input = document.querySelector<HTMLInputElement>(`[data-testid="${testId}-input"]`)
      if (!input) {
        const way = first ? document.querySelector<HTMLElement>(first) : null
        const sheet = document.querySelector<HTMLElement>('[data-testid="filter-bar-filters"]')
        if (!document.querySelector('[data-testid="filter-bar-sheet"]')) (way ?? sheet)?.click()
      } else if (!driven) {
        driven = true
        input.focus()
        input.click()
        if (term !== undefined) {
          Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, term)
          input.dispatchEvent(new Event('input', { bubbles: true }))
        }
      }
      if ((driven && tries > 40) || tries > 250) {
        window.clearInterval(id)
        window.setTimeout(release, 300)
      }
    }, 20)
    return () => {
      window.clearInterval(id)
      release()
    }
  }, [testId, term, first])
  return children
}
