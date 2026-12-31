/**
 * noRawDateShown — platform design rules 27 and 22(h) (letflow-design/platform/NOTES.md): a date is never the raw
 * value of the server, in a table, a card or a text. The screen calls the shared formatter of `i18n/format.ts`.
 *
 * The check parses every source file of web/src and looks at what is SHOWN: the text of a JSX element, the labelled
 * attributes, what a `render` / `accessor` / `cell` / `view` of a column returns, and the values put into a message.
 * A value there whose name says it is a date (`order_date`, `started_at`, `entry.date`, ...) and that is not passed
 * through a function, or is only cut (`.slice(0, 10)`), fails with `file:line`. So does `.replace('T', ' ')`, the
 * hand-made way to show an ISO value.
 *
 * What it cannot see: a raw date first copied into a local variable or an array and shown from there.
 */
// @vitest-environment node
import { describe, it, expect } from 'vitest'
import { readFileSync, readdirSync } from 'node:fs'
import path from 'node:path'
import ts from 'typescript'

const SRC_ROOT = path.resolve(__dirname, '..')

/** Property names that hold a date or an instant. */
const DATE_NAME = /^(date|at|deadline|date_(from|to)|valid_(from|to|until)|[A-Za-z_]*_(date|at|on)|[a-z][A-Za-z]*(Date|At))$/
/** Receivers that are dictionaries of screen words: `m.date` is the word "Date", not a value. */
const WORDS = /^(m|t|tm|um|hm|L|words|messages|labels|copy|[A-Za-z]*Messages|[A-Za-z]*Words)$/
/** Methods that keep the value raw: cutting or re-joining an ISO string is not formatting it. */
const RAW_METHODS = new Set(['slice', 'substring', 'substr', 'replace', 'split', 'trim', 'concat', 'toString', 'toISOString', 'padStart'])
const SHOWN_ATTRIBUTES = new Set(['aria-label', 'title', 'label', 'text', 'description', 'message', 'lede', 'subtitle', 'hint', 'alt'])
const SHOWN_CALLBACKS = new Set(['render', 'accessor', 'cell', 'view'])
const MESSAGE_CALLS = new Set(['t', 'f', 'formatMessage', 'fill', 'fillText'])

/** The lines of `code` (1-based) that show a raw date. */
export function scanCode(code: string, fileName = 'x.tsx'): number[] {
  const source = ts.createSourceFile(fileName, code, ts.ScriptTarget.Latest, true, fileName.endsWith('.ts') ? ts.ScriptKind.TS : ts.ScriptKind.TSX)
  const lines = new Set<number>()
  const hit = (node: ts.Node) => lines.add(source.getLineAndCharacterOfPosition(node.getStart(source)).line + 1)

  const isWords = (receiver: ts.Expression): boolean => {
    let root = receiver
    while (ts.isPropertyAccessExpression(root)) root = root.expression
    return ts.isIdentifier(root) && WORDS.test(root.text)
  }

  /** `node` is shown to a person: is it, or a part of it, a raw date? */
  const check = (node: ts.Expression): void => {
    if (ts.isPropertyAccessExpression(node)) {
      const name = node.name.text
      // a server field is snake_case, a screen word is not: `m.updated_at` is a row, `m.date` is a word
      if (DATE_NAME.test(name) && (name.includes('_') || !isWords(node.expression))) hit(node)
    } else if (ts.isElementAccessExpression(node)) {
      const key = node.argumentExpression
      if (ts.isStringLiteralLike(key) && DATE_NAME.test(key.text)) hit(node)
    } else if (ts.isParenthesizedExpression(node) || ts.isNonNullExpression(node) || ts.isAsExpression(node)) {
      check(node.expression)
    } else if (ts.isConditionalExpression(node)) {
      check(node.whenTrue)
      check(node.whenFalse)
    } else if (ts.isBinaryExpression(node)) {
      const op = node.operatorToken.kind
      if (op === ts.SyntaxKind.AmpersandAmpersandToken) check(node.right)
      else if (op === ts.SyntaxKind.BarBarToken || op === ts.SyntaxKind.QuestionQuestionToken || op === ts.SyntaxKind.PlusToken) {
        check(node.left)
        check(node.right)
      }
    } else if (ts.isTemplateExpression(node)) {
      node.templateSpans.forEach((span) => check(span.expression))
    } else if (ts.isArrayLiteralExpression(node)) {
      node.elements.forEach(check)
    } else if (ts.isCallExpression(node)) {
      const callee = node.expression
      if (ts.isPropertyAccessExpression(callee) && RAW_METHODS.has(callee.name.text)) check(callee.expression)
      else if (ts.isIdentifier(callee) && callee.text === 'String') node.arguments.forEach(check)
    }
  }

  /** What a column callback gives back. */
  const checkReturns = (fn: ts.Node): void => {
    if (ts.isArrowFunction(fn) && !ts.isBlock(fn.body)) {
      check(fn.body)
      return
    }
    const walk = (node: ts.Node): void => {
      if (ts.isReturnStatement(node) && node.expression) check(node.expression)
      else if (!ts.isArrowFunction(node) && !ts.isFunctionExpression(node)) ts.forEachChild(node, walk)
    }
    if (ts.isArrowFunction(fn) || ts.isFunctionExpression(fn)) ts.forEachChild(fn.body, walk)
  }

  const visit = (node: ts.Node): void => {
    if (ts.isJsxExpression(node) && node.expression && (ts.isJsxElement(node.parent) || ts.isJsxFragment(node.parent))) {
      check(node.expression)
    } else if (ts.isJsxAttribute(node) && SHOWN_ATTRIBUTES.has(node.name.getText(source))) {
      if (node.initializer && ts.isJsxExpression(node.initializer) && node.initializer.expression) check(node.initializer.expression)
    } else if (ts.isPropertyAssignment(node) && SHOWN_CALLBACKS.has(node.name.getText(source))) {
      checkReturns(node.initializer)
    } else if (ts.isCallExpression(node)) {
      const callee = node.expression
      const name = ts.isIdentifier(callee) ? callee.text : ts.isPropertyAccessExpression(callee) ? callee.name.text : ''
      if (MESSAGE_CALLS.has(name)) {
        for (const arg of node.arguments) {
          if (!ts.isObjectLiteralExpression(arg)) continue
          for (const property of arg.properties) if (ts.isPropertyAssignment(property)) check(property.initializer)
        }
      }
      if (name === 'replace') {
        const [from, to] = node.arguments
        if (from && ts.isStringLiteralLike(from) && to) {
          if (from.text === 'T' && ts.isStringLiteralLike(to) && to.text === ' ') hit(node)
          else if (/^\{\w+\}$/.test(from.text)) check(to)
        }
      }
    }
    ts.forEachChild(node, visit)
  }
  visit(source)
  return [...lines].sort((a, b) => a - b)
}

