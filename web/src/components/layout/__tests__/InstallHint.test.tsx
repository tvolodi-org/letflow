// @vitest-environment jsdom
/** O-003 / checklist 19 and T-5430: the install guide is a closed line on a phone that opens on a tap; it is not
 *  drawn on a wider screen or in the installed app. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { InstallHint } from '../InstallHint'
import { installHintMessages } from '../installHintMessages'
expect.extend(jestDomMatchers)

function device({ phone, installed = false }: { phone: boolean; installed?: boolean }) {
  vi.stubGlobal('matchMedia', (query: string) => ({
    matches: query.includes('max-width') ? phone : installed,
    addEventListener: () => undefined,
    removeEventListener: () => undefined,
  }))
}

afterEach(() => {
  cleanup()
  vi.unstubAllGlobals()
  useUiLocaleStore.getState().setLocaleTransient(null)
})

describe('InstallHint', () => {
  it('H1 phone: one closed line that opens on a tap and closes again', async () => {
    device({ phone: true })
    const user = userEvent.setup()
    render(<InstallHint />)
    expect(screen.getByTestId('install-hint-open')).toBeInTheDocument()
    expect(screen.queryByTestId('install-hint')).toBeNull()
    await user.click(screen.getByTestId('install-hint-open'))
    expect(screen.getByTestId('install-hint')).toBeInTheDocument()
    await user.click(screen.getByTestId('install-hint-read'))
    expect(screen.queryByTestId('install-hint')).toBeNull()
    expect(screen.getByTestId('install-hint-open')).toBeInTheDocument()
  })

  it('H2 a wide screen draws nothing', () => {
    device({ phone: false })
    const { container } = render(<InstallHint />)
    expect(container).toBeEmptyDOMElement()
  })

  it('H3 the installed app draws nothing', () => {
    device({ phone: true, installed: true })
    const { container } = render(<InstallHint />)
    expect(container).toBeEmptyDOMElement()
  })

  it.each(['ru', 'kk'] as const)('H4 %s has its own words', (loc) => {
    expect(installHintMessages[loc].title).not.toBe(installHintMessages.en.title)
    expect(installHintMessages[loc].read).not.toBe(installHintMessages.en.read)
    expect(installHintMessages[loc].iphoneSteps).toHaveLength(installHintMessages.en.iphoneSteps.length)
    expect(installHintMessages[loc].androidSteps).toHaveLength(installHintMessages.en.androidSteps.length)
  })
})
