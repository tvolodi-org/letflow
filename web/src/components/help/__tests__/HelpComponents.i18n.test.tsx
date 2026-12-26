// @vitest-environment jsdom
/** T-5196 (GUI audit F31, BP-TENANT-ADMIN-31): HelpPanel, HelpTrigger (via helpMessages) and StalenessBadge speak the UI language. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { HelpPanel } from '../HelpPanel'
import { StalenessBadge } from '../StalenessBadge'
import { helpMessages } from '../helpMessages'
import { HelpTrigger } from '../HelpTrigger'
import { GLOSSARY } from '@/i18n/glossary'
expect.extend(jestDomMatchers)
vi.mock('../HelpMarkdown', () => ({ HelpMarkdown: () => null }))
vi.mock('@/hooks/useHelpContent', () => ({
  useHelpContent: () => ({ status: 'ready', content: { title: 'T', body: '', media: [], stale: false, confirmedAt: null } }),
}))

const OLD_ENGLISH = ['Help', 'Close help', 'This help content may be outdated', 'Not yet reviewed', 'Last reviewed']
const content = { title: 'T', body: '', media: [], stale: true, confirmedAt: null } as never

afterEach(cleanup)
function setLocale(l: UiLocale) { useUiLocaleStore.getState().setLocaleTransient(l) }

describe('help components i18n', () => {
  it.each(['ru', 'kk'] as const)('%s: no English literal', (l) => {
    setLocale(l)
    render(<><HelpPanel content={content} onClose={() => {}} /><StalenessBadge kind="stale" /><StalenessBadge kind="reviewed" confirmedAt={null} /><HelpTrigger screenId="s" /></>)
    expect(screen.getByLabelText(GLOSSARY['help.closeHelp'][l])).toBeTruthy()
    expect(screen.getAllByText(helpMessages[l].outdated)).toBeTruthy()
    expect(screen.getByText(helpMessages[l].notReviewed)).toBeTruthy()
    expect(screen.getByLabelText(GLOSSARY['common.help'][l])).toBeTruthy()
    expect(document.querySelector('[aria-label="Help"]')).toBeNull()
    for (const t of OLD_ENGLISH) expect(document.body.textContent).not.toContain(t)
    expect(document.querySelector(`[aria-label="Close help"]`)).toBeNull()
  })
  it('en: unchanged text', () => {
    setLocale('en')
    render(<StalenessBadge kind="stale" />)
    expect(screen.getByText('This help content may be outdated')).toBeTruthy()
  })
})
