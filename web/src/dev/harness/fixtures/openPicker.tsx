/** Harness only (REQ-971): a shot can neither click nor type, so this focuses the shared picker of a field
 *  once it is there (the focus opens its list) and writes the term, holding the ready signal meanwhile. */
import { useEffect, type ReactElement } from 'react'
import { holdHarnessReady } from '../fixtureFetch'

export function OpenPicker({ name, term, children }: { name: string; term?: string; children: ReactElement }): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let tries = 0
    const timer = window.setInterval(() => {
      const input = document.querySelector<HTMLInputElement>(`[data-testid="${name}-input"]`)
      tries += 1
      if (tries > 200) {
        window.clearInterval(timer)
        release()
      }
      if (!input || input.disabled) return
      window.clearInterval(timer)
      input.scrollIntoView?.({ block: 'center' })
      input.focus()
      input.click()
      if (term !== undefined) {
        Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, 'value')?.set?.call(input, term)
        input.dispatchEvent(new Event('input', { bubbles: true }))
      }
      window.setTimeout(release, 400)
    }, 50)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [name, term])
  return children
}
