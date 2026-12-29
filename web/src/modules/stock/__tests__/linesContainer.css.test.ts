// @vitest-environment node
/** T-1410 B2: jsdom has no layout, so this only pins that the container-query card rules exist; the screenshots carry the proof. */
import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

const css = readFileSync(new URL('../../../styles/base.css', import.meta.url), 'utf8')

describe('lf-lines container-query card mode', () => {
  it('makes the lines card a container and switches to cards by container width', () => {
    expect(css).toMatch(/\.lf-doc__lines \{ container: lf-lines \/ inline-size; \}/)
    expect(css).toMatch(/@container lf-lines \(max-width: 520px\)/)
    expect(css).not.toMatch(/@container lf-lines \(max-width: (700|1000)px\)/)
  })
  it('U4 T-1438: no 1440 px re-template stacks the lines under the header; edit tables have a floor width', () => {
    // T-2006 supersedes T-1448: editing obeys Row too, retaining list | header | lines.
    expect(css).toContain('@container lfhost (min-width: 901px)')
    expect(css).toContain('grid-template-areas: "list top top" "list header lines"')
    expect(css).not.toContain('.lf-doc:has(.lf-le[data-readonly="false"]) > .lf-doc__list { display: none; }')
    expect(css).not.toContain('"list top" "list header" "list lines"')
    expect(css).toMatch(/\.lf-lines--edit \{ min-width: 38rem; \}/)
    expect(css).toMatch(/\.lf-topbar \{ background: var\(--paper\); backdrop-filter: none; \}/)
  })
  it('U5 T-1438: a view table drops the components.css min-width so it fits the card (no scrollbar bar)', () => {
    expect(css).toMatch(/\.lf-doc__lines \.lf-lines:not\(\.lf-lines--edit\):not\(\.lf-lines--wide\) \{ min-width: 0; \}/)
  })
  it('U6 T-1438: the harness edit helpers know the edit and save labels of en, ru and kk', () => {
    const fx = readFileSync(new URL('../../../dev/harness/fixtures/stockDocuments.tsx', import.meta.url), 'utf8')
    for (const label of ['Изменить', 'Өзгерту', 'Сохранить черновик', 'Жобаны сақтау']) expect(fx).toContain(label)
  })
})

describe('LE2-T9 the lines panel fills the window and keeps a fixed fallback', () => {
  it('base.css keeps the fixed height and adds a viewport fill rule for wide, tall windows', () => {
    expect(css).toContain('.lf-doc__lines .lf-le { height: min(70vh, 720px); min-height: 22rem; }')
    expect(css).toMatch(/@media \(min-width: 900px\) and \(min-height: 700px\) \{\s*\.lf-doc__lines \.lf-le \{ height: clamp\(22rem, calc\(100dvh - 15rem\), 64rem\); \}/)
  })
})

/** The declarations of every rule that hangs on the grid of the opening balance (the only grid with a
 *  place and a responsible): the part after the selector, up to the closing brace. */
const gridRules = (): string[] =>
  css
    .split(':has(th.is-col-location)')
    .slice(1)
    .map((rest) => rest.slice(0, rest.indexOf('}') + 1))

describe('REQ-965 (T-5333) the columns of the opening grid', () => {
  it('gives the line-number column the room its longest word needs ("Строка")', () => {
    // The header of the line-number column is ONE word in every language ("Line", "Строка", "Жол"), so it
    // cannot wrap: the shared 3rem of the column cut the ru word in half and it overlapped the header of
    // the item (the GUI review of the slice). The cell keeps 24px of padding, so the column needs about
    // 45px of room for the word: 4.5rem is the bound, 5rem is what the grid takes.
    const width = gridRules().join(' ').match(/th\.is-idx \{ width: ([\d.]+)rem; \}/)
    expect(width, 'the grid declares no width of its own for the line-number column').not.toBeNull()
    expect(Number(width![1])).toBeGreaterThanOrEqual(4.5)
  })

  it('widens the line-number column of the opening grid only', () => {
    // The other grids (the receipt, the issue, the quick count, the inspection) keep the shared width:
    // only the grid with a place and a responsible needs the room of the picker and of its header.
    expect(css).toContain('.lf-le__table:not(.lf-le__table--saved) th.is-idx { width: 3rem; }')
  })
})
