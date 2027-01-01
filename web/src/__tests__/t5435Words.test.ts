/** t5435Words.test.ts — T-5435 (the GUI audit of 29 Dec 2026): the words the owner decided hold, and the
 *  word "tenant" is gone from the company screens.
 *
 *  The test reads the catalogues only: the message catalogues of the tree, the glossary and the two
 *  catalogues the decided words live in. It names the word, the file and the line, so a catalogue that
 *  carries the old word is found without a browser and without a screen.
 *
 *  The screens of the platform operator keep the word "tenant": there it is the right word
 *  (`pages/admin/tenants` — the owner of the platform registers the tenants there).
 */
import { describe, it, expect } from 'vitest'
import { readFileSync, readdirSync, statSync } from 'node:fs'
import path from 'node:path'

import { GLOSSARY } from '@/i18n/glossary'

const REPO_ROOT = path.resolve(__dirname, '../../..')
const SRC = path.join(REPO_ROOT, 'web', 'src')

/** The words the owner took off the company screens: the Russian and the Kazakh of the word "tenant"
 *  (T-5435). The audit named «тенант»; the product also wrote «арендатор» (the same word in the
 *  technical sense), so both spellings are refused. The Kazakh of the word in the catalogues of the
 *  process designer was «жалғауда» (and «жалғауға»); the bare «жалғау» is a word of its own in Kazakh
 *  (the ending of an address), so it is not refused. */
const BANNED_WORDS = ['тенант', 'тұрант', 'арендатор', 'жалғауда', 'жалғауға']

/** The screens of the platform operator: there the word "tenant" is the right word. */
const PLATFORM_OPERATOR = path.join('pages', 'admin', 'tenants')

/** The screens of the platform operator, for the English word. The platform registers the tenants,
 *  a service has an owner tenant and a notification of the platform names the tenant it is about:
 *  there the word is the right word, so the English of those screens is not checked. */
const PLATFORM_OPERATOR_SCREENS = [
  PLATFORM_OPERATOR,
  path.join('pages', 'admin', 'onboarding'),
  path.join('pages', 'admin', 'services'),
  path.join('pages', 'admin', 'platformScreensMessages.ts'),
  path.join('pages', 'admin', 'notificationTemplatesMessages.ts'),
]

/** The entries of the menu of the platform operator: there the word "tenant" is the right word. */
const PLATFORM_NAV_ROUTES = ['/admin/tenants', '/admin/onboarding/new']

/** The catalogues that do not end in `Messages.ts` but hold the texts of a screen. */
const EXTRA_CATALOGUES = [path.join('components', 'ui', 'DateField.tsx')]

function walk(dir: string, out: string[] = []): string[] {
  for (const entry of readdirSync(dir)) {
    const full = path.join(dir, entry)
    if (statSync(full).isDirectory()) walk(full, out)
    else if (entry.endsWith('Messages.ts')) out.push(full)
  }
  return out
}

/** Every catalogue of the tree, the platform operator screens apart. */
function companyCatalogues(): string[] {
  const files = walk(SRC).concat(EXTRA_CATALOGUES.map((p) => path.join(SRC, p)))
  return files.filter((f) => !f.includes(PLATFORM_OPERATOR))
}

/** Every catalogue of the tree, the screens of the platform operator apart (the English word). */
function companyEnglishCatalogues(): string[] {
  return walk(SRC).filter((f) => !PLATFORM_OPERATOR_SCREENS.some((p) => f.includes(p)))
}

/** One finding: the word, the file and the line it stands on. */
interface Finding {
  word: string
  file: string
  line: number
  text: string
}

function findWord(files: string[], word: string): Finding[] {
  const found: Finding[] = []
  for (const file of files) {
    const lines = readFileSync(file, 'utf8').split('\n')
    lines.forEach((text, i) => {
      if (text.toLowerCase().includes(word.toLowerCase())) {
        found.push({ word, file: path.relative(REPO_ROOT, file), line: i + 1, text: text.trim() })
      }
    })
  }
  return found
}

/** The same, for a text that must not be there any more (the old word of a screen). */
function findText(files: string[], needle: string): Finding[] {
  const found: Finding[] = []
  for (const file of files) {
    const lines = readFileSync(file, 'utf8').split('\n')
    lines.forEach((text, i) => {
      if (text.includes(needle)) {
        found.push({ word: needle, file: path.relative(REPO_ROOT, file), line: i + 1, text: text.trim() })
      }
    })
  }
  return found
}

/** The words of a catalogue: the quoted texts of a line. The keys of a catalogue are code (an id of a
 *  message, a name of a field), not the words a person reads, so a ban on a word looks here. */
function literalsOf(line: string): string[] {
  const out: string[] = []
  const re = /'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"/g
  let m: RegExpExecArray | null
  while ((m = re.exec(line)) !== null) out.push(m[1] ?? m[2] ?? '')
  return out
}

