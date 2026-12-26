/**
 * noRawDateInput — platform design rule 10 (letflow-design/platform/NOTES.md "Date and time"): a date or a time is
 * never the browser's own input; it is typed in the shared field (`lf-date`, `lf-time`, `lf-datetime`), in the
 * format of the UI language (DD-MM-YYYY in ru, kk and uz, YYYY-MM-DD in en) and with the error naming the field.
 * The browser's own input shows `mm/dd/yyyy` on a ru screen (GUI audit F23).
 *
 * Rule 22(a) of the same document asks the product for a check that stops a NEW raw input. This test IS that check
 * (the pattern of entities-i18n-grep.test.ts): it walks web/src and fails with `file:line` for every raw date input
 * that is still there.
 *
 * No file is exempt: the allowlist that held the files still to migrate is gone (the exam builder was the last).
 */
import { describe, it, expect } from 'vitest'
import { readFileSync, readdirSync } from 'node:fs'
import path from 'node:path'

const SRC_ROOT = path.resolve(__dirname, '..')

/** The kinds a browser input can take for a date or a time. */
const RAW_KINDS = ['date', 'time', 'datetime-local'] as const

/** `type="date"`, `type='date'`, `type={"date"}` — the browser's own input, in every spelling. */
const TYPE_PATTERNS: RegExp[] = RAW_KINDS.flatMap((kind) => [
  new RegExp(`(?<![\\w-])type\\s*=\\s*"${kind}"`),
  new RegExp(`(?<![\\w-])type\\s*=\\s*'${kind}'`),
  new RegExp(`(?<![\\w-])type\\s*=\\s*\\{\\s*["']${kind}["']\\s*\\}`),
])

/** The name of the raw input as a string literal (`'datetime-local'`), wherever it is written. */
const LITERAL_PATTERN = /['"]datetime-local['"]/

/** A line that is a comment names the input, it does not use it. */
const COMMENT_LINE = /^\s*(\/\/|\/\*|\*)/

/** The lines of `text` (1-based) that carry a raw date input. */
export function scanText(text: string): number[] {
  const out: number[] = []
  text.split('\n').forEach((line, i) => {
    if (COMMENT_LINE.test(line)) return
    if (TYPE_PATTERNS.some((re) => re.test(line)) || LITERAL_PATTERN.test(line)) out.push(i + 1)
  })
  return out
}

/** Every source file of web/src: no test file, no `__tests__`, no dev harness fixture. */
function sourceFiles(dir: string): string[] {
  const out: string[] = []
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (entry.name === '__tests__' || entry.name === 'dev') continue
      out.push(...sourceFiles(path.join(dir, entry.name)))
      continue
    }
    if (!/\.tsx?$/.test(entry.name)) continue
    if (/\.test\.(ts|tsx)$/.test(entry.name)) continue
    out.push(path.join(dir, entry.name))
  }
  return out
}

/** The raw date inputs of the tree: `file:line`, the file relative to web/src. */
function scanTree(): string[] {
  const hits: string[] = []
  for (const file of sourceFiles(SRC_ROOT)) {
    const rel = path.relative(SRC_ROOT, file)
    for (const line of scanText(readFileSync(file, 'utf-8'))) hits.push(`${rel}:${line}`)
  }
  return hits
}

describe('rule 10 — no raw date input in web/src', () => {
  it('walks the tree of web/src', () => {
    expect(sourceFiles(SRC_ROOT).length).toBeGreaterThan(100)
  })

  it('no file carries a raw date input: the allowlist is empty', () => {
    expect(scanTree()).toEqual([])
  })
})

describe('the scanner itself', () => {
  it('reports an invented raw input', () => {
    expect(scanText('      <input name="when" type="date" value={v} onChange={set} />')).toEqual([1])
    expect(scanText("      <input name='when' type='datetime-local' />")).toEqual([1])
    expect(scanText('      <input type={"date"} />')).toEqual([1])
    expect(scanText("      const kind = 'datetime-local'")).toEqual([1])
  })

  it('reports nothing for the shared field', () => {
    expect(scanText('      <DateField label="As of date" value={v} onChange={set} />')).toEqual([])
    expect(scanText('      <DateTimeField label="Planned start" value={v} onChange={set} />')).toEqual([])
  })

  it('reports nothing for a line that only names the input in a comment', () => {
    expect(scanText(' * the closest builtin renders an <input type="date">, same')).toEqual([])
    expect(scanText('// type="date"')).toEqual([])
  })
})
