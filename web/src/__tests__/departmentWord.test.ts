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
import { GLOSSARY } from '@/i18n/glossary'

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

/** The quoted VALUES of a catalog line: the key (a quoted string followed by a colon) and the
 *  `{placeholder}` names are left out, so a key such as `org.units.title` is not a value. */
function messageValues(line: string): string[] {
  const out: string[] = []
  const re = /'((?:[^'\\]|\\.)*)'(\s*:)?/g
  for (let m = re.exec(line); m; m = re.exec(line)) {
    if (m[2]) continue
    out.push(m[1].replace(/\{[^}]*\}/g, ''))
  }
  return out
}

/** The old variants and why each one is out. */
// JavaScript `\w` and `\b` are ASCII-only: a Cyrillic word has no word character and no boundary.
// So the rules below spell the endings out and use NOT_CYR as the boundary.
const NOT_CYR = '(?:^|[^А-Яа-яЁёӘәҒғҚқҢңӨөҰұҮүҺһІі])'
const END_CYR = '(?![А-Яа-яЁёӘәҒғҚқҢңӨөҰұҮүҺһІі])'
const OLD_VARIANTS: { locale: string; why: string; re: RegExp; skip?: RegExp; skipKey?: RegExp }[] = [
  {
    locale: 'ru',
    why: '"организационная единица" and "единица" of the structure are now "подразделение"',
    re: /[Оо]рганизационн(?:ая|ые|ых|ую|ой|ой|ым)\s+единиц|Орг\.\s*единиц|Создать единицу|Новая единица|Вышестоящая единица|Все единицы/,
  },
  {
    locale: 'ru',
    why: 'a bare "единица" of the structure is now "подразделение"; the unit of measure keeps it',
    re: new RegExp(NOT_CYR + '[Ее]диниц(?:а|ы|у|е|ей|ам|ами|ах|ой)?' + END_CYR),
    skipKey: /unit_not_valid|periodUnit|procurement\.form\.unit'|hr\.series\.hint\.number|errMasterRetired/,
    skip: /Ед\. изм|единиц\w* измерения|за единицу|Дробные единицы|измерени/i,
  },
  {
    locale: 'ru',
    why: '"отдел" is replaced: a department is not an "отдел" only',
    re: new RegExp(NOT_CYR + '[Оо]тдел(?:ы|а|ов|у|е|ам|ами|ах)?' + END_CYR),
  },
  {
    locale: 'kk',
    why: '"бірлік" of the structure is now "бөлімше"; the unit of measure and the unit price keep it',
    re: new RegExp(NOT_CYR + '[Бб]ірлі(?:к|гі|гін|гіне|гінде|гімен)'),
    skip: /Өлшем|өлшем|баға|Баға/,
  },
  {
    locale: 'kk',
    why: '"бөлім" (a section) is not the department: "бөлімше"',
    re: new RegExp(NOT_CYR + '[Бб]өлім(?:і|ін|нің|ді|дер|дерді|дерін|ден|нен|ге|ке)?' + END_CYR),
    skipKey: /Байланысты бөлімдер|бөлімін (ашу|пайдаланыңыз)|\{n\}-бөлім|Бөлім қосу|Шығарылған бөлім|\['Module', 'Модуль', '(Бөлім|Модуль бөлімі)'\]|бөлім \{n\}|entities\.field\.section_id|permissionDenied|exam\.builder\./,
  },
  { locale: 'kk', why: '"ұйымдық бірлік" is now "бөлімше"', re: /[Ұұ]йымдық бірлік/ },
  { locale: 'en', why: '"org unit" is now "department"', re: /\borg(anisational)? units?\b/i },
  {
    locale: 'en',
    why: 'a bare "unit" of the structure ("Unit", "Unit moved", "Filter by unit", "Create unit") is now "department"',
    re: /\bunits?\b/i,
    skip: /unit (price|of measure|cost)|Unit of|units of production|meter|measure|item, unit, lot/i,
    skipKey: /\.col\.unit'|\.field\.unit'|form\.unit|unitCost|periodUnit|minorUnits|unit_not_valid|unit_invalid|surplus\.unit|'item\.unit'|colUnit|unitPrice|kc\.col\.unit/,
  },
]

/** (file suffix, line text start, reason) of a value the review decided to keep. Empty: none. */
const ALLOW: { file: string; has: string; reason: string }[] = [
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
          const values = messageValues(line)
          if (values.length === 0) return
          for (const v of OLD_VARIANTS) {
            if (v.skipKey && v.skipKey.test(line)) continue
            const hit = values.some(
              (val) =>
                v.re.test(val) &&
                !(v.skip && v.skip.test(val)) &&
                (v.locale !== 'en' || !/[А-Яа-яЁёӘәҒғҚқҢңӨөҰұҮүҺһІі]/.test(val)),
            )
            if (!hit) continue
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
    const row = GLOSSARY['org.unit']
    // The title is the plural of the glossary word: its stem (without the ending) starts it.
    const stem = (w: string) => w.slice(0, Math.max(4, w.length - 2)).toLowerCase()
    for (const [loc, re] of [
      ['en', /'org\.units\.title': '([^']+)'/],
      ['ru', /'org\.units\.title': 'Подразделения'/],
      ['kk', /'org\.units\.title': 'Бөлімшелер'/],
    ] as const) {
      const org = readFileSync(path.join(SRC, 'modules/org/orgMessages.ts'), 'utf8')
      expect(re.test(org)).toBe(true)
      expect(org.toLowerCase()).toContain(stem(row[loc]))
    }
  })
})
