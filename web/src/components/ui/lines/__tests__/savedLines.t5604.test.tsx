// @vitest-environment jsdom
/**
 * T-5604 (the GUI audit of 29 Dec 2026, "Saved lines of a document: readable columns"): the saved lines
 * are read in a narrow panel - the lines card of a document beside its list - so the table must not
 * squeeze its columns: a heading that does not fit wraps onto two lines instead of being cut, a text
 * column (a name, a place, a person) is at least 160 px and cuts its value with an ellipsis, the table
 * that does not fit scrolls sideways inside its own frame (the page does not get wider) and the number
 * of the line and the first name stay in place. A line nobody has filled is not a saved line: the list
 * says "No lines yet".
 *
 * jsdom does not run the cascade, so the size half reads the CSS text (the pattern of
 * rowMenuStyle.test.tsx); the screenshots carry the proof of the pixels.
 */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { LFLinesEditor } from '../LFLinesEditor'
import { countSavedLines } from '../savedLines'
import type { LeColumn, LeMode } from '../types'

expect.extend(jestDomMatchers)

const base = readFileSync(resolve(process.cwd(), 'src', 'styles', 'base.css'), 'utf8')
const components = readFileSync(resolve(process.cwd(), 'src', 'styles', 'components.css'), 'utf8')

afterEach(() => cleanup())

/** The declarations of the rule of `selector`, read out of the stylesheet. */
const declarations = (selector: string): Record<string, string> => {
  const at = base.indexOf(`${selector} {`)
  expect(at, `base.css has no rule of ${selector}`).toBeGreaterThan(-1)
  const body = base.slice(at + selector.length + 2, base.indexOf('}', at))
  const out: Record<string, string> = {}
  for (const part of body.split(';')) {
    const colon = part.indexOf(':')
    if (colon < 0) continue
    const name = part.slice(0, colon).trim()
    if (name) out[name] = part.slice(colon + 1).trim()
  }
  return out
}

