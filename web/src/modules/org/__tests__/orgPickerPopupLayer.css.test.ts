// @vitest-environment node
/** REQ-966 (T-5398): the list of the shared picker stands in a portal on the body of the page. A picker inside
 *  a dialog (the transfer dialog of the employees, the move dialog of the units) opened its list behind the
 *  scrim of the dialog, so the row could not be chosen with the mouse or with the finger. jsdom has no layout,
 *  so this pins the layers of the two: the list of the picker stands above the scrim of the dialog.
 *  The rule lives in base.css (the style of the app): components.css is the released copy of the design
 *  system and is never edited here. */
import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

const base = readFileSync(new URL('../../../styles/base.css', import.meta.url), 'utf8')
const released = readFileSync(new URL('../../../styles/components.css', import.meta.url), 'utf8')
const tokens = readFileSync(new URL('../../../styles/tokens.css', import.meta.url), 'utf8')

interface Rule {
  selector: string
  body: string
}

/** The rules of a style sheet: the selector and what it declares. */
const rules = (css: string): Rule[] => {
  const out: Rule[] = []
  const re = /([^{}]+)\{([^{}]*)\}/g
  let m: RegExpExecArray | null
  while ((m = re.exec(css)) !== null) out.push({ selector: m[1], body: m[2] })
  return out
}

/** The number of a layer token of the released tokens. */
const layer = (name: string): number => {
  const found = tokens.match(new RegExp(`--${name}:\\s*(\\d+)\\s*;`))
  if (!found) throw new Error(`the token --${name} is not in tokens.css`)
  return Number(found[1])
}

/** The z-index of the rule that names the class: a number, a token or a calc of them. */
const zIndexOf = (css: string, cls: string): string | undefined => {
  for (const rule of rules(css)) {
    const names = rule.selector
      .split(',')
      .some((part) => part.trim().split(/\s+/).includes(cls))
    if (!names) continue
    const value = rule.body.match(/z-index:\s*([^;]+);/)?.[1]
    if (value) return value.trim()
  }
  return undefined
}

/** The number of a z-index value. */
const numberOf = (value: string | undefined): number | undefined => {
  if (value === undefined) return undefined
  const calc = value.match(/^calc\((.+)\)$/)?.[1]
  if (calc) {
    const parts = calc.match(/^var\(--([a-z0-9-]+)\)\s*\+\s*(\d+)$/)
    return parts ? layer(parts[1]) + Number(parts[2]) : undefined
  }
  const token = value.match(/^var\(--([a-z0-9-]+)\)$/)?.[1]
  if (token) return layer(token)
  return /^\d+$/.test(value) ? Number(value) : undefined
}

describe('the list of the shared picker inside a dialog', () => {
  it('stands above the scrim of the dialog', () => {
    // the scrim of the dialog stands on the layer of the modal
    expect(numberOf(zIndexOf(released, '.lf-scrim'))).toBe(layer('z-modal'))
    // the list of the picker is portaled to the body of the page: it needs a layer of its own, above the scrim
    const popup = numberOf(zIndexOf(base, '.lf-refpicker__pop'))
    expect(popup).toBeDefined()
    expect(popup as number).toBeGreaterThan(layer('z-modal'))
  })
})
