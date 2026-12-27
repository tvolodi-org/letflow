// @vitest-environment jsdom
/** T-5203 (GUI audit F31): MetricsPage.tsx shows no English literal in ru or kk; en is unchanged. */
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { screen, cleanup } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'
expect.extend(jestDomMatchers)

vi.mock('react-router-dom', () => ({ Navigate: () => null }))
vi.mock('@/api/metrics', async (importOriginal) => {
  const actual = await importOriginal<typeof import('@/api/metrics')>()
  return { ...actual, metricsApi: { prometheusText: vi.fn() } }
})

import { metricsApi } from '@/api/metrics'
import MetricsPage from '@/pages/admin/MetricsPage'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { renderWithAccess } from '@/auth/access/testing'

// The English literals MetricsPage.tsx carried before T-5203.
// ('No samples for this metric family.' needs a family with no samples, which the parser never yields from text.)
const OLD_ENGLISH = ['Sample', 'Labels', 'Value']

async function renderIn(locale: UiLocale, body: string) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  vi.mocked(metricsApi.prometheusText).mockResolvedValue(body)
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return renderWithAccess(<QueryClientProvider client={qc}><MetricsPage /></QueryClientProvider>, 'platformAdmin')
}

afterEach(() => { cleanup(); useUiLocaleStore.getState().setLocaleTransient('en') })

describe('MetricsPage i18n (T-5203)', () => {
  it('en: unchanged text', async () => {
    await renderIn('en', '# TYPE up gauge\nup 1\n')
    expect(await screen.findByText('Sample')).toBeInTheDocument()
    expect(screen.getByText('Labels')).toBeInTheDocument()
  })

  it.each(['ru', 'kk'] as const)('%s: no English literal', async (locale) => {
    await renderIn(locale, '# TYPE up gauge\nup 1\n')
    await screen.findAllByText('up', { selector: 'strong' })
    for (const t of OLD_ENGLISH) expect(screen.queryByText(t), `${locale}: ${t}`).toBeNull()
  })
})
