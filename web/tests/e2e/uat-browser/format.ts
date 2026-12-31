/** T-4348 (BP-PLATFORM-48): the browser scenario format of docs/bp/uat-browser-scenario-format.md as plain code with no
 *  browser in it: the verbs, the validator the guard test runs over test/uat/browser/*.json, `${var}` templating, the one
 *  failure line and the secret redaction. The driver (uat-browser-driver.ts) plays what this module accepts. */

/**
 * T-4987: the prefix that tells a HARNESS error from a product red.
 *
 * A harness error is raised by the harness itself: the scenario file, the input the run was not
 * given, the login of the identity provider, the environment. The PRODUCT did not fail, so the
 * reader of a run (the nightly's classifier) must not open a product defect for it. The text of the
 * error is never changed: the prefix is put in front of it, so every grep on the old text holds.
 */
export const HARNESS_PREFIX = 'HARNESS: '

/** An error of the harness (the file, the input, the login, the environment), not of the product. */
export class HarnessError extends Error {
  constructor(message: string) {
    super(`${HARNESS_PREFIX}${message}`)
    this.name = 'HarnessError'
  }
}

/** The text of an error without the harness prefix (the prefix is put back by the reader). */
export function bareMessage(e: unknown): string {
  const message = e instanceof Error ? e.message : String(e)
  return message.startsWith(HARNESS_PREFIX) ? message.slice(HARNESS_PREFIX.length) : message
}

export const VERBS = [
  'open',
  'fill',
  'select',
  'click',
  'check',
  'uncheck',
  'upload',
  'expect_text',
  'expect_not_text',
  'expect_visible',
  'expect_row',
  'expect_row_order',
  'expect_readable_refusal',
  'expect_value_shape',
  'screenshot',
  'save',
  'record_text',
] as const
export type Verb = (typeof VERBS)[number]

/**
 * T-4937: the kinds of file the verb `upload` may attach. The driver GENERATES the bytes of a
 * kind (web/tests/e2e/uat-browser/uploads.ts): a scenario never carries a file of its own, never
 * names a path of the repository and never attaches the data of a person.
 */
export const UPLOAD_KINDS = ['xlsx-users', 'png-logo', 'json-bundle', 'docx-two-column'] as const
export type UploadKind = (typeof UPLOAD_KINDS)[number]

/** What a kind is to the screen: the extension its name carries and the media type the browser
 *  tells the server (a drop zone refuses a file of another type, components/ui/DropZone.tsx). */
export const UPLOAD_KIND_INFO: Record<UploadKind, { extension: string; mimeType: string; defaultName: string }> = {
  'xlsx-users': {
    extension: '.xlsx',
    mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    defaultName: 'users.xlsx',
  },
  'png-logo': { extension: '.png', mimeType: 'image/png', defaultName: 'logo.png' },
  'json-bundle': { extension: '.json', mimeType: 'application/json', defaultName: 'company-configuration.json' },
  'docx-two-column': {
    extension: '.docx',
    mimeType: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    defaultName: 'own-template.docx',
  },
}

/** The argument of the verb `upload`: the file the browser sees and the kind of its bytes. */
export interface UploadSpec {
  /** the file name the browser sees */
  name: string
  /** `generated:<kind>`: the driver builds the bytes */
  from: string
}

export const LANGUAGES = ['en', 'ru', 'kk'] as const
export const API_METHODS = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'] as const