/** The ranges of the desktop blocks of the stylesheet (the rules that hold only above a phone). */
const desktopRanges = (): Array<[number, number]> => {
  const out: Array<[number, number]> = []
  const re = /@media \(min-width: 641px\) \{/g
  let m: RegExpExecArray | null
  while ((m = re.exec(base)) !== null) {
    let depth = 0
    for (let i = m.index; i < base.length; i++) {
      if (base[i] === '{') depth++
      else if (base[i] === '}') {
        depth--
        if (depth === 0) {
          out.push([m.index, i])
          break
        }
      }
    }
  }
  return out
}

/** The declarations of a rule that holds only above a phone (a phone keeps its cards). */
const desktopDeclarations = (selector: string): Record<string, string> => {
  const at = base.indexOf(`${selector} {`)
  expect(at, `base.css has no rule of ${selector}`).toBeGreaterThan(-1)
  expect(desktopRanges().some(([from, to]) => at > from && at < to), `the rule of ${selector} does not hold only above a phone`).toBe(true)
  return declarations(selector)
}

interface Ln {
  item: string
  qty: string
}
const columns: LeColumn<Ln>[] = [
  { key: 'item', label: 'Item', name: true, view: (l) => l.item },
  { key: 'qty', label: 'Quantity', num: true, view: (l) => l.qty },
]
const line = (item: string, qty: string): Ln => ({ item, qty })

function Host(props: { lines: Ln[]; mode?: LeMode }) {
  return (
    <div style={{ height: 600 }}>
      <LFLinesEditor<Ln>
        screenId="t5604"
        lines={props.lines}
        onChange={() => undefined}
        columns={columns}
        blank={() => line('', '')}
        duplicate={(l) => ({ ...l })}
        isBlank={(l) => l.item === '' && l.qty === ''}
        max={100}
        mode={props.mode ?? 'form'}
        onModeChange={() => undefined}
        searchText={(l) => l.item}
      />
    </div>
  )
}

describe('T-5604 the saved lines of a document in a narrow panel', () => {
  it('the table does not squeeze its columns, and a heading that does not fit wraps instead of being cut', () => {
    // The table of the saved lines is laid out by its content, so the table is as wide as its frame
    // and the page does not get wider.
    expect(desktopDeclarations('.lf-le__table--saved')['table-layout']).toBe('auto')
    // A heading of the saved lines wraps onto two lines when its column is narrower than the text:
    // a ru or kk heading (the quantity of the receipt) is longer than the narrow panel of the lines
    // card, and a heading that is cut at the edge of the frame cannot be read (the GUI review of
    // 01 Jan 2027).
    const heading = desktopDeclarations('.lf-le__table--saved th')
    expect(heading['white-space']).toBe('normal')
    expect(heading['height']).toBe('auto')
    expect(heading['min-height']).toBe('var(--row-h-compact)')
    // The released rule of the shared table keeps a heading on one line; the saved table overrides it.
    expect(components).toContain('.lf-le__table th { position: sticky; top: 0;')
    // The whole heading is in the markup (the cut of a long text is a matter of CSS, not of the DOM).
    render(<Host lines={[line('Bolt M8', '3')]} />)
    const heads = screen.getByTestId('lines-saved-table').querySelectorAll('thead th')
    expect([...heads].map((th) => th.textContent?.trim())).toEqual(['#', 'Item', 'Quantity'])
  })

  it('the table that does not fit scrolls inside its own frame; the page does not get wider', () => {
    render(<Host lines={[line('Bolt M8', '3')]} />)
    const frame = screen.getByTestId('lines-saved')
    // The table stands in the frame that scrolls (the released rule of the frame).
    expect(frame.className).toContain('lf-le__scroll')
    expect(components).toContain('.lf-le__scroll { flex: 1; min-height: 0; overflow: auto;')
    // The frame is inside the editor, which does not grow with the table (the released rule of the editor).
    expect(components).toContain('overflow: hidden; }')
    expect(frame.querySelector('table')).toBe(screen.getByTestId('lines-saved-table'))
  })

  it('a text column (a name, a place, a person) is at least 160 px and cuts its value with an ellipsis', () => {
    expect(desktopDeclarations('.lf-le__table--saved th.is-name, .lf-le__table--saved td.is-name')['min-width']).toBe('var(--field-w-s)')
    expect(desktopDeclarations('.lf-le__table--saved td.is-name .lf-le__cut')['max-width']).toBe('var(--field-w-s)')
    // The value is cut with an ellipsis (the released rule of the cut text).
    expect(components).toContain('.lf-le__cut { display: block; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }')
  })

  it('the number of the line and the first name stay in place while the table scrolls', () => {
    const sticky = desktopDeclarations('.lf-le__table--saved th.is-sticky, .lf-le__table--saved td.is-sticky')
    expect(sticky['position']).toBe('sticky')
    expect(sticky['left']).toBe('0')
    // The name stands next to the number, so it stands at the width of the number column.
    expect(desktopDeclarations('.lf-le__table--saved th.is-sticky2, .lf-le__table--saved td.is-sticky2')['left']).toBe(
      'calc(var(--space-8) + var(--space-4))',
    )
    render(<Host lines={[line('Bolt M8', '3')]} />)
    const row = screen.getByTestId('line-saved-row')
    expect(row.querySelector('td.is-idx')?.className).toContain('is-sticky')
    expect(row.querySelector('td[data-col="item"]')?.className).toContain('is-sticky2')
    expect(row.querySelector('td[data-col="qty"]')?.className).not.toContain('is-sticky2')
  })

  it('the cell of a cut name carries the whole text as its tooltip', () => {
    render(<Host lines={[line('Bolt M8, zinc plated, 100 pieces', '3')]} />)
    const cell = screen.getByTestId('line-saved-row').querySelector('td[data-col="item"]')
    expect(cell?.className).toContain('is-name')
    expect(cell).toHaveAttribute('title', 'Bolt M8, zinc plated, 100 pieces')
  })

  it('a line nobody has filled is not a saved line: the list says "No lines yet" and the counter says 0', () => {
    render(<Host lines={[line('', '')]} />)
    expect(screen.queryAllByTestId('line-saved-row')).toHaveLength(0)
    expect(screen.getByTestId('lines-saved-empty')).toHaveTextContent('No lines yet')
    expect(screen.getByText('0 of 100 lines')).toBeInTheDocument()
  })

  it('the lines that have something in them are listed', () => {
    render(<Host lines={[line('Bolt M8', '3'), line('Nut M8', '2')]} />)
    expect(screen.getAllByTestId('line-saved-row')).toHaveLength(2)
    expect(screen.getByText('2 of 100 lines')).toBeInTheDocument()
  })

  it('the rule of the saved lines lives in one place: the badge of the card and of the tab counts them too', () => {
    // savedLines.ts is the rule: a line that the caller calls blank is not a saved line. The editor
    // counts them, and the badge of the card and of the tab counts them the same way.
    const isBlank = (l: Ln) => l.item === '' && l.qty === ''
    expect(countSavedLines([line('', '')], isBlank)).toBe(0)
    expect(countSavedLines([line('', ''), line('Bolt M8', '3')], isBlank)).toBe(1)
    expect(countSavedLines([line('Bolt M8', '3'), line('Nut M8', '2')], isBlank)).toBe(2)
  })
})
