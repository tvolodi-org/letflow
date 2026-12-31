/** Harness fixtures of the phone layout (T-5428): the states the shots of the round must show - the "⋯"
 *  menu of the header open, and the sheet of the filters open with two filters set (the button of the phone
 *  then says 2). A shot cannot click, so the render presses the control itself once the screen has rendered.
 *  The screens of the list itself are the ones of `stockDocuments.tsx`; these are the two states on top of them. */
import { useEffect, useRef, type ReactElement } from 'react'
import DocumentsPage from '@/modules/stock/documents/DocumentsPage'
import { stockDocumentsScreens, withAuth } from './stockDocuments'
import { linesEditorScreens } from './linesEditor'
import type { HarnessScreen } from '../types'

const wait = (ms: number) => new Promise<void>((resolve) => window.setTimeout(resolve, ms))

/** Harness only: presses the control with this test id (the "⋯" menu of the header has no text of its own). */
export function ClickTestId({ testId, children }: { testId: string; children: ReactElement }): ReactElement {
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    running.current ??= (async () => {
      for (let i = 0; i < 100; i += 1) {
        const el = document.querySelector<HTMLElement>(`[data-testid="${testId}"]`)
        if (el) {
          el.click()
          await wait(300)
          return
        }
        await wait(50)
      }
    })()
    return () => undefined
  }, [testId])
  return children
}

/** Harness only: opens the sheet of the filters and sets two filters (the kind and the number), so the
 *  button of the phone says "Filters (2)". The search of the list counts as a filter of the bar. */
export function OpenFilterSheet({ children, closeAfter = false }: { children: ReactElement; closeAfter?: boolean }): ReactElement {
  const running = useRef<Promise<void> | null>(null)
  useEffect(() => {
    running.current ??= (async () => {
      const button = await waitFor('[data-testid="filter-bar-filters"]')
      if (!button) return
      button.click()
      // Two filters of the sheet: the kind and the state. The button of the bar then says 2.
      // The waits between the two are short: the ready signal of the harness (the gate of the load
      // event, and with it the shot) waits for the network to be quiet for three polls, so a slow
      // fixture would be shot before it had finished and the picture would show the state before the
      // click of "Show".
      for (let i = 0; i < 2; i += 1) {
        const select = await waitForNth<HTMLSelectElement>('.lf-toolbar select', i)
        const option = select ? [...select.options].find((o) => o.value !== '') : undefined
        if (!select || !option) break
        const setter = Object.getOwnPropertyDescriptor(HTMLSelectElement.prototype, 'value')?.set
        setter?.call(select, option.value)
        select.dispatchEvent(new Event('change', { bubbles: true }))
        await wait(0)
      }
      // The sheet closes again ("Show"), so the button of the bar stands with its number.
      if (closeAfter) {
        const show = await waitFor('[data-testid="filter-bar-sheet-confirm"]')
        show?.click()
      }
      await wait(200)
    })()
    return () => undefined
  }, [closeAfter])
  return children
}

/** The n-th element of a query (the controls of the sheet). */
async function waitForNth<T extends HTMLElement = HTMLElement>(selector: string, n: number): Promise<T | null> {
  for (let i = 0; i < 200; i += 1) {
    const el = document.querySelectorAll<T>(selector)[n]
    if (el) return el
    await wait(25)
  }
  return null
}

async function waitFor<T extends HTMLElement = HTMLElement>(selector: string): Promise<T | null> {
  for (let i = 0; i < 200; i += 1) {
    const el = document.querySelector<T>(selector)
    if (el) return el
    await wait(25)
  }
  return null
}

const list = stockDocumentsScreens.find((s) => s.name === 'stock-documents')
const openDocument = linesEditorScreens.find((s) => s.name === 'lines-view-draft')

export const phoneLayoutT5428Screens: HarnessScreen[] = [
  ...(list
    ? [
        { ...list, name: 'stock-documents-more-open', render: () => withAuth(<ClickTestId testId="page-header-more"><DocumentsPage /></ClickTestId>) },
        { ...list, name: 'stock-documents-filters-open', render: () => withAuth(<OpenFilterSheet><DocumentsPage /></OpenFilterSheet>) },
        { ...list, name: 'stock-documents-filters-set', render: () => withAuth(<OpenFilterSheet closeAfter><DocumentsPage /></OpenFilterSheet>) },
      ]
    : []),
  ...(openDocument ? [{ ...openDocument, name: 'stock-document-lines-cards' }] : []),
]