export type UiElement = Partial<Record<Verb, unknown>>
export interface ApiCall {
  api: string
  path: string
  body?: unknown
  /**
   * T-5542: the `Idempotency-Key` header of a write step. A route that reads the key from the HEADER
   * (the recipe writes of the MES module, `lib/letflow/modules/mes_core/router.ex::idempotency_key/1`)
   * refuses the write with 400 `idempotency_key_required` without it, so a walk of such a route names
   * the key HERE and the driver sends it as the header. A route that pops the key off the BODY (the
   * module routers that use `lib/letflow/modules/router_kit.ex::pop_key/1`) takes it from the body
   * instead: there the key stays in the body, and a body that carries it beside the fields is the
   * way that route is called.
   */
  idempotency_key?: string
}
export interface MailRead {
  to: string
  subject?: string
  /** variable name -> a regular expression whose first group is the value (a password's name must say so: rule 3). */
  save: Record<string, string>
}
/**
 * T-4485: the argument of the verb `expect_value_shape`: the element that holds the value (its test
 * id -- a secret has no visible text of its own to look for) and the shape the value must have (a
 * regular expression). The value is read, checked and forgotten: it never reaches a line, a note or
 * a picture.
 */
export interface ValueShape {
  id: string
  pattern: string
}
/**
 * T-5252: the RECORDED LIMIT of the environment of a step: the answer that means "this walk cannot
 * be performed HERE" (the setting of the environment is off, so the route refuses with the code the
 * limit names).
 *
 * `status` is the status the refusal carries, `code` the code of the answer (the `detail` of the
 * problem body) when the route names one, and `because` the reason in one line, with the record it
 * rests on. A limit without a reason is no limit: the reader of a run must know WHY the walk
 * stopped.
 */
export interface StepLimit {
  status: number
  code?: string
  because: string
}
export interface Step {
  id: string
  actor: string
  says?: string
  ui?: UiElement[]
  do?: ApiCall
  /** T-4362: wait for the mail of THIS run in the QA Mailpit (GET only) and keep text read out of its body. */
  mail?: MailRead
  /** T-4507: `status` is the status the answer must carry; `json` names what the answer must HOLD (a path -> the
   *  value at it). A path that names a list item by its key never counts it, so a list that grows cannot move a read. */
  expect?: { status?: number; json?: Record<string, unknown> }
  save?: Record<string, string>
  poll?: { every_s: number; for_s: number }
  wait_s?: number
  requires?: unknown
  /**
   * T-4994: the step runs only when the state of the run says so. `equals`: the step is SKIPPED when the
   * variable holds that text; `not_equals`: the step is skipped when it does NOT hold it (a variable the
   * run has no value for is skipped too). A skipped step is not a failure.
   *
   * This is the browser leg's own form of the field. The API runner's form (a list of the names of the
   * variables that are already there) has no use here: every input of a browser scenario is in the
   * variables of the run from the start.
   */
  skip_if?: { var: string; equals?: string; not_equals?: string }
  blocked_by?: string
  /**
   * T-5252: the recorded limit of the environment of THIS step (the answer that means "this walk
   * cannot be performed here"). The driver honours it: the answer is a fault of the environment and
   * not a red of the product, so the walk stops with a HARNESS fault and the leg of the night opens
   * no p1 task for the file. A step without a limit says nothing about its environment.
   */
  limit?: StepLimit
}
export interface ActorSpec {
  /** 'platform': the saved login state of the leg. 'password': a person of the tenant, logged in through the IdP form. */
  login: 'platform' | 'password' | 'blank'
  username?: string
  password?: string
  /** 'blank': a fresh browser with no login, on this address (usually "https://${slug}.${hostname_suffix}"). */
  base?: string
}
export interface Scenario {
  id: string
  bp_entry?: string
  mode: 'browser'
  language: (typeof LANGUAGES)[number]
  viewport: string
  inputs?: string[]
  defaults?: Record<string, string>
  actors?: Record<string, ActorSpec>
  /** Optional: a repo path of a message catalogue file; every label of the scenario must appear in it. */
  catalogue?: string
  /**
   * T-4994: the values of the run the files that come after it consume (the setup file of a block hands
   * the company and the personas of the block over to the files of the block). The driver writes them at
   * the end of the run to the file the environment names (UAT_BROWSER_OUTPUTS_FILE), one NAME=value line
   * per name. A file that declares no `outputs` writes no file at all, so the hand-over of a block is
   * never overwritten by the member files that follow it.
   */
  outputs?: string[]
  steps: Step[]
  cleanup: Step[]
}

