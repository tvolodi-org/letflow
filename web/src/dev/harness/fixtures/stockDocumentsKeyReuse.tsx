/** REQ-848: harness fixture showing the key-reuse error (idempotency_key_reuse 409) on the issue dialog of a stock document. */
import { useEffect, type ReactElement } from 'react'
import DocumentPage from '@/modules/stock/documents/DocumentPage'
import { type FixtureRoute, type HarnessScreen } from '../types'
import { routes as baseRoutes, withAuth } from './stockDocuments'

const DOCS_API = '/api/v1/modules/stock/documents'
const DOC_ID = 'doc-draft'

/** Same routes as stockDocuments but intercepts issue with the idempotency_key_reuse 409. */
const keyReuseRoutes: FixtureRoute[] = [
  ...baseRoutes,
  {
    match: (path, method) => path === `${DOCS_API}/${DOC_ID}/issue` && method === 'POST',
    reply: () => ({
      status: 409,
      body: { reason: 'idempotency_key_reuse', title: 'Conflict', type: 'idempotency_key_reuse' },
    }),
  },
]

/** Programmatically clicks Issue → Confirm so the 409 error appears in the dialog for the screenshot. */
function OpenIssueDialog({ children }: { children: ReactElement }): ReactElement {
  useEffect(() => {
    const ISSUE_LABELS = ['Issue', 'Выпустить', 'Выдать в работу', 'Шығару']
    let stage = 0
    const started = Date.now()
    const id = window.setInterval(() => {
      if (Date.now() - started > 6000) return window.clearInterval(id)
      const buttons = Array.from(document.querySelectorAll('button'))
      if (stage === 0) {
        const btn = buttons.find((b) => ISSUE_LABELS.includes(b.textContent?.trim() ?? ''))
        if (btn) {
          btn.click()
          stage = 1
        }
      } else if (stage === 1) {
        const confirm = document.querySelector<HTMLButtonElement>('[data-testid="confirm-dialog-confirm"]')
        if (confirm) {
          confirm.click()
          stage = 2
          window.clearInterval(id)
        }
      }
    }, 50)
    return () => window.clearInterval(id)
  }, [])
  return children
}

const POST_DIRECT = '/api/v1/modules/stock/voice/documents/doc-draft-post/post-direct'
const postRoutes = (status: number, body: unknown): FixtureRoute[] => [
  ...baseRoutes,
  { match: (path, method) => path === POST_DIRECT && method === 'POST', reply: () => ({ status, body }) },
]

/** Opens the Post confirm dialog (T-3626) for the screenshot; `confirm` also taps the confirm button (result / refusal states). */
function OpenPostDialog({ children, confirm = false }: { children: ReactElement; confirm?: boolean }): ReactElement {
  useEffect(() => {
    const POST_LABELS = ['Post', 'Провести', 'Жүргізу']
    let clicked = false
    const started = Date.now()
    const id = window.setInterval(() => {
      if (Date.now() - started > 6000) return window.clearInterval(id)
      const btn = clicked ? undefined : Array.from(document.querySelectorAll('button')).find((b) => POST_LABELS.includes(b.textContent?.trim() ?? ''))
      if (btn) {
        btn.click()
        if (!confirm) window.clearInterval(id)
        else clicked = true
      } else if (clicked) {
        const ok = document.querySelector<HTMLButtonElement>('[data-testid="confirm-dialog-confirm"]')
        if (ok) {
          ok.click()
          window.clearInterval(id)
        }
      }
    }, 50)
    return () => window.clearInterval(id)
  }, [confirm])
  return children
}

export const stockDocumentsKeyReuseScreens: HarnessScreen[] = [
  {
    name: 'stock-document-key-reuse-error',
    routes: keyReuseRoutes,
    initialPath: `/${DOC_ID}`,
    routePattern: '/:id',
    render: (): ReactElement =>
      withAuth(
        <OpenIssueDialog>
          <DocumentPage />
        </OpenIssueDialog>,
      ),
  },
  {
    name: 'stock-document-post-dialog',
    routes: baseRoutes,
    initialPath: '/doc-draft-post',
    routePattern: '/:id',
    render: (): ReactElement =>
      withAuth(
        <OpenPostDialog>
          <DocumentPage />
        </OpenPostDialog>,
      ),
  },
  {
    name: 'stock-document-post-result',
    routes: postRoutes(200, { outcome: 'posted' }),
    initialPath: '/doc-draft-post',
    routePattern: '/:id',
    render: (): ReactElement => withAuth(<OpenPostDialog confirm><DocumentPage /></OpenPostDialog>),
  },
  {
    name: 'stock-document-post-refused',
    routes: postRoutes(403, { reason: 'post_not_permitted' }),
    initialPath: '/doc-draft-post',
    routePattern: '/:id',
    render: (): ReactElement => withAuth(<OpenPostDialog confirm><DocumentPage /></OpenPostDialog>),
  },
]
