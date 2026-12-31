// @vitest-environment jsdom
/**
 * T-5434: the shared row menu (web/src/components/ui/RowMenu.tsx) and the rules of it in
 * web/src/styles/base.css. jsdom does not run the cascade, so the size half reads the CSS text.
 * The rules are the ones the design asks for: 44 px items, a trigger as high as the button beside it on a
 * desktop and 44 px on a phone, a dangerous item in red.
 */
import { describe, expect, it } from 'vitest'
import { render, screen } from '@testing-library/react'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { RowMenu } from '@/components/ui/RowMenu'

const base = readFileSync(resolve(process.cwd(), 'src', 'styles', 'base.css'), 'utf8')
/** The block of the phone: the media query with the trigger inside it. */
const phone = /@media \(max-width: 640px\) \{[^{}]*\.lf-rowmenu__trigger[^{}]*\{([^}]*)\}/.exec(base)

describe('T-5434: the shared row menu', () => {
  it('the items of the menu are 44 px high', () => {
    const item = /\.lf-lang__item\.lf-rowmenu__item\s*\{([^}]*)\}/.exec(base)
    expect(item?.[1]).toContain('min-height: 44px')
  })

  it('the trigger is 44 px on a phone', () => {
    expect(phone?.[1]).toContain('--h: 44px')
    expect(phone?.[1]).toContain('min-width: 44px')
  })

  it('a dangerous item is red', () => {
    const danger = /\.lf-lang__item\.lf-rowmenu__item--danger\s*\{([^}]*)\}/.exec(base)
    expect(danger?.[1]).toContain('color: var(--danger)')
  })

  it('the trigger is the button of the row, so it is as high as the button beside it', () => {
    render(<RowMenu row="Row 1" items={[{ id: 'a', label: 'A' }]} />)
    const trigger = screen.getByRole('button', { name: 'Actions: Row 1' })
    // the classes of the small secondary button of the row (Button: lf-btn lf-btn--secondary lf-btn--s)
    expect(trigger.className).toContain('lf-btn lf-btn--secondary lf-btn--s')
  })
})
