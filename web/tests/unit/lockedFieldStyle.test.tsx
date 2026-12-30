// @vitest-environment jsdom
/**
 * T-5396: the value of a locked field stays readable. Covers web/src/styles/base.css and the placeholder mark
 * of web/src/components/ui/Select.tsx. jsdom does not run the cascade, so the style half reads the CSS text.
 */
import { describe, expect, it } from 'vitest'
import { render } from '@testing-library/react'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { Select } from '@/components/ui/Select'
import { contrastRatio } from '@/theming/applyBranding'

const read = (file: string): string => readFileSync(resolve(process.cwd(), 'src', file), 'utf8').replace(/\/\*[\s\S]*?\*\//g, '')
const base = read('styles/base.css')
const rules = [...base.matchAll(/([^{}]+)\{([^{}]*)\}/g)].map((m) => ({ selector: m[1].trim(), body: m[2] }))
/** A rule of a locked field: a disabled or aria-disabled control, input, select or textarea. */
const LOCKED = /(\.lf-control|\.lf-form|input|select|textarea)[^,]*(:disabled|\[aria-disabled)/

const rule = (start: string): string => rules.find((r) => r.selector.startsWith(start))?.body ?? ''

describe('T-5396: a locked field keeps its value readable', () => {
  it('base.css fades no locked field', () => {
    const faded = rules.filter((r) => LOCKED.test(r.selector) && /opacity:\s*0?\.\d/.test(r.body))
    expect(faded.map((r) => r.selector)).toEqual([])
  })

  it('base.css loads after components.css and undoes its fade: quiet box, light line, no shadow', () => {
    const main = read('main.tsx')
    expect(main.indexOf('./styles/base.css')).toBeGreaterThan(main.indexOf('./styles/components.css'))
    const box = rule('.lf-control[aria-disabled="true"],')
    for (const d of ['opacity: 1', 'background: var(--paper-sunken)', 'border-color: var(--line)', 'box-shadow: none', 'cursor: not-allowed']) {
      expect(box).toContain(d)
    }
    expect(rule('.lf-control input:disabled, .lf-control select:disabled')).toContain('color: var(--ink)')
  })

  it('hides the placeholder of a locked input, textarea and select', () => {
    for (const start of ['.lf-control input:disabled::placeholder', 'select:disabled:has(> option[data-placeholder]:checked)']) {
      expect(rule(start)).toContain('color: transparent')
    }
    const { container } = render(<Select label="Kind" placeholder="Choose" value="" disabled options={[]} onChange={() => undefined} />)
    expect(container.querySelector('option[data-placeholder]')?.textContent).toBe('Choose')
  })

  it('the value has at least 4.5:1 on the box of a locked field, light and dark', () => {
    const tokens = read('styles/tokens.css')
    const hex = (from: string, name: string): [number, number, number] => {
      const h = new RegExp(`--${name}:\\s*#([0-9a-f]{6})`, 'i').exec(tokens.slice(tokens.indexOf(from)))![1]
      return [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16)) as [number, number, number]
    }
    for (const theme of [':root, [data-theme="light"]', '[data-theme="dark"] {']) {
      const ratio = contrastRatio(hex(theme, 'ink'), hex(theme, 'paper-sunken'))
      console.info(`locked value contrast ${theme}: ${ratio.toFixed(2)}`)
      expect(ratio).toBeGreaterThanOrEqual(4.5)
    }
  })
})
