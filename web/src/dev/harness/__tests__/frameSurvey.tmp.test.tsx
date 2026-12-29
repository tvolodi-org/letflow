// @vitest-environment jsdom
import { it } from 'vitest'
import { writeFileSync } from 'node:fs'
import { act, cleanup, render } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'

it('survey', async () => {
  const out: string[] = []
  const names = Object.keys(HARNESS_SCREENS)
  await import('@/components/layout/AppShell')
  for (const n of names) {
    let err = ''
    try {
      render(<MemoryRouter initialEntries={[`/__harness/${n}`]}><Routes><Route path="/__harness/:screen/*" element={<HarnessPage />} /></Routes></MemoryRouter>)
      await act(() => new Promise((r) => setTimeout(r, 60)))
    } catch (e) { err = String(e).slice(0, 120) }
    out.push([n, HARNESS_SCREENS[n]!.frame ?? 'default', document.querySelectorAll('[data-testid="sidenav"]').length, document.querySelectorAll('main').length, err].join('\t'))
    try { cleanup() } catch { /* next */ }
    document.body.innerHTML = ''
  }
  writeFileSync(process.env.SURVEY_OUT!, out.join('\n'))
}, 500_000)
