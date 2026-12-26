/** departmentWord.test.ts — T-5127
 *
 * The unit of the company structure (`org_unit`) has ONE word per language in every message
 * catalog: en "department", ru "подразделение", kk "бөлімше" (the `org.unit` row of
 * `docs/glossary-ui.md`). The old variants must not come back in a message value. The unit of
 * MEASURE is another term ("Ед. изм.", "Өлшем бірлігі", the unit price) and keeps its words.
 *
 * The catalog files are FOUND (every `*Messages.ts` under `src/` plus `orgNavLabels.ts`), like
 * `catalog-completeness.test.ts` does, so a new catalog is held to the rule with no edit here.
 */
import { describe, it, expect } from 'vitest'
import { readdirSync, readFileSync, statSync } from 'node:fs'
import path from 'node:path'

const SRC = path.resolve(__dirname, '..')

function catalogFiles(dir: string, out: string[] = []): string[] {
  for (const name of readdirSync(dir)) {
    const full = path.join(dir, name)
    if (statSync(full).isDirectory()) {
      if (name === '__tests__' || name === 'node_modules') continue
      catalogFiles(full, out)
    } else if (/(Messages|NavLabels)\.ts$/.test(name)) out.push(full)
  }
  return out
}

/** The old variants and why each one is out. */
const OLD_VARIANTS: { locale: string; why: string; re: RegExp; skip?: RegExp }[] = [
  {
    locale: 'ru',
    why: '"организационная единица" and "единица" of the structure are now "подразделение"',
    re: /Организационн\w* единиц|организационн\w* единиц|Орг\. единиц|Создать единицу|Новая единица|Вышестоящая единица|Все единицы/,
  },
  { locale: 'ru', why: '"отдел" is replaced: a department is not an "отдел" only', re: /\b[Оо]тдел(ы|а|ов)?\b/ },
  {
    locale: 'kk',
    why: '"бірлік" of the structure is now "бөлімше"; the unit of measure and the unit price keep it',
    re: /(^|[^а-яәғқңөұүһі])[Бб]ірлік(гі|гін|тің|тер)?/,
    skip: /Өлшем|өлшем|баға|Баға/,
  },
  { locale: 'kk', why: '"бөлім" (a section) is not the department: "бөлімше"', re: /(^|[^а-яәғқңөұүһі])[Бб]өлім(і|ін|нің)?([^а-яәғқңөұүһі]|$)/, skip: /Байланысты бөлімдер|бөлімін (ашу|пайдаланыңыз)|\{n\}-бөлім|Бөлім қосу|\['Module', 'Модуль', '(Бөлім|Модуль бөлімі)'\]|бөлім \{n\}|entities\.field\.section_id/ },
  { locale: 'kk', why: '"ұйымдық бірлік" is now "бөлімше"', re: /[Ұұ]йымдық бірлік/ },
  { locale: 'en', why: '"org unit" is now "department"', re: /\borg(anisational)? units?\b/i },
  {
    locale: 'en',
    why: 'a bare "unit" of the structure ("another unit", "parent unit", "create unit") is now "department"',
    re: /\b(another|parent|new|create|move|all|the chosen|that) units?\b|\bunits and\b/i,
    skip: /unit (price|of measure)|Unit of|units of production|meter|measure/i,
  },
]

/** (file suffix, line text start, reason) of a value the review decided to keep. Empty: none. */
const ALLOW: { file: string; has: string; reason: string }[] = [
  { file: 'i18n/importMessages.ts', has: 'Тауарларды, бірліктерді', reason: 'units of measure in the import lede' },
  { file: 'catalogItemsItemsMessages.ts', has: "'catalog_items.items.col.unit'", reason: 'the unit of measure of an item' },
  { file: 'maintenanceMessages.ts', has: "'maintenance.meters.unit'", reason: 'the unit a meter counts in' },
  { file: 'maintenanceMessages.ts', has: "'maintenance.meters.emptyHint'", reason: 'the unit a meter counts in' },
  { file: 'maintenanceMessages.ts', has: "'maintenance.plan.classUnit'", reason: 'the unit of the period of a plan' },
]

describe('one word for a department in en, ru and kk (T-5127)', () => {
  const files = catalogFiles(SRC)

  it('finds the catalogs', () => {
    expect(files.length).toBeGreaterThan(50)
  })

  it('no old department variant occurs in a message value', () => {
    const found: string[] = []
    for (const file of files) {
      readFileSync(file, 'utf8')
        .split('\n')
        .forEach((line, i) => {
          if (/^\s*(\/\/|\*|\/\*)/.test(line)) return
          for (const v of OLD_VARIANTS) {
            if (!v.re.test(line) || (v.skip && v.skip.test(line))) continue
            if (ALLOW.some((a) => file.endsWith(a.file) && line.includes(a.has))) continue
            found.push(`${path.relative(SRC, file)}:${i + 1} [${v.locale}] ${v.why}: ${line.trim().slice(0, 120)}`)
          }
        })
    }
    expect(found).toEqual([])
  })

  it('the unit of measure words are still there', () => {
    const stock = readFileSync(path.join(SRC, 'modules/stock/stockMessages.ts'), 'utf8')
    expect(stock).toContain("'stock.col.unit': 'Unit'")
    expect(stock).toMatch(/'stock\.col\.unit': '[^']*Ед\. изм/)
    const docs = readFileSync(path.join(SRC, 'modules/stock/documents/documentsMessages.ts'), 'utf8')
    expect(docs).toContain("'stock.doc.field.unitPrice': 'Бірлік бағасы'")
  })

  it('the three screens name the structure unit with the glossary word', () => {
    const org = readFileSync(path.join(SRC, 'modules/org/orgMessages.ts'), 'utf8')
    expect(org).toContain("'org.units.title': 'Departments'")
    expect(org).toContain("'org.units.title': 'Подразделения'")
    expect(org).toContain("'org.units.title': 'Бөлімшелер'")
  })
})
