/** HrPrintMenu — the disclosure menu of the print actions of the HR orders (BP-HR-21): per group the four
 *  choices of format (PDF, Word) and language (Russian, Kazakh). Built like the print menu of the asset
 *  documents (`aria-haspopup`, role=menu, Escape closes and returns focus, an outside mousedown closes,
 *  arrows move); the HR module does not import another module. The download belongs to the caller
 *  (`onPick`). A blocked button, and a group without a form, say why on the screen. */
import { useEffect, useId, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { ChevronDown, FileText } from 'lucide-react'
import { PortalMenu } from '@/components/ui/PortalMenu'
import type { PrintFormat, PrintLang } from './hrPrint'

const CHOICES: ReadonlyArray<{ format: PrintFormat; lang: PrintLang }> = [
  { format: 'pdf', lang: 'ru' },
  { format: 'pdf', lang: 'kk' },
  { format: 'docx', lang: 'ru' },
  { format: 'docx', lang: 'kk' },
]

export interface HrPrintGroup {
  /** Key of the group, part of the test ids when the menu has more than one group. */
  id: string
  title?: string
  /** Message id: why the group has no choices. */
  reasonId?: string
}

export interface HrPrintMenuProps {
  label: string
  testId: string
  groups: HrPrintGroup[]
  /** True while a download runs. */
  busy: boolean
  /** Message id: the whole button is disabled and this is why. */
  blockedReasonId?: string | null
  onPick: (groupId: string, format: PrintFormat, lang: PrintLang) => void
}

export function HrPrintMenu({ label, testId, groups, busy, blockedReasonId, onPick }: HrPrintMenuProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const [open, setOpen] = useState(false)
  const reasonDomId = useId()
  const root = useRef<HTMLDivElement | null>(null)
  const menu = useRef<HTMLDivElement | null>(null)
  const trigger = useRef<HTMLButtonElement | null>(null)

  useEffect(() => {
    if (!open) return
    const away = (e: MouseEvent) => {
      const n = e.target as Node
      if (root.current != null && !root.current.contains(n) && !(menu.current?.contains(n) ?? false)) setOpen(false)
    }
    document.addEventListener('mousedown', away)
    return () => document.removeEventListener('mousedown', away)
  }, [open])

  const blocked = Boolean(blockedReasonId)

  const pick = (groupId: string, format: PrintFormat, lang: PrintLang) => {
    setOpen(false)
    trigger.current?.focus()
    onPick(groupId, format, lang)
  }
  const onKeyDown = (e: React.KeyboardEvent) => {
    if (e.key === 'Escape' && open) {
      e.stopPropagation()
      setOpen(false)
      trigger.current?.focus()
      return
    }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault()
      if (!open) {
        setOpen(!blocked)
        return
      }
      const items = Array.from(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])
      if (items.length === 0) return
      const i = items.indexOf(document.activeElement as HTMLElement)
      items[e.key === 'ArrowDown' ? (i + 1) % items.length : i <= 0 ? items.length - 1 : i - 1].focus()
    }
  }

  return (
    <div className="lf-lang lf-formmenu" ref={root} onKeyDown={onKeyDown}>
      <button
        ref={trigger}
        type="button"
        className={`lf-btn lf-btn--secondary lf-btn--s${busy ? ' is-loading' : ''}`}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-busy={busy || undefined}
        aria-describedby={blocked ? reasonDomId : undefined}
        disabled={busy || blocked}
        data-testid={testId}
        onClick={() => setOpen((o) => !o)}
      >
        <FileText className="lf-icon" aria-hidden="true" />
        {label}
        <ChevronDown className="lf-icon" aria-hidden="true" />
      </button>
      {blockedReasonId && (
        <span id={reasonDomId} className="lf-hint" data-testid={`${testId}-reason`}>
          {t(blockedReasonId)}
        </span>
      )}
      {open && !blocked && (
        <PortalMenu anchor={trigger} menuRef={menu} label={label}>
          {groups.map((group, index) => (
            <div key={group.id} role="group" aria-label={group.title ?? label}>
              {index > 0 && <div className="lf-lang__sep" role="separator" />}
              {group.title && (
                <div className="lf-lang__item" aria-hidden="true">
                  <strong>{group.title}</strong>
                </div>
              )}
              {group.reasonId ? (
                <a
                  href="#"
                  role="menuitem"
                  aria-disabled="true"
                  className="lf-lang__item"
                  data-testid={`${testId}-${group.id}-none`}
                  onClick={(e) => e.preventDefault()}
                >
                  <span className="lf-lang__code lf-formmenu__reason">{t(group.reasonId)}</span>
                </a>
              ) : (
                CHOICES.map(({ format, lang }) => {
                  const itemId = [testId, ...(group.title ? [group.id] : []), format, lang].join('-')
                  return (
                    <a
                      key={`${format}-${lang}`}
                      href="#"
                      role="menuitem"
                      className="lf-lang__item"
                      data-testid={itemId}
                      onClick={(e) => {
                        e.preventDefault()
                        pick(group.id, format, lang)
                      }}
                      onKeyDown={(e) => {
                        if (e.key === ' ') {
                          e.preventDefault()
                          pick(group.id, format, lang)
                        }
                      }}
                    >
                      <span>{t(`hr.print.item.${format}.${lang}`)}</span>
                    </a>
                  )
                })
              )}
            </div>
          ))}
        </PortalMenu>
      )}
    </div>
  )
}
