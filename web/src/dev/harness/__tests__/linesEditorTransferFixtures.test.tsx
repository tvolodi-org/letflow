// @vitest-environment jsdom
/** REQ-775 AC6: the harness screens of the picture set of a 1000-line transfer (the editor and the
 *  view, each at the top and at the bottom of the virtual window) show the state the pictures of the
 *  task folder show: a transfer of 1000 lines, the virtual window of the rows (only a window of them
 *  is mounted) and the line numbers that run on across the whole document.
 *
 *  The screens live in web/src/dev/harness/fixtures/linesEditor.tsx and the ready signal of the harness
 *  in web/src/dev/harness/readySignal.ts; the pictures are taken of them with the screenshot tool of the
 *  repository.
 *
 *  The budgets of the waits are the ones of a loaded host: the render of the 1000 lines of the document
 *  (a phone draws the whole list as cards of the page) starves the timers of the screen, and a poll of
 *  the screen can come seconds late. A wait of five seconds is not enough there, and the red of such a
 *  test lands in the checks step of the machine and in no file of the diff of the task that ran it. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { pendingFixtureRequests } from '../fixtureFetch'
import { HARNESS_SCREENS } from '../registry'

expect.extend(jestDomMatchers)

const WAIT = { timeout: 5000 }
/** The wait of a screen that has to render the 1000 lines of the document first. */
const WAIT_SLOW = { timeout: 15000 }
/** The budget of a test of such a screen: the render of the document takes seconds on a loaded host. */
const TEST_TIMEOUT = 40000

