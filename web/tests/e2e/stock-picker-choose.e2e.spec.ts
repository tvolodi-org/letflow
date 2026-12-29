/**
 * T-5333 (REQ-965): the GATE B helper `choose` drives the shared search-and-choose picker of REQ-964.
 *
 * The stock family no longer draws a native list: the department, the place, the responsible and the
 * counterparty of a document are the shared picker (a combobox whose list stands in a portal at the
 * end of the body). The specs of the stock family pick a record through `choose`
 * (tests/e2e/support/gateB.ts), so the helper drives the picker the way a user drives it: the term
 * is typed into the field and the option of the list is clicked.
 *
 * This spec proves the helper against the REAL picker of the product through the harness (no backend,
 * no IdP): the harness screens carry the real document form, the real side group and the real lines
 * grid with fixture records. The CI job of the stock family drives the same helper against a real
 * tenant (gate-b-stock.e2e.spec.ts, gate-b-stock-print.e2e.spec.ts).
 */
import { expect, test } from '@playwright/test'
import { choose } from './support/gateB'

test.describe.configure({ mode: 'serial' })

/** The separator of the display of the picker: the en dash (rule 17 of the design system). */
const SEP = '–'

test('the document form: the department and the place are chosen from the list of the picker', async ({ page }) => {
  await page.goto('/__harness/stock-picker-form-receipt')
  const form = page.getByTestId('document-form')
  await expect(form).toBeVisible()
  // The department shows the code first (the kinds people type and search by).
  await choose(form.getByLabel(/^Department/), 'Unit 3')
  await expect(form.getByLabel(/^Department/)).toHaveValue(`U-3 ${SEP} Unit 3`)
  // The place shows the translated name first and the code small.
  await choose(form.getByLabel(/^Location/), 'Shelf 2')
  await expect(form.getByLabel(/^Location/)).toHaveValue(`Shelf 2 ${SEP} S-2`)
})

test('the side group: the responsible by name and the first place of the list', async ({ page }) => {
  await page.goto('/__harness/stock-picker-side')
  const side = page.getByTestId('side-from')
  await expect(side).toBeVisible()
  await choose(side.getByLabel(/^Responsible/), 'Shelf 2')
  await expect(side.getByLabel(/^Responsible/)).toHaveValue(`Shelf 2 ${SEP} P-2`)
  // No text: the first record of the list is chosen (the helper of the native list did the same).
  await choose(side.getByLabel(/^Location/))
  await expect(side.getByLabel(/^Location/)).toHaveValue(`Shelf 1 ${SEP} P-1`)
})

test('the lines grid: the place of a line is chosen from the list of the picker', async ({ page }) => {
  await page.setViewportSize({ width: 2560, height: 1100 })
  await page.goto('/__harness/stock-picker-grid')
  const editor = page.getByTestId('lines-editor')
  await expect(editor).toBeVisible()
  // The second line of the fixture carries no place: the picker of the cell is empty.
  const row = editor.locator('[data-testid="line-editor-row"]').nth(1)
  await choose(row.getByLabel(/^Location/), 'Shelf 4')
  await expect(row.getByLabel(/^Location/)).toHaveValue(`Shelf 4 ${SEP} P-4`)
})
