/**
 * REQ-970: the shared search-and-choose picker of the maintenance screens, driven the way a person
 * drives it: the term is typed into the field and the row of the list is clicked with the mouse.
 *
 * The screen of the family (web/src/modules/maintenance/MaintenanceOrdersPage.tsx) puts a picker into
 * the ASSIGN DIALOG of a work order (the person who does the work). The list of a picker stands in a
 * portal at the end of the body, so the rule of the design system ("in a dialog the open list lies
 * above the dialog and its shade") is proved by a click on a row of that list, not by a picture (the
 * design of the shared picker, 30 Dec 2026).
 *
 * The case runs against the harness (no backend, no IdP), like the cases of the locations family
 * (tests/e2e/locations-picker-choose.e2e.spec.ts).
 */
import { expect, test } from '@playwright/test'
import { chooseInPicker } from './support/refPicker'

test.describe('the shared picker of the maintenance screens (the harness)', () => {
  test('the assign dialog: the person is chosen from the list of the picker', async ({ page }) => {
    await page.goto('/__harness/maintenance-order-assign')
    const dialog = page.getByTestId('assign-dialog')
    await expect(dialog).toBeVisible()
    // the list of the picker stands above the dialog and its shade: the row is clicked there
    const field = dialog.getByTestId('maintenance-assignee-input')
    await chooseInPicker(field, 'Ann Planner')
    // the field shows the person the way the picker shows a person: the display name first, the login small
    await expect(field).toHaveValue('Ann Planner – ann')
  })
})
