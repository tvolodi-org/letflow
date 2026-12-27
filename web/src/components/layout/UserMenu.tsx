/** UserMenu — REQ-957. The one menu of the person in the shell: the trigger in the top bar (and the
 *  avatar button of the collapsed rail) open it, and it holds the personal actions of the shell — My
 *  settings, My reports, the language, the theme, Reset layout and Sign out — under a header that
 *  names the person, the role and the organisation.
 *
 *  Built like the other in-product menus (web/src/components/ui/NewMenu.tsx::NewMenu): `role="menu"`
 *  with `role="menuitem"` and `role="menuitemradio"` items, the arrow keys with a wrap, Home and End,
 *  Enter and Space to choose, Escape closes and gives the focus back to the trigger, Tab closes it, a
 *  mousedown outside closes it. The popup is drawn through the portal of the product
 *  (web/src/components/ui/PortalMenu.tsx::PortalMenu), so no panel of the screen clips it.
 *
 *  The header is not a menu item: it takes no focus and carries no menu role. The role line is absent
 *  for a caller with no role, and the organisation line is absent when the session carries no name for
 *  the organisation (the English literal of the tenant context never reaches a ru or kk reader).
 *
 *  The component has no text of its own: the caller hands it the words of the catalogues it owns. */
import { useEffect, useRef, type RefObject } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { Check } from 'lucide-react'
import { PortalMenu } from '@/components/ui/PortalMenu'
import { UI_LOCALE_LABELS, UI_LOCALES, type UiLocale } from '@/i18n/uiLocaleStore'
import { GLOSSARY } from '@/i18n/glossary'
import { uiMessages } from '@/components/ui/uiMessages'
import { layoutMessages } from '@/components/ui/layout/layoutMessages'
import { themeToggleMessages } from '@/components/ui/ThemeToggle'
import { roleLabel } from '@/auth/access/roleLabels'
import { mySettingsMessages } from '@/pages/me/mySettingsMessages'
import { myProblemReportsMessages } from '@/pages/me/myProblemReportsMessages'
import { navMessages } from './navMessages'
import type { Theme } from '@/theming/theme'

export interface UserMenuProps {
  /** The menu is drawn only while this is true. */
  open: boolean
  /** The trigger the menu hangs under; the focus goes back to it when the menu closes. */
  anchor: RefObject<HTMLElement | null>
  /** Where the focus goes when the menu opens with a key ('first' or 'last' item); null for a click. */
  focusOnOpen: 'first' | 'last' | null
  onClose: () => void
  /** The display name of the session — the visible text of the trigger and the first line of the header. */
  displayName: string
  /** The roles of the access answer; empty means no role line at all. */
  roles: string[]
  /** The name of the organisation of the session; null means no organisation line at all. */
  organisation: string | null
  locale: UiLocale
  theme: Theme
  onSelectLocale: (code: UiLocale) => void
  onSelectTheme: (theme: Theme) => void
  onResetLayout: () => void
  onSignOut: () => void
}

/** The width under which the shell is a phone: the menu of the person fills the window then, and
 *  its items are 48 px high (the rule of components.css at the same width). */
export const PHONE_WIDTH = 640

/** The initials of a display name: the first letter of the first word and of the second word. */
export function userMenuInitials(displayName: string): string {
  const words = displayName.trim().split(/\s+/).filter(Boolean)
  if (words.length === 0) return ''
  return `${words[0]!.charAt(0)}${words[1]?.charAt(0) ?? ''}`.toUpperCase()
}