/** The word in the texts of a catalogue (not in its keys). */
function findWordInText(files: string[], word: string): Finding[] {
  const found: Finding[] = []
  for (const file of files) {
    const lines = readFileSync(file, 'utf8').split('\n')
    lines.forEach((text, i) => {
      if (literalsOf(text).some((t) => t.toLowerCase().includes(word.toLowerCase()))) {
        found.push({ word, file: path.relative(REPO_ROOT, file), line: i + 1, text: text.trim() })
      }
    })
  }
  return found
}

/** The word in the texts of a catalogue (not in its keys): the key of an entry is code (an id of a
 *  message, a name of a property), not a word a person reads. */
function findWordInEntryTexts(files: string[], word: string): Finding[] {
  const found: Finding[] = []
  for (const file of files) {
    const lines = readFileSync(file, 'utf8').split('\n')
    lines.forEach((text, i) => {
      const { texts } = entryOf(text)
      if (texts.some((t) => t.toLowerCase().includes(word.toLowerCase()))) {
        found.push({ word, file: path.relative(REPO_ROOT, file), line: i + 1, text: text.trim() })
      }
    })
  }
  return found
}

/** A line of a catalogue: the key of the entry (when the line has one) and the texts of its value.
 *  The keys are code (an id of a message, a route), not the words a person reads, so a ban on a word
 *  looks at the texts only. */
function entryOf(line: string): { key: string | null; texts: string[] } {
  const m = /^\s*(?:'([^']*)'|"([^"]*)")\s*:\s*(.*)$/.exec(line)
  const key = m ? (m[1] ?? m[2] ?? null) : null
  const rest = m ? m[3] : line
  return { key, texts: literalsOf(rest) }
}

/** A value that is a name and not a text: a route, an id, a test id. */
function isIdentifier(value: string): boolean {
  return /^[a-z0-9_.\-/]+$/.test(value)
}

/** The English word "tenant" in the texts of the company catalogues (the keys are not texts). */
function findEnglishTenant(files: string[]): Finding[] {
  const found: Finding[] = []
  for (const file of files) {
    const lines = readFileSync(file, 'utf8').split('\n')
    lines.forEach((text, i) => {
      const { key, texts } = entryOf(text)
      if (key !== null && PLATFORM_NAV_ROUTES.includes(key)) return
      if (texts.some((t) => !isIdentifier(t) && /\btenants?\b/i.test(t))) {
        found.push({ word: 'tenant', file: path.relative(REPO_ROOT, file), line: i + 1, text: text.trim() })
      }
    })
  }
  return found
}

const catalogue = (rel: string): string => readFileSync(path.join(SRC, rel), 'utf8')

/** The areas whose place is a storage place (the design of 1 Jan 2027, "One word for a place").
 *  The assets keep "place": an asset also stands in an office or a hall, which is no storage place. */
const STORAGE_PLACE_AREAS = [
  path.join('modules', 'stock'),
  path.join('modules', 'codes'),
  path.join('modules', 'catalog_items'),
  path.join('pages', 'tasks'),
  path.join('modules', 'locations'),
]

/** The area of the assets: the word of its place is "place" / Место / орын. */
const ASSET_AREA = path.join('modules', 'assets')

/** The values that keep a word the rule does not reach, named one by one (the key of the entry).
 *  The key is code (an id of a message), the value is the word a person reads. */
const PLACE_WORD_EXCEPTIONS: Record<string, string[]> = {
  // the position of the place in the tree: the section names the place, not the tree
  [path.join('modules', 'locations', 'locationsMessages.ts')]: ['locations.tree.sectionPlace'],
  // the name of the transfer: the document kind and the cause of the movement of a goods
  [path.join('modules', 'stock', 'documents', 'documentsMessages.ts')]: ['stock.doc.kind.transfer'],
  [path.join('modules', 'catalog_items', 'catalogItemsItemsMessages.ts')]: ['catalog_items.items.cause.transfer'],
}

/** The language of every line of a catalogue. The catalogues open their blocks in two shapes:
 *  `const countsEn: Record<string, string> = {` and `  en: {`. */
