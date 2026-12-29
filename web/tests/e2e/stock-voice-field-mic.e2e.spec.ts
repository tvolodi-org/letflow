/** REQ-946 part 1 (GUI audit F19): the microphone of a picker sits inside the box of its own field. Measures the button
 *  box (>= 44 x 44 at 390 wide, >= 40 x 40 at 1280), that it does not meet the arrow of the picker, and the height of the form.
 *  Runs against the dev-only screen harness (no login, no backend). Not a CI gate; run by hand:
 *    cd web && LF_CHROMIUM=<chromium path> npx playwright test tests/e2e/stock-voice-field-mic.e2e.spec.ts --config=playwright.config.ts */
import { expect, test, type Locator } from '@playwright/test'

test.use({ video: 'off', launchOptions: process.env['LF_CHROMIUM'] ? { executablePath: process.env['LF_CHROMIUM'] } : {} })

interface Box { x: number; y: number; width: number; height: number }
const box = async (l: Locator): Promise<Box> => {
  const b = await l.first().boundingBox()
  if (!b) throw new Error('no box')
  return b
}
const intersects = (a: Box, b: Box) => a.x < b.x + b.width && b.x < a.x + a.width && a.y < b.y + b.height && b.y < a.y + a.height

for (const { width, height, min } of [{ width: 390, height: 844, min: 44 }, { width: 1280, height: 900, min: 40 }]) {
  test(`the microphone button of a select at ${width} px`, async ({ page }) => {
    await page.setViewportSize({ width, height })
    await page.goto('/__harness/stock-document-new-receipt')
    const btn = page.getByTestId('field-mic-location-btn')
    await btn.waitFor()
    const b = await box(btn)
    const chev = await box(page.getByTestId('field-mic-location-btn').locator('xpath=ancestor::div[contains(@class,"lf-control")][1]').locator('.lf-refpicker__arrow'))
    const form = await box(page.getByTestId('document-form'))
    console.log(`mic ${width}: button ${b.width}x${b.height}, chevron ${chev.width}x${chev.height}, form height ${form.height}`)
    expect(b.width).toBeGreaterThanOrEqual(min)
    expect(b.height).toBeGreaterThanOrEqual(min)
    expect(intersects(b, chev)).toBe(false)
  })
}
