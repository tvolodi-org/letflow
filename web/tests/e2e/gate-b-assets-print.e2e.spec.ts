/** T-1915: click the print button of the asset document screen through real screens and check the PDF. QA/CI only
 *  (Stock browser e2e job; the host cannot run the Keycloak stack). A fresh card is made per run, so a re-run never
 *  meets `asset_already_in_register`. */
import { readFileSync } from 'node:fs'
import { expect, test, type BrowserContext, type Page } from '@playwright/test'
import { ENV, SKIP_REASON, hasAdmin, signIn, setPrefs, openRoute, choose, localDateTime,
  headerNumber, issueDocument, claimAndComplete, fillDateTime } from './support/gateB'
import { pdfTextItems } from './support/pdfText'

test.describe.configure({ mode: 'serial', timeout: 120_000 })
test.skip(!hasAdmin, SKIP_REASON)
let context: BrowserContext
let page: Page
let number = ''
let changeNumber = ''
let writeoffNumber = ''
// One number per ATTEMPT: a retry of E1 in the same run would otherwise meet `asset_already_in_register` (T-1964).
let inventoryNumber = `E2E-${ENV.runTag}`
// T-2017 slice 1: screens for these optional attributes ship in slice 2. Enrich the real card
// POST (no response mock); commission and print still run through the real screens and backend.
const technical = {
  manufacturer: 'DA2 Works', asset_type: 'Lathe', model: 'M16', type: 'Bench',
  brand: 'AM', category: 'Tool', sort: 'First', serial_number: 'SN-2017',
  passport_number: 'PASS-17', useful_life_months: 120, commissioning_date: '2026-03-02',
}

type Kind = { url: RegExp; type: string; ext: 'pdf' | 'docx'; magic: string; name?: RegExp }
const PLAIN: Kind = { url: /\/modules\/assets\/documents\/[^/]+\/print(?!.*form=)/, type: 'application/pdf', ext: 'pdf', magic: '%PDF' }
const FORM_PDF: Kind = { url: /\/modules\/assets\/documents\/[^/]+\/print\?.*form=da1.*format=pdf/, type: 'application/pdf', ext: 'pdf', magic: '%PDF', name: /_DA-1\.pdf$/ }
const DA4_PDF: Kind = { url: /\/modules\/assets\/documents\/[^/]+\/print\?.*form=da4.*format=pdf/, type: 'application/pdf', ext: 'pdf', magic: '%PDF', name: /_DA-4\.pdf$/ }
const DA4_DOCX: Kind = {
  url: /\/modules\/assets\/documents\/[^/]+\/print\?.*form=da4.*format=docx/,
  type: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', ext: 'docx', magic: 'PK', name: /_DA-4\.docx$/,
}
const DA3_PDF: Kind = { url: /\/modules\/assets\/documents\/[^/]+\/print\?.*form=da3.*format=pdf/, type: 'application/pdf', ext: 'pdf', magic: '%PDF', name: /_DA-3\.pdf$/ }
const DA3_DOCX: Kind = {
  url: /\/modules\/assets\/documents\/[^/]+\/print\?.*form=da3.*format=docx/,
  type: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', ext: 'docx', magic: 'PK', name: /_DA-3\.docx$/,
}
const DA2_PDF: Kind = { url: /\/modules\/assets\/cards\/[^/]+\/print\?.*form=da2.*format=pdf/, type: 'application/pdf', ext: 'pdf', magic: '%PDF', name: /_DA-2\.pdf$/ }
const DA2_DOCX: Kind = {
  url: /\/modules\/assets\/cards\/[^/]+\/print\?.*form=da2.*format=docx/,
  type: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', ext: 'docx', magic: 'PK', name: /_DA-2\.docx$/,
}
const FORM_DOCX: Kind = {
  url: /\/modules\/assets\/documents\/[^/]+\/print\?.*form=da1.*format=docx/,
  type: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document', ext: 'docx', magic: 'PK', name: /_DA-1\.docx$/,
}

/** Clicks, waits for the print response and the browser download, checks status, type, name and magic bytes; the
 *  returned text is the PDF's text items (a .docx has no text reader here: its bytes are checked only). */