const FORBIDDEN_KEYS = /^(sleep|wait_ms|pause|delay|wait_for_timeout|timeout_ms)$/i
const SECRET_NAME = /pass(word)?|secret|token|pwd|credential/i

export function isSecretName(name: string): boolean {
  return SECRET_NAME.test(name)
}

/** Every label or text a ui element names (what the user must see), for the catalogue check. */
export function labelsOf(el: UiElement): string[] {
  const out: string[] = []
  for (const [verb, arg] of Object.entries(el)) {
    // `screenshot` and `save` name no text of the screen; `record_text` names the NOTE the run keeps,
    // not a text the user must see (T-4372); `expect_value_shape` names a test id and a shape, no
    // text of the screen (T-4485).
    if (verb === 'screenshot' || verb === 'save' || verb === 'record_text' || verb === 'expect_value_shape') continue
    if (verb === 'open') {
      if (typeof arg === 'string' && arg.startsWith('menu:')) out.push(arg.slice(5))
    } else if (verb === 'fill' || verb === 'select') {
      if (arg && typeof arg === 'object') out.push(...Object.keys(arg as object))
      if (verb === 'select' && arg && typeof arg === 'object') {
        out.push(...Object.values(arg as Record<string, unknown>).filter((v): v is string => typeof v === 'string'))
      }
    } else if (verb === 'click') {
      if (typeof arg === 'string') out.push(arg)
    } else if (verb === 'upload') {
      // T-4937: the key names the control the file is attached to: the text the user reads, or the
      // test id of a control with no visible text of its own (a drop zone holds a hidden input,
      // components/ui/DropZone.tsx). A test id is not a text of the screen, so it is not checked
      // against the catalogue: a name without a space is one.
      if (arg && typeof arg === 'object') {
        for (const label of Object.keys(arg as Record<string, unknown>)) {
          if (label.includes(' ')) out.push(label)
        }
      }
    } else if (typeof arg === 'string') {
      out.push(arg)
    }
  }
  return out.filter((l) => !l.includes('${'))
}

function plain(v: unknown): v is Record<string, unknown> {
  return typeof v === 'object' && v !== null && !Array.isArray(v)
}

function mentionsProductionTenant(v: unknown): boolean {
  if (Array.isArray(v)) return v.some(mentionsProductionTenant)
  if (!plain(v)) return false
  return Object.entries(v).some(([k, x]) => (/^tenant_?type$/i.test(k) && x === 'production') || mentionsProductionTenant(x))
}

/** The problems of one scenario object against the format page, one sentence each; empty = the file obeys the format.
 *  `catalogueText` is the text of the file named by `scenario.catalogue` (read by the caller). */
