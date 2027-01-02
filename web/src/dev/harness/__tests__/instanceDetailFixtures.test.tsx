// @vitest-environment jsdom
/**
 * T-5459, point 6: the harness screens of the page of a running process.
 *
 * `instance-detail-history` opens the tab «История» with the events of the history, so the table of
 * the history stands on the page at 390 px — the picture that proves the page itself never scrolls
 * sideways. The wrapper of the tab is the item of the grid of the content column (in the product the
 * page itself is that item), so it takes no width of its own: without `min-width: 0` it takes the
 * width of its widest child — the table of 640 px — and the page scrolls sideways on a phone.
 *
 * The last test walks the screen itself: the table on the screen is the table of the REAL panel, and
 * in a Russian screen its columns carry their Russian words. The picture of the screen therefore
 * stands for what a user sees, and the test fails without the change (the panel of the trunk carried
 * its English words).
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

const HISTORY_PATH = '/api/v1/instances/inst-detail/history'

/** jsdom has no layout, so the ResizeObserver the graph of the snapshot asks for is stubbed (the
 *  convention of the tests of the diagram). */
class RO {
  constructor(private cb: ResizeObserverCallback) {}
  observe(el: Element) {
    this.cb([{ contentRect: { width: 1200, height: 600 }, target: el } as unknown as ResizeObserverEntry], this as unknown as ResizeObserver)
  }
  unobserve() {}
  disconnect() {}
}
class DOMMatrixRO {
  m22 = 1
}

beforeEach(() => {
  vi.stubGlobal('ResizeObserver', RO)
  vi.stubGlobal('DOMMatrixReadOnly', DOMMatrixRO)
})

/** The screen of the harness, in the language of the shot. */
function renderHarness(screenName: string, lang: 'en' | 'ru' | 'kk') {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${screenName}?lang=${lang}`]}>
      <Routes>
        <Route path="/__harness/:screen/*" element={<HarnessPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  document.documentElement.removeAttribute('lang')
})

describe('T-5459 — the harness screens of the page of a running process', () => {
  it('registers the screen of the tab of the history', () => {
    expect(HARNESS_SCREENS['instance-detail-history']).toBeTruthy()
    expect(HARNESS_SCREENS['instance-detail-history'].initialPath).toBe('/instances/inst-detail')
  })

  it('answers two events of the history, so the table stands on the page', () => {
    const screen = HARNESS_SCREENS['instance-detail-history']
    const route = screen.routes.find((r) => r.match(HISTORY_PATH, 'GET'))
    expect(route).toBeTruthy()

    const reply = route!.reply('default', HISTORY_PATH, undefined)
    const events = reply.body as { event_type: string }[]
    expect(events).toHaveLength(2)
    expect(events[0].event_type).toBe('INSTANCE_STARTED')
  })

  it('answers an empty timeline, so the two screens of the tabs stand apart', () => {
    const screen = HARNESS_SCREENS['instance-detail-history']
    const route = screen.routes.find((r) => r.match('/api/v1/instances/inst-detail/timeline', 'GET'))
    expect(route).toBeTruthy()
    expect(route!.reply('default', '/api/v1/instances/inst-detail/timeline', undefined).body).toEqual({
      items: [],
      next_cursor: null,
      count: 0,
    })
  })

  it('shows the history table of the real panel in Russian, so the picture stands for the product', async () => {
    renderHarness('instance-detail-history', 'ru')

    // The columns of the table of the history carry their Russian words.
    expect(await screen.findAllByRole('columnheader', { name: 'Тип' })).toHaveLength(1)
    expect(screen.queryByRole('columnheader', { name: 'Type' })).toBeNull()
    // The events of the fixture stand in the screen: the word of the event, and its code beside it.
    // The filter of the panel names the events in the same words (T-5459), so the word of an event
    // is read in the row of the table and not in the whole page.
    const cells = await screen.findAllByRole('cell', { name: /Процесс запущен/ })
    expect(cells).toHaveLength(1)
    expect(cells[0].textContent).toContain('INSTANCE_STARTED')
    expect(screen.getAllByText('INSTANCE_STARTED').length).toBeGreaterThan(0)
  })
})
