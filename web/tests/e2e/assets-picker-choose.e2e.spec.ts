/**
 * REQ-970 slice A: the shared search-and-choose picker of the fixed assets screens, driven the way a person drives it.
 * On a phone the filters of a list stand in a sheet (a dialog), and the list of a picker stands in a portal, so the
 * rule "in a dialog the open list lies above the dialog and its shade" is proved by a mouse click on a row of it:
 * the balances screen (web/src/modules/assets/register/BalancesPage.tsx). Slice B adds the document list filter
 * (web/src/modules/assets/documents/DocumentList.tsx) and a side of a document (AssetSideGroup.tsx).
 *
 * The cases run against the harness (no backend, no IdP):
 *   cd web && npx playwright test tests/e2e/assets-picker-choose.e2e.spec.ts --config=playwright.config.ts
 */
import { expect, test } from '@playwright/test'
import { chooseInPicker } from './support/refPicker'

test.use({ launchOptions: process.env['LF_CHROMIUM'] ? { executablePath: process.env['LF_CHROMIUM'] } : {} })

test.describe('the shared picker of the assets screens (the harness)', () => {
  test('the filter sheet of a phone: a department is chosen from the list above the dialog', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 })
    await page.goto('/__harness/asset-balances')
    await page.getByTestId('filter-bar-filters').click()
    const field = page.getByTestId('filter-bar-sheet').getByTestId('asset-balance-org_unit-input')
    await chooseInPicker(field, 'IT department')
    await expect(field).toHaveValue('IT – IT department')
  })

  test('the card list: a department is chosen in the filter of the bar', async ({ page }) => {
    await page.setViewportSize({ width: 1440, height: 900 })
    await page.goto('/__harness/asset-cards')
    const field = page.getByTestId('asset-filter-org-unit-input')
    await chooseInPicker(field, 'IT department')
    await expect(field).toHaveValue('GATEA-OU-IT – IT department')
  })

  test('the document list on a phone: a department is chosen from the list above the filter sheet', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 })
    await page.goto('/__harness/asset-documents')
    await page.getByTestId('filter-bar-filters').click()
    const field = page.getByTestId('filter-bar-sheet').getByTestId('asset-documents-filter-org-unit-input')
    await chooseInPicker(field, 'IT department')
    await expect(field).toHaveValue('IT – IT department')
  })

  test('a side of a new document: a person is chosen with the mouse', async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 })
    await page.goto('/__harness/asset-document-new-handover')
    const field = page.getByTestId('asset-doc-to-responsibleId-input')
    await chooseInPicker(field, 'Marat Kenzhebekov')
    await expect(field).toHaveValue('Marat Kenzhebekov – E-027')
  })
})
