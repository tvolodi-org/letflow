/** T-4348 (BP-PLATFORM-48): the generic driver. It reads the scenario file(s) named by UAT_BROWSER_SCENARIO_FILE (a
 *  blank-separated list, repo-relative, under test/uat/browser/), plays the `ui` verbs in a real browser, finds by what the
 *  user sees (label, role, text), waits for a visible text and never sleeps, takes a picture after every step, and ends a
 *  red run with ONE line: `step <id> | verb <verb> | expected <what> | saw <text>`. API steps (`do`) use the session of the
 *  actor named; `cleanup` ALWAYS runs, and a purge that does not answer 200 fails the scenario.
 *  QA only: the leg (project/scripts/uat_browser.sh of the team repository) passes the base url and the saved state.
 *  Picture rule: password inputs and [data-secret] are masked in every picture. No NETWORK call here but the app's own.
 *  T-4987: an error of the HARNESS (the file, the input, the login, the environment) is thrown with the prefix
 *  `HARNESS: ` in front of its text, and a failure a STEP raises is not; the realm of the run is printed once as
 *  `uat realm: <name>` (the nightly's "realm recorded" check reads it). */
import { chmodSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs'
import { dirname, isAbsolute, resolve } from 'node:path'
import { expect, test, type APIRequestContext, type Browser, type BrowserContext, type Locator, type Page } from '@playwright/test'
import { ActorRegistry, type ActorSession } from './actors'
import { extractFirst, findMail, mailpitReachable, type FetchLike } from './mailpit'
import {
  answerIsLimit,
  bareMessage,
  expectedStatus,
  previousMonthVars,
  runYearVars,
  failureLine,
  HarnessError,
  HARNESS_PREFIX,
  isReadableRefusal,
  isSecretName,
  jsonVerdict,
  readPath,
  redact,
  subst,
  substDeep,
  validateScenario,
  type ApiCall,
  type Scenario,
  type Step,
  type UiElement,
  type UploadSpec,
  type ValueShape,
  type Verb,
} from './format'
import { uploadFileOf } from './uploads'
import { chooseInPicker } from '../support/refPicker'

const MASK = 'input[type="password"], input[autocomplete*="password"], [data-secret]'

export interface Session {
  page: Page
  context: BrowserContext
  /** The bearer of the app's own API calls this session made (read from a request of the page), for API steps. */
  bearer: () => Promise<string | undefined>
}

class StepFailure extends Error {
  constructor(
    readonly verb: string,
    readonly expected: string,
    readonly saw: string,
  ) {
    super(`${verb}: ${expected}`)
  }
}

const esc = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')
/** A label as the user sees it: a required field carries a trailing " *" the robot ignores (TaskDetail.tsx).
 *  The shared Field adds, after its star, the word of the required state for the speech reader (REQ-961).
 *  An optional field carries the word "optional" of its language inside its label (Field, DateField): that
 *  word is part of the accessible name and is ignored too. */
export const labelRe = (label: string) =>
  new RegExp(`^\\s*${esc(label)}\\s*(\\*(\\s*(required|обязательно|міндетті))?|optional|необязательно|міндетті емес)?\\s*$`, 'i')
/**
 * A label as the user sees it on a button that carries a COUNT BADGE: the visible text of the task filter
 * "All Tasks" is "All Tasks 50" (the count is a badge in the button, TaskInboxPage.tsx). The user calls the
 * button "All Tasks", so the badge is tolerated. The EXACT text always wins: the menu entry "My Tasks" is
 * found before the filter button "My Tasks 35" is (see buttonOf/2).
 */
export const countedLabelRe = (label: string) => new RegExp(`^\\s*${esc(label)}\\s*\\*?\\s*\\d*\\s*$`, 'i')

export function repoRoot(): string {
  return resolve(process.cwd(), '..')
}

export function scenarioFiles(env: string | undefined): string[] {
  return (env ?? '').split(/\s+/).filter(Boolean)
}

export function loadScenario(file: string): Scenario {
  const abs = isAbsolute(file) ? file : resolve(repoRoot(), file)
  let raw: unknown
  try {
    raw = JSON.parse(readFileSync(abs, 'utf8'))
  } catch (e) {
    // T-4987: the file of the run cannot be read: a harness error, not a product red.
    throw new HarnessError(`scenario ${file} cannot be read: ${bareMessage(e)}`)
  }
  const cat = typeof (raw as { catalogue?: unknown })?.catalogue === 'string' ? (raw as { catalogue: string }).catalogue : undefined
  const problems = validateScenario(raw, cat ? readFileSync(resolve(repoRoot(), cat), 'utf8') : undefined)
  // T-4987: a file that breaks the format (an unknown verb, a missing cleanup) is a harness error:
  // the PRODUCT was never reached.
  if (problems.length) throw new HarnessError(`scenario ${file} breaks the format: ${problems.join('; ')}`)
  return raw as Scenario
}

/** The values of `inputs`: env UAT_BROWSER_INPUT_<NAME>, else the file's `defaults`, else a generated throw-away value. */
export function buildVars(s: Scenario, env: NodeJS.ProcessEnv): Record<string, string> {
  const run = Math.random().toString(36).slice(2, 10)
  const vars: Record<string, string> = { run_id: run, ...previousMonthVars(new Date()), ...runYearVars(new Date()) }
  for (const name of s.inputs ?? []) {
    const given = env[`UAT_BROWSER_INPUT_${name.toUpperCase()}`] ?? s.defaults?.[name]
    vars[name] = given !== undefined ? subst(given, vars) : name === 'slug' ? `uat-tmp-${run}` : ''
    // T-4987: the run was not given the input: a harness error (the environment), not a product red.
    if (vars[name] === '' && given === undefined) {
      throw new HarnessError(`input ${name} has no value (UAT_BROWSER_INPUT_${name.toUpperCase()})`)
    }
  }
  return vars
}

/**
 * T-4987: the realm of the run, printed ONCE as `uat realm: <name>`.
 *
 * The nightly's "realm recorded" check (project/scripts/nightly_realm_run.sh of the team
 * repository, the `realms` reader of project/scripts/uat_nightly.py) reads the run's own files and
 * looks for the name of the realm of a tenant (`t-` + 20 hex digits). A leg whose files name no
 * realm is UNRECORDED: nobody learns which realm the run left on QA.
 *
 * The driver learns the realm in two ways: the scenario saves it (`save: {"realm":
 * "$.idp_realm_id"}` of the tenant record -- the throw-away company the run registered), or the
 * login of a fixed company shows it in the address of the identity provider (`<idp>/realms/<name>`).
 */
export interface RealmNote {
  /** Print the realm of the run, if the line was not printed yet. */
  note(realm: string | undefined | null): void
  /** Was the line printed? */
  printed(): boolean
}

/** The note of the realm of a run: one line, once, in the output of the run. */
export function realmNote(sink: (line: string) => void = (line) => console.log(line)): RealmNote {
  let said = false
  return {
    note(realm) {
      if (said) return
      const name = (realm ?? '').trim()
      if (!name) return
      said = true
      sink(`uat realm: ${name}`)
    },
    printed: () => said,
  }
}

/** The realm in the address of the identity provider (`<idp>/realms/<name>/...`), or nothing. */
export function realmInUrl(url: string): string | undefined {
  const m = /\/realms\/([A-Za-z0-9._-]+)/.exec(url)
  return m?.[1]
}

function field(page: Page, label: string): Locator {
  return page.getByLabel(labelRe(label)).first()
}

/**
 * The shared date-time field (`DateTimeField`) shows ONE label and takes a moment, but it is two boxes: the date
 * and the time. A walk types a moment in one step, so the value is split here and the two boxes are filled.
 * Returns false when the label names no such group (an ordinary field), and the caller fills it as before.
 */
async function fillDateTime(page: Page, label: string, value: string, wait: number): Promise<boolean> {
  const m = /^(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2})/.exec(value.trim())
  if (!m) return false
  const group = page.getByRole('group', { name: labelRe(label) }).first()
  if ((await group.count()) === 0) return false
  const date = group.locator('input').first()
  const time = group.locator('input').nth(1)
  await date.fill(m[1], { timeout: wait })
  await time.fill(m[2], { timeout: wait })
  // The field shows the day in the format of the screen (the day first in ru, kk and uz), so the value that is
  // checked is the moment, not the order of its parts.
  await expect(date).toHaveValue(/^\d{4}-\d{2}-\d{2}$|^\d{2}-\d{2}-\d{4}$/, { timeout: wait })
  await expect(time).toHaveValue(/^\d{2}:\d{2}$/, { timeout: wait })
  return true
}

