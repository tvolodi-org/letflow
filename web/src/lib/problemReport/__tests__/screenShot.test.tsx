// @vitest-environment jsdom
/** T-3565 (SR-8, version 1): one picture of the page at the click: secret screens, blanking, size limit, privacy view. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { cleanup, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { toCanvas } from 'html-to-image'
import { ReportProblemButton } from '@/components/layout/ReportProblemButton'
import { reportProblemMessages as M } from '@/components/layout/reportProblemMessages'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { keepInPicture, MAX_SHOT_BYTES, takeScreenshot } from '../screenShot'
expect.extend(jestDomMatchers)
vi.mock('html-to-image', () => ({ toCanvas: vi.fn() }))
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: null }) }))
vi.mock('@/auth/access', () => ({ useAccess: () => ({ roles: [], state: { status: 'loading' } }) }))
vi.mock('@/hooks/useSubmitProblemReport', () => ({ useSubmitProblemReport: () => ({ mutate: vi.fn(), isPending: false }) }))
const render_ = vi.mocked(toCanvas)
const jpeg = (bytes: number) => `data:image/jpeg;base64,${btoa('x'.repeat(bytes))}`
let encoded: string
beforeEach(() => {
  window.history.pushState({}, '', '/admin/stock/documents')
  useUiLocaleStore.getState().setLocaleTransient('en')
  encoded = jpeg(1000)
  render_.mockReset().mockResolvedValue(document.createElement('canvas'))
  vi.spyOn(HTMLCanvasElement.prototype, 'getContext').mockReturnValue({ drawImage: vi.fn() } as never)
  vi.spyOn(HTMLCanvasElement.prototype, 'toDataURL').mockImplementation(() => encoded)
})
afterEach(() => { cleanup(); vi.restoreAllMocks(); vi.unstubAllGlobals(); vi.useRealTimers() })
describe('takeScreenshot', () => {
  it('gives one JPEG of the visible page, blanked by the filter', async () => {
    await expect(takeScreenshot()).resolves.toMatchObject({ contentType: 'image/jpeg', size: 1000 })
    expect(render_).toHaveBeenCalledWith(document.body, expect.objectContaining({ filter: keepInPicture, width: window.innerWidth }))
  })
  it.each(['/admin/tokens', '/webhooks', '/admin/users', '/admin/users/import', '/admin/users/u-1', '/signup', '/signup/verify',
    '/login', '/auth/callback', '/Admin/Tokens/', '//admin//%74okens'])('takes no picture on %s', async (path) => {
    window.history.pushState({}, '', `${window.location.origin}${path}`)
    await expect(takeScreenshot()).resolves.toBeNull()
    expect(render_).not.toHaveBeenCalled()
  })
  it('draws a scrolled pane from the position the user sees, and puts the page back after', async () => {
    document.body.innerHTML = '<div id="pane"><p id="row" style="transform: none">row</p></div><div id="top"><p id="still">x</p></div>'
    const pane = document.getElementById('pane') as HTMLElement
    Object.defineProperty(pane, 'scrollTop', { value: 120, configurable: true })
    Object.defineProperty(pane, 'scrollLeft', { value: 15, configurable: true })
    const style = (id: string) => (document.getElementById(id) as HTMLElement).style.transform
    let during = ['', '']
    render_.mockImplementationOnce(async () => { during = [style('row'), style('still')]; return document.createElement('canvas') })
    await takeScreenshot()
    expect(during).toEqual(['translate(-15px, -120px)', ''])
    expect(style('row')).toBe('none')
    document.body.innerHTML = ''
  })
  it('leaves password fields and data-secret elements out of what the library draws', async () => {
    document.body.innerHTML = '<p>Bolt M8</p><input type="password" value="pw-canary"><input autocomplete="new-password" value="shown-canary"><div data-secret><b>key-canary</b></div>'
    vi.stubGlobal('SVGImageElement', class {}) // jsdom lacks it
    const lib = await vi.importActual<typeof import('html-to-image')>('html-to-image')
    const svg = decodeURIComponent(await lib.toSvg(document.body, { filter: keepInPicture, skipFonts: true }))
    expect(svg).toContain('Bolt M8')
    expect(svg).not.toMatch(/canary/)
    document.body.innerHTML = ''
  })
  it('leaves a secret nested inside an svg out of what the library draws', async () => {
    document.body.innerHTML = '<p>Bolt M8</p><svg width="40" height="20"><text data-secret>svg-canary</text></svg><svg width="9" height="9"><text>plain-svg</text></svg>'
    vi.stubGlobal('SVGImageElement', class {}) // jsdom lacks it
    const lib = await vi.importActual<typeof import('html-to-image')>('html-to-image')
    const svg = decodeURIComponent(await lib.toSvg(document.body, { filter: keepInPicture, skipFonts: true }))
    expect(svg).toContain('Bolt M8')
    expect(svg).toContain('plain-svg')
    expect(svg).not.toMatch(/canary/)
    document.body.innerHTML = ''
  })
  it('attaches nothing when drawing fails, the user moves on meanwhile, or 2 seconds pass', async () => {
    render_.mockRejectedValueOnce(new Error('filter failed'))
    await expect(takeScreenshot()).resolves.toBeNull()
    render_.mockImplementationOnce(async () => { window.history.pushState({}, '', '/admin/tokens'); return document.createElement('canvas') })
    await expect(takeScreenshot()).resolves.toBeNull()
    vi.useFakeTimers()
    render_.mockReturnValueOnce(new Promise(() => undefined))
    const result = takeScreenshot()
    await vi.advanceTimersByTimeAsync(2000)
    await expect(result).resolves.toBeNull() // and it gives up after 2 seconds
  })
  it('encodes smaller until under the limit, and gives nothing if it never is', async () => {
    encoded = jpeg(MAX_SHOT_BYTES + 1)
    vi.mocked(HTMLCanvasElement.prototype.toDataURL).mockImplementationOnce(() => encoded).mockImplementationOnce(() => jpeg(MAX_SHOT_BYTES))
    await expect(takeScreenshot()).resolves.toMatchObject({ size: MAX_SHOT_BYTES })
    await expect(takeScreenshot()).resolves.toBeNull()
  })
})
describe('Report a problem with the picture', () => {
  const open = async (crash?: Error) => {
    render(<ReportProblemButton crash={crash} />)
    await userEvent.click(screen.getByTestId('topbar-report-problem'))
    await screen.findByTestId('report-dialog')
  }
  it('shows what will be sent, large on request, unticked consent naming the picture; Remove drops it', async () => {
    await open()
    expect(screen.getByTestId('report-consent')).not.toBeChecked()
    expect(screen.getByLabelText(`${M.en.consent} ${M.en.shotNote}`)).toBeInTheDocument()
    expect(screen.getByTestId('report-preview')).toHaveTextContent('image/jpeg')
    await userEvent.click(screen.getByRole('button', { name: M.en.shotOpen }))
    expect(screen.getByTestId('report-shot-large')).toHaveAttribute('src', encoded)
    await userEvent.keyboard('{Escape}')
    expect(screen.queryByTestId('report-shot-large')).toBeNull()
    await userEvent.click(screen.getByRole('button', { name: M.en.shotOpen }))
    await userEvent.click(screen.getByTestId('report-shot-confirm'))
    expect(screen.getByTestId('report-preview')).not.toHaveTextContent('image/jpeg')
    expect(screen.getByLabelText(M.en.consent)).toBeInTheDocument()
  })
  it.each([['/webhooks', undefined], ['/tasks', new Error('boom')]])('opens without a picture (%s, crash %s)', async (path, crash) => {
    window.history.pushState({}, '', path)
    await open(crash)
    expect(screen.queryByRole('button', { name: M.en.shotOpen })).toBeNull()
    expect(render_).not.toHaveBeenCalled()
  })
})