async function download(click: () => Promise<void>, kind: Kind = PLAIN) {
  const [response, file] = await Promise.all([
    page.waitForResponse(r => kind.url.test(r.url())),
    page.waitForEvent('download'), click(),
  ])
  expect(response.status()).toBe(200)
  expect(response.headers()['content-type']).toContain(kind.type)
  expect(file.suggestedFilename()).toMatch(kind.name ?? /\.pdf$/)
  const path = await file.path()
  expect(path).toBeTruthy()
  const bytes = readFileSync(path!)
  expect(bytes.subarray(0, kind.magic.length).toString()).toBe(kind.magic)
  return kind.ext === 'pdf' ? pdfTextItems(bytes).join('\n') : ''
}
/** The "Official form" menu entry (no typed URL): open the menu, click the item. */
async function pickForm(
  item: 'form-da1-pdf' | 'form-da1-docx' | 'form-da2-pdf' | 'form-da2-docx' | 'form-da3-pdf' | 'form-da3-docx' | 'form-da4-pdf' | 'form-da4-docx', kind: Kind,
) {
  return download(async () => {
    await page.getByTestId('official-form-menu').click()
    await page.getByTestId(item).click()
  }, kind)
}
async function reopen(hint = number) {
  await openRoute(page, '/admin/assets/documents')
  await page.getByTestId('document-row').filter({ hasText: hint }).first().click()
  await expect(page.getByTestId('document-header')).toBeVisible()
}

test.beforeAll(async ({ browser }) => {
  context = await browser.newContext()
  page = await context.newPage()
  await signIn(page, ENV.admin, ENV.adminPw)
  await setPrefs(page, { lang: 'en' })
})
test.afterAll(async () => {
  await context?.close()
})

// Playwright requires an object pattern as the first argument; this spec drives the shared `page` from beforeAll.
// eslint-disable-next-line no-empty-pattern
test('E1 a card, a commission started from it, issued', async ({}, testInfo) => {
  inventoryNumber = `E2E-${ENV.runTag}-${testInfo.retry}`
  await openRoute(page, '/admin/assets/cards')
  await page.getByTestId('asset-create').first().click()
  await page.getByLabel('Inventory number').fill(inventoryNumber)
  await page.getByLabel('Name', { exact: true }).fill(`Print test ${ENV.runTag}`)
  const createPath = /\/api\/v1\/modules\/assets\/cards$/
  await page.route(createPath, async route => {
    if (route.request().method() !== 'POST') return route.continue()
    return route.continue({ postData: JSON.stringify({ ...route.request().postDataJSON(), ...technical }) })
  })
  const created = page.waitForResponse(r => createPath.test(r.url()) && r.request().method() === 'POST')
  await page.getByTestId('asset-save').click()
  expect((await created).status()).toBe(201)
  await page.unroute(createPath)
  await page.locator('[data-testid^="card-actions-panel-"]').first().click()
  await page.getByTestId('card-action-commission').click()
  const form = page.getByTestId('document-form')
  await expect(form).toBeVisible()
  await choose(form.getByLabel(/^Department/).first(), 'Warehouse team')
  // A commission of a non-intangible card needs a location linked to the department (location_rule/3, `not_linked`).
  await choose(form.getByLabel(/^Location/).first(), 'Central warehouse')
  await choose(form.getByLabel(/^Material responsible/).first(), 'Saule Zhumabek')
  await fillDateTime(form, 'Time', localDateTime(-1))
  await page.getByRole('button', { name: 'Save', exact: true }).click()
  await expect(page.getByTestId('document-header')).toBeVisible({ timeout: 30_000 })
  await expect(page.getByTestId('document-actions')).toBeVisible()
  await issueDocument(page)
  number = await headerNumber(page)
  expect(number).not.toBe('')
})

// T-1994 (owner finding O-002): the approval task row of an asset document names the document by its number and kind,
// and names people, never "Another user". Runs in the Stock e2e job, against the real backend.
test('E1b the commission task row shows its number and named people', async () => {
  const row = page.getByTestId('task-row').filter({ hasText: number })
  await expect(async () => {
    await openRoute(page, '/tasks')
    await expect(row.first()).toBeVisible({ timeout: 5_000 })
  }).toPass({ timeout: 60_000, intervals: [1_000, 2_000, 4_000] })
  await expect(row.first().getByTestId('task-instance-id')).toContainText(`${number} - `)
  await expect(row.first().getByTestId('task-created-at')).toBeVisible()
  await expect(row.first().getByTestId('task-issuer')).toContainText(/^\S/)
  // T-5435: the issuer is named without a label; the old "Issued by: ..." may not come back
  await expect(row.first()).not.toContainText('Issued by')
  await expect(row.first()).not.toContainText('Another user')
  // Serial spec: E2 prints from the document screen, so leave the page where E1 left it.
  await reopen()
})