/**
 * The button (or the link) whose visible text the user calls `name`.
 *
 * `badge` allows a button that carries a COUNT BADGE after its label ("All Tasks 50" -- the count is a
 * badge inside the button, TaskInboxPage.tsx): the user calls that button "All Tasks", so the badge is
 * tolerated. Without it the robot cannot click the filter at all: the accessible name of the button is
 * the label plus its count (the nightly run of 11 Dec 2026 failed on it).
 *
 * The EXACT text always wins and is given time to appear first: a nav link and a filter button may carry
 * the same label ("My Tasks"), and the badge fallback must not steal the click from the link.
 *
 * The badge fallback belongs to a BUTTON of the page only. A menu entry is a link whose text is exactly
 * what the user reads (a menu entry carries no count), so a menu entry is looked up by its exact text --
 * otherwise `menu:My Tasks` could land on the filter button "My Tasks 35" and click a filter where the
 * step meant to navigate.
 */
async function buttonOf(page: Page, name: string, opts?: { badge?: boolean; wait?: number }): Promise<Locator> {
  // A TAB of a record (the tab strip of a detail panel, T-1954) is a button with the role `tab`: the
  // role of the element wins over the tag, so the lookup has to ask for it by name.
  // The ITEM of a menu (the "New" menu of the page header, `components/ui/NewMenu.tsx`) is a link with
  // the role `menuitem`, so it is not a `link` for the lookup either: the user clicks it by its visible
  // text, and the run of a scenario that names a kind of the menu (BP-HR-71, BP-PLATFORM-61) has to
  // reach it the same way.
  const exact = page
    .getByRole('button', { name: labelRe(name) })
    .or(page.getByRole('link', { name: labelRe(name) }))
    .or(page.getByRole('tab', { name: labelRe(name) }))
    .or(page.getByRole('menuitem', { name: labelRe(name) }))
  if (!opts?.badge) return exact.first()
  const appeared = await exact
    .first()
    .waitFor({ state: 'visible', timeout: opts.wait ?? 3000 })
    .then(() => true, () => false)
  if (appeared) return exact.first()
  const counted = page
    .getByRole('button', { name: countedLabelRe(name) })
    .or(page.getByRole('link', { name: countedLabelRe(name) }))
    .or(page.getByRole('tab', { name: countedLabelRe(name) }))
  const appearedCounted = await counted
    .first()
    .waitFor({ state: 'visible', timeout: opts.wait ?? 3000 })
    .then(() => true, () => false)
  if (appearedCounted) return counted.first()
  // A ROW of a tree (the master column of a ListDetail screen, the record of a company) is a div with
  // the role `treeitem`: it carries the name of the record and its code, so it is found by the text it
  // holds and not by an exact label.
  return page.getByRole('treeitem', { name: new RegExp(esc(name), 'i') }).first()
}

const rowOf = (page: Page, text: string): Locator => page.locator('tr, [role="row"], li').filter({ hasText: text }).first()

/** The WORDS of the page the user is looking at (T-4372): the host of the address bar and the visible text of the
 *  body (the headings, the field labels, the button texts). The value of a password input is not text, so it is never
 *  in there; every known secret is masked anyway. The run keeps this as TEXT, so the reader of a run gets the words of
 *  the screen and not a picture of them. */
