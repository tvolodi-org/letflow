/** REQ-955 AC12: the two big buttons of the confirmation dialogue (the Confirm and the Cancel of the post-by-voice
 *  dialogue) are at least 44 px tall at 390 x 844 (the rule of criterion 9). The measurement is printed.
 *  Runs against the dev-only screen harness (no login, no backend): the screen `stock-voice-post-training` is the
 *  dialogue in its training form (the summary, the question and the large Confirm and Cancel); it is registered
 *  today, so this spec adds no fixture and no registry line.
 *  Not a CI gate (the workflow of the product runs only its four fixed stock specs); run by hand:
 *    cd web && LF_CHROMIUM=<chromium path> npx playwright test --config=playwright.config.ts tests/e2e/stock-voice-post-buttons.e2e.spec.ts */
import { expect, test } from '@playwright/test'

test.use({ video: 'off', launchOptions: process.env['LF_CHROMIUM'] ? { executablePath: process.env['LF_CHROMIUM'] } : {} })

const MIN_HEIGHT = 44

test('the Confirm and Cancel buttons of the voice confirmation dialogue at 390 x 844', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 })
  // the shell reads the tenant branding on load; it is answered here, so the run needs no API and the
  // measurement does not depend on whether one is running (the button sizes come from the tokens).
  await page.route('**/api/tenant-config*', (route) =>
    route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        oidc_authority: 'http://127.0.0.1:9/oidc',
        client_id: 'letflow-web',
      }),
    }),
  )
  await page.goto('/__harness/stock-voice-post-training')
  // the summary is read first: the dialogue is in its reading phase, the two big buttons are on the screen
  await page.getByTestId('post-voice-summary').waitFor()
  await page.evaluate(() => document.fonts.ready)
  const confirm = await page.getByTestId('post-voice-dialog-confirm').boundingBox()
  const cancel = await page.getByTestId('post-voice-dialog-cancel').boundingBox()
  console.log(
    `voice post buttons at 390 x 844: confirm ${confirm?.width}x${confirm?.height}, cancel ${cancel?.width}x${cancel?.height}`,
  )
  expect(confirm, 'the Confirm button of the dialogue').not.toBeNull()
  expect(cancel, 'the Cancel button of the dialogue').not.toBeNull()
  expect(confirm!.height).toBeGreaterThanOrEqual(MIN_HEIGHT)
  expect(cancel!.height).toBeGreaterThanOrEqual(MIN_HEIGHT)
})
