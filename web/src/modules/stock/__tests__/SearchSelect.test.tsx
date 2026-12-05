// @vitest-environment jsdom
/** T-3809 (STOCK-55) — place and org-unit drop-downs are searched by name or code; an item's default place is proposed. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { SearchSelect, filterOptions } from '../documents/SearchSelect'
import { itemPlace, scanLines } from '../documents/LinesEditor'
import { toLeItem } from '../documents/linesCatalog'
import { emptyLine } from '../documents/documentsModel'
import { docEn } from '../documents/documentsMessages'

expect.extend(jestDomMatchers)
afterEach(() => cleanup())

const many = Array.from({ length: 10 }, (_, i) => ({ value: `p${i}`, label: `P-${i} – Shelf ${i}` }))
const few = many.slice(0, 3)

function show(options: typeof many, value = '') {
  return render(
    <IntlProvider locale="en" messages={docEn}>
      <SearchSelect label="Place" value={value} onChange={() => {}} options={options} placeholder="Choose" />
    </IntlProvider>,
  )
}

describe('SearchSelect', () => {
  it('SS1 narrows a long list by name or by code', () => {
    show(many)
    const box = screen.getByRole('searchbox')
    fireEvent.change(box, { target: { value: 'p-7' } })
    expect(screen.getAllByRole('option').map((o) => o.textContent)).toEqual(['Choose', 'P-7 – Shelf 7'])
    fireEvent.change(box, { target: { value: 'shelf 3' } })
    expect(screen.getAllByRole('option').map((o) => o.textContent)).toEqual(['Choose', 'P-3 – Shelf 3'])
  })
  it('SS4 says so when nothing matches', () => {
    show(many)
    expect(screen.queryByRole('status')).toBeNull()
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'zzz' } })
    expect(screen.getByRole('status').textContent).toBe('Nothing found')
  })
  it('SS5 a selected-only match is not "Nothing found"; a real no-match is', () => {
    show(many, 'p2')
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'p-2' } })
    expect(screen.queryByRole('status')).toBeNull()
    fireEvent.change(screen.getByRole('searchbox'), { target: { value: 'zzz' } })
    expect(screen.getByRole('status').textContent).toBe('Nothing found')
  })
  it('SS2 shows no search on a short list', () => {
    show(few)
    expect(screen.queryByRole('searchbox')).toBeNull()
    expect(screen.getAllByRole('option')).toHaveLength(4)
  })
  it('SS3 keeps the chosen option while the filter hides the rest', () => {
    expect(filterOptions(many, 'zzz', 'p2').map((o) => o.value)).toEqual(['p2'])
    expect(filterOptions(many, '  ', '').length).toBe(10)
  })
})

describe('item default place', () => {
  const locs = [{ value: 'L1' }]
  it('IP1 reads default_location_id from the item picker fields', () => {
    expect(toLeItem({ value: 'i1', label: 'x', fields: { code: 'A', name: 'a', default_location_id: 'L1' } }).defaultLocationId).toBe('L1')
  })
  it('IP2 proposes it on an empty place only, for an active place of a kind with a place column', () => {
    const it = { defaultLocationId: 'L1' }
    expect(itemPlace(it, '', true, locs)).toEqual({ locationId: 'L1' })
    expect(itemPlace(it, 'L9', true, locs)).toEqual({})
    expect(itemPlace(it, '', false, locs)).toEqual({})
    expect(itemPlace(it, '', true, [])).toEqual({})
    expect(itemPlace(null, '', true, locs)).toEqual({})
  })
})

describe('scan applies the default place', () => {
  const resolve = (c: string) => (c === 'B' ? { id: 'i1', unitId: 'm1', defaultLocationId: 'L1' } : null)
  const place = (it: { defaultLocationId?: string }) => itemPlace(it, '', true, [{ value: 'L1' }])
  it('IP3 a new scanned line gets the place; an incremented line keeps its own', () => {
    expect(scanLines('B', [], resolve, place).lines[0]!.locationId).toBe('L1')
    const kept = { ...emptyLine(), itemId: 'i1', quantity: '2', locationId: 'L9' }
    expect(scanLines('B', [kept], resolve, place).lines[0]!.locationId).toBe('L9')
  })
})