export async function visibleText(page: Page, secrets: Iterable<string>, timeout = 5000): Promise<string> {
  let host = ''
  try {
    host = new URL(page.url()).host
  } catch {
    host = ''
  }
  const text = await page.locator('body').innerText({ timeout }).catch(() => '')
  return redact(`${host}\n${text}`.trim(), secrets)
}

/**
 * The values of the elements the product marks as secret (`data-secret`), read from the screen.
 *
 * T-4485: the one-time password of the first administrator is shown in such an element, so every
 * picture of the run masks it (the MASK above) and the run masks it in every line and every note.
 * The run learns the value from the screen, never from the scenario: nothing writes it down.
 */
export async function secretValues(page: Page): Promise<string[]> {
  try {
    const marked = page.locator('[data-secret]')
    const count = await marked.count()
    const out: string[] = []
    for (let i = 0; i < count; i++) {
      const text = (await marked.nth(i).innerText({ timeout: 500 }).catch(() => '')).trim()
      if (text) out.push(text)
    }
    return out
  } catch {
    // A page without the marker (a fake one in a test): nothing to learn.
    return []
  }
}

/** What the run keeps beside the pictures: the text of a page or of a mail (T-4372). */
interface RunContext {
  /** Every secret known so far: the values a variable whose name says so holds, and the actors' passwords. */
  secrets: Set<string>
  /** Keeps one note of the run (a text annotation), with every secret masked. */
  record: (text: string) => Promise<void>
}

/** What the user sees instead: the visible alert, else the nearest heading. Never throws. */
async function whatWasSeen(page: Page): Promise<string> {
  for (const sel of ['[role="alert"]', '[data-testid="toast"], [role="status"]', 'h1, h2, [role="heading"]']) {
    try {
      const t = await page.locator(sel).first().innerText({ timeout: 500 })
      if (t.trim()) return t
    } catch {
      /* next */
    }
  }
  return ''
}

async function refusalUnder(page: Page, label: string): Promise<string> {
  const f = field(page, label)
  const ids = ((await f.getAttribute('aria-describedby', { timeout: 1000 }).catch(() => null)) ?? '').split(/\s+/).filter(Boolean)
  // The hint of a field (`<id>-hint`, components/ui/Field.tsx) is described by the control too, and it is not a refusal.
  for (const id of ids.filter((x) => !x.endsWith('-hint'))) {
    const t = await page.locator(`[id="${id}"]`).innerText({ timeout: 500 }).catch(() => '')
    if (t.trim()) return t
  }
  const near = f.locator('xpath=ancestor::*[.//*[@role="alert"]][1]//*[@role="alert"]').first()
  return (await near.innerText({ timeout: 500 }).catch(() => '')) || (await page.locator('[role="alert"]').first().innerText({ timeout: 500 }).catch(() => ''))
}

/**
 * The file input the verb `upload` attaches to (T-4937).
 *
 * The control is named as the user sees it: the visible text of the drop zone or of the field.
 * The input itself is often HIDDEN behind that text (a drop zone holds an `input[type=file]` that
 * is `sr-only` and `aria-hidden`, components/ui/DropZone.tsx), so the input is the one BEHIND the
 * text the user reads. A control with no visible text of its own is named by its test id
 * (`dropzone-input`), as the other verbs allow.
 */
async function fileInputOf(page: Page, label: string, wait: number): Promise<Locator> {
  const candidates = [
    // a real field with the label (its label element points at the input)
    page.getByLabel(labelRe(label)),
    // the input behind the text the user reads (the drop zone)
    page.getByText(label, { exact: false }).locator('xpath=ancestor::*[.//input[@type="file"]][1]//input[@type="file"]'),
    // the control named by its test id
    page.getByTestId(label),
  ]
  for (const candidate of candidates) {
    const one = candidate.first()
    const there = await one.waitFor({ state: 'attached', timeout: Math.min(wait, 5000) }).then(() => true, () => false)
    if (!there) continue
    const type = await one.getAttribute('type', { timeout: 1000 }).catch(() => null)
    if (type === 'file') return one
  }
  throw new StepFailure('upload', `a file input for "${label}"`, 'the screen holds no file input')
}

/**
 * The branch buttons of the side menu that are CLOSED.
 *
 * The menu is a tree: an entry that sits in a group is drawn only when that group is open (REQ-945:
 * the 22 items of Company administration are drawn under five named groups, so a closed group draws
 * no link of its entries at all). The selector names the class of the branch and NOT the accessible
 * name of the `nav`, because that name is translated ("Main", "Основная навигация",
 * "Негізгі навигация") and a walk in Russian or Kazakh opens its branches too.
 */
const CLOSED_BRANCHES = 'nav .lf-sidenav__branch[aria-expanded="false"]'

/** Opens the closed branches of the side menu, one after the other. The loop is bounded: a branch
 *  that does not open must not hang the walk. */
async function openClosedBranches(page: Page, wait: number): Promise<void> {
  const closed = page.locator(CLOSED_BRANCHES)
  for (let attempt = 0; attempt < 25; attempt += 1) {
    if ((await closed.count()) === 0) return
    await closed.first().click({ timeout: Math.min(wait, 5000) })
  }
}

/**
 * The menu entry with that VISIBLE name.
 *
 * An entry that sits in a CLOSED group of the tree is not on the page at all (the tree draws the
 * entries of a group only when it is open), so the entry is looked for again after the closed
 * groups of the menu have been opened. An entry that is already on the page is clicked as it is:
 * the walk of a flat entry (one that is not in a group) changes nothing.
 */
