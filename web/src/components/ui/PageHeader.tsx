/** PageHeader — NOTES.md section 2: eyebrow, title, one-sentence lede, actions (at most one primary). */
import type { ReactNode } from 'react'
import { PageTypeDeclaration, type PageType } from '@/components/layout/pageType'

export interface PageHeaderProps {
  title: string
  eyebrow?: string
  lede?: ReactNode
  actions?: ReactNode
  /** T-5100: the type of the page (design rule 16): `data` fills the window, `form` is the narrow
   *  column of one record, `reading` is the measure column. The header declares it for the page it
   *  opens; a page without a header declares it with `PageTypeDeclaration` itself. */
  pageType?: PageType
}

export function PageHeader({ title, eyebrow, lede, actions, pageType }: PageHeaderProps) {
  return (
    <header className="lf-pagehead" data-testid="page-header">
      {pageType != null && <PageTypeDeclaration type={pageType} />}
      <div className="lf-pagehead__text">
        {eyebrow != null && <p className="eyebrow">{eyebrow}</p>}
        <h1 className="lf-pagehead__title">{title}</h1>
        {lede != null && <p className="lf-pagehead__lede">{lede}</p>}
      </div>
      {actions != null && (
        <div className="lf-pagehead__actions" data-testid="page-header-actions">
          {actions}
        </div>
      )}
    </header>
  )
}
