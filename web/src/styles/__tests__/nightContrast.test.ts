// @vitest-environment jsdom
/**
 * T-5104 (F4) — the theme button stands at the foot of the DARK side menu (`.lf-night`). The night block repaints
 * `--ink` to the light `--on-night`, but the light `lf-btn--secondary` kept its own light `--paper-raised`
 * background: a cream icon on a cream square (about 1.1:1). The button is a ghost button now, and the pair it is
 * drawn in is checked here: the night background and the text colour on it must keep a readable contrast in
 * BOTH themes (the dark block of the tokens carries its own `--night`).
 *
 * The general contrast check of every button variant on the night background (the platform NOTES rule 22(d)) is
 * the design owner's lint task, not this one; this file proves the pair the theme button is drawn in.
 */
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, render } from '@testing-library/react'
import { createElement } from 'react'
import { ThemeToggle } from '@/components/ui/ThemeToggle'

const css = readFileSync(join(__dirname, '..', 'tokens.css'), 'utf8')

/** The body of the block whose selector names the given text. */
function blockWith(selector: string): string {
  const at = css.indexOf(selector)
  if (at < 0) throw new Error(`tokens.css holds no block for ${selector}`)
  const open = css.indexOf('{', at)
  const close = css.indexOf('}', open)
  if (open < 0 || close < 0) throw new Error(`tokens.css holds no block for ${selector}`)
  return css.slice(open + 1, close)
}

/** The value of one custom property of a block body. */
function token(body: string, name: string): string {
  const found = body.match(new RegExp(`${name}:\\s*(#[0-9a-fA-F]{3,8})`))
  if (!found) throw new Error(`the block holds no ${name}`)
  return found[1]
}

/** The relative luminance of a hex colour (WCAG 2.1). */
function luminance(hex: string): number {
  const digits = hex.replace('#', '')
  const channels = [0, 2, 4].map((i) => parseInt(digits.slice(i, i + 2), 16) / 255)
  const linear = channels.map((c) => (c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4))
  return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
}

/** The contrast ratio of two hex colours (WCAG 2.1): 1 is invisible, 21 is black on white. */
function contrast(a: string, b: string): number {
  const [light, dark] = [luminance(a), luminance(b)].sort((x, y) => y - x)
  return (light + 0.05) / (dark + 0.05)
}

afterEach(cleanup)

describe('the night side menu keeps a readable contrast', () => {
  it.each([
    ['the light theme', ':root, [data-theme="light"]'],
    ['the dark theme of the attribute', '[data-theme="dark"]'],
    ['the dark theme of the system', ':root:not([data-theme="light"])'],
  ])('the text on the night background is readable in %s', (_name, selector) => {
    const body = blockWith(selector)
    const ratio = contrast(token(body, '--on-night'), token(body, '--night'))
    expect(ratio).toBeGreaterThanOrEqual(4.5)
  })

  it('the theme button carries no light button variant (it stands on the night background)', () => {
    const { container } = render(createElement(ThemeToggle, { locale: 'en' }))
    const button = container.querySelector('button')
    expect(button).not.toBeNull()
    expect(button!.className).not.toContain('lf-btn--secondary')
    expect(button!.className).toContain('lf-btn--ghost')
  })
})
