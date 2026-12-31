/** PageHeader — NOTES.md section 2: eyebrow, title, one-sentence lede, actions (at most one primary).
 *
 *  T-5428 (platform rule 29): the header of a page on a phone is ONE row: the title, the one main
 *  button and a "⋯" menu with everything else. A page that gives `primary`/`more` is a converted
 *  page; a page that gives only `actions` keeps today's look (eyebrow, lede, actions in a row).
 *  On a phone the eyebrow and the lede of a converted page are not shown (rule 29a).
 *
 *  The "⋯" menu is a menu of R5 (docs/design-system/page-header-actions.md): the trigger is a
 *  `button` with `aria-haspopup="menu"` and `aria-expanded`; the popup is a `role="menu"` list
 *  named by the trigger label; its items are `role="menuitem"`. ArrowDown/ArrowUp on the closed
 *  trigger open it and focus the first/last item; the arrows move with wrap, Home/End jump;
 *  Enter/Space choose; Escape closes and returns focus to the trigger; Tab and a mousedown outside
 *  close it. The menu stays in the DOM when it closes (hidden), so the item that opened a panel
 *  keeps it open behind the closed menu. */
import React, { useEffect, useRef, useState, type KeyboardEvent as ReactKeyboardEvent, type ReactNode } from 'react'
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
  const [pendingFocus, setPendingFocus] = useState<'first' | 'last' | null>(null)
  const trigger = useRef<HTMLButtonElement | null>(null)
  const menu = useRef<HTMLDivElement | null>(null)
  const moreLabel = pageHeaderMessages[locale].more

  // The items of the menu: the focus walks over them (R5).
  const items = () => Array.from(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])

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

  // Opened with the keyboard: the focus goes to the first or the last item.
  useEffect(() => {
    if (!open || pendingFocus == null) return
    const list = items()
    if (list.length > 0) list[pendingFocus === 'first' ? 0 : list.length - 1].focus()
    setPendingFocus(null)
  }, [open, pendingFocus])

  // The keys of the menu (R5). The popup hangs in a portal, but its events travel the React tree,
  // so the keys of its items arrive here.
  const onKeyDown = (e: ReactKeyboardEvent) => {
    if (!open) {
      // The closed trigger: ArrowDown/ArrowUp open the menu and focus the first or the last item.
      if ((e.key === 'ArrowDown' || e.key === 'ArrowUp') && e.target === trigger.current) {
        e.preventDefault()
        setPendingFocus(e.key === 'ArrowDown' ? 'first' : 'last')
        setOpen(true)
      }
      return
    }
    if (e.key === 'Escape') {
      e.preventDefault()
      e.stopPropagation()
      setOpen(false)
      trigger.current?.focus()
      return
    }
    if (e.key === 'Tab') {
      setOpen(false)
      return
    }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      const list = items()
      if (list.length === 0) return
      const i = list.indexOf(document.activeElement as HTMLElement)
      // The arrows move with wrap.
      const next = e.key === 'ArrowDown' ? (i < 0 ? 0 : i + 1) : i <= 0 ? list.length - 1 : i - 1
      list[(next + list.length) % list.length].focus()
      return
    }
    if (e.key === 'Home' || e.key === 'End') {
      e.preventDefault()
      const list = items()
      if (list.length > 0) list[e.key === 'Home' ? 0 : list.length - 1].focus()
    }
  }

  // A converted page on a phone: one row - the title, the one main button and the "⋯" menu.
  const phoneRow = converted && phone
  const hasMore = more !== undefined && more !== null
  // The items of the menu: every further action of the caller is one item of the list.
  const menuItems = React.Children.map(more, (child, index) => (
    <div
      key={index}
      role="menuitem"
      tabIndex={-1}
      className="lf-pagehead__item"
      data-testid={`page-header-more-item-${index}`}
      onClick={() => setOpen(false)}
      onKeyDown={(e) => {
        // Enter/Space choose the item: the control of the item acts (the help opens its panel).
        if (e.key !== 'Enter' && e.key !== ' ') return
        e.preventDefault()
        e.stopPropagation()
        e.currentTarget.querySelector<HTMLElement>('button, a[href]')?.click()
      }}
    >
      {child}
    </div>
  ))

  const actionsNode = phoneRow ? (
    <>
      {primary}
      {hasMore && (
        <>
          <button
            ref={trigger}
            type="button"
            className="lf-btn lf-btn--secondary lf-btn--s lf-btn--icon lf-rowmenu__trigger"
            aria-haspopup="menu"
            aria-expanded={open}
            aria-label={moreLabel}
            data-testid="page-header-more"
            onClick={() => setOpen((v) => !v)}
          >
            <MoreHorizontal className="lf-icon" aria-hidden="true" />
          </button>
          <PortalMenu anchor={trigger} menuRef={menu} label={moreLabel} open={open}>
            {menuItems}
          </PortalMenu>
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
        <div className="lf-pagehead__actions" data-testid="page-header-actions" onKeyDown={onKeyDown}>
          {converted ? actionsNode : actions}
        </div>
      )}
    </header>
  )
}