async function clickMenuEntry(page: Page, name: string, wait: number): Promise<void> {
  const entry = await buttonOf(page, name)
  if (await entry.isVisible().catch(() => false)) {
    await entry.click({ timeout: wait })
    return
  }
  // The entry is not on the page yet: the menu has not drawn, or the entry sits in a closed group.
  // Wait for the menu to draw and look again: an entry that stands flat is then on the page, and the
  // groups of the menu stay as the person left them.
  await page
    .locator('nav .lf-sidenav__item, nav .lf-sidenav__branch')
    .first()
    .waitFor({ state: 'attached', timeout: wait })
  const drawn = await buttonOf(page, name)
  if (await drawn.isVisible().catch(() => false)) {
    await drawn.click({ timeout: wait })
    return
  }
  // The entry is in a closed group: open the closed groups of the menu and click the entry.
  await openClosedBranches(page, wait)
  await (await buttonOf(page, name)).click({ timeout: wait })
}

/** Plays ONE verb. `wait` is the bound of a wait in ms; the bound is a timeout of an assertion, never a sleep. */
async function playVerb(page: Page, verb: Verb, arg: unknown, wait: number, vars: Record<string, string>, shot: (n: string) => Promise<void>, ctx: RunContext): Promise<void> {
  const fail = async (expected: string): Promise<never> => {
    // T-4485: a secret that is on the screen when the step fails is learned first, so the failure
    // line masks it like every other secret of the run.
    for (const s of await secretValues(page)) ctx.secrets.add(s)
    throw new StepFailure(verb, expected, await whatWasSeen(page))
  }
  const run = async (expected: string, act: () => Promise<unknown>): Promise<void> => {
    try {
      await act()
    } catch (e) {
      if (e instanceof StepFailure) throw e
      await fail(expected)
    }
  }
  switch (verb) {
    case 'open': {
      const a = String(arg)
      if (a.startsWith('menu:')) {
        const name = a.slice(5)
        await run(`menu entry "${name}"`, async () => clickMenuEntry(page, name, wait))
      } else {
        await run(`route ${a}`, () => page.goto(a, { timeout: wait }))
      }
      return
    }
    case 'fill':
      for (const [label, value] of Object.entries(arg as Record<string, string>)) {
        await run(`field "${label}"`, async () => {
          if (await fillDateTime(page, label, value, wait)) return
          const f = field(page, label)
          await f.fill(value, { timeout: wait })
          await expect(f).toHaveValue(value, { timeout: wait })
        })
      }
      return
    case 'select':
      for (const [label, option] of Object.entries(arg as Record<string, string>)) {
        await run(`option "${option}" in "${label}"`, async () => {
          const control = field(page, label)
          // The shared search-and-choose picker of REQ-964 is a combobox, not a native list: the term
          // is typed into the field and the option of the list is clicked (the one helper both robots
          // of the product use, tests/e2e/support/refPicker.ts).
          if ((await control.getAttribute('role')) === 'combobox') {
            await chooseInPicker(control, option, wait)
            return
          }
          await control.selectOption({ label: option }, { timeout: wait })
        })
      }
      return
    case 'click': {
      const id = typeof arg === 'object' && arg !== null ? (arg as { id?: string }).id : undefined
      if (id) await run(`element ${id}`, () => page.getByTestId(id).click({ timeout: wait }))
      else await run(`button "${String(arg)}"`, async () => (await buttonOf(page, String(arg), { badge: true, wait: Math.min(wait, 3000) })).click({ timeout: wait }))
      return
    }
    case 'check':
    case 'uncheck':
      await run(`checkbox "${String(arg)}"`, () => (verb === 'check' ? field(page, String(arg)).check({ timeout: wait }) : field(page, String(arg)).uncheck({ timeout: wait })))
      return
    case 'upload': {
      // T-4937: the file is attached to the control the scenario names. The bytes are GENERATED by
      // the driver from the kind the step names (web/tests/e2e/uat-browser/uploads.ts): the step
      // carries no file of its own and no data of a person.
      for (const [label, spec] of Object.entries(arg as Record<string, UploadSpec>)) {
        const file = uploadFileOf(spec, vars.run_id ?? 'run')
        await run(`the file "${file.name}" on "${label}"`, async () => {
          const input = await fileInputOf(page, label, wait)
          await input.setInputFiles({ name: file.name, mimeType: file.mimeType, buffer: Buffer.from(file.bytes) })
        })
      }
      return
    }
    case 'expect_text':
    case 'expect_visible':
      await run(`text "${String(arg)}"`, () => expect(page.getByText(String(arg), { exact: false }).filter({ visible: true }).first()).toBeVisible({ timeout: wait }))
      return
    case 'expect_not_text':
      await run(`no text "${String(arg)}"`, async () => {
        await expect(page.getByText(String(arg), { exact: false })).toHaveCount(0, { timeout: Math.min(wait, 3000) })
      })
      return
    case 'expect_row':
      await run(`a row with "${String(arg)}"`, () => expect(rowOf(page, String(arg))).toBeVisible({ timeout: wait }))
      return
    case 'expect_row_order': {
      // The order of the rows of a list (T-4482): the rows that hold these texts appear in this
      // order among themselves. The rows between them may be any, so a scenario can name the rows
      // whose relative order it knows (the order of two tasks whose statuses differ) and leave the
      // rest out.
      //
      // The list RELOADS after the click that changed the order (the server owns the order), so the
      // rows of the screen are the ones of the data a moment later: the verb reads them again until
      // they stand in that order, or the bound of the step is over. It never sleeps.
      const texts = (arg as unknown[]).map(String)
      const readRows = async (): Promise<string[]> => {
        const rows = page.locator('tbody tr')
        const count = await rows.count()
        const rowsText: string[] = []
        for (let i = 0; i < count; i++) {
          rowsText.push((await rows.nth(i).innerText({ timeout: wait })).replace(/\s+/g, ' '))
        }
        return rowsText
      }
      // The place of every text among the rows, -1 when no row holds it.
      const places = (rowsText: string[]): number[] =>
        texts.map((text) => rowsText.findIndex((row) => row.includes(text)))
      const inOrder = (rowsText: string[]): boolean => {
        const at = places(rowsText)
        return at.every((place, i) => place >= 0 && (i === 0 || place > at[i - 1]))
      }
      await run(`the rows in the order ${texts.join(' | ')}`, async () => {
        try {
          await expect.poll(async () => inOrder(await readRows()), { timeout: wait }).toBe(true)
        } catch {
          // The wait is over: read the rows one last time and name what is wrong with them.
          const rowsText = await readRows()
          const at = places(rowsText)
          if (rowsText.length < texts.length) {
            throw new StepFailure(verb, `${texts.length} rows in the order ${texts.join(' | ')}`, `${rowsText.length} rows in the list`)
          }
          const missing = texts.filter((_text, i) => at[i] < 0)
          if (missing.length > 0) {
            throw new StepFailure(verb, `a row with "${missing[0]}"`, 'no row of the list holds it')
          }
          for (let i = 1; i < at.length; i++) {
            if (at[i] <= at[i - 1]) {
              throw new StepFailure(
                verb,
                `"${texts[i - 1]}" above "${texts[i]}"`,
                `"${texts[i]}" is above "${texts[i - 1]}"`,
              )
            }
          }
          throw new StepFailure(verb, `the rows in the order ${texts.join(' | ')}`, `${rowsText.length} rows in the list`)
        }
      })
      return
    }
    case 'expect_readable_refusal': {
      const label = String(arg)
      let seen = ''
      try {
        await expect
          // Playwright's expect has no `toSatisfy` (a Vitest matcher): the poll answers the verdict itself.
          .poll(async () => isReadableRefusal((seen = await refusalUnder(page, label))), { timeout: wait })
          .toBe(true)
      } catch {
        throw new StepFailure(verb, `a readable sentence under "${label}"`, seen || (await whatWasSeen(page)))
      }
      return
    }
    case 'expect_value_shape': {
      // T-4485: a value of the right shape is shown (the one-time password of the first
      // administrator). The value is read, checked and forgotten: it is learned as a secret BEFORE
      // the shape is checked, so even a value of another shape never reaches a line, and it never
      // reaches a note (the words of the screen are masked with it) nor a picture (the element
      // carries data-secret, the MASK above).
      // T-5800: the value is read AGAIN until it takes the shape or the bound of the step ends. A value
      // the screen fetches again after an action (the status of a revoked token) still shows the old
      // word right after the click, so one read is not the verdict. Every value read is learned.
      const { id, pattern } = arg as ValueShape
      await run(`a value of the shape ${pattern}`, async () => {
        const el = page.getByTestId(id)
        await el.waitFor({ state: 'visible', timeout: wait })
        const shape = new RegExp(pattern)
        let value = ''
        try {
          await expect
            .poll(
              async () => {
                value = (await el.innerText({ timeout: wait })).trim()
                if (value) ctx.secrets.add(value)
                return value !== '' && shape.test(value)
              },
              { timeout: wait },
            )
            .toBe(true)
        } catch {
          throw new StepFailure(verb, `a value of the shape ${pattern}`, value ? 'a value of another shape is shown' : 'no value is shown')
        }
      })
      return
    }
    case 'screenshot':
      await shot(String(arg))
      return
    case 'record_text': {
      // T-4372: the words of the screen, kept as text beside the pictures.
      const name = String(arg)
      await run(`the text of the page (${name})`, async () => {
        // T-4485: a secret that is on the screen is learned first, so the words of the screen are
        // kept without it.
        for (const s of await secretValues(page)) ctx.secrets.add(s)
        await ctx.record(`${name}\n${await visibleText(page, ctx.secrets)}`)
      })
      return
    }
    case 'save':
      for (const [name, how] of Object.entries(arg as Record<string, string>)) {
        await run(`something to save as ${name}`, async () => {
          if (how.startsWith('row:')) vars[name] = (await rowOf(page, how.slice(4)).innerText({ timeout: wait })).replace(/\s+/g, ' ').trim()
          else if (how.startsWith('text:')) {
            vars[name] = (await page.getByText(how.slice(5), { exact: true }).first().locator('xpath=following-sibling::*[1]').innerText({ timeout: wait })).trim()
          } else throw new Error('save: row:<text> or text:<label>')
        })
      }
      return
  }
}

