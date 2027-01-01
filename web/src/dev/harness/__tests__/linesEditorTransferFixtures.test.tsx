// @vitest-environment jsdom
/** REQ-775 AC6: the harness screens of the picture set of a 1000-line transfer (the editor and the
 *  view, each at the top and at the bottom of the virtual window) show the state the pictures of the
 *  task folder show: a transfer of 1000 lines, the virtual window of the rows (only a window of them
 *  is mounted) and the line numbers that run on across the whole document.
 *
 *  The screens live in web/src/dev/harness/fixtures/linesEditor.tsx; the pictures are taken of them
 *  with the screenshot tool of the repository. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

expect.extend(jestDomMatchers)

const WAIT = { timeout: 5000 }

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
})