export function UserMenu({
  open,
  anchor,
  focusOnOpen,
  onClose,
  displayName,
  roles,
  organisation,
  locale,
  theme,
  onSelectLocale,
  onSelectTheme,
  onResetLayout,
  onSignOut,
}: UserMenuProps) {
  const menuRef = useRef<HTMLDivElement | null>(null)
  const navigate = useNavigate()
  const shell = navMessages[locale]
  const ui = uiMessages[locale]
  const lm = layoutMessages[locale]
  const themeWords = themeToggleMessages[locale]
  const roleWord = GLOSSARY['admin.role'][locale]

  const itemEls = (): HTMLElement[] =>
    menuRef.current == null
      ? []
      : Array.from(menuRef.current.querySelectorAll<HTMLElement>('[role="menuitem"], [role="menuitemradio"]'))
  const focusItem = (i: number) => {
    const els = itemEls()
    if (els.length > 0) els[(i + els.length) % els.length].focus()
  }

  // The menu opened with a key takes the focus of its first or last item.
  useEffect(() => {
    if (!open || focusOnOpen == null) return
    const els = itemEls()
    if (els.length > 0) els[focusOnOpen === 'first' ? 0 : els.length - 1].focus()
  }, [open, focusOnOpen])

  // A mousedown outside the menu closes it.
  useEffect(() => {
    if (!open) return
    const away = (e: MouseEvent) => {
      const el = e.target as Node
      if (menuRef.current != null && !menuRef.current.contains(el) && anchor.current != null && !anchor.current.contains(el)) {
        onClose()
      }
    }
    document.addEventListener('mousedown', away)
    return () => document.removeEventListener('mousedown', away)
  }, [open, anchor, onClose])

  /** Closes the menu and gives the focus back to the trigger that opened it. */
  const closeAndReturnFocus = () => {
    onClose()
    anchor.current?.focus()
  }

  const onKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'Escape') {
      e.preventDefault()
      e.stopPropagation()
      closeAndReturnFocus()
      return
    }
    if (e.key === 'Tab') {
      onClose()
      return
    }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      const els = itemEls()
      const i = els.indexOf(document.activeElement as HTMLElement)
      focusItem(e.key === 'ArrowDown' ? (i < 0 ? 0 : i + 1) : i <= 0 ? -1 : i - 1)
      return
    }
    if (e.key === 'Home' || e.key === 'End') {
      e.preventDefault()
      focusItem(e.key === 'Home' ? 0 : -1)
    }
  }

  /** The keys of a menu item: Enter and Space choose it. */
  const chooseKeys = (choose: () => void) => (e: React.KeyboardEvent) => {
    if (e.key === ' ' || e.key === 'Enter') {
      e.preventDefault()
      e.stopPropagation()
      choose()
    }
  }

  /** The keys of a LINK item: Enter and Space open the page the item points at. A browser opens a
   *  link with Enter only, and Space would scroll the page, so the anchor's own activation is
   *  cancelled and the navigation runs here: the page opens with the keyboard alone. */
  const linkKeys = (to: string) => (e: React.KeyboardEvent) => {
    if (e.key === ' ' || e.key === 'Enter') {
      e.preventDefault()
      e.stopPropagation()
      navigate(to)
      onClose()
    }
  }

  if (!open) return null

  return (
    <PortalMenu anchor={anchor} menuRef={menuRef} label={shell.accountMenu} fullWidthBelow={PHONE_WIDTH}>
      <div className="lf-usermenu" data-testid="user-menu" onKeyDown={onKeyDown}>
        <div className="lf-usermenu__header" data-testid="user-menu-header">
          <div className="lf-usermenu__name" data-testid="user-menu-name">
            {displayName}
          </div>
          {roles.length > 0 && (
            <div className="lf-usermenu__line" data-testid="user-menu-roles">
              {roleWord}: {roles.map((r) => roleLabel(r, locale)).join(', ')}
            </div>
          )}
          {organisation != null && organisation !== '' && (
            <div className="lf-usermenu__line" data-testid="user-menu-organisation">
              {shell.organisation}: {organisation}
            </div>
          )}
        </div>

        <Link
          role="menuitem"
          to="/me/settings"
          className="lf-lang__item lf-usermenu__item"
          data-testid="user-menu-settings"
          onClick={onClose}
          onKeyDown={linkKeys('/me/settings')}
        >
          <span>{mySettingsMessages[locale].link}</span>
        </Link>

        <Link
          role="menuitem"
          to="/me/problem-reports"
          className="lf-lang__item lf-usermenu__item"
          data-testid="user-menu-reports"
          onClick={onClose}
          onKeyDown={linkKeys('/me/problem-reports')}
        >
          <span>{myProblemReportsMessages[locale].link}</span>
        </Link>

        <div className="lf-usermenu__group" role="group" aria-label={ui.language} data-testid="user-menu-language">
          <div className="lf-usermenu__group-name" aria-hidden="true">
            {ui.language}
          </div>
          {UI_LOCALES.map((code) => {
            const isCurrent = code === locale
            return (
              <a
                key={code}
                href="#"
                role="menuitemradio"
                aria-checked={isCurrent}
                aria-current={isCurrent ? 'true' : undefined}
                className="lf-lang__item lf-usermenu__item"
                data-testid={`user-menu-language-${code}`}
                onClick={(e) => {
                  e.preventDefault()
                  onSelectLocale(code)
                  closeAndReturnFocus()
                }}
                onKeyDown={chooseKeys(() => {
                  onSelectLocale(code)
                  closeAndReturnFocus()
                })}
              >
                <span>{UI_LOCALE_LABELS[code]}</span>
                <span className="lf-usermenu__trail">
                  <span className="lf-lang__code">{code.toUpperCase()}</span>
                  {isCurrent ? <Check className="lf-icon" aria-hidden="true" /> : <span />}
                </span>
              </a>
            )
          })}
        </div>

        <div className="lf-usermenu__group" role="group" aria-label={themeWords.group} data-testid="user-menu-theme">
          <div className="lf-usermenu__group-name" aria-hidden="true">
            {themeWords.group}
          </div>
          {(['light', 'dark'] as const).map((value) => {
            const isCurrent = value === theme
            return (
              <a
                key={value}
                href="#"
                role="menuitemradio"
                aria-checked={isCurrent}
                aria-current={isCurrent ? 'true' : undefined}
                className="lf-lang__item lf-usermenu__item"
                data-testid={`user-menu-theme-${value}`}
                onClick={(e) => {
                  e.preventDefault()
                  onSelectTheme(value)
                  closeAndReturnFocus()
                }}
                onKeyDown={chooseKeys(() => {
                  onSelectTheme(value)
                  closeAndReturnFocus()
                })}
              >
                <span>{value === 'light' ? themeWords.lightTheme : themeWords.darkTheme}</span>
                <span className="lf-usermenu__trail">
                  {isCurrent ? <Check className="lf-icon" aria-hidden="true" /> : <span />}
                </span>
              </a>
            )
          })}
        </div>

        <a
          href="#"
          role="menuitem"
          className="lf-lang__item lf-usermenu__item"
          title={lm.resetLayoutHint}
          data-testid="user-menu-reset-layout"
          onClick={(e) => {
            e.preventDefault()
            onResetLayout()
            closeAndReturnFocus()
          }}
          onKeyDown={chooseKeys(() => {
            onResetLayout()
            closeAndReturnFocus()
          })}
        >
          <span>{lm.resetLayout}</span>
        </a>

        {/* The separator of the product's menus (the rule of base.css); it keeps Reset layout and
            Sign out from sitting next to each other with the same weight (F6). */}
        <div className="lf-lang__sep lf-formmenu__sep" role="separator" />

        <a
          href="#"
          role="menuitem"
          className="lf-lang__item lf-usermenu__item"
          data-testid="user-menu-sign-out"
          onClick={(e) => {
            e.preventDefault()
            onSignOut()
          }}
          onKeyDown={chooseKeys(onSignOut)}
        >
          <span>{shell.signOut}</span>
        </a>
      </div>
    </PortalMenu>
  )
}

