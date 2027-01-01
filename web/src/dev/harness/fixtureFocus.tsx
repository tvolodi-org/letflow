/** fixtureFocus — harness only: the shots of the shared picker (REQ-970).
 *
 *  A shot cannot click, so the list of a picker is opened by the screen itself: the field is focused (and
 *  clicked) until the state of the picker stands on the screen (the open list, the line "nothing found", the
 *  line "there is nothing to choose yet." or the line of the load error). The ready signal goes out then, and
 *  the drive goes on for two seconds more: the tool waits 650 ms after the signal, and the state must stand in
 *  the shot.
 *
 *  `click` clicks a control first (the button that opens the dialog the picker stands in). */
import { useEffect, type ReactElement } from 'react'
import { holdHarnessReady } from './fixtureFetch'

export function OpenPicker({
  picker,
  term,
  click,
  children,
}: {
  /** The test id of the picker (the field carries `<picker>-input`). */
  picker: string
  /** The typed search (a term that matches nothing shows the empty result). */
  term?: string
  /** The test id of a control to click first (the button that opens the dialog of the picker). */
  click?: string
  children: ReactElement
}): ReactElement {
  useEffect(() => {
    const release = holdHarnessReady()
    let tries = 0
    let drives = 0
    let held = 0
    let out = false
    const id = window.setInterval(() => {
      tries += 1
      if (click !== undefined) {
        const button = document.querySelector<HTMLElement>(`[data-testid="${click}"]`)
        if (button !== null) button.click()
      }
      const input = document.querySelector<HTMLInputElement>(`[data-testid="${picker}-input"]`)
      if (input !== null) {
        drives += 1
        // the field is scrolled into the view (a field low on the page stands below the fold)
        if (drives === 1 || drives % 10 === 0) input.scrollIntoView({ block: 'center' })
        input.focus()
        input.click()
        if (term !== undefined) {
          Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, term)
          input.dispatchEvent(new Event('input', { bubbles: true }))
        }
      }
      // the state of the picker: the open list, the line "nothing found", the empty list, the load error
      const shown = ['pop', 'no-match', 'empty', 'error'].some((s) =>
        document.querySelector(`[data-testid="${picker}-${s}"]`) !== null,
      )
      if (shown && !out) {
        out = true
        window.setTimeout(release, 300)
      }
      if (out) held += 1
      if ((out && held > 100) || tries > 750) {
        window.clearInterval(id)
        release()
      }
    }, 20)
    return () => {
      window.clearInterval(id)
      release()
    }
  }, [click, picker, term])
  return children
}