/** T-4362: one try at the mail of this run (GET only, see mailpit.ts); the saved text never reaches a line or a picture.
 *  T-4372: the run keeps the WORDS of the mail (its subject and the first lines of its body) as text, with the
 *  one-time password masked: the reader of the run gets the invitation itself and not a picture of it. */
async function mailStep(step: Step, vars: Record<string, string>, since: number, mailFetch: FetchLike | undefined, ctx: RunContext): Promise<void> {
  const m = substDeep(step.mail as NonNullable<Step['mail']>, vars)
  let found: { subject: string; text: string } | undefined
  try {
    found = await findMail({ to: m.to, since, subject: m.subject }, mailFetch)
  } catch (e) {
    throw new StepFailure(`mail to ${m.to}`, 'the QA Mailpit to answer', e instanceof Error ? e.message : 'no answer')
  }
  if (found === undefined) throw new StepFailure(`mail to ${m.to}`, `a mail${m.subject ? ` "${m.subject}"` : ''} to arrive`, 'no such mail yet')
  for (const [name, pattern] of Object.entries(m.save)) {
    try {
      vars[name] = extractFirst(found.text, pattern)
      // The one-time password is known from here on: it is masked in every note of the run.
      if (isSecretName(name)) ctx.secrets.add(vars[name])
    } catch {
      throw new StepFailure(`mail to ${m.to}`, `the text for ${name} in the mail`, 'the mail has no such text')
    }
  }
  await ctx.record(`mail to ${m.to} | subject: ${found.subject}\n${found.text.split('\n').slice(0, 12).join('\n')}`)
}

