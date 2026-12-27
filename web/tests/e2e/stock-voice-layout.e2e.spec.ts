/** REQ-947 part 3 (GUI audit F18): the collapsed voice panel row fits one line in en, ru and kk. Prints the row height,
 *  the bar height, the first-field offset below the page header and the first control top of the receipt and write-off
 *  forms at 1032 x 900 (content width of the shell: 1280 - 248) and at 390 x 844. Never 1280 x 900.
 *  Runs against the dev-only screen harness (no login, no backend). Not a CI gate; run by hand:
 *    cd web && LF_CHROMIUM=<chromium path> npx playwright test --config=playwright.config.ts tests/e2e/stock-voice-layout.e2e.spec.ts */
import { expect, test, type Page } from '@playwright/test'

test.use({ video: 'off', launchOptions: process.env['LF_CHROMIUM'] ? { executablePath: process.env['LF_CHROMIUM'] } : {} })

const LANGS = ['en', 'ru', 'kk'] as const
const SIZES = [{ width: 1032, height: 900 }, { width: 390, height: 844 }]

async function measure(page: Page, screen: string, lang: 'en' | 'ru' | 'kk') {
  await page.goto(`/__harness/${screen}?lang=${lang}`)
  // the panel is mounted for receipt, issue and transfer only: the write-off form is the reference without it
  await (screen.endsWith('receipt') ? page.locator('.lf-voice-panel') : page.locator('[data-testid="document-form"] .lf-control')).first().waitFor()
  // the language is applied through the store after the first paint: wait until the panel text is in it
  if (screen.endsWith('receipt')) await expect(page.getByTestId('voice-status')).toContainText({ en: 'Ready', ru: 'Готово', kk: 'Дайын' }[lang])
  await page.evaluate(() => document.fonts.ready)
  await page.waitForTimeout(800)
  return page.evaluate(() => {
    const h = (s: string) => document.querySelector(s)?.getBoundingClientRect()
    const head = h('header.lf-pagehead')
    const fields = [...document.querySelectorAll('[data-testid="document-form"] .lf-field')].map((e) => e.getBoundingClientRect())
    const first = fields.find((r) => head && r.top >= head.bottom)
    return {
      row: h('.lf-voice-panel')?.height ?? -1,
      bar: h('.lf-doc__bar')?.height ?? -1,
      firstField: first && head ? first.top - head.bottom : -1,
      parts: [...document.querySelectorAll('.lf-voice-panel > *')].map((e) => Math.round(e.getBoundingClientRect().width) + 'x' + Math.round(e.getBoundingClientRect().height)).join(' '),
      control: document.querySelector('[data-testid="document-form"] .lf-control')?.getBoundingClientRect().top ?? -1,
    }
  })
}

for (const { width, height } of SIZES) {
  for (const lang of LANGS) {
    test(`voice row at ${width} x ${height} in ${lang}`, async ({ page }) => {
      await page.setViewportSize({ width, height })
      const rc = await measure(page, 'stock-document-new-receipt', lang)
      const wo = await measure(page, 'stock-document-new-writeoff', lang)
      const diff = Math.abs(rc.control - wo.control)
      console.log(`voice ${width} ${lang}: row ${rc.row}, bar ${rc.bar}, first field ${rc.firstField}, control diff ${diff}, panel parts ${rc.parts}`)
      expect(rc.row).toBeGreaterThan(0)
      if (width === 1032) {
        expect(rc.firstField).toBeLessThanOrEqual(227)
        expect(rc.row).toBeLessThanOrEqual(68)
        expect(rc.bar).toBe(66)
        expect(diff).toBeLessThanOrEqual(68)
      } else {
        // PM target of the slice: ru and kk equal to en (the hard gates 323/375/357 pass on the unmodified tree)
        expect(rc.row).toBeLessThanOrEqual(64)
        expect(rc.firstField).toBeLessThanOrEqual(323)
      }
    })
  }
}
