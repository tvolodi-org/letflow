// @vitest-environment jsdom
import { afterEach, describe, expect, it, vi } from 'vitest'
import { cleanup, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { NotFoundPage } from '@/pages/NotFoundPage'
import VerifyCertificatePage from '@/pages/VerifyCertificatePage'
import { client } from '@/api/client'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'

// Files: web/src/pages/NotFoundPage.tsx, VerifyCertificatePage.tsx, OidcCallbackPage.tsx (via publicPagesMessages.ts).
const OLD = [
  'Page not found',
  'The page you requested does not exist',
  'Completing sign-in',
  'Certificate not valid',
  'Certificate valid',
  'This certificate could not be verified.',
  'Candidate',
  'Exam',
  'Issued on',
  'Score',
]

function setLocale(l: 'en' | 'ru' | 'kk') {
  useUiLocaleStore.setState({ choice: l })
}

function renderVerify() {
  return render(
    <MemoryRouter initialEntries={['/verify/h']}>
      <Routes>
        <Route path="/verify/:handle" element={<VerifyCertificatePage />} />
      </Routes>
    </MemoryRouter>,
  )
}

afterEach(() => {
  cleanup()
  vi.restoreAllMocks()
  setLocale('en')
})

describe('public pages i18n (GUI audit F31)', () => {
  it.each(['ru', 'kk'] as const)('%s: not-found page has no English literal', (l) => {
    setLocale(l)
    const { container } = render(<NotFoundPage />)
    for (const o of OLD) expect(container.textContent).not.toContain(o)
  })

  it('en: not-found page unchanged', () => {
    render(<NotFoundPage />)
    expect(screen.getByText('Page not found')).toBeTruthy()
  })

  it.each(['ru', 'kk'] as const)('%s: certificate pages have no English literal', async (l) => {
    setLocale(l)
    vi.spyOn(client, 'getPublic').mockResolvedValue({
      status: 200,
      body: { candidate_name: 'A', exam_title: 'E1', score_pct: 5, issued_on: '2026-10-01' },
    } as never)
    const { container } = renderVerify()
    await waitFor(() => expect(screen.getByTestId('verify-valid')).toBeTruthy())
    for (const o of OLD) expect(container.textContent).not.toContain(o)
    cleanup()
    vi.spyOn(client, 'getPublic').mockResolvedValue({ status: 404, body: null } as never)
    const r2 = renderVerify()
    await waitFor(() => expect(screen.getByTestId('verify-invalid')).toBeTruthy())
    for (const o of OLD) expect(r2.container.textContent).not.toContain(o)
  })

  it('en: certificate page unchanged', async () => {
    vi.spyOn(client, 'getPublic').mockResolvedValue({ status: 404, body: null } as never)
    renderVerify()
    await waitFor(() => expect(screen.getByText('Certificate not valid')).toBeTruthy())
  })
})