async function apiStep(session: Session | undefined, req: APIRequestContext, step: Step, base: string, vars: Record<string, string>): Promise<void> {
  const call = substDeep(step.do as ApiCall, vars)
  const headers: Record<string, string> = {}
  const bearer = session ? await session.bearer() : undefined
  if (bearer) headers.authorization = bearer
  // T-5542: the `Idempotency-Key` header of a write step. A route that reads the key from the header
  // (the recipe writes of the MES module, lib/letflow/modules/mes_core/router.ex::idempotency_key/1)
  // refuses the write with 400 `idempotency_key_required` without it.
  if (call.idempotency_key) headers['idempotency-key'] = call.idempotency_key
  const res = await req.fetch(new URL(call.path, base).toString(), { method: call.api, headers, data: call.body ?? undefined })
  const want = expectedStatus(step)
  const answer = await res.text()
  let json: unknown
  try {
    json = JSON.parse(answer)
  } catch {
    json = undefined
  }
  if (res.status() !== want) {
    // T-5252: the RECORDED LIMIT of the environment of this step: the answer that means "this walk
    // cannot be performed here" (the setting of the environment is off, so the route refuses with the
    // code the limit names). The product answered CORRECTLY, so this is a fault of the ENVIRONMENT
    // and not a red of the product: the walk stops with a HARNESS fault, and the leg of the night
    // opens no p1 task for the file (T-4986: a fault of the environment never opens a task per
    // file). The limit names the code of the answer, so an answer with another code stays a red.
    const detail = (json as { detail?: unknown } | undefined)?.detail
    if (answerIsLimit(step.limit, res.status(), detail)) {
      const code = typeof detail === 'string' ? detail : ''
      throw new HarnessError(
        `the environment refuses this step: ${step.limit?.because} (the answer was ${res.status()} ${code})`.trim(),
      )
    }
    throw new StepFailure(`do ${call.api} ${call.path}`, `status ${want}`, `status ${res.status()} ${answer.slice(0, 160)}`)
  }
  // T-4507: what the answer must HOLD, not only the status it carries. A path that names a list item by its key
  // (never by its position) and a missing one fails the step with a line that names it.
  const wants = step.expect?.json
  if (wants && Object.keys(wants).length > 0) {
    const verdict = jsonVerdict(json, wants)
    if (!verdict.ok) throw new StepFailure(`do ${call.api} ${call.path}`, verdict.expected, verdict.saw)
  }
  for (const [name, path] of Object.entries(step.save ?? {})) {
    const at = subst(path, vars)
    const v = readPath(json, at)
    if (v === undefined) throw new StepFailure(`do ${call.api} ${call.path}`, `${at} in the answer`, 'no such field')
    vars[name] = v
  }
}

/** The real actor opener: `platform` is the leg's logged-in page; `password` logs a fresh context in through the IdP form.
 *  `realm` (T-4987) is the note of the realm of the run: the login of a FIXED company shows the realm
 *  of that company in the address of the identity provider, and the note prints it once. */
export function realOpener(
  page: Page,
  browser: Browser,
  base: string,
  language: string,
  viewport: { width: number; height: number },
  realm?: RealmNote,
) {
  // T-5513: `home` is the address of the actor. Only a request to it gives the token of the actor (the same tab can
  // hold the platform session on the platform address). `loads` is false for a `blank` actor: its own ui steps sign
  // it in, so a load of the app during that sign-in would break it; only a tab that shows nothing yet is loaded.
  const bearerOf = (p: Page, home: string, loads = true) => {
    let opened = false
    let seen: string | undefined
    const mine = (r: { headers: () => Record<string, string>; url: () => string }) => {
      const url = new URL(r.url())
      return !!r.headers()['authorization'] && url.origin === new URL(home).origin && url.pathname.startsWith('/api/')
    }
    p.on('request', (r) => {
      if (mine(r)) seen = r.headers()['authorization']
    })
    const next = () =>
      p.waitForRequest(mine, { timeout: 20_000 }).then((r) => (seen = r.headers()['authorization'])).catch(() => undefined)
    return async () => {
      if (!seen && !opened && (loads || p.url() === 'about:blank')) {
        // An API step may run before the page has requested anything: load the app once so it makes its first /api/ call.
        opened = true
        const first = next()
        await p.goto(home).catch(() => undefined)
        await first
      }
      if (!seen) await next()
      return seen
    }
  }
  return async (_name: string, spec: { login: string }, who: { username?: string; password?: string }): Promise<ActorSession<Session>> => {
    if (spec.login === 'platform') {
      // T-4371: the leg's page is a fresh tab: a scenario whose first step is a menu entry would wait 60 s on about:blank.
      if (page.url() === 'about:blank') await page.goto(base)
      return { session: { page, context: page.context(), bearer: bearerOf(page, base) }, secrets: [] }
    }
    if (spec.login === 'blank') {
      // T-4362: a fresh browser on the tenant's own address; the scenario's ui steps do the login themselves.
      const own = spec.base ?? base
      const context = await browser.newContext({ baseURL: own, viewport })
      await context.addInitScript((l) => window.localStorage.setItem('lf-locale', l), language)
      const p = await context.newPage()
      return { session: { page: p, context, bearer: bearerOf(p, own, false) }, secrets: [] }
    }
    // UNVERIFIED on a real QA: the labels of the identity provider's form (a keycloak form shows "Username or email" and
    // "Password"); a failure shows up as the step's failure line with the text the user saw.
    const context = await browser.newContext({ baseURL: base, viewport })
    await context.addInitScript((l) => window.localStorage.setItem('lf-locale', l), language)
    const p = await context.newPage()
    const bearer = bearerOf(p, base)
    await p.goto('/')
    await p.getByLabel(/username|e-?mail|логин|пользоват/i).first().fill(who.username ?? '', { timeout: 60_000 })
    // T-4987: the form of the identity provider is on the realm of the company, so its address names it.
    realm?.note(realmInUrl(p.url()))
    await p.getByLabel(/^password|пароль/i).first().fill(who.password ?? '')
    await p.getByRole('button', { name: /sign in|log in|войти|кіру/i }).first().click()
    await p.waitForURL((u) => u.origin === new URL(base).origin, { timeout: 60_000 })
    return { session: { page: p, context, bearer }, secrets: who.password ? [who.password] : [] }
  }
}

