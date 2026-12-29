/** noUuidInDom — T-1378. The shared check behind "a reference field never shows an id": the visible text of a rendered
 *  screen, and the title / value / aria-label / placeholder attributes a user can read or copy, match no uuid. */
export const UUID_PATTERN = /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i

const ATTRIBUTES = ['title', 'value', 'aria-label', 'placeholder', 'alt']

/** Every uuid found in the container's text and readable attributes (empty when clean). */
export function uuidsInDom(container: Element): string[] {
  const found: string[] = []
  const take = (s: string | null | undefined) => {
    const m = s?.match(new RegExp(UUID_PATTERN.source, 'gi'))
    if (m) found.push(...m)
  }
  take(container.textContent)
  container.querySelectorAll('*').forEach((el) => {
    for (const a of ATTRIBUTES) {
      // an <option>'s value is the submitted id, not what the user reads (its text is checked as text)
      if (a === 'value' && el.tagName === 'OPTION') continue
      take(el.getAttribute(a))
    }
    // the current value of a form control (not an attribute once the user or React changed it)
    if (el instanceof HTMLInputElement || el instanceof HTMLTextAreaElement) take(el.value)
  })
  return found
}

/** `true` when no uuid is visible: `expect(noUuidInDom(container)).toBe(true)` (the failure message lists the ids via `uuidsInDom`). */
export function noUuidInDom(container: Element): boolean {
  return uuidsInDom(container).length === 0
}

/** The popup of a picker stands in a portal at the end of the body (web/src/components/ui/RefPicker.tsx),
 *  OUTSIDE the container the screen was rendered in: a uuid inside a row of such a list is on the screen
 *  although the container does not hold it. The check of a screen that draws a picker reads those rows
 *  too (REQ-965: the shared picker replaced the plain list, and the list is now in the portal). */
export function uuidsInPortals(): string[] {
  const found: string[] = []
  document.querySelectorAll('[data-testid$="-pop"]').forEach((el) => found.push(...uuidsInDom(el)))
  return found
}

/** The check of a screen that draws a picker: the container AND the open popup of the picker. */
export function noUuidOnScreen(container: Element): boolean {
  return uuidsInDom(container).length === 0 && uuidsInPortals().length === 0
}
