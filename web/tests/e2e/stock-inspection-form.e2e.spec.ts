/** REQ-949 (BP-STOCK-46): the controls of the form of the inspection of an issued receipt are as tall as the
 *  control of the product: 40 px at the desktop width and 44 px at 640 px and below (the token --control-h of
 *  web/src/styles/tokens.css and of web/src/styles/components.css). The spec measures the picker of the receipt,
 *  the damaged quantity of every row, the note and the button Save and issue at 1032 x 900 (the content width of
 *  the shell: 1280 - the side nav of 248 px; the harness draws no side nav, so the viewport of the spec is that
 *  width, the rule of REQ-947) and at 390 x 844, never at 1280 x 900.
 *  Runs against the dev-only screen harness (no login, no backend). Not a CI gate; run by hand:
 *    cd web && LF_CHROMIUM=<chromium path> npx playwright test --config=playwright.config.ts tests/e2e/stock-inspection-form.e2e.spec.ts */
import { expect, test, type Page } from '@playwright/test'

test.use({ video: 'off', launchOptions: process.env['LF_CHROMIUM'] ? { executablePath: process.env['LF_CHROMIUM'] } : {} })

const SIZES = [{ width: 1032, height: 900 }, { width: 390, height: 844 }]

async function measure(page: Page) {
  await page.goto('/__harness/stock-inspection-form?lang=en')
  await page.locator('[data-testid="inspection-damaged-1"]').waitFor()
  await page.evaluate(() => document.fonts.ready)
  await page.waitForTimeout(400)
  return page.evaluate(() => {
    const box = (sel: string) => {
      const el = document.querySelector(sel)
      const control = el?.closest('.lf-control') ?? el
      return control ? Math.round(control.getBoundingClientRect().height) : -1
    }
    return {
      picker: box('[data-testid="inspection-receipt-picker"] select'),
      damaged: box('[data-testid="inspection-damaged-1"]'),
      note: box('[data-testid="inspection-note"]'),
      save: box('[data-testid="inspection-save"]'),
    }
  })
}

for (const { width, height } of SIZES) {
  test(`the controls of the inspection form at ${width} x ${height}`, async ({ page }) => {
    await page.setViewportSize({ width, height })
    const m = await measure(page)
    console.log(`inspection ${width}: picker ${m.picker}, damaged ${m.damaged}, note ${m.note}, save ${m.save}`)
    const expected = width === 1032 ? 40 : 44
    expect(m.picker).toBe(expected)
    expect(m.damaged).toBe(expected)
    expect(m.note).toBe(expected)
    expect(m.save).toBe(expected)
  })
}
