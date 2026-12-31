/** Harness fixtures of the public pages of T-5195 (the words come from publicPagesMessages.ts).
 *
 *  `not-found-page` renders the catch-all page; `oidc-callback-page` renders the callback page while the tenant
 *  configuration never answers, so the page stays on its "Completing sign-in..." status text. The screens render
 *  the REAL pages; the data is invented. */
import { AuthContext, type AuthContextValue } from '@/auth/AuthContext'
import { NotFoundPage } from '@/pages/NotFoundPage'
import OidcCallbackPage from '@/pages/OidcCallbackPage'
import VerifyCertificatePage from '@/pages/VerifyCertificatePage'
import type { HarnessScreen } from '../types'

const AUTH = { session: null, isAuthenticated: false, setSession: () => {} } as unknown as AuthContextValue

export const publicPagesScreens: HarnessScreen[] = [
  {
    // The certificate is valid: the page shows the candidate and the result.
    name: 'verify-certificate',
    frame: 'none',
    initialPath: '/verify/demo-handle',
    routePattern: '/verify/:handle',
    routes: [
      {
        match: path => path.startsWith('/api/public/certificate/'),
        // empty: the server answers not found, the page shows its single "not valid" result.
        reply: state =>
          state === 'empty'
            ? { status: 404, body: { title: 'Not found', status: 404 } }
            : {
                status: 200,
                body: {
                  candidate_name: 'Aigerim Sarsenova',
                  exam_title: 'Warehouse operations, level 2',
                  score_pct: 87,
                  issued_on: '2026-10-30',
                },
              },
      },
    ],
    render: () => <VerifyCertificatePage />,
  },
  {
    // The server answers not found: the page shows its single "not valid" result (the invalid state).
    name: 'verify-certificate-invalid',
    frame: 'none',
    initialPath: '/verify/demo-handle',
    routePattern: '/verify/:handle',
    routes: [
      {
        match: path => path.startsWith('/api/public/certificate/'),
        reply: () => ({ status: 404, body: { title: 'Not found', status: 404 } }),
      },
    ],
    render: () => <VerifyCertificatePage />,
  },
  { name: 'not-found-page', routes: [], render: () => <NotFoundPage /> },
  {
    name: 'oidc-callback-page',
    frame: 'none',
    routes: [{ match: path => path.startsWith('/api/tenant-config'), pending: true, reply: () => ({ status: 200, body: {} }) }],
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <OidcCallbackPage />
      </AuthContext.Provider>
    ),
  },
]