test('E2 the issued commission prints a PDF with the title and the inventory number', async () => {
  const text = await download(async () => {
    await page.getByTestId('official-form-menu').click()
    await page.getByTestId('document-print').click()
  })
  expect(text).toContain('Act of commissioning')
  expect(text).toContain(inventoryNumber)
})

test('E3 the posted commission prints too', async () => {
  await claimAndComplete(page, number)
  await expect(async () => {
    await reopen()
    await expect(page.getByTestId('document-header')).toContainText('Posted')
  }).toPass({ timeout: 60_000 })
  const text = await download(async () => {
    await page.getByTestId('official-form-menu').click()
    await page.getByTestId('document-print').click()
  })
  expect(text).toContain('Act of commissioning')
})

test('E4 in Russian the act is Russian', async () => {
  await setPrefs(page, { lang: 'ru' })
  await reopen()
  const text = await download(async () => {
    await page.getByTestId('official-form-menu').click()
    await page.getByTestId('document-print').click()
  })
  expect(text).toContain('Акт ввода в эксплуатацию')
  await setPrefs(page, { lang: 'en' })
})

test('E5 a draft has no print button', async () => {
  await openRoute(page, '/admin/assets/documents/new?kind=writeoff')
  await expect(page.getByTestId('document-form')).toBeVisible()
  await expect(page.getByTestId('document-print')).toHaveCount(0)
  await expect(page.getByTestId('official-form-menu')).toHaveCount(0)
})

test('E6 the official form DA-1 is reached through the menu: PDF with the ru title and the card, then .docx', async () => {
  await reopen()
  const text = await pickForm('form-da1-pdf', FORM_PDF)
  expect(text).toContain('АКТ ПРИЕМКИ - ПЕРЕДАЧИ ДОЛГОСРОЧНЫХ АКТИВОВ')
  expect(text).toContain(inventoryNumber)
  await reopen()
  await pickForm('form-da1-docx', FORM_DOCX)
})

test('E7 in the Kazakh UI the form is printed in Kazakh', async () => {
  await setPrefs(page, { lang: 'kk' })
  await reopen()
  const text = await pickForm('form-da1-pdf', FORM_PDF)
  expect(text).toContain('ҰЗАҚ МЕРЗІМДІ АКТИВТЕРДІ ҚАБЫЛДАП АЛУ-БЕРУ АКТІСІ')
  await setPrefs(page, { lang: 'en' })
})

test('E8 a change of responsible from the card: DA-4 is reached through the menu, PDF then .docx', async () => {
  await openRoute(page, '/admin/assets/cards')
  await page.getByRole('row').filter({ hasText: inventoryNumber }).first().click()
  await page.locator('[data-testid^="card-actions-panel-"]').first().click()
  await page.getByTestId('card-action-change').click()
  const form = page.getByTestId('document-form')
  await expect(form).toBeVisible()
  await choose(form.getByTestId('side-from').getByLabel(/^Material responsible/), 'Saule Zhumabek')
  await choose(form.getByTestId('side-to').getByLabel(/^Material responsible/), 'Yerlan Mukanov')
  await fillDateTime(form, 'Time', localDateTime(-1))
  await page.getByRole('button', { name: 'Save', exact: true }).click()
  await expect(page.getByTestId('document-header')).toBeVisible({ timeout: 30_000 })
  await issueDocument(page)
  changeNumber = await headerNumber(page)
  expect(changeNumber).not.toBe('')
  await expect(page.getByTestId('official-form-menu')).toBeVisible()
  await page.getByTestId('official-form-menu').click()
  await expect(page.getByTestId('form-da1-pdf')).toHaveCount(0)
  await page.keyboard.press('Escape')
  const text = await pickForm('form-da4-pdf', DA4_PDF)
  expect(text).toContain('НАКЛАДНАЯ НА ВНУТРЕННЕЕ ПЕРЕМЕЩЕНИЕ')
  expect(text).toContain(inventoryNumber)
  await pickForm('form-da4-docx', DA4_DOCX)
})

