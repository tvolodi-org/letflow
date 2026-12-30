// @vitest-environment jsdom
/** T-5426: HarnessPage draws a screen inside the real frame (HarnessFrame, frameRoutes), narrow only where the
 *  page declares it; no fixture draws a page column of its own. */
import { afterEach, describe, expect, it } from 'vitest'
import { readdirSync, readFileSync } from 'node:fs'
import { join, relative, resolve } from 'node:path'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { HarnessPage } from '../HarnessPage'
import { HARNESS_SCREENS } from '../registry'
import { makeFixtureFetch } from '../fixtureFetch'
import { FRAME_ROUTES } from '../frameRoutes'

expect.extend(jestDomMatchers)

const HARNESS_DIR = resolve(process.cwd(), 'src/dev/harness')
const WAIT = { timeout: 10_000 }
const TEST_TIMEOUT = 30_000

function renderHarness(name: string) {
  return render(
    <MemoryRouter initialEntries={[`/__harness/${name}`]}>
      <Routes>
        <Route path="/__harness/:screen/*" element={<HarnessPage />} />
      </Routes>
    </MemoryRouter>,
  )
}

const sideMenus = () => document.querySelectorAll('[data-testid="sidenav"]').length
const column = () => document.querySelector('main#main-content')?.className

afterEach(() => cleanup())

describe('the frame around a harness screen', () => {
  it('a list screen has the side menu and fills the window', async () => {
    renderHarness('tenants-list')
    await waitFor(() => expect(sideMenus()).toBe(1), WAIT)
    await waitFor(() => expect(column()).toContain('lf-content--fluid'), WAIT)
    expect(document.querySelectorAll('main')).toHaveLength(1)
  }, TEST_TIMEOUT)

  it('a screen that mounts the shell itself has one side menu', async () => {
    renderHarness('layout-base')
    await waitFor(() => expect(sideMenus()).toBe(1), WAIT)
    expect(document.querySelectorAll('main')).toHaveLength(1)
  }, TEST_TIMEOUT)

  it('the official forms shell screen has one side menu', async () => {
    // fixtures/officialFormTemplates.tsx mounts AppShell for this screen only
    renderHarness('official-forms-hr-contract-shell')
    // the screen's own content first: its lazy shell is drawn only then
    expect((await screen.findAllByText('Labour contract', {}, WAIT)).length).toBeGreaterThan(0)
    expect(sideMenus()).toBe(1)
    expect(document.querySelectorAll('main')).toHaveLength(1)
  }, TEST_TIMEOUT)

  it('the browser specs can ask for the plain page column', async () => {
    window.localStorage.setItem('lf.harness.bare', '1')
    try {
      renderHarness('tenants-list')
      await waitFor(() => expect(document.querySelectorAll('main.lf-content')).toHaveLength(1), WAIT)
      expect(sideMenus()).toBe(0)
    } finally {
      window.localStorage.removeItem('lf.harness.bare')
    }
  }, TEST_TIMEOUT)

  it('a public page has no frame', async () => {
    renderHarness('verify-certificate')
    expect(await screen.findByText('Aigerim Sarsenova', {}, WAIT)).toBeInTheDocument()
    expect(sideMenus()).toBe(0)
  }, TEST_TIMEOUT)

  it('only the public screens opt out of the frame', () => {
    const none = Object.values(HARNESS_SCREENS).filter((s) => s.frame === 'none').map((s) => s.name)
    expect(none).toContain('verify-certificate')
    expect(none.filter((n) => !/^(verify|signup|oidc|company-not-found)/.test(n))).toEqual([])
  })

  it('no fixture draws a page column of its own', () => {
    const files = (dir: string): string[] =>
      readdirSync(dir, { withFileTypes: true }).flatMap((e) =>
        e.isDirectory() ? (e.name === '__tests__' ? [] : files(join(dir, e.name))) : [join(dir, e.name)],
      )
    const own = files(HARNESS_DIR)
      .filter((f) => /<main\b[^>]*lf-content/.test(readFileSync(f, 'utf8')))
      .map((f) => relative(HARNESS_DIR, f))
      // the plain page column of the frame itself (BareColumn), not a fixture's
      .filter((f) => f !== 'HarnessFrame.tsx')
    expect(own).toEqual([])
  })

  it('the frame routes answer their default reply in every state, after the routes of the screen', async () => {
    const own = [{ match: (p: string) => p === '/health', reply: () => ({ status: 200, body: { status: 'screen' } }) }]
    const failing = makeFixtureFetch(own, 'error', FRAME_ROUTES)
    expect((await failing('/health')).status).toBe(500)
    expect((await failing('/api/v1/me/menu')).status).toBe(200)
    const loaded = makeFixtureFetch(own, 'default', FRAME_ROUTES)
    expect(await (await loaded('/health')).json()).toEqual({ status: 'screen' })
  })
})
