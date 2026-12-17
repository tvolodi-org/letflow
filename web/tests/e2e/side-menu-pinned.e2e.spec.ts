/** T-4635: the collapse button of the side menu is pinned at the top and only the list of links scrolls
 *  (docs/bp/platform-side-menu.md §4.4, the small fix). A window 600 px tall with the tenant administrator's long menu;
 *  the list is scrolled to its LAST link with the wheel. Dev screen harness, no backend.
 *  Not a CI gate; proof is the local run:
 *    cd web && LF_CHROMIUM=<chromium path> npx playwright test tests/e2e/side-menu-pinned.e2e.spec.ts --config=playwright.config.ts
 *  (without LF_CHROMIUM the Playwright-pinned browser is used). LF_SHOTS=<dir> also writes the screenshots there. */
import { expect, test, type Locator, type Page } from '@playwright/test'

test.use({ video: 'off', launchOptions: process.env['LF_CHROMIUM'] ? { executablePath: process.env['LF_CHROMIUM'] } : {} })

const shot = async (page: Page, name: string) => {
  const dir = process.env['LF_SHOTS']
  const body = await page.screenshot(dir ? { path: `${dir}/${name}.png` } : {})
  await test.info().attach(name, { body, contentType: 'image/png' })
}

async function scrollToLastLink(page: Page, last: Locator) {
  const b = await page.locator('#app-sidenav').boundingBox()
  await page.mouse.move(b!.x + b!.width / 2, b!.y + b!.height / 2)
  await expect(async () => {
    await page.mouse.wheel(0, 4000)
    await expect(last).toBeInViewport({ ratio: 0.9, timeout: 500 })
  }).toPass()
}

test('1440x600: the collapse button stays in the same place when the menu is scrolled to its last link', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 600 })
  await page.goto('/__harness/nav-role-admin')
  const links = page.locator('#app-sidenav nav a.lf-sidenav__item')
  await expect.poll(() => links.count()).toBeGreaterThan(15)
  const last = links.last()
  await expect(last).not.toBeInViewport()

  const toggle = page.getByTestId('sidenav-toggle')
  await expect(toggle).toBeInViewport({ ratio: 1 })
  const before = await toggle.boundingBox()
  await shot(page, 'sidenav-light-1440-top')

  await scrollToLastLink(page, last)
  await shot(page, 'sidenav-light-1440-last-link')
  await expect(toggle).toBeInViewport({ ratio: 1 })
  expect(await toggle.boundingBox()).toEqual(before)

  // It still works from the scrolled state, and stays at the top in the icon rail.
  await toggle.click()
  await expect(page.locator('.lf-app')).toHaveAttribute('data-nav', 'collapsed')
  await scrollToLastLink(page, last)
  await expect(toggle).toBeInViewport({ ratio: 1 })
  await shot(page, 'sidenav-rail-light-1440-last-link')
})

test('390x600: with the drawer open and scrolled to its last link the scrim still closes the drawer', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 600 })
  await page.goto('/__harness/nav-drawer-open')
  const app = page.locator('.lf-app')
  await expect(app).toHaveClass(/is-nav-open/)
  const links = page.locator('#app-sidenav nav a.lf-sidenav__item')
  await expect.poll(() => links.count()).toBeGreaterThan(15)
  const last = links.last()
  await expect(last).not.toBeInViewport()

  const brand = page.locator('#app-sidenav .lf-sidenav__brand')
  const before = await brand.boundingBox()
  await scrollToLastLink(page, last)
  // Only the list scrolled: the header of the drawer did not move.
  expect(await brand.boundingBox()).toEqual(before)
  const scrim = page.getByTestId('nav-scrim')
  await expect(scrim).toBeVisible()
  await scrim.click({ position: { x: 370, y: 300 } })
  await expect(app).not.toHaveClass(/is-nav-open/)
})

/** T-4632 (slice 3): the same check with the search field in the pinned header and every group of the menu open. A shot of
 *  the top of the list alone is not the check: each shot below is taken with the list scrolled to its last link. */
async function openEveryGroup(page: Page) {
  const nav = page.locator('#app-sidenav nav')
  const closed = nav.locator('button.lf-sidenav__branch[aria-expanded="false"]')
  await expect(nav.locator('button.lf-sidenav__branch').first()).toBeVisible()
  while ((await closed.count()) > 0) await closed.first().click()
  await nav.evaluate((el) => (el.scrollTop = 0))
}

