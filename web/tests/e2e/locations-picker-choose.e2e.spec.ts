/**
 * REQ-969: the shared search-and-choose picker of the Locations screens, driven the way a person
 * drives it: the term is typed into the field and the row of the list is clicked with the mouse.
 *
 * The screens of the family (web/src/modules/locations/LocationTreePage.tsx and
 * web/src/modules/locations/LocationLinksPage.tsx) no longer draw a native list: the parent of a new
 * place, the target of a move and the end of a link are the shared picker of REQ-964 (a combobox
 * whose list stands in a portal at the end of the body).
 *
 * The case below opens the MOVE DIALOG of a place and chooses a record there: the list of a picker
 * stands in a portal, so the rule of the design system ("in a dialog the open list lies above the
 * dialog and its shade") is proved by a click on a row of that list, not by a picture.
 *
 * The case runs against the harness (no backend, no IdP), like the cases of the stock family
 * (tests/e2e/support/stockPickerHarness.ts).
 */
import { expect, test } from '@playwright/test'
import { chooseInPicker } from './support/refPicker'

test.describe('the shared picker of the locations screens (the harness)', () => {
  test('the move dialog: the new parent is chosen from the list of the picker', async ({ page }) => {
    await page.goto('/__harness/locations-move-picker')
    const dialog = page.getByTestId('loc-move')
    await expect(dialog).toBeVisible()
    // the list of the picker stands above the dialog and its shade: the row is clicked there
    await chooseInPicker(dialog.getByLabel(/^New parent/), 'Astana depot')
    await expect(dialog.getByLabel(/^New parent/)).toHaveValue('Astana depot – WH-AST')
  })

  test('the parent of a new place: a place of the tree is chosen from the list of the picker', async ({ page }) => {
    await page.goto('/__harness/locations-picker-open')
    const field = page.getByTestId('loc-field-parent_id-input')
    await expect(field).toBeVisible()
    await chooseInPicker(field, 'Rack 01')
    await expect(field).toHaveValue('Rack 01 – WH-ALA-A-01')
  })
})