/**
 * The hand-over of a run (T-4994): the values the files that come after it consume.
 *
 * The driver writes them at the END of the run -- also when a step was red, for the names that were
 * saved before it -- to the file the environment names (`UAT_BROWSER_OUTPUTS_FILE`), one `NAME=value`
 * line per name, mode 600 (the file holds the passwords of the personas of the block). NOTHING is
 * printed: the file is the only place the values reach.
 *
 * Without the variable there is no file at all, and a scenario that declares no `outputs` writes none
 * either: the hand-over of a block is never overwritten by the member files that follow it.
 */
export function writeOutputs(s: Scenario, vars: Record<string, string>, file: string | undefined): string[] {
  const names = s.outputs ?? []
  if (!file || names.length === 0) return []
  const lines: string[] = []
  for (const name of names) {
    const value = vars[name]
    if (value === undefined) continue
    // A value never carries a line break: a NAME=value file is read line by line.
    lines.push(`${name}=${value.replace(/[\r\n]+/g, ' ')}`)
  }
  mkdirSync(dirname(file), { recursive: true })
  writeFileSync(file, lines.length > 0 ? `${lines.join('\n')}\n` : '', { mode: 0o600 })
  chmodSync(file, 0o600)
  return lines
}

/** Plays a scenario. Returns normally when every step and every cleanup step is green; throws the ONE failure line. */
export async function playScenario(
  s: Scenario,
  actors: ActorRegistry<Session>,
  vars: Record<string, string>,
  opts: {
    outDir: string
    base: string
    request: APIRequestContext
    mailFetch?: FetchLike
    since?: number
    attach?: (name: string, path: string) => Promise<void>
    record?: (text: string) => void | Promise<void>
    realm?: RealmNote
    outputsFile?: string
  },
): Promise<void> {
  mkdirSync(opts.outDir, { recursive: true })
  const since = opts.since ?? Date.now() - 60_000
  // T-4987: the note of the realm of the run (one line, once).
  const realm = opts.realm ?? realmNote()
  const secrets = new Set<string>()
  for (const [k, v] of Object.entries(vars)) if (isSecretName(k) && v) secrets.add(v)
  const note = async () => {
    for (const x of await actors.secrets()) secrets.add(x)
    for (const [k, v] of Object.entries(vars)) if (isSecretName(k) && v) secrets.add(v)
  }
  // T-4372: the run keeps the words of the screens and of the mails as text (an annotation of the run), every
  // secret masked. The pictures stay for the layout; the words are for the reader.
  const record = async (text: string) => {
    const masked = redact(text, secrets)
    await opts.record?.(masked.length > 4000 ? `${masked.slice(0, 4000)}…` : masked)
  }
  const ctx: RunContext = { secrets, record }
  const shotOf = (page: Page, id: string) => async (extra?: string) => {
    const path = `${opts.outDir}/${id}${extra ? `-${extra}` : ''}.png`
    await page.screenshot({ path, mask: [page.locator(MASK)], fullPage: false }).catch(() => undefined)
    await opts.attach?.(`${id}${extra ? `-${extra}` : ''}`, path)
  }

  const playStep = async (st: Step, isCleanup: boolean): Promise<void> => {
    if (st.blocked_by) return
    // T-4994: a step the state of the run makes pointless is SKIPPED, not failed (the teardown of a
    // block signs in only when the company is still alive; a company that is already gone needs no
    // sign-in, and the calls that remove it answer 200 all the same).
    if (st.skip_if) {
      const value = vars[st.skip_if.var]
      const skipped =
        st.skip_if.equals !== undefined ? value === st.skip_if.equals : value !== st.skip_if.not_equals
      if (skipped) {
        console.log(`uat_browser: step ${st.id} is skipped (the state of the run says so)`)
        return
      }
    }
    const who = await actors.get(st.actor)
    await note()
    const wait = (st.wait_s ?? 30) * 1000
    const attempt = async () => {
      if (st.do) return apiStep(who.session, opts.request, st, opts.base, vars)
      if (st.mail) return mailStep(st, vars, since, opts.mailFetch, ctx)
      for (const el of st.ui as UiElement[]) {
        const [verb] = Object.keys(el) as Verb[]
        await playVerb(who.session.page, verb, substDeep(el[verb], vars), wait, vars, shotOf(who.session.page, st.id), ctx)
      }
    }
    try {
      if (st.poll) {
        // Hand-written retry: toPass would replace the StepFailure with its own error and lose the one failure line.
        const until = Date.now() + st.poll.for_s * 1000
        for (;;) {
          try {
            await attempt()
            break
          } catch (e) {
            if (Date.now() + st.poll.every_s * 1000 > until) throw e
            await who.session.page.waitForTimeout(st.poll.every_s * 1000)
          }
        }
      } else await attempt()
    } finally {
      if (!isCleanup || st.ui) await shotOf(who.session.page, st.id)()
    }
  }

  /**
   * The one failure line of a step.
   *
   * T-4987: a failure a STEP raises (a selector not found, an expectation that did not hold) is a
   * red of the PRODUCT and its line is the line of the run. Every other error is a HARNESS error
   * (the file, the input, the login, the environment): its text is kept as it is and the prefix
   * `HARNESS: ` is put in front of the line, so the reader of the run tells the two apart.
   */
  const lineOf = (id: string, e: unknown): string => {
    if (e instanceof StepFailure) return failureLine({ id, verb: e.verb, expected: e.expected, saw: e.saw }, secrets)
    return failureLine({ id, verb: 'step', expected: 'the step to run', saw: bareMessage(e) }, secrets)
  }
  /** Is this failure a harness error (and not a red of the product)? */
  const isHarness = (e: unknown): boolean => !(e instanceof StepFailure)

  /** The realm of the run, once it is known (the scenario saved it, or the login showed it). */
  const noteRealm = (): void => {
    for (const name of ['realm', 'tenant_realm']) {
      const value = vars[name]
      if (typeof value === 'string' && value.trim() !== '') {
        realm.note(value)
        return
      }
    }
  }

  let first: string | undefined
  let firstHarness = false
  try {
    for (const st of s.steps) {
      try {
        await playStep(st, false)
      } catch (e) {
        await note()
        first = lineOf(st.id, e)
        firstHarness = isHarness(e)
        break
      } finally {
        noteRealm()
      }
    }
  } finally {
    // ALWAYS: the throw-away data goes, even after a red step. A cleanup failure is reported too (the first red stays first).
    for (const st of s.cleanup) {
      try {
        await playStep(st, true)
      } catch (e) {
        await note()
        if (first === undefined) {
          first = lineOf(st.id, e)
          firstHarness = isHarness(e)
        }
        console.log(`[cleanup red] ${lineOf(st.id, e)}`)
      }
    }
    // T-4994: the hand-over of the run happens at the end of it, also after a red step: the names that
    // were saved before it are what the next file of the block needs. A file that cannot be written is
    // said in one line without a value (the values never reach a line of the log).
    try {
      writeOutputs(s, vars, opts.outputsFile)
    } catch (e) {
      console.error(`uat_browser: the outputs file was not written: ${e instanceof Error ? e.message : String(e)}`)
    }
  }
  if (first) {
    const text = redact(first, secrets)
    // T-5252: a harness error is thrown as a PLAIN Error whose message carries the prefix
    // `HARNESS: `. Playwright renders a thrown error as `<name>: <message>`
    // (playwright/lib/worker/workerProcessEntry.js: `message: name + e.message`), so a
    // `HarnessError` renders as "HarnessError: HARNESS: ..." -- a line the leg of the night does
    // NOT read (it reads the first line of the error-context.md that starts with "Error:" or with
    // "HARNESS:"), and a fault of the environment falls back to FAIL (a red of the product). A plain
    // Error renders as "Error: HARNESS: ...", and the leg reads the prefix: the class is HARNESS
    // (T-4986: a fault of the environment never opens a task per file).
    throw firstHarness ? new Error(`${HARNESS_PREFIX}${text}`) : new Error(text)
  }
}

