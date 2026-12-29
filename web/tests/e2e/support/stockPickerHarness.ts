/**
 * stockPickerHarness — the harness cases of the shared picker of the stock screens (T-5333, REQ-965).
 *
 * The picker of the stock family (the department, the place, the responsible, the counterparty, the
 * item of a conclusion and the place and the responsible of a line) is the shared search-and-choose
 * field of REQ-964: a combobox whose list stands in a portal at the end of the body. A robot drives
 * it through ONE helper (`./refPicker.ts`), which the GATE B specs and the UAT browser driver call
 * alike.
 *
 * The cases below drive that helper against the REAL screens of the product through the harness (the
 * fixture records, no backend and no IdP). They live in one module because two runners play them:
 *
 *  * `web/tests/e2e/stock-picker-choose.e2e.spec.ts` -- the file the change lane runs (the lane has
 *    no IdP and no API of the product, and these cases need neither);
 *  * `web/tests/e2e/gate-b-stock.e2e.spec.ts` -- the spec the CI job of the stock family lists
 *    (`.github/workflows/stock-e2e.yml`); the team does not edit that workflow, so a case runs in CI
 *    only from a spec the job already names.
 */
import { expect, test } from '@playwright/test'
import { chooseInPicker } from './refPicker'

/** The separator of the display of the picker: the en dash (rule 17 of the design system). */
const SEP = '–'

/** The cases of the harness screens: the document form, the side group and the lines grid. */
export function registerStockPickerHarness(): void {
  test.describe('the shared picker of the stock screens (the harness)', () => {
    test('the document form: the department and the place are chosen from the list of the picker', async ({ page }) => {
      await page.goto('/__harness/stock-picker-form-receipt')
      const form = page.getByTestId('document-form')
      await expect(form).toBeVisible()
      // The department shows the code first (the kinds people type and search by).
      await chooseInPicker(form.getByLabel(/^Department/), 'Unit 3')
      await expect(form.getByLabel(/^Department/)).toHaveValue(`U-3 ${SEP} Unit 3`)
      // The place shows the translated name first and the code small.
      await chooseInPicker(form.getByLabel(/^Location/), 'Shelf 2')
      await expect(form.getByLabel(/^Location/)).toHaveValue(`Shelf 2 ${SEP} S-2`)
    })

    test('a term that names the whole option is found in either order (the way a walk names a record)', async ({ page }) => {
      await page.goto('/__harness/stock-picker-side')
      const side = page.getByTestId('side-from')
      await expect(side).toBeVisible()
      // The place is drawn name first ("Shelf 2 – P-2"), while a walk of the family names the record the
      // way the plain list of the day showed it ("P-2 - Shelf 2"): the helper finds the option in either
      // order (the parts of the display are matched, not the whole text).
      await chooseInPicker(side.getByLabel(/^Location/), 'P-2 - Shelf 2')
      await expect(side.getByLabel(/^Location/)).toHaveValue(`Shelf 2 ${SEP} P-2`)
    })

    test('the side group: the responsible by name and the first place of the list', async ({ page }) => {
      await page.goto('/__harness/stock-picker-side')
      const side = page.getByTestId('side-from')
      await expect(side).toBeVisible()
      await chooseInPicker(side.getByLabel(/^Responsible/), 'Shelf 2')
      await expect(side.getByLabel(/^Responsible/)).toHaveValue(`Shelf 2 ${SEP} P-2`)
      // No text: the first record of the list is chosen (the helper of the native list did the same).
      await chooseInPicker(side.getByLabel(/^Location/))
      await expect(side.getByLabel(/^Location/)).toHaveValue(`Shelf 1 ${SEP} P-1`)
    })

    test('the lines grid: the place of a line is chosen from the list of the picker', async ({ page }) => {
      await page.setViewportSize({ width: 2560, height: 1100 })
      await page.goto('/__harness/stock-picker-grid')
      const editor = page.getByTestId('lines-editor')
      await expect(editor).toBeVisible()
      // The second line of the fixture carries no place: the picker of the cell is empty.
      const row = editor.locator('[data-testid="line-editor-row"]').nth(1)
      await chooseInPicker(row.getByLabel(/^Location/), 'Shelf 4')
      await expect(row.getByLabel(/^Location/)).toHaveValue(`Shelf 4 ${SEP} P-4`)
    })
  })
}
