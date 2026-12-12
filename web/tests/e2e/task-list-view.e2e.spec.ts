/** SR-13 (T-4481) — the task list screen: the column view (created at, status, issuer, assignee, process code,
 *  instance id), the sort of a column by a click, the status filter and the card layout of a phone.
 *
 *  The harness answers the list (the server owns the narrowing and the order, T-4480); what this file walks is
 *  the screen: the columns it shows, the direction it shows, and the cards it keeps on a phone. The URL state
 *  (filter, status, sort, dir) is proved by the unit test of the screen — the harness renders the screen under
 *  its own path, so the browser URL is not the screen's URL here. */
import { expect, test } from '@playwright/test'

test.use({ video: 'off', launchOptions: process.env['LF_CHROMIUM'] ? { executablePath: process.env['LF_CHROMIUM'] } : {} })

const HARNESS = '/__harness/tasks-inbox-columns?lang=en'

test('the list shows the created at, the status, the issuer, the assignee, the process and the instance', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 })
  await page.goto(HARNESS)
  const row = page.getByTestId('task-row').first()
  await expect(row).toBeVisible()
  // The date AND the time of the created at.
  await expect(row.getByTestId('task-created-at')).toContainText(/\d{1,2}:\d{2}/)
  await expect(row.getByTestId('task-status')).toBeVisible()
  await expect(row.getByTestId('task-issuer')).toContainText('Anna Issuer')
  await expect(row.getByTestId('task-assignee')).toBeVisible()
  await expect(row.getByTestId('task-process-code')).toHaveText('Stock document flow')
  await expect(row.getByTestId('task-bp-instance')).toHaveText('aaaaaaaa')
})

test('a click on a column header sorts it and shows the direction', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 })
  await page.goto(HARNESS)
  const header = page.getByTestId('task-sort-created_at')
  // The harness screen starts with the created at descending: the direction is shown.
  await expect(header).toHaveAttribute('aria-sort', 'descending')

  await page.getByTestId('task-sort-button-created_at').click()
  await expect(header).toHaveAttribute('aria-sort', 'ascending')
})

test('the status filter shows the status of the screen', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 })
  await page.goto(HARNESS)
  await expect(page.getByLabel('Status')).toHaveValue('PENDING')
})

test('on a phone the list keeps its cards', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 900 })
  await page.goto(HARNESS)
  // The header of a stacked table is hidden and every row is a card of its own.
  await expect(page.getByTestId('task-sort-created_at')).not.toBeVisible()
  await expect(page.getByTestId('task-row').first()).toBeVisible()
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true)
})
