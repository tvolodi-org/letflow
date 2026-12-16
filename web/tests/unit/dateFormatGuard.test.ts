// @vitest-environment node
/**
 * T-1381 guard -- dates are shown through the one shared formatter (`src/i18n/format.ts`).
 * Bans, in screens and helpers under src/: `.toLocaleDateString(`, `.toLocaleTimeString(`, `.toLocaleString(`,
 * `.toDateString(`, `.toTimeString(`, `new Date(...).toString(`, `Intl.DateTimeFormat` and `intl.formatDate(` /
 * `intl.formatTime(` outside the allowlist below. Comment lines are skipped.
 */
import { describe, it, expect } from 'vitest'
import { readFileSync } from 'node:fs'
import { join, relative } from 'node:path'
import fg from 'fast-glob'

const SRC_ROOT = join(__dirname, '..', '..', 'src')

export const BANNED: { name: string; re: RegExp }[] = [
  { name: 'toLocale(Date|Time)?String', re: /\.toLocale(Date|Time)?String\(/ },
  { name: 'toDateString/toTimeString', re: /\.to(Date|Time)String\(/ },
  { name: 'new Date(...).toString()', re: /new Date\([^)]*\)\.toString\(/ },
  { name: 'Intl.DateTimeFormat', re: /\bIntl\.DateTimeFormat\b(?!Options|Part)/ },
  { name: 'intl.formatDate/formatTime', re: /\bintl\.format(Date|Time)\(/ },
]

/** file (relative to src, forward slashes) -> pattern names allowed there, each with its reason. */
const ALLOW: Record<string, { names: string[]; reason: string }> = {
  'i18n/format.ts': { names: ['Intl.DateTimeFormat'], reason: 'the shared formatter itself' },
  'modules/assets/documents/documentForm.ts': { names: ['Intl.DateTimeFormat'], reason: 'offsetMinutes: zone arithmetic for the input value, not display' },
  'modules/stock/documents/documentsModel.ts': { names: ['Intl.DateTimeFormat'], reason: 'offsetMinutes: zone arithmetic for the input value, not display' },
  'modules/stock/counts/countsModel.ts': { names: ['Intl.DateTimeFormat'], reason: 'parts(): the datetime-local input value, not display' },
  'pages/scheduledJobs/scheduledJobsTime.ts': { names: ['Intl.DateTimeFormat'], reason: 'offsetMinutes: zone arithmetic for the date-time input value, not display' },
  'modules/maintenance/MaintenanceCalendarPage.tsx': { names: ['Intl.DateTimeFormat'], reason: 'the month heading (month name and year in the UI locale), not a date value' },
  'modules/stock/register/stockRegisterModel.ts': { names: ['Intl.DateTimeFormat'], reason: 'tenantTodayIso(): the tenant day as a date-input value (zone arithmetic), not display' },
}

export function violations(file: string, content: string): string[] {
  const allowed = ALLOW[file]?.names ?? []
  const code = content.split('\n').map((l, i) => ({ l, i: i + 1 })).filter(({ l }) => {
    const t = l.trim()
    return !t.startsWith('*') && !t.startsWith('//') && !t.startsWith('/*')
  })
  const out: string[] = []
  for (const { l, i } of code) for (const b of BANNED) if (!allowed.includes(b.name) && b.re.test(l)) out.push(`${file}:${i} ${b.name}`)
  return out
}

/** The failure text: each offending file on a `failed-file:` line. This test globs src/, so without the line the
 *  team's checks cannot see that the red belongs to the change that added the file (T-4641). */
export function report(found: string[]): string {
  const files = [...new Set(found.map((v) => v.slice(0, v.indexOf(':'))))]
  return ['dates are shown through src/i18n/format.ts', ...found, ...files.map((f) => `failed-file: web/src/${f}`), ''].join('\n')
}

describe('T-1381 G1 -- no hand-built date strings in src/', () => {
  it('no banned date-format pattern outside the allowlist', async () => {
    const files = await fg('**/*.{ts,tsx}', { cwd: SRC_ROOT, ignore: ['**/__tests__/**', '**/*.test.*'] })
    const found = files.flatMap((f) => violations(relative(SRC_ROOT, join(SRC_ROOT, f)).split('\\').join('/'), readFileSync(join(SRC_ROOT, f), 'utf-8')))
    expect(found, report(found)).toEqual([])
  })

  it('self-test: each banned pattern is flagged, an allowlisted one is not', () => {
    const samples = [
      'x.toLocaleDateString()', 'x.toLocaleTimeString("ru")', 'x.toLocaleString()', 'x.toDateString()', 'x.toTimeString()',
      'new Date(v).toString()', 'new Intl.DateTimeFormat("en")', 'intl.formatDate(d)', 'intl.formatTime(d)',
    ]
    for (const s of samples) expect(violations('pages/X.tsx', s).length, s).toBe(1)
    expect(violations('pages/X.tsx', '// x.toLocaleString()')).toEqual([])
    expect(violations('i18n/format.ts', 'new Intl.DateTimeFormat("en")')).toEqual([])
  })

  it('self-test: the failure names each offending file once, on a line of its own', () => {
    const found = violations('modules/hr/NewPage.tsx', 'new Intl.DateTimeFormat("ru")\nx.toDateString()')
    expect(found.length).toBe(2)
    expect(report(found).split('\n').filter((l) => l.startsWith('failed-file:'))).toEqual(['failed-file: web/src/modules/hr/NewPage.tsx'])
  })

  it('every allowlist entry still exists and still needs it', async () => {
    for (const f of Object.keys(ALLOW)) {
      const content = readFileSync(join(SRC_ROOT, f), 'utf-8')
      expect(BANNED.some((b) => ALLOW[f].names.includes(b.name) && b.re.test(content)), f).toBe(true)
    }
  })
})
