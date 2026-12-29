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

/**
 * Choose a record in the shared picker: the term is typed into the field and the option of the list
 * is clicked. The option is found by the test id of the picker (`<picker>-option-<id>`), which the
 * field carries (`<picker>-input`).
 */
export async function chooseInPicker(control: Locator, term: string, timeout = 20_000): Promise<void> {
  const page = control.page()
  const testId = await control.getAttribute('data-testid')
  const picker = (testId ?? 'ref-picker').replace(/-input$/, '')
  const options = page.locator(`[data-testid^="${picker}-option-"]`)
  await control.fill(term, { timeout })
  let index = -1
  const find = async (): Promise<number> => {
    const texts = await options.allInnerTexts()
    index = texts.findIndex((t) => fold(t).includes(fold(term)))
    return index
  }
  if ((await find()) < 0) {
    // The term names the whole option: the search of the picker found nothing, so the list is asked
    // again without a term and the option is looked for by its text.
    await control.fill('', { timeout })
  }
  await expect.poll(find, { timeout }).toBeGreaterThanOrEqual(0)
  await options.nth(index).click({ timeout })
}
