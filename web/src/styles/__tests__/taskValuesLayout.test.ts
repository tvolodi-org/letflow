// @vitest-environment node
/** T-4524: the submitted values of a COMPLETED task are a definition list (`.lf-dl`), and the label column
 *  of `.lf-dl` is `max-content`. In the record pane of the task screen the pane is narrow (the task list
 *  takes 70 % of the work area since SR-13, T-4481), so the label column ("Realm ID (leave empty to have
 *  one made)") took the whole pane and the VALUE column collapsed to zero: the value was drawn as a
 *  one-character strip at the edge of the pane and could not be read (the nightly browser leg of
 *  BP-PLATFORM-01 was red on the value of the hostname). base.css stacks the values of the task form, the
 *  same way the narrow header column stacks its facts (`.lf-doc__header .lf-dl`). */
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { describe, expect, it } from 'vitest'

const read = (f: string) => readFileSync(join(__dirname, '..', f), 'utf8')

describe('the submitted values of a task fit the record pane', () => {
  it('the design list puts the labels in a max-content column and the values in the rest', () => {
    expect(read('components.css')).toMatch(/\.lf-dl\s*\{[^}]*grid-template-columns:\s*max-content minmax\(0, 1fr\)/)
  })

  it('base.css stacks the values of the task form, so the value column keeps its width', () => {
    const base = read('base.css')
    expect(base).toMatch(/\.lf-taskvalues \.lf-dl\s*\{[^}]*grid-template-columns:\s*minmax\(0, 1fr\)/)
    expect(base).toMatch(/\.lf-taskvalues \.lf-dl dd\s*\{[^}]*margin:\s*0 0 var\(--space-3\)/)
  })
})
