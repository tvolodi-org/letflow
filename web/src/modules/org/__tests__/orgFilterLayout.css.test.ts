// @vitest-environment node
/** REQ-966 (T-5398): the unit filter of the positions and the employees lists stands in the body of the list
 *  card, where the search above it stands in the tools area. jsdom has no layout, so this pins that the rule
 *  exists and that it takes the side space of the search above it; the screenshots carry the proof. */
import { readFileSync } from 'node:fs'
import { describe, expect, it } from 'vitest'

const base = readFileSync(new URL('../../../styles/base.css', import.meta.url), 'utf8')
const released = readFileSync(new URL('../../../styles/components.css', import.meta.url), 'utf8')

/** The side space of a rule: the value of its `padding` or of its `padding-inline`. */
const sideSpace = (css: string, selector: string): string | undefined => {
  const rule = css.split(selector).slice(1)[0]?.split('}')[0]
  if (!rule) return undefined
  return rule.match(/padding(?:-inline)?:\s*([^;]+);/)?.[1].trim()
}

describe('the unit filter of the Organization lists', () => {
  it('takes the side space of the search above it', () => {
    // The search above the filter stands in the tools area of the list card, whose side space is the
    // space of the card (the released rule). The filter stands in the body of the card, so it needs a
    // side space of its own: without it its label and its frame touched the edge of the card.
    expect(sideSpace(released, '.lf-reg__tools')).toBe('var(--space-4)')
    expect(sideSpace(base, '.lf-org__filter')).toBe('var(--space-4)')
  })
})