function languageOfLines(file: string): Map<number, string> {
  const lines = readFileSync(file, 'utf8').split('\n')
  const blocks: { lang: string; indent: number; first: number; last: number }[] = []
  lines.forEach((line, i) => {
    const flat = /^(?:export\s+)?const\s+(\w+)\b.*=\s*\{\s*$/.exec(line)
    const nested = /^(\s*)(en|ru|kk):\s*\{\s*$/.exec(line)
    if (!flat && !nested) return
    let lang: string
    let indent = 0
    if (flat) {
      const name = flat[1]
      if (/En$/.test(name)) lang = 'en'
      else if (/Ru$/.test(name)) lang = 'ru'
      else if (/Kk$/.test(name)) lang = 'kk'
      else if (/^(en|ru|kk)$/i.test(name)) lang = name.toLowerCase()
      else return
    } else if (nested) {
      lang = nested[2]
      indent = nested[1].length
    } else {
      return
    }
    let last = lines.length
    for (let j = i + 1; j < lines.length; j++) {
      const stripped = lines[j].trim()
      const cur = lines[j].length - lines[j].trimStart().length
      if ((stripped === '}' || stripped === '},') && cur <= indent) {
        last = j
        break
      }
    }
    blocks.push({ lang, indent, first: i + 1, last })
  })
  const map = new Map<number, string>()
  for (const b of blocks) {
    for (let n = b.first; n <= b.last; n++) map.set(n, b.lang)
  }
  return map
}

/** The texts of a line of a catalogue: the key of the entry is code, not a word a person reads. */
function valueTextsOf(line: string): { key: string | null; texts: string[] } {
  const m = /^\s*(?:'([^']*)'|"([^"]*)"|([A-Za-z_][\w]*))\s*:\s*(.*)$/.exec(line)
  if (!m) return { key: null, texts: literalsOf(line) }
  return { key: m[1] ?? m[2] ?? m[3] ?? null, texts: literalsOf(m[4]) }
}

/** Why a value of a catalogue says a place the wrong way: the language, the value and the area of
 *  the screen decide it; an empty string means the value names the place the way the area does. */
function placeWordWhy(lang: string, word: string, assets: boolean): string {
  if (lang === 'en') {
    if (/\blocations?\b/i.test(word)) return "the English 'location'"
    if (!assets && /(?<!storage )\bplaces?\b/i.test(word) && !/\bdecimal places?\b/i.test(word)) {
      return "the English 'place' alone"
    }
    return ''
  }
  if (lang === 'ru') {
    // The letters of the Russian are not `\w` in JavaScript, so a word boundary is named
    // with the letters of every script: the old `\b` never stood before a Russian word.
    if (!assets && /(?<![\p{L}])мест\p{L}*(?![\p{L}])/iu.test(word) && !/хранения/iu.test(word)) {
      return "the Russian 'место' alone"
    }
    // a word repeated by a replacement run twice ('Разделы места хранения хранения')
    if (/(?<![\p{L}])(\p{L}{3,})\s+\1(?![\p{L}])/iu.test(word)) {
      return `the Russian '${word.match(/(?<![\p{L}])(\p{L}{3,})\s+\1(?![\p{L}])/iu)?.[1]}' twice`
    }
    return ''
  }
  if (lang === 'kk') {
    // The word of the storage place drops its vowel: «сақтау орны», not «сақтау орыны». The
    // rule stands before the rule of the bare «орын», which the storage place itself is.
    if (/(?<![\p{L}])орынын?(?![\p{L}])/iu.test(word)) {
      return "the Kazakh 'орыны' (the word of the storage place is 'орны')"
    }
    // the verb "to carry out" (орындау, орындалды) is another word; "Орнына" is "instead"
    if (!assets && /(?<![\p{L}])орын(?!дау|даң|дал|дарып)\p{L}*(?![\p{L}])/iu.test(word) && !/сақтау/iu.test(word)) {
      return "the Kazakh 'орын' alone"
    }
    return ''
  }
  return ''
}

/** The word of a place in a value of a catalogue: the word of the area, the language and the value. */
function findPlaceWords(files: string[], assets: boolean): Finding[] {
  const found: Finding[] = []
  for (const file of files) {
    const rel = path.relative(REPO_ROOT, file)
    const languages = languageOfLines(file)
    const lines = readFileSync(file, 'utf8').split('\n')
    lines.forEach((text, i) => {
      const lang = languages.get(i + 1)
      if (!lang) return
      const { key, texts } = valueTextsOf(text)
      const relSrc = path.relative(SRC, file)
      if (key !== null && (PLACE_WORD_EXCEPTIONS[relSrc] ?? []).includes(key)) return
      for (const value of texts) {
        if (!value || isIdentifier(value)) continue
        // a placeholder ({item}, {location}) is the name of a parameter, not a word a person reads
        const word = value.replace(/\{[^}]*\}/g, ' ')
        const why = placeWordWhy(lang, word, assets)
        if (why) found.push({ word: why, file: rel, line: i + 1, text: text.trim() })
      }
    })
  }
  return found
}