export interface UserMenuTriggerProps {
  /** The trigger of the top bar carries the name of the person; the one of the rail carries the initials. */
  variant: 'bar' | 'rail'
  /** The accessible name of the button: '<the word of the catalogue>: <the display name>'. */
  label: string
  displayName: string
  /** True while the menu this trigger opens is open. */
  open: boolean
  /** Opens the menu (the element is the trigger itself) or toggles it. */
  onOpen: (el: HTMLElement | null, focus: 'first' | 'last' | null) => void
  /** Closes the menu the trigger opened: the keys that close it while the focus is on the trigger. */
  onClose: () => void
  /** The trigger element (a callback ref): the menu hangs under it and the focus goes back to it. */
  buttonRef: (el: HTMLButtonElement | null) => void
}

/** The trigger of the menu of the person: never an icon-only button, the name of the person is its text. */
export function UserMenuTrigger({ variant, label, displayName, open, onOpen, onClose, buttonRef }: UserMenuTriggerProps) {
  const accessibleName = `${label}: ${displayName}`
  const el = useRef<HTMLButtonElement | null>(null)
  return (
    <button
      ref={(node) => {
        el.current = node
        buttonRef(node)
      }}
      type="button"
      className={variant === 'rail' ? 'lf-btn lf-btn--ghost lf-usermenu__rail' : 'lf-btn lf-btn--ghost lf-usermenu__trigger'}
      aria-haspopup="menu"
      aria-expanded={open}
      aria-label={accessibleName}
      data-testid={variant === 'rail' ? 'user-menu-rail-trigger' : 'user-menu-trigger'}
      onClick={() => onOpen(el.current, null)}
      onKeyDown={(e) => {
        if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
          e.preventDefault()
          onOpen(el.current, e.key === 'ArrowDown' ? 'first' : 'last')
          return
        }
        // The menu was opened with a click, so the focus is still on the trigger: the keys that close
        // the menu are answered here too (the menu itself is drawn in the portal, so it never sees the
        // keys of the trigger). Escape leaves the focus where it is, on the trigger.
        if (!open) return
        if (e.key === 'Escape') {
          e.preventDefault()
          e.stopPropagation()
          onClose()
          return
        }
        if (e.key === 'Tab') {
          e.stopPropagation()
          onClose()
        }
      }}
    >
      {variant === 'rail' ? (
        <span aria-hidden="true">{userMenuInitials(displayName)}</span>
      ) : (
        <span className="lf-usermenu__trigger-name">{displayName}</span>
      )}
    </button>
  )
}