export function validateScenario(raw: unknown, catalogueText?: string): string[] {
  const p: string[] = []
  if (!plain(raw)) return ['the file is not a JSON object']
  const s = raw as Record<string, unknown>
  if (typeof s.id !== 'string' || !s.id) p.push('header: id is missing')
  if (s.mode !== 'browser') p.push('header: mode must be "browser"')
  if (!LANGUAGES.includes(s.language as never)) p.push('header: language must be en, ru or kk')
  if (typeof s.viewport !== 'string' || !/^\d{3,4}x\d{3,4}$/.test(s.viewport)) p.push('header: viewport must look like 1440x900')
  const actors = plain(s.actors) ? (s.actors as Record<string, unknown>) : {}
  const actorNames = new Set<string>(['admin', ...Object.keys(actors)])
  for (const [name, a] of Object.entries(actors)) {
    if (!plain(a) || (a.login !== 'platform' && a.login !== 'password' && a.login !== 'blank')) p.push(`actor ${name}: login must be platform, password or blank`)
    else if (a.login === 'password' && (typeof a.username !== 'string' || typeof a.password !== 'string')) {
      p.push(`actor ${name}: a password actor needs username and password (usually "\${var}" values)`)
    }
  }
  if (!Array.isArray(s.steps) || s.steps.length === 0) p.push('steps: a scenario needs at least one step')
  if (!Array.isArray(s.cleanup) || s.cleanup.length === 0) p.push('cleanup: a scenario needs a cleanup list (it always runs)')
  if (s.outputs !== undefined) {
    // T-4994: the hand-over of a block: a list of the names of the values of the run.
    if (!Array.isArray(s.outputs) || s.outputs.length === 0) p.push('header: outputs must be a non-empty list of names')
    else {
      for (const name of s.outputs) {
        if (typeof name !== 'string' || !/^[A-Za-z0-9_.]+$/.test(name)) {
          p.push(`header: outputs name "${String(name)}" must be a name of a value of the run (letters, digits, dots and underscores)`)
        }
      }
    }
  }
  const ids = new Set<string>()
  const labels: string[] = []
  const all: [string, unknown][] = [
    ...((Array.isArray(s.steps) ? s.steps : []) as unknown[]).map((x): [string, unknown] => ['step', x]),
    ...((Array.isArray(s.cleanup) ? s.cleanup : []) as unknown[]).map((x): [string, unknown] => ['cleanup', x]),
  ]
  for (const [where, st] of all) {
    if (!plain(st)) {
      p.push(`${where}: not an object`)
      continue
    }
    const id = typeof st.id === 'string' ? st.id : ''
    const at = `${where} ${id || '(no id)'}`
    if (!id) p.push(`${at}: id is missing`)
    else if (ids.has(id)) p.push(`${at}: id is used twice`)
    ids.add(id)
    if (typeof st.actor !== 'string' || !actorNames.has(st.actor)) p.push(`${at}: actor "${String(st.actor)}" is not admin or declared in actors`)
    for (const k of Object.keys(st)) if (FORBIDDEN_KEYS.test(k)) p.push(`${at}: "${k}" is a fixed sleep; wait for a text instead (wait_s, poll)`)
    const hasUi = st.ui !== undefined
    const hasDo = st.do !== undefined
    const hasMail = st.mail !== undefined
    const kinds = [hasUi, hasDo, hasMail].filter(Boolean).length
    if (kinds !== 1) p.push(`${at}: a step has exactly one of "do", "ui" or "mail", not ${kinds > 1 ? 'both' : 'neither'}`)
    if (where === 'cleanup' && hasMail) p.push(`${at}: cleanup steps are API calls (do), not mail`)
    if (hasMail) {
      const m = st.mail
      if (!plain(m) || typeof m.to !== 'string' || !m.to || !plain(m.save) || Object.keys(m.save).length === 0) {
        p.push(`${at}: mail needs "to" and a non-empty "save" (name -> pattern)`)
      } else {
        for (const [k, pat] of Object.entries(m.save)) {
          try {
            new RegExp(String(pat), 'm')
          } catch {
            p.push(`${at}: mail save "${k}" is not a valid pattern`)
          }
        }
      }
    }
    if (where === 'cleanup' && hasUi) p.push(`${at}: cleanup steps are API calls (do), not ui`)
    if (hasDo) {
      const d = st.do
      if (!plain(d) || !API_METHODS.includes(d.api as never) || typeof d.path !== 'string' || !d.path.startsWith('/')) {
        p.push(`${at}: do needs api (${API_METHODS.join('|')}) and a path starting with /`)
      }
      if (plain(d) && mentionsProductionTenant(d.body)) p.push(`${at}: a scenario never makes a production-type tenant (the purge refuses it)`)
      // T-5542: the key of the `Idempotency-Key` header of a write step: a text, not empty and at
      // most the 200 bytes the route reads (lib/letflow/modules/mes_core/router.ex::idempotency_key/1).
      if (plain(d) && d.idempotency_key !== undefined) {
        const key = d.idempotency_key
        if (typeof key !== 'string' || key.trim() === '') {
          p.push(`${at}: idempotency_key must be a non-empty text (the key of the Idempotency-Key header)`)
        } else if (Buffer.byteLength(key, 'utf8') > 200) {
          p.push(`${at}: idempotency_key must be at most 200 bytes (the cap of the key the route reads)`)
        }
      }
      if (!plain(st.expect) || typeof st.expect.status !== 'number') p.push(`${at}: an API step needs expect.status`)
      if (plain(st.expect) && st.expect.json !== undefined) {
        const wants = st.expect.json
        if (!plain(wants)) p.push(`${at}: expect.json is a map of path -> the value at it`)
        else {
          for (const [path, want] of Object.entries(wants)) {
            if (!path.startsWith('$.')) p.push(`${at}: expect.json path "${path}" must start with $.`)
            if (/\[\d+\]/.test(path)) {
              p.push(`${at}: expect.json path "${path}" counts a list item; name it by its key ($.items[?name=x].field)`)
            }
            if (!['string', 'number', 'boolean'].includes(typeof want)) {
              p.push(`${at}: expect.json "${path}" wants a text, a number or a boolean`)
            }
          }
        }
      }
      if (plain(st.save)) for (const k of Object.keys(st.save)) if (isSecretName(k) && where === 'cleanup') p.push(`${at}: cleanup saves nothing`)
    }
    if (hasUi) {
      if (!Array.isArray(st.ui) || st.ui.length === 0) p.push(`${at}: ui must be a non-empty list`)
      else {
        for (const el of st.ui as unknown[]) {
          const keys = plain(el) ? Object.keys(el) : []
          if (keys.length !== 1) {
            p.push(`${at}: one element of ui is ONE verb (got ${keys.length} keys)`)
            continue
          }
          const verb = keys[0]
          if (!VERBS.includes(verb as Verb)) {
            p.push(`${at}: unknown verb "${verb}" (known: ${VERBS.join(', ')})`)
            continue
          }
          const arg = (el as Record<string, unknown>)[verb]
          if (verb === 'fill' && plain(arg)) {
            for (const [label, val] of Object.entries(arg)) {
              if (/^tenant type$/i.test(label) && val === 'production') p.push(`${at}: a scenario never makes a production-type tenant`)
            }
          }
          if (verb === 'save' && plain(arg)) {
            for (const k of Object.keys(arg)) if (isSecretName(k)) p.push(`${at}: save "${k}": a password or token is never saved (rule 3)`)
          }
          if (verb === 'record_text' && (typeof arg !== 'string' || arg.trim() === '')) {
            p.push(`${at}: record_text needs the name of the note the run keeps (a non-empty string)`)
          }
          if (verb === 'expect_row_order') {
            // The verb names the rows whose order the run knows: a list of at least two texts.
            if (!Array.isArray(arg) || arg.length < 2) {
              p.push(`${at}: expect_row_order needs a list of at least two texts (the rows whose order the run knows)`)
            } else if (arg.some((t) => typeof t !== 'string' || t.trim() === '')) {
              p.push(`${at}: expect_row_order takes non-empty texts (the text of a row)`)
            }
          }
          if (verb === 'expect_value_shape') {
            // T-4485: the element that holds the value (its test id) and the shape it must have.
            if (!plain(arg) || typeof (arg as { id?: unknown }).id !== 'string' || !(arg as { id: string }).id) {
              p.push(`${at}: expect_value_shape needs the test id of the element that holds the value`)
            }
            if (!plain(arg) || typeof (arg as { pattern?: unknown }).pattern !== 'string' || !(arg as { pattern: string }).pattern) {
              p.push(`${at}: expect_value_shape needs the shape the value must have (a pattern)`)
            } else {
              try {
                new RegExp((arg as { pattern: string }).pattern)
              } catch {
                p.push(`${at}: expect_value_shape pattern "${(arg as { pattern: string }).pattern}" is not a valid pattern`)
              }
            }
          }
          if (verb === 'upload') {
            // T-4937: the control the file is attached to, and the file: its name and the KIND of
            // its bytes. The bytes themselves are never in a scenario: the driver generates them.
            if (!plain(arg) || Object.keys(arg).length === 0) {
              p.push(`${at}: upload needs a control to attach the file to ({"<label>": {"name": ..., "from": "generated:<kind>"}})`)
            } else {
              for (const [label, spec] of Object.entries(arg)) {
                if (!plain(spec)) {
                  p.push(`${at}: upload "${label}" needs {"name": ..., "from": "generated:<kind>"}`)
                  continue
                }
                for (const k of Object.keys(spec)) {
                  if (k !== 'name' && k !== 'from') {
                    p.push(`${at}: upload "${label}": only "name" and "from" are allowed (the driver generates the bytes)`)
                  }
                }
                const name = (spec as { name?: unknown }).name
                if (typeof name !== 'string' || name.trim() === '') {
                  p.push(`${at}: upload "${label}" needs a "name" (the file name the browser sees)`)
                }
                const from = (spec as { from?: unknown }).from
                if (typeof from !== 'string' || !from.startsWith('generated:')) {
                  p.push(`${at}: upload "${label}" needs a "from" of the form "generated:<kind>" (known kinds: ${UPLOAD_KINDS.join(', ')})`)
                  continue
                }
                const kind = from.slice('generated:'.length)
                if (!UPLOAD_KINDS.includes(kind as UploadKind)) {
                  p.push(`${at}: upload "${label}": the kind "${kind}" is not known (known kinds: ${UPLOAD_KINDS.join(', ')})`)
                  continue
                }
                const extension = UPLOAD_KIND_INFO[kind as UploadKind].extension
                if (typeof name === 'string' && name.trim() !== '' && !name.toLowerCase().endsWith(extension)) {
                  p.push(`${at}: upload "${label}": the file name "${name}" must end with "${extension}" (the kind ${kind})`)
                }
              }
            }
          }
          labels.push(...labelsOf(el as UiElement))
        }
      }
    }
    if (st.poll !== undefined) {
      const po = st.poll
      if (!plain(po) || typeof po.every_s !== 'number' || typeof po.for_s !== 'number' || po.every_s <= 0 || po.for_s < po.every_s) {
        p.push(`${at}: poll needs every_s > 0 and for_s >= every_s`)
      }
    }
    if (st.skip_if !== undefined) {
      // T-4994: the step runs only when the state of the run says so.
      const si = st.skip_if
      if (!plain(si) || typeof si.var !== 'string' || !si.var) {
        p.push(`${at}: skip_if needs the name of the variable it reads ("var")`)
      } else if ((si.equals === undefined) === (si.not_equals === undefined)) {
        p.push(`${at}: skip_if needs exactly one of "equals" and "not_equals"`)
      } else if (si.equals !== undefined && typeof si.equals !== 'string') {
        p.push(`${at}: skip_if "equals" must be a text`)
      } else if (si.not_equals !== undefined && typeof si.not_equals !== 'string') {
        p.push(`${at}: skip_if "not_equals" must be a text`)
      }
    }
    if (st.limit !== undefined) {
      // T-5252: the recorded limit of the environment of the step. A limit without the status of
      // the refusal, without the code or without the reason is no limit.
      const li = st.limit
      if (!plain(li) || typeof li.status !== 'number' || !Number.isInteger(li.status)) {
        p.push(`${at}: limit needs the status of the refusal (a number)`)
      }
      if (li !== undefined && plain(li) && li.code !== undefined && typeof li.code !== 'string') {
        p.push(`${at}: limit "code" must be a text`)
      }
      if (!plain(li) || typeof li.because !== 'string' || li.because.trim() === '') {
        p.push(`${at}: limit needs "because": why the walk cannot be performed here`)
      }
      if (!st.do) {
        p.push(`${at}: limit is the answer of a route, so the step needs a "do"`)
      }
    }
  }
  if (typeof s.catalogue === 'string') {
    if (catalogueText === undefined) p.push(`catalogue: ${s.catalogue} could not be read`)
    else for (const l of new Set(labels)) if (!catalogueText.includes(l)) p.push(`label "${l}" is not in the catalogue ${s.catalogue}`)
  }
  return p
}