describe('T-5435: the decided words hold', () => {
  it('the glossary holds the words the owner decided (29 Dec 2026)', () => {
    expect(GLOSSARY['common.company']).toEqual({ en: 'company', ru: 'компания', kk: 'компания' })
    expect(GLOSSARY['nav.runningProcesses']).toEqual({
      en: 'Running processes',
      ru: 'Запущенные процессы',
      kk: 'Іске қосылған процестер',
    })
    expect(GLOSSARY['common.storagePlace']).toEqual({
      en: 'storage place',
      ru: 'место хранения',
      kk: 'сақтау орны',
    })
    expect(GLOSSARY['action.download']).toEqual({ en: 'Download', ru: 'Скачать', kk: 'Жүктеп алу' })
    expect(GLOSSARY['action.upload']).toEqual({ en: 'Upload', ru: 'Загрузить', kk: 'Жүктеп салу' })
  })

  it('the menu of the processes, the page of the processes and the tile of the dashboard take the word of the glossary', () => {
    const nav = catalogue(path.join('components', 'layout', 'navMessages.ts'))
    expect(nav).toContain("GLOSSARY['nav.runningProcesses']")
    const board = catalogue(path.join('pages', 'instances', 'instancesMessages.ts'))
    expect(board).toContain("GLOSSARY['nav.runningProcesses']")
    // One name for one place: the tile of the dashboard said "Active processes" of its own.
    const dashboard = catalogue(path.join('pages', 'dashboard', 'TenantDashboardPage.tsx'))
    expect(dashboard).toContain("GLOSSARY['nav.runningProcesses']")
    const dashboardMessages = catalogue(path.join('pages', 'dashboard', 'dashboardMessages.ts'))
    expect(dashboardMessages).not.toContain('activeInstances')
    expect(dashboardMessages).not.toMatch(/Активные процессы/)
    expect(dashboardMessages).not.toMatch(/Белсенді процестер/)
  })

  it('the state of an HR order names the approval it waits for', () => {
    const hr = catalogue(path.join('modules', 'hr', 'hrMessages.ts'))
    expect(hr).toContain("'hr.orders.state.executed': 'Awaiting approval',")
    expect(hr).toContain("'hr.orders.state.executed': 'На утверждении',")
    expect(hr).toContain("'hr.orders.state.executed': 'Бекітуді күтуде',")
    // The old word reads as "carried out": it may not come back.
    expect(findText([path.join(SRC, 'modules', 'hr', 'hrMessages.ts')], "state.executed': 'Исполнен'")).toEqual([])
  })

  it('the Kazakh of the official forms tells the download from the upload', () => {
    const forms = catalogue(path.join('pages', 'admin', 'official-forms', 'officialFormsMessages.ts'))
    expect(forms).toContain("'officialForms.row.download': ['Download', 'Скачать', 'Жүктеп алу']")
    expect(forms).toContain("'officialForms.action.upload': ['Upload template', 'Загрузить шаблон', 'Үлгіні жүктеп салу']")
    // The old word of the download in Kazakh is the word of the upload: it may not come back.
    expect(findText([path.join(SRC, 'pages', 'admin', 'official-forms', 'officialFormsMessages.ts')], "'Жүктеу'")).toEqual([])
  })
})

describe('T-5435: the word "tenant" is gone from the company screens', () => {
  it('no catalogue of a company screen carries the word', () => {
    const files = companyCatalogues()
    const findings = BANNED_WORDS.flatMap((word) => findWord(files, word))
    expect(
      findings.map((f) => `${f.word} in ${f.file}:${f.line} — ${f.text}`),
      'the word "tenant" stands on a company screen; the screens of the platform operator keep it',
    ).toEqual([])
  })

  it('the screens of the platform operator keep the word', () => {
    const files = walk(SRC).filter((f) => f.includes(PLATFORM_OPERATOR))
    expect(files.length).toBeGreaterThan(0)
    expect(findWord(files, 'тенант').length).toBeGreaterThan(0)
  })

  it('no catalogue of a company screen says "tenant" in a text', () => {
    const findings = findEnglishTenant(companyEnglishCatalogues())
    expect(
      findings.map((f) => `${f.word} in ${f.file}:${f.line} — ${f.text}`),
      'the English of a company screen says the company; the screens of the platform operator keep the word',
    ).toEqual([])
  })

  it('the screens of the platform operator keep the English word', () => {
    const files = walk(SRC).filter((f) => PLATFORM_OPERATOR_SCREENS.some((p) => f.includes(p)))
    expect(files.length).toBeGreaterThan(0)
    expect(findEnglishTenant(files).length).toBeGreaterThan(0)
    // The menu of the platform operator keeps it too: the platform registers the tenants.
    const nav = catalogue(path.join('components', 'layout', 'navMessages.ts'))
    expect(nav).toContain("'/admin/tenants': 'Tenants',")
  })

  it('the English of the screens this change touched says the company', () => {
    // The English word of the same catalogue: the ru and the kk of these texts say "company", so
    // the English of the same text may not say "tenant" any more (one catalogue, one word).
    const assets = catalogue(path.join('modules', 'assets', 'assetsMessages.ts'))
    expect(assets).toContain("'assets.field.currencyHint': 'Empty = company currency.',")
    expect(assets).toContain("'assets.field.currencyTenant': 'Company currency',")
    expect(assets).toContain("'assets.error.currency_mismatch': 'The currency must be the company currency.',")
    const maintenance = catalogue(path.join('modules', 'maintenance', 'maintenanceMessages.ts'))
    expect(maintenance).toContain("'maintenance.meters.zoneUnknown': 'The time zone of the company is not known yet: try again in a moment.',")
    expect(maintenance).toContain("'maintenance.plans.limits.capPerRun': 'Orders per company and run',")
    const documents = catalogue(path.join('modules', 'assets', 'documents', 'documentsMessages.ts'))
    expect(documents).toContain("'assets.doc.error.definition_not_active': 'The document type is not active for this company.',")
    const entities = catalogue(path.join('i18n', 'entitiesMessages.ts'))
    expect(entities).toContain("'You do not have permission to write a protected field. Ask a company administrator.',")
    const quick = catalogue(path.join('modules', 'stock', 'quickCount', 'quickCountMessages.ts'))
    expect(quick).toContain("'stock.qc.error.definition_not_active': 'Quick count is not available for this company yet. Ask a company administrator to check the Stock module setup, then try again.',")
    const diagram = catalogue(path.join('i18n', 'processDiagramMessages.ts'))
    expect(diagram).toContain("'The platform function catalogue is not available in this company.',")
    expect(diagram).toContain("'No platform function is available in this company.',")
    expect(diagram).toContain("'The template catalogue is not available in this company.',")
    // The refusals of the signer panel: the ru and the kk of these texts say "your company", so the
    // English of the same texts says it too (one catalogue, one word for the organization).
    const hr = catalogue(path.join('modules', 'hr', 'hrMessages.ts'))
    expect(hr).toContain("'hr.signers.refusal.forbidden': 'You may not keep the company signer of your company.',")
    expect(hr).toContain("'hr.signers.refusal.company': 'That company does not belong to your company, or it is retired.',")
    expect(hr).toContain("'hr.signers.refusal.notfound': 'That period is not a period of your company.',")
    expect(hr).toContain("'hr.signers.refusal.forbidden': 'Вы не можете вести подписанта компании в вашей компании.',")
    expect(hr).toContain("'hr.signers.refusal.forbidden': 'Сіз өз компанияңыздың қол қоюшысын жүргізе алмайсыз.',")
  })

  it('the Kazakh of the process designer says the company too', () => {
    const diagram = catalogue(path.join('i18n', 'processDiagramMessages.ts'))
    expect(diagram).toContain("'Бұл компанияда платформалық функциялар каталогы қолжетімсіз.'")
    expect(diagram).toContain("'Бұл компанияда қолжетімді платформалық функция жоқ.'")
    expect(diagram).toContain("'Бұл компанияда үлгі каталогы қолжетімсіз.'")
    // The old Kazakh word of the company was the word of the tenant: it may not come back.
    expect(findText([path.join(SRC, 'i18n', 'processDiagramMessages.ts')], 'жалғауда')).toEqual([])
  })

  it('the two components that are not a catalogue say the company too', () => {
    const switcher = readFileSync(path.join(SRC, 'auth', 'TenantSwitcher.tsx'), 'utf8')
    expect(switcher).toContain("trigger: 'Switch company'")
    expect(switcher).toContain("failed: 'Could not switch company.'")
    expect(switcher).not.toContain("'Switch tenant'")
    const lifecycle = readFileSync(
      path.join(SRC, 'pages', 'admin', 'moduleLifecycle', 'moduleLifecycleErrors.ts'),
      'utf8',
    )
    expect(lifecycle).toContain('You do not have access to this area. Contact your company administrator.')
    expect(lifecycle).not.toContain('Contact your tenant administrator.')
  })
})