/** Every source file of web/src: no test file, no `__tests__`, no dev harness fixture. */
function sourceFiles(dir: string): string[] {
  const out: string[] = []
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    if (entry.isDirectory()) {
      if (entry.name === '__tests__' || entry.name === 'dev') continue
      out.push(...sourceFiles(path.join(dir, entry.name)))
    } else if (/\.tsx?$/.test(entry.name) && !/\.test\./.test(entry.name)) out.push(path.join(dir, entry.name))
  }
  return out
}

describe('rule 27: no screen shows a raw date', () => {
  it('no table, card or text of web/src shows the raw value of a date', () => {
    const found: string[] = []
    for (const file of sourceFiles(SRC_ROOT)) {
      const relative = path.relative(SRC_ROOT, file).split(path.sep).join('/')
      for (const line of scanCode(readFileSync(file, 'utf8'), file)) found.push(`src/${relative}:${line}`)
    }
    expect(found, `a raw date is shown here; use the formatter of i18n/format.ts:\n${found.join('\n')}`).toEqual([])
  }, 60_000)

  it.each([
    ['a column', `const c = [{ key: 'd', render: (row) => row.order_date }]`],
    ['a column with an empty value', `const c = [{ render: (row) => row.end_date ?? '' }]`],
    ['a cut value', `const c = [{ accessor: (m) => m.updated_at.slice(0, 10) }]`],
    ['a table cell', `const a = <td className="mono">{e.date}</td>`],
    ['a card fact', `const a = <span>{loaded.cancellation.at ? loaded.cancellation.at.slice(0, 10) : '-'}</span>`],
    ['a message value', `const a = t('x', { date: moving.date })`],
    ['a labelled attribute', 'const a = <button aria-label={`move ${e.date}`} />'],
    ['a hand-made ISO text', `const when = (iso) => iso.slice(0, 16).replace('T', ' ')`],
  ])('finds %s', (_, code) => {
    expect(scanCode(code)).toEqual([1])
  })

  it.each([
    ['a formatted value', `const c = [{ render: (row) => formatDate(row.order_date) || '-' }]`],
    ['a key and a test id', 'const a = <tr key={e.date} data-testid={`row-${e.date}`} />'],
    ['a condition', `const a = <p>{row.decided_at ? formatDateTime(row.decided_at) : '-'}</p>`],
    ['a word of the screen', `const a = <th>{m.date}</th>`],
    ['a sort value', `const c = [{ sortValue: (row) => row.started_at }]`],
  ])('accepts %s', (_, code) => {
    expect(scanCode(code)).toEqual([])
  })

  it('names the line', () => {
    expect(scanCode(`const a = (\n  <dl>\n    <dd>{day.date}</dd>\n  </dl>\n)`)).toEqual([3])
  })
})