/**
 * The month before the day of `now`, as the variables `previous_month_year` and `previous_month` of a run: a
 * screen that opens "the month before today" is cleaned by an API step that names that month in its path, and
 * a scenario never writes a calendar date itself (T-4414).
 */
export function previousMonthVars(now: Date): { previous_month_year: string; previous_month: string } {
  const month = now.getMonth()
  return month === 0
    ? { previous_month_year: String(now.getFullYear() - 1), previous_month: '12' }
    : { previous_month_year: String(now.getFullYear()), previous_month: String(month) }
}

/**
 * The year of the day of `now` in the default tenant zone, as the variable `run_year` of a run. An order of a
 * series that counts per year (К, П) is approved only in the year of its order date (the server answers
 * `order_date_outside_period`), so its date takes this year and never `previous_month_year`, which names the
 * year before in January (T-5590).
 */
export function runYearVars(now: Date): { run_year: string } {
  return { run_year: new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Almaty', year: 'numeric' }).format(now) }
}

/** `${name}` templating; a name with no value is an error, never an empty string.
 *  T-4987: the error is a HARNESS error (the file names a variable the run has no value for), so
 *  its message carries the prefix `HARNESS: `. */
export function subst(text: string, vars: Record<string, string>): string {
  return text.replace(/\$\{([A-Za-z0-9_.]+)\}/g, (_m, name: string) => {
    if (!(name in vars)) throw new HarnessError(`variable ${name} has no value`)
    return vars[name]
  })
}

export function substDeep<T>(v: T, vars: Record<string, string>): T {
  if (typeof v === 'string') return subst(v, vars) as unknown as T
  if (Array.isArray(v)) return v.map((x) => substDeep(x, vars)) as unknown as T
  if (plain(v)) return Object.fromEntries(Object.entries(v).map(([k, x]) => [subst(k, vars), substDeep(x, vars)])) as unknown as T
  return v
}

/** Replace every known secret value; short values (under 4 chars) are left, they would blank ordinary words. */
export function redact(text: string, secrets: Iterable<string>): string {
  let out = text
  for (const s of secrets) if (s.length >= 4) out = out.split(s).join('***')
  return out
}

/** `step <id> | verb <verb> | expected <what> | saw <text>`: ONE line, no secret, no stack. */
export function failureLine(f: { id: string; verb: string; expected: string; saw: string }, secrets: Iterable<string> = []): string {
  const one = (t: string) => t.replace(/\s+/g, ' ').trim().slice(0, 240)
  return redact(`step ${one(f.id)} | verb ${one(f.verb)} | expected ${one(f.expected)} | saw ${one(f.saw) || 'nothing'}`, secrets)
}

/** A refusal the user can read: a sentence of a few words, never the generic failure toast. */
export function isReadableRefusal(text: string): boolean {
  const t = text.replace(/\s+/g, ' ').trim()
  return t.length >= 15 && t.split(' ').length >= 3 && !/the action failed/i.test(t)
}

/** `$.a.b` / `a.b` read from a parsed JSON answer, as a string; undefined when absent.
 *  The reader is `jsonPath` (the reader of `expect.json`), so a path of a `save` names a list item by
 *  its KEY the same way (`$.items[?node_name=x].id`); a path that counts a list item
 *  (`$.items.0.id`) names nothing and reads nothing (T-3105: a list that grows must not move a read). */
export function readPath(json: unknown, path: string): string | undefined {
  const found = jsonPath(json, path)
  if (!found.ok) return undefined
  const value = found.value
  return value === undefined || value === null ? undefined : typeof value === 'string' ? value : JSON.stringify(value)
}

/** `$.a.b[?key=value].c`: the part of a path that names a list item by its key (`key=value`), or null. */
function selectorOf(path: string): { key: string; value: string } | null {
  const m = /\[\?([A-Za-z0-9_-]+)=([^\]]+)\]/.exec(path)
  return m ? { key: m[1], value: m[2] } : null
}