describe('T-5435: one name for a place and an error that says what is allowed', () => {

  it('the sentences of the stock, the codes, the catalogue and the tasks call a place a storage place', () => {
    // The design of 1 Jan 2027 ("One word for a place") is not a rule about the labels only: the
    // sentences of the same screens carry the word too, so one screen shows one name.
    const storage = walk(SRC).filter((f) => STORAGE_PLACE_AREAS.some((a) => f.includes(a)))
    const findings = findPlaceWords(storage, false)
    expect(
      findings.map((f) => `${f.word} in ${f.file}:${f.line} — ${f.text}`),
      'the stock, the codes, the catalogue, the tasks and the module of the places say storage place / место хранения / сақтау орны in every sentence',
    ).toEqual([])
  })

  it('the screens of the assets call the place a place (an asset also stands in an office)', () => {
    // The assets keep "place" (the design of 1 Jan 2027): the word "location" is not it, the word
    // "place" is. The Russian and the Kazakh of the assets keep "Место" and "орын".
    const assets = walk(SRC).filter((f) => f.includes(ASSET_AREA))
    const findings = findPlaceWords(assets, true)
    expect(
      findings.map((f) => `${f.word} in ${f.file}:${f.line} — ${f.text}`),
      'the screens of the assets say place, and their Russian and Kazakh keep Место and орын',
    ).toEqual([])
  })
  it('no catalogue of a company screen names a place with the old words', () => {
    // The owner decided on 1 Jan 2027: the Russian of "location" is gone from the company screens.
    // The stems are matched WITHOUT regard to case («Местонахождение» stood in a sentence, in lower
    // case) and the key of an entry (an id, not a word) is not read.
    const files = companyCatalogues()
    const stems = ['местонахождени', 'локаци']
    const findings = stems.flatMap((stem) => findWordInEntryTexts(files, stem))
    expect(
      findings.map((f) => `${f.word} in ${f.file}:${f.line} — ${f.text}`),
      'the old words of a place are gone from the company screens; the stems are matched without regard to case',
    ).toEqual([])
  })

  it('the count order form names the time zone once (the field names it, the form does not)', () => {
    // The design of 29 Dec 2026: the time zone stands under the time field once per form. The form had
    // the sentence of the field and its own hint below the two date-time fields, so it read it twice.
    const counts = catalogue(path.join('modules', 'stock', 'counts', 'countsMessages.ts'))
    expect(counts).not.toContain('counts.form.timeHint')
    const form = readFileSync(path.join(SRC, 'modules', 'stock', 'counts', 'CountOrderForm.tsx'), 'utf8')
    expect(form).not.toContain('counts.form.timeHint')
    // the shared field of the date-time names it once per form (the first one of the form)
    const field = readFileSync(path.join(SRC, 'components', 'ui', 'DateField.tsx'), 'utf8')
    expect(field).toContain('data-lf-tz-hint')
  })

  it('the count of the quick count calls the place a storage place', () => {
    const quick = catalogue(path.join('modules', 'stock', 'quickCount', 'quickCountMessages.ts'))
    expect(quick).toContain("'stock.qc.location': 'Место хранения',")
    expect(quick).toContain("'stock.qc.location': 'Storage place',")
    expect(quick).toContain("'stock.qc.location': 'Сақтау орны',")
  })

  it('the stock screens call the place a storage place', () => {
    const stock = catalogue(path.join('modules', 'stock', 'stockMessages.ts'))
    expect(stock).toContain("'stock.col.location': 'Storage place',")
    expect(stock).toContain("'stock.col.location': 'Место хранения',")
    expect(stock).toContain("'stock.col.location': 'Сақтау орны',")
    expect(stock).toContain("'stock.filter.location': 'Место хранения',")
    const counts = catalogue(path.join('modules', 'stock', 'counts', 'countsMessages.ts'))
    expect(counts).toContain("'counts.form.locations': 'Storage place roots',")
    expect(counts).toContain("'counts.form.locations': 'Корневые места хранения',")
    expect(counts).toContain("'counts.form.locations': 'Сақтау орындарының түбірлері',")
    const codes = catalogue(path.join('modules', 'codes', 'codesMessages.ts'))
    expect(codes).toContain("'codes.target.location_node': 'Storage place',")
    expect(codes).toContain("'codes.target.location_node': 'Место хранения',")
    expect(codes).toContain("'codes.target.location_node': 'Сақтау орны',")
  })

  it('the asset screens call the place a place (an asset also stands in an office)', () => {
    // The owner decided on 1 Jan 2027: an asset stands in an office or a hall too, which is no
    // storage place, so the asset screens keep the plain word.
    const register = catalogue(path.join('modules', 'assets', 'register', 'registerMessages.ts'))
    expect(register).toContain("'assets.reg.col.location': 'Place',")
    expect(register).toContain("'assets.reg.col.location': 'Место',")
    expect(register).toContain("'assets.reg.col.location': 'Орын',")
    expect(register).toContain("'assets.reg.filter.location': 'Место',")
    const documents = catalogue(path.join('modules', 'assets', 'documents', 'documentsMessages.ts'))
    expect(documents).toContain("'assets.doc.opening.col.location': 'Место',")
    expect(documents).toContain("'assets.doc.opening.col.location': 'Орын',")
    const sheet = catalogue(path.join('modules', 'assets', 'counts', 'assetCountSheetMessages.ts'))
    expect(sheet).toContain("'assets.sheet.field.place': 'Место',")
    expect(sheet).toContain("'assets.sheet.field.place': 'Орны',")
    const counts = catalogue(path.join('modules', 'assets', 'counts', 'assetCountsMessages.ts'))
    expect(counts).toContain("'assets.count.form.locations': 'Корневые места',")
    expect(counts).toContain("'assets.count.form.locations': 'Түбірлік орындар',")
  })

  it('the rule of the word of the storage place refuses the spelling with the vowel', () => {
    // The review of 1 Jan 2027 found 18 strings that wrote «сақтау орыны» / «сақтау орынын»: the word
    // of the storage place drops its vowel («сақтау орны»). The rule read the value, not a list of
    // the words, and every value with «сақтау» was exempt, so it let them pass.
    expect(placeWordWhy('kk', 'Бұл сақтау орыны шығарылған.', false)).not.toBe('')
    expect(placeWordWhy('kk', 'Сақтау орынын құру', false)).not.toBe('')
    // the spelling the design decided passes
    expect(placeWordWhy('kk', 'Бұл сақтау орны шығарылған.', false)).toBe('')
    expect(placeWordWhy('kk', 'Сақтау орнын құру', false)).toBe('')
    // the verb of the assets area is another word
    expect(placeWordWhy('kk', 'Релиз миграцияларын орындап, бетті қайта жүктеңіз.', true)).toBe('')
  })

  it('the catalogues of the branch say the word of the storage place the way the design decided', () => {
    // The strings the review named, one by one: the word of the storage place is «орны».
    const counts = catalogue(path.join('modules', 'stock', 'counts', 'countsMessages.ts'))
    expect(counts).toContain("'counts.scan.place': 'Ағымдағы сақтау орны',")
    expect(counts).toContain("'counts.scan.needPlace': 'Алдымен ағымдағы сақтау орнын таңдаңыз.',")
    const documents = catalogue(path.join('modules', 'stock', 'documents', 'documentsMessages.ts'))
    expect(documents).toContain("'stock.doc.picker.createPlace': 'Сақтау орнын құру',")
    expect(documents).toContain("'stock.doc.picker.noPlaceReason': 'Қойма құжаты тауар жылжитын сақтау орнын көрсетеді.'")
    const stock = catalogue(path.join('modules', 'stock', 'stockMessages.ts'))
    expect(stock).toContain("'stock.balances.cardHint': 'Есепке алу карточкасын басып шығару үшін қорды және сақтау орнын таңдаңыз.',")
    const low = catalogue(path.join('modules', 'stock', 'lowStock', 'lowStockMessages.ts'))
    expect(low).toContain("'stock.low.err.inactive': 'Тауар немесе сақтау орны белсенді емес.',")
    const help = catalogue(path.join('modules', 'stock', 'help', 'stockHelpMessages.ts'))
    expect(help).toContain("'Журналды сүзгілермен тарылтыңыз: тауар, бөлімше, сақтау орны, кезең.',")
    const items = catalogue(path.join('modules', 'catalog_items', 'catalogItemsItemsMessages.ts'))
    expect(items).toContain("'catalog_items.items.form.error.locationInactive': 'Бұл сақтау орны шығарылған.',")
    const locations = catalogue(path.join('modules', 'locations', 'locationsMessages.ts'))
    expect(locations).toContain("'locations.common.parent': 'Аталық сақтау орны',")
    // the count of the tree stands after a number: the Kazakh takes the singular there
    expect(locations).toContain("'locations.tree.countUnit': 'сақтау орны',")
  })

  it('the tile of the dashboard names the process in the singular after a number', () => {
    // The number stands before the word: «Кемінде 3 іске қосылған процесс», not «процестер».
    const dashboard = catalogue(path.join('pages', 'dashboard', 'dashboardMessages.ts'))
    expect(dashboard).toContain("runningProcessesAtLeast: 'Кемінде {n} іске қосылған процесс',")
  })

  it('the module of places is called what its menu entry says', () => {
    const locations = catalogue(path.join('modules', 'locations', 'locationsMessages.ts'))
    expect(locations).toContain("'locations.tree.title': 'Storage places',")
    expect(locations).toContain("'locations.tree.title': 'Места хранения',")
    expect(locations).toContain("'locations.tree.title': 'Сақтау орындары',")
    expect(locations).toContain("'import.type.location_node': 'Storage places',")
    expect(locations).toContain("'import.type.location_node': 'Места хранения',")
    expect(locations).toContain("'import.type.location_node': 'Сақтау орындары',")
    // the tab group of the tree: the word of the place, once (a replacement run twice doubled it)
    expect(locations).toContain("'locations.tree.tabsLabel': 'Storage place sections',")
    expect(locations).toContain("'locations.tree.tabsLabel': 'Разделы места хранения',")
    expect(locations).toContain("'locations.tree.tabsLabel': 'Сақтау орнының бөлімдері',")
    const nav = catalogue(path.join('modules', 'locations', 'locationsNavLabels.ts'))
    expect(nav).toContain("'/admin/locations': 'Storage places',")
    expect(nav).toContain("'/admin/locations': 'Места хранения',")
    expect(nav).toContain("'/admin/locations': 'Сақтау орындары',")
    const lifecycle = catalogue(path.join('pages', 'admin', 'moduleLifecycle', 'moduleInstallInfo.ts'))
    expect(lifecycle).toContain("locations: 'Storage places',")
    expect(lifecycle).toContain("locations: 'Места хранения',")
    expect(lifecycle).toContain("locations: 'Сақтау орындары',")
    const routes = catalogue(path.join('pages', 'admin', 'approval-routes', 'approvalRoutesMessages.ts'))
    expect(routes).toContain(
      "'approvalRoutes.module.locations': ['Storage places', 'Места хранения', 'Сақтау орындары']",
    )
    // The checklist of the first steps names the module the way its menu entry names it (the words of
    // the steps carry the words of the screens they link to).
    const firstSteps = catalogue(path.join('pages', 'dashboard', 'firstStepsMessages.ts'))
    expect(firstSteps).toContain("stepLocation: 'Storage places',")
    expect(firstSteps).toContain("stepLink: 'Storage place links',")
    expect(firstSteps).toContain("stepLocation: 'Места хранения',")
    expect(firstSteps).toContain("stepLink: 'Связи мест хранения',")
    expect(firstSteps).toContain("stepLocation: 'Сақтау орындары',")
    expect(firstSteps).toContain("stepLink: 'Сақтау орындарының байланыстары',")
  })

  it('the error of a field of the org screens says that the value is not accepted', () => {
    const org = catalogue(path.join('modules', 'org', 'orgMessages.ts'))
    // The reason stands after the colon of the label of the field, so it starts with a small letter.
    expect(org).toContain("'org.error.field_invalid': 'this value is not accepted.',")
    expect(org).toContain("'org.error.field_invalid': 'это значение не принимается.',")
    expect(org).toContain("'org.error.field_invalid': 'бұл мән қабылданбайды.',")
    // The banner of a refused field says where to look; it does not repeat the reason.
    expect(org).toContain("'org.error.checkMarkedFields': 'Check the marked fields.',")
    expect(org).toContain("'org.error.checkMarkedFields': 'Проверьте отмеченные поля.',")
    expect(org).toContain("'org.error.checkMarkedFields': 'Белгіленген өрістерді тексеріңіз.',")
    // The old wording said nothing about what is allowed: it may not come back.
    expect(findText([path.join(SRC, 'modules', 'org', 'orgMessages.ts')], 'Недопустимое значение.')).toEqual([])
  })
})

