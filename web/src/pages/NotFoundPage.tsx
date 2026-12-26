/** NotFoundPage — catch-all route for paths that do not match any static or
 *  module-provided route. Renders a minimal "not found" indicator with a
 *  stable data-testid so tests can assert its presence. */
import { PageTypeDeclaration } from '@/components/layout/pageType'
import { usePublicPageText } from './publicPagesMessages'

export function NotFoundPage() {
  const t = usePublicPageText()
  return (
    <div data-testid="not-found-page" style={{ padding: '2rem', textAlign: 'center' }}>
      {/* T-5101: the type of the page — the not-found page is long text, not a data screen. */}
      <PageTypeDeclaration type="reading" />
      <h2>{t('notFound.title')}</h2>
      <p>{t('notFound.body')}</p>
    </div>
  )
}
