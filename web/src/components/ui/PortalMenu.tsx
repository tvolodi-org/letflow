/** PortalMenu — T-2020 (owner checklist 28). The popup of a disclosure menu, rendered into `document.body` so that no
 *  panel, divider or `overflow` box of the screen can clip it. It is placed with `position: fixed` under its trigger,
 *  right-aligned to the trigger (start-aligned when that would leave the window on the left), kept 8 px inside every
 *  edge of the window, opened upwards when there is no room below (T-5434), and follows the trigger on resize and scroll. The menu semantics (role=menu, items, keys) stay with the caller. */
import { useLayoutEffect, useState, type ReactNode, type RefObject } from 'react'
import { createPortal } from 'react-dom'

export interface PortalMenuProps {
  /** The trigger button the menu hangs under. */
  anchor: RefObject<HTMLElement | null>
  /** Ref of the menu box itself (the caller needs it for arrow keys and outside-click tests). */
  menuRef: RefObject<HTMLDivElement | null>
  label: string
  children: ReactNode
  /** The menu fills the window under its trigger when the window is at most this wide (a phone): a
   *  full-width list, not a narrow box beside the trigger. REQ-957: the menu of the person of the
   *  shell, whose items are 48 px high under the same width. */
  fullWidthBelow?: number
  /** T-5428: the menu stays in the DOM when it closes, hidden. Its children keep their state: the
   *  panel of the help opens from an item of the menu and must survive the closing of the menu. */
  open?: boolean
  /** 'start': the menu opens to the right, its left edge under the trigger's (a trigger at the left edge of a
   *  panel, so the menu does not cover the list beside it). It still stays inside the window. */
  align?: 'start'
}

const GAP = 6
const EDGE = 8

export function PortalMenu({ anchor, menuRef, label, children, fullWidthBelow, open = true, align }: PortalMenuProps) {
  const [pos, setPos] = useState<{ top: number; left: number; maxHeight: number; width?: number } | null>(null)

  useLayoutEffect(() => {
    const place = () => {
      const a = anchor.current
      const m = menuRef.current
      if (a == null || m == null) return
      const r = a.getBoundingClientRect()
      let top = r.bottom + GAP
      if (fullWidthBelow != null && window.innerWidth <= fullWidthBelow) {
        // A full-width menu (a phone): the list runs under the trigger from the left edge of the window.
        setPos({ top, left: 0, maxHeight: Math.max(120, window.innerHeight - top - EDGE), width: window.innerWidth })
        return
      }
      const w = m.getBoundingClientRect().width
      let left = align === 'start' ? r.left : r.right - w
      if (left < EDGE) left = r.left
      left = Math.max(EDGE, Math.min(left, window.innerWidth - w - EDGE))
      // A long menu (plain items + official forms) must stay reachable on a short window: it scrolls inside the box.
      let room = window.innerHeight - top - EDGE
      const above = r.top - GAP - EDGE
      // The content height, not the box: the box is already cut to the maxHeight of the last placement.
      if (m.scrollHeight > room && above > room) {
        room = above
        top = Math.max(EDGE, r.top - GAP - m.scrollHeight)
      }
      setPos({ top, left, maxHeight: Math.max(120, room) })
    }
    place()
    window.addEventListener('resize', place)
    window.addEventListener('scroll', place, true)
    // T-5434: items can change after opening (the asset card reads its facts then) and widen the box; place it again.
    const grown = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(place)
    if (menuRef.current != null) grown?.observe(menuRef.current)
    return () => {
      grown?.disconnect()
      window.removeEventListener('resize', place)
      window.removeEventListener('scroll', place, true)
    }
  }, [anchor, menuRef, fullWidthBelow, align])

  return createPortal(
    <div
      className="lf-formmenu lf-formmenu--pop"
      data-testid="portal-menu"
      style={{
        top: pos?.top ?? 0,
        left: pos?.left ?? 0,
        width: pos?.width,
        visibility: !open || pos === null ? 'hidden' : 'visible',
      }}
    >
      <div
        className="lf-lang__menu"
        role="menu"
        aria-label={label}
        ref={menuRef as RefObject<HTMLDivElement>}
        style={{ maxHeight: pos?.maxHeight, overflowY: 'auto', width: pos?.width, maxWidth: pos?.width != null ? 'none' : undefined }}
      >
        {children}
      </div>
    </div>,
    document.body,
  )
}
