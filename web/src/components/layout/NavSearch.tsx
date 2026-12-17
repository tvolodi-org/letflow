/** The search field in the pinned header of the side menu (T-4632, slice 3 of docs/bp/platform-side-menu.md,
 *  requirement R2). The narrowing itself is `navSearch.ts`; this file holds the field, its keys, the announced
 *  number of results and, in the icon rail, the search icon that opens the menu at the field. */
import { useEffect, useRef, useState, type KeyboardEvent, type RefObject } from 'react'
import { Search } from 'lucide-react'
import type { NavCatalog } from './navMessages'

/** How long the person must stop typing before the number of results is announced (R2.7). */
export const ANNOUNCE_DELAY_MS = 500

const shownLinks = (nav: HTMLElement | null) =>
  Array.from(nav?.querySelectorAll<HTMLAnchorElement>('a.lf-sidenav__item') ?? []).filter((a) => a.closest('[hidden]') == null)

/** Arrow Down and Arrow Up on a link of the menu move between the shown links; above the first one is the field. */
export function moveBetweenLinks(e: KeyboardEvent<HTMLElement>) {
  if ((e.key !== 'ArrowDown' && e.key !== 'ArrowUp') || e.altKey || e.ctrlKey || e.metaKey || e.shiftKey) return
  const links = shownLinks(e.currentTarget)
  const at = links.indexOf(e.target as HTMLAnchorElement)
  if (at < 0) return
  const next =
    e.key === 'ArrowDown'
      ? links[at + 1]
      : (links[at - 1] ?? e.currentTarget.parentElement?.querySelector<HTMLElement>('[data-testid="nav-search-input"]'))
  if (next == null) return
  e.preventDefault()
  next.focus()
}

export function NavSearch({
  value,
  onChange,
  count,
  collapsed,
  onExpand,
  navRef,
  messages,
}: {
  value: string
  onChange: (value: string) => void
  /** Links that match `value`. */
  count: number
  /** The icon rail: an icon instead of the field (R2.9). */
  collapsed: boolean
  onExpand: () => void
  navRef: RefObject<HTMLElement | null>
  messages: NavCatalog['search']
}) {
  const input = useRef<HTMLInputElement>(null)
  // Set by the rail's icon only: the field never takes the cursor by itself, also not when the drawer opens.
  const focusWhenShown = useRef(false)
  useEffect(() => {
    if (collapsed || !focusWhenShown.current) return
    focusWhenShown.current = false
    input.current?.focus()
  }, [collapsed])

  const [announced, setAnnounced] = useState('')
  const searching = value.trim() !== ''
  const result = !searching ? '' : count === 0 ? messages.nothingFound : messages.found.replace('{n}', String(count))
  useEffect(() => {
    if (result === '') {
      setAnnounced('')
      return
    }
    const id = window.setTimeout(() => setAnnounced(result), ANNOUNCE_DELAY_MS)
    return () => window.clearTimeout(id)
  }, [result, value])

  const onKeyDown = (e: KeyboardEvent<HTMLInputElement>) => {
    if (e.nativeEvent.isComposing) return
    if (e.key === 'Escape' && value !== '') {
      // Clears and does nothing else: the drawer's own Escape listener (on window) must not see it.
      e.preventDefault()
      e.stopPropagation()
      onChange('')
      return
    }
    if (e.key !== 'ArrowDown' && e.key !== 'Enter') return
    const first = shownLinks(navRef.current)[0]
    if (first == null) return
    e.preventDefault()
    if (e.key === 'Enter') first.click()
    else first.focus()
  }

  return (
    <div className="lf-sidenav__search" data-testid="nav-search">
      {collapsed ? (
        <button
          type="button"
          className="lf-sidenav__search-open"
          data-testid="nav-search-open"
          aria-label={messages.placeholder}
          title={messages.placeholder}
          onClick={() => {
            focusWhenShown.current = true
            onExpand()
          }}
        >
          <Search className="lf-icon" aria-hidden="true" />
        </button>
      ) : (
        <label className="lf-sidenav__search-field">
          <Search className="lf-icon" aria-hidden="true" />
          <input
            ref={input}
            type="search"
            data-testid="nav-search-input"
            aria-label={messages.placeholder}
            placeholder={messages.placeholder}
            autoComplete="off"
            value={value}
            onChange={(e) => onChange(e.target.value)}
            onKeyDown={onKeyDown}
          />
        </label>
      )}
      <span className="sr-only" role="status" data-testid="nav-search-status">
        {announced}
      </span>
    </div>
  )
}