/** One case of the driver spec: the title of the test and the scenario file it plays. */
export interface DriverCase {
  title: string
  /** The scenario file of the case ('' for the case that says the variable is missing). */
  file: string
}

/**
 * The cases the driver spec plays.
 *
 * T-4485: a spec file that collects NO test is a playwright error ("No tests found", exit 1) -
 * and the driver is named by the specs of the product that play a scenario file (the change lane
 * plays them for every change that touches the driver), so the list always holds at least one
 * case: the scenarios of the run, or the one that says which variable is missing. The case that
 * misses its variable is skipped by the describe around it, so it plays nothing.
 */
export function driverCases(files: string[]): DriverCase[] {
  if (files.length === 0) {
    return [{ title: 'no scenario file is named (UAT_BROWSER_SCENARIO_FILE is not set)', file: '' }]
  }
  return files.map((file) => ({ title: `scenario ${file}`, file }))
}

export function registerDriver(): void {
  const files = scenarioFiles(process.env.UAT_BROWSER_SCENARIO_FILE)
  const state = process.env.QA_STORAGE_STATE
  const base = process.env.QA_BASE_URL || 'https://qa.bizdala.com'
  test.describe('UAT browser scenarios (generic driver)', () => {
    test.skip(files.length === 0, 'UAT_BROWSER_SCENARIO_FILE is not set')
    test.skip(!state, 'QA_STORAGE_STATE is not set')
    test.use({ storageState: state, baseURL: base })
    test.describe.configure({ timeout: 600_000 })
    for (const c of driverCases(files)) {
      test(c.title, async ({ page, browser, request }, info) => {
        // The case that names no scenario file plays nothing: the describe above skips it.
        if (!c.file) return
        const s = loadScenario(c.file)
        const [w, h] = s.viewport.split('x').map(Number)
        await page.setViewportSize({ width: w, height: h })
        await page.addInitScript((l) => window.localStorage.setItem('lf-locale', l), s.language)
        const vars = buildVars(s, process.env)
        // A scenario that reads mail needs the tunnel: without it the scenario is NOT RUN (no tenant is made).
        const needsMail = s.steps.some((x) => x.mail)
        test.skip(needsMail && !(await mailpitReachable()), 'NOT RUN: the QA Mailpit is not reachable (tunnel qa-mailtrap-tunnel.service on 127.0.0.1:8025)')
        const since = Date.now() - 60_000
        // T-4987: the note of the realm of the run: the login of a fixed company shows the realm,
        // the scenario saves the realm of the company it registered. One line, once, in the output.
        const realm = realmNote()
        const actors = new ActorRegistry<Session>(
          s.actors ?? {},
          realOpener(page, browser, base, s.language, { width: w, height: h }, realm),
          vars,
        )
        try {
          await playScenario(s, actors, vars, {
            outDir: info.outputPath('steps'),
            base,
            request,
            since,
            realm,
            attach: async (name, path) => {
              await info.attach(name, { path, contentType: 'image/png' })
            },
            // T-4372: the WORDS of a screen or of a mail are kept as text beside the pictures: an annotation of the
            // run (the report holds it) and a line of the log, so the reader of the run does not need a picture.
            record: (text) => {
              info.annotations.push({ type: 'note', description: text })
              console.log(`uat_browser note:\n${text}`)
            },
            // T-4994: the hand-over of the run (the values the next file of a block consumes) goes to
            // the file the environment names; nothing of it is printed.
            outputsFile: process.env.UAT_BROWSER_OUTPUTS_FILE,
          })
        } finally {
          for (const x of await actors.sessions()) if (x.page !== page) await x.context.close().catch(() => undefined)
        }
      })
    }
  })
}
