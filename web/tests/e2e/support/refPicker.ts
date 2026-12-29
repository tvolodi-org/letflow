/** refPicker — the one way a robot drives the shared search-and-choose picker of REQ-964.
 *
 *  The picker (web/src/components/ui/RefPicker.tsx) is a combobox: the user types in the field where
 *  the value is shown and chooses in the list, and the list stands in a portal at the end of the body
 *  (so the option is NOT inside the field). Both robots of the product pick a record through this
 *  helper -- the GATE B specs (support/gateB.ts) and the UAT browser driver
 *  (uat-browser/driver.ts) -- so the picker is driven the same way in both.
 *
 *  The search of the picker takes the NAME or the CODE of a record (rule 17 of the design system). A
 *  term that names the whole option ("code - title") matches nothing there, so the list is asked
 *  again without a term and the option is looked for by its text (the dashes of a display read the
 *  same: ' - ' and ' – ').
 *
 *  The option of the list shows the name and the code in the order of the kind of the record: the
 *  place and the responsible NAME first, the department and the item of a conclusion CODE first. A
 *  walk that names a record writes the two in ITS order ("UAT-STK01-LOC-123 - UAT stock zone 123",
 *  the way the plain list of the day showed it), so the option is looked for by its PARTS: the code
 *  and the name of the term are matched against the parts of the option, in either order (T-5333,
 *  the review of the walk of the stock family).
 *
 *  The field is FILLED, not clicked. A click is hit-tested at the point it aims at, and the trailing
 *  control of the field (the microphone of the voice) stands at the right end of the box: in the
 *  narrow From side of a two-sided document (the field is about 145 px wide there) the microphone
 *  covered the middle of the input, so the click never reached the field (CI run 52460968011,
 *  P4 Transfer). Filling focuses the field -- the picker opens on the focus -- and puts the term in
 *  it, which is what a user does. */
import { expect, type Locator } from '@playwright/test'

/** The text as the robots compare it: the dashes of a display read the same, the case does not. */
const fold = (text: string): string =>
  text.replace(/[–—-]/g, '-').replace(/\s+/g, ' ').trim().toLowerCase()

/** The parts of a display: the name and the code are apart, the dash between them separates them.
 *  A code holds dashes of its own ("UAT-STK01-LOC-123"), so only a dash with spaces around it
 *  separates. */
const parts = (text: string): string[] =>
  fold(text).split(/\s+-\s+/).map((p) => p.trim()).filter((p) => p !== '')

/**
 * True when the option of the list names the record the term names. The whole text of the option is
 * the first rule (a term that is a name or a code fits inside it). A term that names BOTH parts of
 * the option ("CODE - Title") fits inside neither, so the parts are matched against the parts of the
 * option, in either order: the name and the code of the term are two names the option holds.
 */
const names = (optionText: string, term: string): boolean => {
  const option = fold(optionText)
  const wanted = fold(term)
  // No term: the first record of the list (what the helper of the native list did).
  if (wanted === '') return true
  if (option.includes(wanted)) return true
  const optionParts = parts(optionText)
  const termParts = parts(term)
  if (optionParts.length < 2 || termParts.length !== optionParts.length) return false
  const taken = new Set<number>()
  return termParts.every((part) => {
    const at = optionParts.findIndex((p, i) => !taken.has(i) && p.includes(part))
    if (at < 0) return false
    taken.add(at)
    return true
  })
}

/**
 * Choose a record in the shared picker: the term is typed into the field and the option of the list
 * is clicked. The option is found by the test id of the picker (`<picker>-option-<id>`), which the
 * field carries (`<picker>-input`).
 */
export async function chooseInPicker(control: Locator, term = '', timeout = 20_000): Promise<void> {
  const page = control.page()
  const testId = await control.getAttribute('data-testid')
  const picker = (testId ?? 'ref-picker').replace(/-input$/, '')
  const options = page.locator(`[data-testid^="${picker}-option-"]`)
  await control.fill(term, { timeout })
  let index = -1
  const find = async (): Promise<number> => {
    const texts = await options.allInnerTexts()
    index = texts.findIndex((t) => names(t, term))
    return index
  }
  if ((await find()) < 0) {
    // The term names the whole option: the search of the picker found nothing, so the list is asked
    // again without a term and the option is looked for by its text (its parts, in either order).
    await control.fill('', { timeout })
  }
  await expect.poll(find, { timeout }).toBeGreaterThanOrEqual(0)
  await options.nth(index).click({ timeout })
}