for (const width of [1440, 390]) {
  test(`${width}x600: the search field stays in the same place when the long menu is scrolled to its last link`, async ({ page }) => {
    await page.setViewportSize({ width, height: 600 })
    await page.goto('/__harness/side-menu-search-long')
    if (width < 900) await page.getByTestId('topbar-menu').click()
    await openEveryGroup(page)
    const links = page.locator('#app-sidenav nav a.lf-sidenav__item')
    await expect.poll(() => links.count()).toBeGreaterThan(15)
    const last = links.last()
    await expect(last).not.toBeInViewport()

    const field = page.getByTestId('nav-search-input')
    await expect(field).toBeInViewport({ ratio: 1 })
    const before = await field.boundingBox()
    await scrollToLastLink(page, last)
    await shot(page, `side-menu-search-light-${width}-last-link`)
    await expect(last).toBeInViewport({ ratio: 0.9 })
    await expect(field).toBeInViewport({ ratio: 1 })
    expect(await field.boundingBox()).toEqual(before)
    if (width >= 900) await expect(page.getByTestId('sidenav-toggle')).toBeInViewport({ ratio: 1 })
    // The list is the only thing that scrolled.
    expect(await page.locator('#app-sidenav').evaluate((el) => el.scrollTop)).toBe(0)
    expect(await page.locator('#app-sidenav nav').evaluate((el) => el.scrollTop)).toBeGreaterThan(0)

    // And the field works from there: it narrows the list to the match, under its open parents.
    await field.fill('low sto')
    await expect(links).toHaveCount(1)
    await expect(links.first()).toHaveAttribute('href', '/admin/stock/low-stock')
    await field.fill('no such screen')
    await expect(links).toHaveCount(0)
    await expect(page.getByTestId('nav-search-empty')).toBeVisible()
  })
}

/** T-4633 (slice 4), the acceptance of the design's §5: the same long menu, scrolled to its last link, in three states.
 *  Without any other scrolling the control is in the header above the list, the search is under it, and pressing the
 *  control from that scrolled state collapses the menu (in the drawer: closes it). */
const STATES = [
  { name: '1440-full', width: 1440, control: 'sidenav-toggle', search: 'nav-search-input' },
  { name: '1440-rail', width: 1440, control: 'sidenav-toggle', search: 'nav-search-open' },
  { name: '390-drawer', width: 390, control: 'sidenav-close', search: 'nav-search-input' },
]
for (const c of STATES) {
  test(`${c.name}: the control in the header is reachable with the long menu scrolled to its last link`, async ({ page }) => {
    await page.setViewportSize({ width: c.width, height: 600 })
    await page.goto('/__harness/side-menu-search-long')
    const app = page.locator('.lf-app')
    if (c.width < 900) await page.getByTestId('topbar-menu').click()
    await openEveryGroup(page)
    const rail = c.name === '1440-rail'
    if (rail) {
      await page.getByTestId('sidenav-toggle').click()
      await expect(app).toHaveAttribute('data-nav', 'collapsed')
    }
    const links = page.locator('#app-sidenav nav a.lf-sidenav__item')
    await expect.poll(() => links.count()).toBeGreaterThan(15)
    const last = links.last()
    await scrollToLastLink(page, last)
    await shot(page, `side-menu-collapse-light-${c.name}-last-link`)

    const control = page.getByTestId(c.control)
    const search = page.getByTestId(c.search)
    await expect(control).toBeInViewport({ ratio: 1 })
    await expect(search).toBeInViewport({ ratio: 1 })
    expect(await page.locator('#app-sidenav').evaluate((el) => el.scrollTop)).toBe(0)
    expect(await page.locator('#app-sidenav nav').evaluate((el) => el.scrollTop)).toBeGreaterThan(0)
    const at = (await control.boundingBox())!
    const head = (await page.getByTestId('sidenav-head').boundingBox())!
    const nav = (await page.locator('#app-sidenav nav').boundingBox())!
    expect(at.y + at.height).toBeLessThanOrEqual((await search.boundingBox())!.y)
    expect(head.y + head.height).toBeLessThanOrEqual(nav.y)
    if (rail) {
      expect(at.y).toBe(head.y)
    } else {
      // the right end of the company-name row
      const brand = (await page.locator('#app-sidenav .lf-sidenav__brand').boundingBox())!
      expect(at.x).toBeGreaterThanOrEqual(brand.x + brand.width)
      expect(Math.abs(at.x + at.width - (head.x + head.width))).toBeLessThanOrEqual(1)
    }

    await control.click()
    if (c.width < 900) await expect(app).not.toHaveClass(/is-nav-open/)
    else await expect(app).toHaveAttribute('data-nav', rail ? 'expanded' : 'collapsed')
    if (c.name === '1440-full') await expect(page.getByTestId('nav-search-open')).toBeVisible()
  })
}
