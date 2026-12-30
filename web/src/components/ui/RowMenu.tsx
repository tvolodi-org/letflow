/** RowMenu — T-5434 (design rule 19). The one "Actions" menu of a record: the rows of a list and the panel of the asset
 *  card. A row shows at most three actions, the rest stand here.
 *
 *  Rules: an action the person may never do is not passed in at all; an action that is not possible NOW is passed with
 *  `lockedReason` and stays in the menu, locked, its reason as visible text (touch has no hover); `danger` actions are
 *  drawn last, after a line, in red (the caller's `onSelect` asks before it acts). The popup is a `PortalMenu`, so no
 *  table or panel box clips it. Arrows move, Enter/Space pick, Escape returns to the trigger. */
import { useEffect, useRef, useState, type KeyboardEvent, type MouseEvent as ReactMouseEvent } from 'react'
import { ChevronDown, MoreHorizontal } from 'lucide-react'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { PortalMenu } from './PortalMenu'
import { rowMenuMessages } from './rowMenuMessages'

export interface RowMenuItem {
  id: string
  label: string
  onSelect?: () => void
  /** An action that leaves the screen is a real link. */
  href?: string
  lockedReason?: string
  /** Its own request is running: locked for the moment, with the shared "Working…" word as its
   *  reason (owner checklist 23: a disabled action says why in plain words). */
  busy?: boolean
  danger?: boolean
  testId?: string
}

export interface RowMenuProps {
  items: RowMenuItem[]
  /** A row: what names the record; the trigger is "⋯" with the name "Actions: {row}". */
  row?: string
  /** A panel: the trigger is a button with this text. Used when `row` is not given. */
  text?: string
  testId?: string
  /** Opens at once (harness screenshots). */
  initialOpen?: boolean
  onOpenChange?: (open: boolean) => void
}

export function RowMenu({ items, row, text, testId, initialOpen = false, onOpenChange }: RowMenuProps) {
  const locale = useUiLocale()
  const [open, setOpenState] = useState(initialOpen)
  const root = useRef<HTMLDivElement | null>(null)
  const trigger = useRef<HTMLButtonElement | null>(null)
  const menu = useRef<HTMLDivElement | null>(null)
  const focusFirst = useRef(false)
  const label = row !== undefined ? rowMenuMessages[locale].trigger.replace('{row}', () => row) : (text ?? '')

  const setOpen = (next: boolean) => {
    setOpenState(next)
    onOpenChange?.(next)
  }
  // A harness screenshot starts open: tell the caller once, so it reads what the items need.
  useEffect(() => {
    if (initialOpen) onOpenChange?.(true)
    // Once on mount.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  useEffect(() => {
    if (!open) return
    const away = (e: MouseEvent) => {
      const target = e.target as Node
      if (root.current?.contains(target) || menu.current?.contains(target)) return
      setOpenState(false)
      onOpenChange?.(false)
    }
    document.addEventListener('mousedown', away)
    return () => document.removeEventListener('mousedown', away)
  }, [open, onOpenChange])

  const entries = () => Array.from(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])

  // Opened from the keyboard: the focus goes to the first item (one frame later, the popup is placed by then).
  useEffect(() => {
    if (!open || !focusFirst.current) return
    const frame = requestAnimationFrame(() => {
      focusFirst.current = false
      entries()[0]?.focus()
    })
    return () => cancelAnimationFrame(frame)
  }, [open])

  if (items.length === 0) return null

  const close = () => {
    setOpen(false)
    trigger.current?.focus()
  }
  const onKeyDown = (e: KeyboardEvent) => {
    // The row's own handlers (select, Enter) must not see the menu's keys; Escape on a closed menu still closes the panel.
    if (e.key !== 'Escape' || open) e.stopPropagation()
    if (e.key === 'Escape' && open) {
      close()
    } else if (e.key === 'Tab' && open) {
      // The popup lives at the end of the page: Tab goes on from the trigger, not from there.
      close()
    } else if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      if (!open) {
        focusFirst.current = true
        setOpen(true)
        return
      }
      const list = entries()
      if (list.length === 0) return
      const i = list.indexOf(document.activeElement as HTMLElement)
      list[e.key === 'ArrowDown' ? (i + 1) % list.length : i <= 0 ? list.length - 1 : i - 1].focus()
    }
  }

  const toggle = (e: ReactMouseEvent) => {
    // A click from Enter or Space has no click count.
    focusFirst.current = !open && e.detail === 0
    setOpen(!open)
  }

  const renderItem = (item: RowMenuItem) => {
    // A locked action says why in words (owner checklist 23): the reason the caller gave, or the
    // shared word of a busy action, whose own request is running.
    const reason = item.lockedReason ?? (item.busy === true ? rowMenuMessages[locale].working : undefined)
    const locked = reason !== undefined
    const pick = () => {
      if (locked) return
      close()
      item.onSelect?.()
    }
    const className = `lf-lang__item lf-rowmenu__item${item.danger ? ' lf-rowmenu__item--danger' : ''}`
    if (item.href !== undefined && !locked) {
      return (
        <a key={item.id} href={item.href} role="menuitem" tabIndex={-1} className={className} data-testid={item.testId}>
          <span>{item.label}</span>
        </a>
      )
    }
    return (
      <a
        key={item.id}
        href="#"
        role="menuitem"
        tabIndex={-1}
        className={className}
        aria-disabled={locked ? 'true' : undefined}
        title={reason}
        data-testid={item.testId}
        onClick={(e) => {
          e.preventDefault()
          pick()
        }}
        onKeyDown={(e) => {
          if (e.key === ' ') {
            e.preventDefault()
            pick()
          }
        }}
      >
        <span>{item.label}</span>
        {reason !== undefined && <span className="lf-lang__code lf-formmenu__reason">{reason}</span>}
      </a>
    )
  }

  const usual = items.filter((i) => !i.danger)
  const dangerous = items.filter((i) => i.danger)

  return (
    <div
      className="lf-lang lf-formmenu"
      ref={root}
      onKeyDown={onKeyDown}
      onClick={(e) => e.stopPropagation()}
      onMouseDown={(e) => e.stopPropagation()}
    >
      <button
        ref={trigger}
        type="button"
        className={`lf-btn lf-btn--secondary lf-btn--s lf-rowmenu__trigger${row !== undefined ? ' lf-btn--icon' : ''}`}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-label={row !== undefined ? label : undefined}
        data-testid={testId}
        onClick={toggle}
      >
        {row !== undefined ? (
          <MoreHorizontal className="lf-icon" aria-hidden="true" />
        ) : (
          <>
            {label}
            <ChevronDown className="lf-icon" aria-hidden="true" />
          </>
        )}
      </button>
      {open && (
        <PortalMenu anchor={trigger} menuRef={menu} label={label}>
          {usual.map(renderItem)}
          {usual.length > 0 && dangerous.length > 0 && <div className="lf-lang__sep" role="separator" />}
          {dangerous.map(renderItem)}
        </PortalMenu>
      )}
    </div>
  )
}