test('E9 in the Kazakh UI the DA-4 form is printed in Kazakh', async () => {
  await setPrefs(page, { lang: 'kk' })
  await reopen(changeNumber)
  const text = await pickForm('form-da4-pdf', DA4_PDF)
  expect(text).toContain('ІШКІ ӨТКІЗУГЕ')
  await setPrefs(page, { lang: 'en' })
})

// The write-off is last: it takes the card out of use. The register holder is still Saule Zhumabek (E8 only issued).
test('E10 a write-off from the card: DA-3 is reached through the menu, PDF then .docx', async () => {
  await openRoute(page, '/admin/assets/cards')
  await page.getByRole('row').filter({ hasText: inventoryNumber }).first().click()
  await page.locator('[data-testid^="card-actions-panel-"]').first().click()
  await page.getByTestId('card-action-writeoff').click()
  const form = page.getByTestId('document-form')
  await expect(form).toBeVisible()
  await choose(form.getByLabel(/^Material responsible/).first(), 'Saule Zhumabek')
  await choose(form.getByLabel('Reason', { exact: true }), 'Broken')
  await fillDateTime(form, 'Time', localDateTime(-1))
  await page.getByRole('button', { name: 'Save', exact: true }).click()
  await expect(page.getByTestId('document-header')).toBeVisible({ timeout: 30_000 })
  await issueDocument(page)
  writeoffNumber = await headerNumber(page)
  expect(writeoffNumber).not.toBe('')
  await expect(page.getByTestId('official-form-menu')).toBeVisible()
  await page.getByTestId('official-form-menu').click()
  await expect(page.getByTestId('form-da1-pdf')).toHaveCount(0)
  await expect(page.getByTestId('form-da4-pdf')).toHaveCount(0)
  await page.keyboard.press('Escape')
  const text = await pickForm('form-da3-pdf', DA3_PDF)
  expect(text).toContain('АКТ НА ВЫБЫТИЕ')
  expect(text).toContain(inventoryNumber)
  await pickForm('form-da3-docx', DA3_DOCX)
})

test('E11 in the Kazakh UI the DA-3 form is printed in Kazakh', async () => {
  await setPrefs(page, { lang: 'kk' })
  await reopen(writeoffNumber)
  const text = await pickForm('form-da3-pdf', DA3_PDF)
  expect(text).toContain('ІСТЕН ШЫҒАРУ')
  await setPrefs(page, { lang: 'en' })
})

// ДА-2 is a card form: the "Official form" menu in the card header, no typed URL. The register holder is Saule Zhumabek since E3.
async function openCard() {
  await openRoute(page, '/admin/assets/cards')
  await page.getByRole('row').filter({ hasText: inventoryNumber }).first().click()
  await expect(page.getByTestId('official-form-menu')).toBeVisible()
}

test('E12 the card prints ДА-2 through the menu: PDF with the title, the card and the holder, then .docx', async () => {
  await openCard()
  await page.getByTestId('official-form-menu').click()
  await expect(page.getByTestId('form-da1-pdf')).toHaveCount(0)
  await expect(page.getByTestId('form-da3-pdf')).toHaveCount(0)
  await page.keyboard.press('Escape')
  const text = await pickForm('form-da2-pdf', DA2_PDF)
  expect(text).toContain('ИНВЕНТАРНАЯ КАРТОЧКА')
  expect(text).toContain(inventoryNumber)
  expect(text).toContain('Saule Zhumabek')
  for (const value of ['DA2 Works', 'Lathe, M16, Bench, AM, Tool, First', 'SN-2017', 'PASS-17', '120', '02.03.2026']) {
    expect(text).toContain(value)
  }
  await pickForm('form-da2-docx', DA2_DOCX)
})

test('E13 in the Kazakh UI the ҰМА-2 card is printed in Kazakh', async () => {
  await setPrefs(page, { lang: 'kk' })
  await openCard()
  const text = await pickForm('form-da2-pdf', DA2_PDF)
  expect(text).toContain('ТҮГЕНДЕУ КАРТОЧКАСЫ')
  for (const value of ['DA2 Works', 'Lathe, M16, Bench, AM, Tool, First', 'SN-2017', 'PASS-17', '120', '02.03.2026']) {
    expect(text).toContain(value)
  }
  await setPrefs(page, { lang: 'en' })
})