/** The name of the thing a path asks for: the key of the list item it names, else its last field. */
export function wantedName(path: string, fallback: string): string {
  const sel = selectorOf(path)
  if (sel) return sel.value
  const parts = path.replace(/^\$\.?/, '').split(/[.[]/).filter(Boolean)
  return parts.length ? parts[parts.length - 1] : fallback
}

/** `$.a.b[?key=value].c` read from a parsed JSON answer; `ok` is false when the path is not there.
 *  A list item is NAMED by its key, never counted (T-3105 of the API runner: a list that grows must not move a read). */
export function jsonPath(doc: unknown, path: string): { ok: boolean; value?: unknown } {
  let cur: unknown = doc
  const rest = path.replace(/^\$\.?/, '')
  let at = 0
  while (at < rest.length) {
    const m = /^\.?([A-Za-z0-9_-]+)|^\[\?([^\]]+)\]/.exec(rest.slice(at))
    if (!m) return { ok: false }
    at += m[0].length
    if (m[1] !== undefined) {
      if (!plain(cur) || !(m[1] in cur)) return { ok: false }
      cur = cur[m[1]]
    } else {
      if (!Array.isArray(cur)) return { ok: false }
      const pairs = m[2].split('&').map((p) => {
        const [k, ...rest2] = p.split('=')
        return [k, rest2.join('=')] as const
      })
      const item = cur.find((x) => plain(x) && pairs.every(([k, v]) => String(x[k]) === v))
      if (!item) return { ok: false }
      cur = item
    }
  }
  return { ok: true, value: cur }
}

