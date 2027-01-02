// @vitest-environment jsdom
/**
 * L-15 S8: the harness screen of the report builder shows the run panel of a saved report whose
 * listing holds a field the caller may not read. The server answers that field with the
 * redaction marker in place of its value (`Letflow.Entities.Query.FieldGrants`, the key kept),
 * so the cell of that field is empty and the marker is nowhere on the screen.
 */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

expect.extend(jestDomMatchers)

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

describe('the harness screen of the report builder with a redacted field', () => {
  it('is registered', () => {
    expect(HARNESS_SCREENS['report-builder']).toBeDefined()
  })

  it('runs the report and shows the redacted field as an empty cell', async () => {
    renderHarness('report-builder')
    const detail = await screen.findByTestId('report-detail', undefined, { timeout: 8000 })
    await waitFor(() => expect(detail).toBeInTheDocument())
    const cells = Array.from(detail.querySelectorAll('td')).map((c) => c.textContent ?? '')
    expect(cells.length).toBeGreaterThan(0)
    // the redacted field is an empty cell, the other fields carry their value
    expect(cells).toContain('open')
    expect(cells).toContain('42')
    expect(cells).toContain('')
    // the marker of the server is nowhere on the screen
    expect(document.body.textContent).not.toContain('__field_redacted__')
  })
})
