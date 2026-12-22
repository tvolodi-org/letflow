// @vitest-environment jsdom
/**
 * T-4945: the harness screen of the module-upgrade refusal (T-1969).
 *
 * The screen takes its base screen BY NAME. A sibling screen was inserted at the front of the shared
 * array (a272ada85, 15 Nov 2026) and the index then pointed at a screen whose task is not selected:
 * the screen showed an empty document panel, no complete action and no refusal, and the browser spec
 * of the screen (web/tests/e2e/task-upgrade-required.e2e.spec.ts) failed on it.
 *
 * The data of the fixture is invented.
 */
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'
import { TASK_MESSAGES } from '@/pages/tasks/taskMessages'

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

/** The wait of the AppShell screens (30 s): the machine is shared and a render of a whole screen can
 *  take seconds when the load is high. */
const WAIT = { timeout: 30_000 }

/** The budget of a test (5000 ms by default in vitest) must outlast the wait above. */
const TEST_TIMEOUT = 60_000

describe('the harness screen of the module upgrade', () => {
  it('registers the screen of the refusal', () => {
    expect(Object.keys(HARNESS_SCREENS)).toEqual(expect.arrayContaining(['tasks-upgrade-required']))
  })

  it('shows the document of the task and the refusal of the module upgrade', async () => {
    renderHarness('tasks-upgrade-required')
    const alert = await screen.findByTestId('task-error', undefined, WAIT)
    expect(alert.textContent).toBe(TASK_MESSAGES.en.errModuleUpgrade)
  }, TEST_TIMEOUT)
})
