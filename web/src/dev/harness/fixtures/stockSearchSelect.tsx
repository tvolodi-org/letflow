/** T-3809 harness states: the place and org-unit drop-downs with a search box (STOCK-55). */
import { useEffect, useRef, useState, type ReactElement } from 'react'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { SideGroup } from '@/modules/stock/documents/SideGroup'
import type { SideForm } from '@/modules/stock/documents/documentsModel'
import type { HarnessScreen } from '../types'

const place = (i: number) => ({ value: `p${i}`, label: `P-${i} – Shelf ${i}` })

function Host({ count, query, fixed, chosen }: { count: number; query: string; fixed?: boolean; chosen?: string }): ReactElement {
  const [value, setValue] = useState<SideForm>({ orgUnitId: 'p1', locationId: chosen ?? '', responsibleId: '' })
  const box = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (query === '') return
    const t = window.setTimeout(() => {
      const inputs = box.current?.querySelectorAll<HTMLInputElement>('input[type="search"]') ?? []
      const input = inputs[1]
      if (!input) return
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, query)
      input.dispatchEvent(new Event('input', { bubbles: true }))
    }, 100)
    return () => window.clearTimeout(t)
  }, [query])
  const list = Array.from({ length: count }, (_, i) => place(i + 1))
  return (
    <StockIntlProvider>
      <div ref={box} style={{ maxWidth: 560, padding: 16 }}>
        <SideGroup side="from" value={value} onChange={(p) => setValue({ ...value, ...p })} errors={{}} orgUnits={list} locations={list} employees={list.slice(0, 3)} orgUnitFixed={fixed} />
      </div>
    </StockIntlProvider>
  )
}

const screen = (name: string, props: Parameters<typeof Host>[0]): HarnessScreen => ({ name, routes: [], render: () => <Host {...props} /> })

export const stockSearchSelectScreens: HarnessScreen[] = [
  screen('stock-search-empty', { count: 12, query: '' }),
  screen('stock-search-filtered', { count: 12, query: 'shelf 7' }),
  screen('stock-search-nomatch', { count: 12, query: 'zzz' }),
  screen('stock-search-chosen', { count: 12, query: 'shelf 7', chosen: 'p3' }),
  screen('stock-search-short', { count: 4, query: '' }),
  screen('stock-search-fixed', { count: 12, query: '', fixed: true }),
]
