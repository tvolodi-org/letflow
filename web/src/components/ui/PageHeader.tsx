/** PageHeader — NOTES.md section 2: eyebrow, title, one-sentence lede, actions (at most one primary).
 *
 *  T-5428 (platform rule 29): the header of a page on a phone is ONE row: the title, the one main
 *  button and a "⋯" menu with everything else. A page that gives `primary`/`more` is a converted
 *  page; a page that gives only `actions` keeps today's look (eyebrow, lede, actions in a row).
 *  On a phone the eyebrow and the lede of a converted page are not shown (rule 29a). */
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { MoreHorizontal } from 'lucide-react'
import { PageTypeDeclaration, type PageType } from '@/components/layout/pageType'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { pageHeaderMessages } from './pageHeaderMessages'
import { PortalMenu } from './PortalMenu'
import { usePhoneLayout } from './layout/usePhoneLayout'

export interface PageHeaderProps {
  title: string
  eyebrow?: string
  lede?: ReactNode
  /** The actions of a page that is not converted: they stand in a row, as before. */
  actions?: ReactNode
  /** The one main action of a converted page (T-5428). It stays visible on a phone. */
  primary?: ReactNode
  /** The further actions of a converted page: on a phone they stand in the "⋯" menu of the header. */
  more?: ReactNode
  /** T-5100: the type of the page (design rule 16): `data` fills the window, `form` is the narrow
   *  column of one record, `reading` is the measure column. The header declares it for the page it
   *  opens; a page without a header declares it with `PageTypeDeclaration` itself. */
  pageType?: PageType
}

export function PageHeader({ title, eyebrow, lede, actions, primary, more, pageType }: PageHeaderProps) {
  const locale = useUiLocale()
  const phone = usePhoneLayout()
  const converted = primary !== undefined || more !== undefined
  const [open, setOpen] = useState(false)
  const trigger = useRef<HTMLButtonElement | null>(null)
  const menu = useRef<HTMLDivElement | null>(null)

  // The menu of a phone is a popup of the window: it closes when the window changes.
  useEffect(() => {
    if (!open) return
    const away = (e: MouseEvent) => {
      const target = e.target as Node
      if (trigger.current?.contains(target) || menu.current?.contains(target)) return
      setOpen(false)
    }
    const escape = (e: KeyboardEvent) => {
      if (e.key !== 'Escape') return
      setOpen(false)
      trigger.current?.focus()
    }
    document.addEventListener('mousedown', away)
    window.addEventListener('keydown', escape)
    return () => {
      document.removeEventListener('mousedown', away)
      window.removeEventListener('keydown', escape)
    }
  }, [open])

  // A converted page on a phone: one row - the title, the one main button and the "⋯" menu.
  const phoneRow = converted && phone
  const moreLabel = pageHeaderMessages[locale].more
  const actionsNode = phoneRow ? (
    <>
      {primary}
      {more !== undefined && more !== null && (
        <>
          <button
            ref={trigger}
            type="button"
            className="lf-btn lf-btn--secondary lf-btn--s lf-btn--icon lf-rowmenu__trigger"
            aria-haspopup="dialog"
            aria-expanded={open}
            aria-label={moreLabel}
            data-testid="page-header-more"
            onClick={() => setOpen((v) => !v)}
          >
            <MoreHorizontal className="lf-icon" aria-hidden="true" />
          </button>
          {open && (
            <PortalMenu anchor={trigger} menuRef={menu} label={moreLabel} role="dialog">
              {more}
            </PortalMenu>
          )}
        </>
      )}
    </>
  ) : (
    // R1 of docs/design-system/page-header-actions.md: the further actions come first (the help link
    // and the ghost actions), the primary action last (right-most). The container is a plain flex row,
    // so the order of the DOM is the order on the screen.
    <>
      {more}
      {primary}
    </>
  )

  return (
    <header className={`lf-pagehead${phoneRow ? ' lf-pagehead--row' : ''}`} data-testid="page-header">
      {pageType != null && <PageTypeDeclaration type={pageType} />}
      <div className="lf-pagehead__text">
        {eyebrow != null && !phoneRow && <p className="eyebrow">{eyebrow}</p>}
        <h1 className="lf-pagehead__title">{title}</h1>
        {lede != null && !phoneRow && <p className="lf-pagehead__lede">{lede}</p>}
      </div>
      {(converted ? primary != null || more != null : actions != null) && (
        <div className="lf-pagehead__actions" data-testid="page-header-actions">
          {converted ? actionsNode : actions}
        </div>
      )}
    </header>
  )
}
