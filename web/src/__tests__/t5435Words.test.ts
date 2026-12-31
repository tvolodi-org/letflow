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
 *  technical sense), so both spellings are refused. */
const BANNED_WORDS = ['тенант', 'тұрант', 'арендатор']

/** The screens of the platform operator: there the word "tenant" is the right word. */
const PLATFORM_OPERATOR = path.join('pages', 'admin', 'tenants')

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

const catalogue = (rel: string): string => readFileSync(path.join(SRC, rel), 'utf8')

describe('T-5435: the decided words hold', () => {
  it('the glossary holds the words the owner decided (29 Dec 2026)', () => {
    expect(GLOSSARY['common.company']).toEqual({ en: 'company', ru: 'компания', kk: 'компания' })
    expect(GLOSSARY['nav.runningProcesses']).toEqual({
      en: 'Running processes',
      ru: 'Запущенные процессы',
      kk: 'іске қосылған процестер',
    })
    expect(GLOSSARY['common.storagePlace']).toEqual({
      en: 'storage place',
      ru: 'место хранения',
      kk: 'сақтау орны',
    })
    expect(GLOSSARY['action.download']).toEqual({ en: 'Download', ru: 'Скачать', kk: 'Жүктеп алу' })
    expect(GLOSSARY['action.upload']).toEqual({ en: 'Upload', ru: 'Загрузить', kk: 'Жүктеп салу' })
  })

  it('the menu of the processes and the page of the processes take the word of the glossary', () => {
    const nav = catalogue(path.join('components', 'layout', 'navMessages.ts'))
    expect(nav).toContain("GLOSSARY['nav.runningProcesses']")
    const board = catalogue(path.join('pages', 'instances', 'instancesMessages.ts'))
    expect(board).toContain("GLOSSARY['nav.runningProcesses']")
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
    expect(hr).toContain("'hr.signers.refusal.forbidden': 'Сіз сіздің компанияңызда компанияның қол қоюшысын жүргізе алмайсыз.',")
  })
})

describe('T-5435: one name for a place and an error that says what is allowed', () => {
  it('no catalogue calls a storage place a "location" in Russian', () => {
    const files = companyCatalogues()
    expect(findText(files, 'Местонахождение')).toEqual([])
  })

  it('the count of the quick count calls the place a storage place', () => {
    const quick = catalogue(path.join('modules', 'stock', 'quickCount', 'quickCountMessages.ts'))
    expect(quick).toContain("'stock.qc.location': 'Место хранения',")
    expect(quick).toContain("'stock.qc.location': 'Storage place',")
    expect(quick).toContain("'stock.qc.location': 'Сақтау орны',")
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
