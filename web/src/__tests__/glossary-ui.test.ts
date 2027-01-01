/** glossary-ui.test.ts — T-5105: the UI glossary page holds the code to it.
 *
 * The rule of the platform design system (rule 17): a shared term has ONE word in each language.
 * The words live in `web/src/i18n/glossary.ts`; the reference page `docs/glossary-ui.md` states
 * them for the reader. This test is what keeps the two together:
 *
 *  1. the page and the code hold the same terms — in both directions, a term in one and not in
 *     the other fails by name;
 *  2. no cell of the table is empty;
 *  3. the Kazakh cell is not a copy of the Russian one, unless the row is on the short named
 *     allowlist below with a reason (a loanword written the same in Kazakh);
 *  4. the shared pager takes its words from the glossary and carries no literal of its own.
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import path from 'node:path'

import { GLOSSARY, type GlossaryKey } from '@/i18n/glossary'

const REPO_ROOT = path.resolve(__dirname, '../../..')
const GLOSSARY_PAGE = path.join(REPO_ROOT, 'docs', 'glossary-ui.md')
const LOCALES = ['en', 'ru', 'kk'] as const

/** The cells of one markdown table row. */
function cells(line: string): string[] {
  return line
    .trim()
    .replace(/^\|/, '')
    .replace(/\|$/, '')
    .split('|')
    .map((c) => c.trim())
}

/** The rows of the `| key | en | ru | kk |` table of the glossary page. */
function parseGlossaryPage(markdown: string): Map<string, Record<string, string>> {
  const lines = markdown.split('\n')
  const header = lines.findIndex((line) => {
    const c = cells(line)
    return c.length === 4 && c[0] === 'key' && c[1] === 'en' && c[2] === 'ru' && c[3] === 'kk'
  })
  if (header < 0) {
    throw new Error('docs/glossary-ui.md holds no `| key | en | ru | kk |` table')
  }
  const rows = new Map<string, Record<string, string>>()
  for (const line of lines.slice(header + 1)) {
    if (!line.trim().startsWith('|')) break
    const c = cells(line)
    if (c.length !== 4) {
      throw new Error(`docs/glossary-ui.md: a row of the glossary table has ${c.length} cells: ${line}`)
    }
    // The separator row of the table (`| --- | --- | --- | --- |`) is not a term.
    if (c.every((cell) => /^:?-+:?$/.test(cell))) continue
    rows.set(c[0], { en: c[1], ru: c[2], kk: c[3] })
  }
  return rows
}

/** kk values that are the ru value on purpose: a loanword written the same in Kazakh.
 *  Key = the term of the glossary, value = the reason. Every entry must hold a reason, and the
 *  term must be one of the table. */
const KK_SAME_AS_RU_OK: Record<string, string> = {
  // T-5435: the word of the company is decided by the owner and the native speaker (29 Dec 2026);
  // Kazakh writes it as Russian does.
  'common.company': 'the loanword: Kazakh writes the company as Russian does',
}

/** The rows whose kk value is the ru value and that are not allowlisted. */
function russianCopies(rows: Map<string, Record<string, string>>): string[] {
  return [...rows.entries()]
    .filter(([key, word]) => word.kk === word.ru && !(key in KK_SAME_AS_RU_OK))
    .map(([key]) => key)
}

describe('glossary-ui — T-5105: the glossary page and the glossary code hold each other', () => {
  const page = parseGlossaryPage(readFileSync(GLOSSARY_PAGE, 'utf8'))

  it('the page holds every term of the code', () => {
    const missing = (Object.keys(GLOSSARY) as GlossaryKey[]).filter((key) => !page.has(key))
    expect(missing, 'a term of the glossary code is not in docs/glossary-ui.md').toEqual([])
  })

  it('the code holds every term of the page', () => {
    const extra = [...page.keys()].filter((key) => !(key in GLOSSARY))
    expect(extra, 'a term of docs/glossary-ui.md is not in the glossary code').toEqual([])
  })

  it('the words of a term are the same in the page and in the code', () => {
    for (const key of Object.keys(GLOSSARY) as GlossaryKey[]) {
      const row = page.get(key)
      expect(row, `the term '${key}' is not in docs/glossary-ui.md`).toBeDefined()
      for (const locale of LOCALES) {
        expect(row?.[locale], `the term '${key}' differs in the page and in the code (${locale})`).toBe(
          GLOSSARY[key][locale],
        )
      }
    }
  })

  it('no cell of the table is empty', () => {
    for (const [key, word] of page.entries()) {
      for (const locale of LOCALES) {
        expect(word[locale].trim(), `the term '${key}' has an empty ${locale} cell`).not.toBe('')
      }
    }
    for (const key of Object.keys(GLOSSARY) as GlossaryKey[]) {
      for (const locale of LOCALES) {
        expect(GLOSSARY[key][locale].trim(), `the term '${key}' has an empty ${locale} value`).not.toBe('')
      }
    }
  })

  it('the Kazakh word is not the Russian one (a loanword is allowlisted with a reason)', () => {
    expect(
      russianCopies(page),
      'the Kazakh word is a copy of the Russian one: write Kazakh or allowlist the term with a reason',
    ).toEqual([])
  })

  it('every allowlisted term has a reason and is one of the terms', () => {
    for (const [key, reason] of Object.entries(KK_SAME_AS_RU_OK)) {
      expect(reason.trim(), `the allowlisted term '${key}' has no reason`).not.toBe('')
      expect(page.has(key), `the allowlisted term '${key}' is not in docs/glossary-ui.md`).toBe(true)
    }
  })

  it('russianCopies flags a Russian copy (seeded fixture)', () => {
    const seeded = new Map([['seeded', { en: 'Lot', ru: 'Партия', kk: 'Партия' }]])
    expect(russianCopies(seeded)).toEqual(['seeded'])
    expect(russianCopies(new Map([['seeded', { en: 'Lot', ru: 'Партия', kk: 'Топтама' }]]))).toEqual([])
  })

  it('the shared pager takes its words from the glossary and carries no literal of its own', () => {
    const source = readFileSync(
      path.join(REPO_ROOT, 'web', 'src', 'components', 'ui', 'PaginationControls.tsx'),
      'utf8',
    )
    expect(source, 'the pager does not take its words from the glossary').toContain('useGlossary')
    for (const literal of ["'Showing'", "'Previous'", "'Next'", "'Items per page'", "'Pages'"]) {
      expect(source.includes(literal), `the pager carries the literal ${literal} instead of a glossary word`).toBe(
        false,
      )
    }
  })
})