function renderHarness(screenName: string) {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${screenName}`]}>
      <Routes>
        <Route path="/__harness/:screen/*" element={<HarnessPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

afterEach(() => {
  cleanup()
  document.documentElement.removeAttribute('data-theme')
  document.documentElement.removeAttribute('lang')
})

/** The number the row carries in its first cell (the line number of the whole document). */
const indexOf = (row: HTMLElement): string => row.querySelector('td.is-idx')?.textContent?.trim() ?? ''

/** jsdom has no layout: the size of the panel of the rows and the height of the page are faked here and
 *  every scroll of the panel and of the page is recorded, so the scroll of the picture set can be read.
 *  `panelScrollHeight` above `panelHeight` means the panel holds the virtual window of the rows and
 *  scrolls inside itself; `phone` says the window is a phone (T-5428), where the page scrolls instead. */
function fakeLayout(panelScrollHeight: number, panelHeight: number, pageHeight: number, phone = false) {
  const scrolls = { panel: [] as number[], page: [] as number[] }
  const isPanel = (el: Element) =>
    el instanceof HTMLElement && (el.dataset.testid === 'lines-scroll' || el.dataset.testid === 'lines-saved')
  const isPage = (el: Element) => el === (document.scrollingElement ?? document.documentElement)
  const own = (name: string) => Object.getOwnPropertyDescriptor(Element.prototype, name)
  const saved = ['scrollHeight', 'clientHeight', 'scrollTop'].map((n) => [n, own(n)] as const)
  const media = window.matchMedia
  const restore = () => {
    for (const [name, desc] of saved) {
      if (desc) Object.defineProperty(Element.prototype, name, desc)
      else delete (Element.prototype as unknown as Record<string, unknown>)[name]
    }
    window.matchMedia = media
  }
  window.matchMedia = ((query: string) => ({
    matches: phone && query.includes('640px'),
    media: query,
    onchange: null,
    addEventListener: () => undefined,
    removeEventListener: () => undefined,
    addListener: () => undefined,
    removeListener: () => undefined,
    dispatchEvent: () => false,
  })) as unknown as typeof window.matchMedia
  Object.defineProperty(Element.prototype, 'scrollHeight', {
    configurable: true,
    get(this: Element) {
      if (isPanel(this)) return panelScrollHeight
      if (isPage(this)) return pageHeight
      return saved[0]![1]!.get!.call(this)
    },
  })
  Object.defineProperty(Element.prototype, 'clientHeight', {
    configurable: true,
    get(this: Element) {
      if (isPanel(this)) return panelHeight
      return saved[1]![1]!.get!.call(this)
    },
  })
  Object.defineProperty(Element.prototype, 'scrollTop', {
    configurable: true,
    get(this: Element) {
      if (isPanel(this)) return scrolls.panel.at(-1) ?? 0
      if (isPage(this)) return scrolls.page.at(-1) ?? 0
      return saved[2]![1]!.get!.call(this)
    },
    set(this: Element, v: number) {
      if (isPanel(this)) scrolls.panel.push(v)
      if (isPage(this)) scrolls.page.push(v)
      saved[2]![1]!.set!.call(this, v)
    },
  })
  return { scrolls, restore }
}

describe('the harness screens of the 1000-line transfer (REQ-775 AC6)', () => {
  it('registers the four screens of the picture set', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(
      expect.arrayContaining([
        'lines-transfer-grid-top',
        'lines-transfer-grid-bottom',
        'lines-transfer-view-top',
        'lines-transfer-view-bottom',
      ]),
    )
  })

  it('the view of the transfer mounts only the window of the rows in view', async () => {
    renderHarness('lines-transfer-view-top')
    // the document is a transfer (the doc bar names its kind)
    await waitFor(() => expect(screen.getAllByText(/Transfer/).length).toBeGreaterThan(0), WAIT)
    const rows = await screen.findAllByTestId('line-row')
    // the virtual window: the rows in view are mounted, the other 980 are not
    expect(rows.length).toBeGreaterThan(0)
    expect(rows.length).toBeLessThan(1000)
    // the line numbers run on across the whole document
    expect(indexOf(rows[0]!)).toBe('1')
    expect(Number(indexOf(rows[rows.length - 1]!))).toBeGreaterThan(1)
  })

  it('the editor of the transfer shows the maximum of the lines and the rows of the window', async () => {
    renderHarness('lines-transfer-grid-top')
    const banner = await screen.findByTestId('lines-max', {}, WAIT)
    expect(banner.textContent).toContain('1000')
    const rows = await screen.findAllByTestId('line-editor-row')
    expect(rows.length).toBeGreaterThan(0)
    expect(rows.length).toBeLessThan(1000)
    expect(indexOf(rows[0]!)).toBe('1')
  })

  it('the bottom state scrolls the panel of the rows to its end and leaves the page where it is', async () => {
    // a wide window: the panel holds the virtual window of the rows and scrolls inside itself
    const fake = fakeLayout(50000, 400, 50000)
    try {
      renderHarness('lines-transfer-grid-bottom')
      await screen.findAllByTestId('line-editor-row')
      await waitFor(() => expect(fake.scrolls.panel.length).toBeGreaterThan(0), WAIT_SLOW)
      // the end of the virtual window, not the top of it
      expect(fake.scrolls.panel.at(-1)).toBe(50000)
      // the page is not scrolled there: the page scroll would displace the shell of the product
      expect(fake.scrolls.page).toEqual([])
    } finally {
      fake.restore()
    }
  }, TEST_TIMEOUT)

  it('the bottom state waits for the last line of the document before the picture is taken', async () => {
    const fake = fakeLayout(50000, 400, 50000)
    try {
      renderHarness('lines-transfer-grid-bottom')
      const rows = await screen.findAllByTestId('line-editor-row')
      await waitFor(() => expect(fake.scrolls.panel.length).toBeGreaterThan(0), WAIT_SLOW)
      // the rows of the end are drawn again after the panel has been scrolled: until the row of the last
      // line of the document is mounted, the picture would be of the rows that were in view before, so the
      // screen holds the ready signal of the harness
      const last = rows[rows.length - 1]!
      expect(indexOf(last)).not.toBe('1000')
      expect(pendingFixtureRequests()).toBeGreaterThan(0)
      // the last line of the document is mounted: the window has settled and the picture may be taken
      last.querySelector('td.is-idx')!.textContent = '1000'
      await waitFor(() => expect(pendingFixtureRequests()).toBe(0), { timeout: 10000 })
    } finally {
      fake.restore()
    }
  }, TEST_TIMEOUT)

  it('the bottom state of a phone scrolls the page to the end of the list', async () => {
    // a phone (T-5428): the panel has no scroll bar of its own (the whole list is drawn as cards of the page)
    const fake = fakeLayout(0, 0, 50000, true)
    try {
      renderHarness('lines-transfer-grid-bottom')
      // on a phone the lines are cards of the page, not the rows of the grid
      await screen.findAllByTestId('line-saved-row')
      await waitFor(() => expect(fake.scrolls.page.length).toBeGreaterThan(0), WAIT_SLOW)
      // the end of the list, so the last line of the document stands in the picture
      expect(fake.scrolls.page.at(-1)).toBe(50000)
      // the panel of the rows does not scroll there
      expect(fake.scrolls.panel).toEqual([])
    } finally {
      fake.restore()
    }
  }, TEST_TIMEOUT)

  it('the screen of the picture set does not give up before it has scrolled', async () => {
    // The timers of the screen are starved by the render of the 1000 lines of the document: a poll of the
    // screen can come seconds late (on a loaded host the polls of the screen came 2 s and 4 s apart). The
    // screen has to work at least a few times before it may give up, else it gives up before it has
    // scrolled and the picture is of the top of the document. The clock is the only thing faked here (the
    // polls keep their real timers): the poll of the screen finds a clock that jumped over the cap.
    vi.useFakeTimers({ toFake: ['Date'] })
    const fake = fakeLayout(0, 0, 50000, true)
    try {
      renderHarness('lines-transfer-grid-bottom')
      // the clock jumps before the first poll of the screen: that poll comes long after the cap
      vi.setSystemTime(Date.now() + 7000)
      await screen.findAllByTestId('line-saved-row')
      await waitFor(() => expect(fake.scrolls.page.length).toBeGreaterThan(0), WAIT_SLOW)
      // the end of the list: the last line of the document stands in the picture
      expect(fake.scrolls.page.at(-1)).toBe(50000)
    } finally {
      vi.useRealTimers()
      fake.restore()
    }
  }, TEST_TIMEOUT)
})