/** The verdict of the `expect.json` of an API step: every path must hold its value.
 *  The message names the WANTED values and the MISSING ones (the key of the item a path names), so a reader of the
 *  one failure line knows which module (or row) is not there (T-4507). */
export function jsonVerdict(doc: unknown, wants: Record<string, unknown>): { ok: boolean; expected: string; saw: string } {
  const wanted: string[] = []
  const missing: string[] = []
  const wrong: string[] = []
  for (const [path, want] of Object.entries(wants)) {
    const text = typeof want === 'string' ? want : JSON.stringify(want)
    wanted.push(text)
    const found = jsonPath(doc, path)
    if (!found.ok) {
      missing.push(wantedName(path, text))
      continue
    }
    const value = found.value
    const same = typeof want === 'string' ? value === want : JSON.stringify(value) === text
    if (!same) wrong.push(`${wantedName(path, text)}: got ${JSON.stringify(value ?? null)}`)
  }
  if (!missing.length && !wrong.length) return { ok: true, expected: wanted.join(', '), saw: 'as expected' }
  const seen = [
    missing.length ? `missing: ${missing.join(', ')}` : '',
    ...wrong,
  ].filter(Boolean)
  return { ok: false, expected: wanted.join(', '), saw: seen.join('; ') }
}

/** A purge that does not answer 200 FAILS the scenario (PM, 10 Dec 2026), whatever the step expects. */
export function expectedStatus(step: Step): number {
  const path = step.do?.path ?? ''
  return /\/purge\/?$/.test(path) ? 200 : (step.expect?.status ?? 200)
}

/**
 * T-5252: True when the answer IS the recorded limit of the step: the status the limit names and,
 * when the limit names a code, the code of the answer (the `detail` of the problem body).
 *
 * The limit is read only where the answer does NOT hold what the step expects, so a file that wants
 * the refusal as its own outcome (it expects the status) is never stopped by a limit.
 */
export function answerIsLimit(limit: StepLimit | undefined, status: number, detail: unknown): boolean {
  if (!limit) return false
  if (limit.status !== status) return false
  if (limit.code === undefined) return true
  return typeof detail === 'string' && detail === limit.code
}