/** The screens the review of 31 Dec named outside the list of the design: the label of the task
 *  detail, the cancel dialog of a start, the start page, the publish toast of a version and the help
 *  of the replay. A running process is a process there too (T-5435). */
const PROCESS_WORD_SCREENS = [
  path.join('lib', 'references', 'referenceMessages.ts'),
  path.join('pages', 'tasks', 'taskMessages.ts'),
  path.join('pages', 'start', 'startEntryMessages.ts'),
  path.join('pages', 'definitions', 'definitionsMessages.ts'),
  path.join('pages', 'help', 'coreHelpMessages.ts'),
]

/** The screens of the owner's list of 31 Dec, 2026 (the five points of "The look at the first screens").
 *  The word "instance" is gone from them: a running process is a process (T-5435). */
const PROCESS_SCREENS = [
  path.join('pages', 'instances', 'instancesMessages.ts'),
  path.join('pages', 'instances', 'instanceDetailMessages.ts'),
  path.join('pages', 'dashboard', 'dashboardMessages.ts'),
  path.join('i18n', 'processDiagramMessages.ts'),
  path.join('pages', 'admin', 'services', 'servicesMessages.ts'),
]

describe('T-5435: the word of a running process (31 Dec 2026)', () => {
  it('no catalogue of the five screens calls a running process an instance', () => {
    const files = PROCESS_SCREENS.map((rel) => path.join(SRC, rel))
    // The Kazakh word of an instance: the spellings the screens used, not the tail of other words
    // ("Создана" is a Russian word of another meaning).
    const words = ['instance', 'экземпляр', 'экземпляры', 'даналар', 'данасын', 'данада', 'дана ']
    const findings = words.flatMap((word) => findWordInText(files, word))
    expect(
      findings.map((f) => `${f.word} in ${f.file}:${f.line} — ${f.text}`),
      'the word "instance" is gone from the list and the page of the running processes, the dashboard, the process diagram and the services page',
    ).toEqual([])
  })

  it('the screens outside the list of the design name a process too', () => {
    const files = PROCESS_WORD_SCREENS.map((rel) => path.join(SRC, rel))
    const words = ['instance', 'экземпляр', 'экземпляры', 'даналар', 'данасын', 'данада', 'дана ']
    const findings = words.flatMap((word) => findWordInEntryTexts(files, word))
    expect(
      findings.map((f) => `${f.word} in ${f.file}:${f.line} — ${f.text}`),
      'the label of the task detail, the cancel dialog, the start page, the publish toast and the help of the replay name a process',
    ).toEqual([])
  })

  it('the list names the process, its number and the name to type', () => {
    const board = catalogue(path.join('pages', 'instances', 'instancesMessages.ts'))
    expect(board).toContain("definition: 'Process',")
    expect(board).toContain("definition: 'Процесс',")
    expect(board).toContain("definitionPlaceholder: 'Type a process name',")
    expect(board).toContain("definitionPlaceholder: 'Введите название процесса',")
    expect(board).toContain("definitionPlaceholder: 'Процесс атауын енгізіңіз',")
    expect(board).toContain("colInstanceId: 'Process number',")
    expect(board).toContain("colInstanceId: 'Номер процесса',")
    expect(board).toContain("colInstanceId: 'Процесс нөмірі',")
  })

  it('My tasks calls the place a storage place', () => {
    const tasks = catalogue(path.join('pages', 'tasks', 'taskMessages.ts'))
    expect(tasks).toContain("location: 'Storage place',")
    expect(tasks).toContain("location: 'Место хранения',")
    expect(tasks).toContain("location: 'Сақтау орны',")
  })

  it('the hint of the meters keeps its first sentence only', () => {
    const maintenance = catalogue(path.join('modules', 'maintenance', 'maintenanceMessages.ts'))
    expect(maintenance).toContain(
      "'maintenance.meters.readAtHint': 'Leave it empty: the reading is stamped with the moment of the entry.',",
    )
    expect(maintenance).toContain(
      "'maintenance.meters.readAtHint': 'Оставьте поле пустым: показание отмечается временем внесения.',",
    )
    expect(maintenance).toContain(
      "'maintenance.meters.readAtHint': 'Өрісті бос қалдырыңыз: көрсеткіш енгізу уақытымен белгіленеді.',",
    )
    // The second sentence named the time zone again; the line above the field names it once.
    expect(findText([path.join(SRC, 'modules', 'maintenance', 'maintenanceMessages.ts')], 'часовом поясе компании')).toEqual([])
    expect(findText([path.join(SRC, 'modules', 'maintenance', 'maintenanceMessages.ts')], 'компания уақыт белдеуінде')).toEqual([])
  })
})
