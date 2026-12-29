// @vitest-environment jsdom
import { describe, it, expect, afterEach } from 'vitest'
import { cleanup, render } from '@testing-library/react'
import { noUuidInDom, noUuidOnScreen, uuidsInDom, uuidsInPortals } from '../noUuidInDom'

afterEach(cleanup)

const ID = '5b58a738-1c2d-4e3f-8a9b-0c1d2e3f4a5b'

describe('noUuidInDom', () => {
  it('is true for readable text', () => {
    const { container } = render(<p title="Bolt">ITM-1 - Bolt M8</p>)
    expect(noUuidInDom(container)).toBe(true)
  })
  it('finds a uuid in text, a title and an input value', () => {
    const a = render(<p>Item {ID}</p>)
    expect(uuidsInDom(a.container)).toEqual([ID])
    const b = render(<p title={ID}>x</p>)
    expect(noUuidInDom(b.container)).toBe(false)
    const c = render(<input defaultValue={ID} />)
    expect(noUuidInDom(c.container)).toBe(false)
  })
  it('reads the popup of a picker, which stands in a portal outside the container (REQ-965)', () => {
    const { container } = render(<p>ITM-1 - Bolt M8</p>)
    const pop = document.createElement('div')
    pop.setAttribute('data-testid', 'stock-picker-item-pop')
    const row = document.createElement('div')
    row.setAttribute('role', 'option')
    row.textContent = ID
    pop.appendChild(row)
    document.body.appendChild(pop)
    // The container holds no uuid; the row of the list is in the portal at the end of the body.
    expect(noUuidInDom(container)).toBe(true)
    expect(uuidsInPortals()).toEqual([ID])
    expect(noUuidOnScreen(container)).toBe(false)
    pop.remove()
  })

  it('does not flag a short id or a document number', () => {
    const { container } = render(<p>i1 RC-2026-0007 en-7</p>)
    expect(noUuidInDom(container)).toBe(true)
  })
})
