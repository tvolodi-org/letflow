/** DictionaryPicker — reference dictionaries, slice 2 (T-4774; BP-PLATFORM-68/69).
 *
 *  A value picker over one of the platform's dictionaries. It searches the active values by name (any of the
 *  three languages) or code, shows the name in the UI language and STORES THE VALUE CODE: `value` and `onChange`
 *  carry the code, never the name. A value that was hidden later (or is not in the active list) is still shown
 *  with its name, read by code (the server keeps a hidden value readable). With `allowUnmatched` an old free-text
 *  value that matches no code is shown as "unmatched: <text>" (the migration of the HR card fields uses it).
 *  Keyboard: the input is a combobox; ArrowDown/ArrowUp move in the list, Enter picks, Escape closes.
 *
 *  The markup is the system's own reference picker (web/src/components/ui/lines/ItemPicker.tsx): the popup is
 *  `lf-ref-pop` with ONE listbox in a portal (no panel or divider clips it), the rows are `lf-ref-opt`. The rows
 *  read `Name – CODE` (the design system, rule 17: the NAME of a reference first and its code small and mono
 *  after it; a dictionary code is not a code people type, so the code-first form is not the one here). The
 *  field shows the same `Name – CODE`; it is a search field, so focusing it clears the shown value and the typed
 *  term replaces it. The search takes the name and the code, whichever is shown first. */
import React, { useEffect, useId, useMemo, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { X } from 'lucide-react'
import { Button } from './Button'
import { Field } from './Field'
import { useDictionaryPickerMessage } from './dictionaryPickerMessages'
import { useDictionaryValue, useDictionaryValues } from '@/hooks/useDictionaries'
import { dictionaryValueName, type DictionaryValue } from '@/api/dictionaries'
import { useUiLocale } from '@/i18n/uiLocaleStore'

export interface DictionaryPickerProps {
  dictionary: string
  /** The code of the chosen value, or null/'' for none. Free text only with `allowUnmatched`. */
  value: string | null
  /** The code of the picked value, or null when cleared. */
  onChange: (code: string | null) => void
  label: string
  hint?: string
  error?: string
  optional?: boolean
  disabled?: boolean
  width?: 's' | 'm' | 'l'
  /** Show a stored value that matches no code as "unmatched: <text>" instead of dropping it. */
  allowUnmatched?: boolean
  /** Harness only: the list starts open (the screenshot tool cannot click). */
  initialOpen?: boolean
  /** Harness only: the term the search field starts with (a term that matches no value shows the empty result). */
  initialTerm?: string
  'data-testid'?: string
}

function matches(v: DictionaryValue, term: string): boolean {
  const t = term.trim().toLowerCase()
  if (!t) return true
  return (
    v.code.toLowerCase().includes(t) ||
    v.names.kk.toLowerCase().includes(t) ||
    v.names.ru.toLowerCase().includes(t) ||
    v.names.en.toLowerCase().includes(t)
  )
}

export function DictionaryPicker(props: DictionaryPickerProps): React.ReactElement {
  const { dictionary, value, onChange, allowUnmatched = false } = props
  const testId = props['data-testid'] ?? 'dictionary-picker'
  const msg = useDictionaryPickerMessage()
  const locale = useUiLocale()
  const listId = useId()
  const inputRef = useRef<HTMLInputElement>(null)
  // The typed term and the shown value are two things: the field shows the value until the user types.
  const [editing, setEditing] = useState(!!props.initialTerm)
  const [term, setTerm] = useState(props.initialTerm ?? '')
  const [open, setOpen] = useState(props.initialOpen ?? false)
  const [active, setActive] = useState(0)
  const [rect, setRect] = useState<DOMRect | null>(null)

  const list = useDictionaryValues(dictionary)
  const code = value ? value : null
  const inList = code ? (list.data?.items ?? []).find((v) => v.code === code) : undefined
  // A value the active list does not hold (hidden later, or old free text): ask the server by code.
  const single = useDictionaryValue(dictionary, code, !!code && list.isSuccess && !inList)
  const current = inList ?? single.data
  const unmatched = !!code && !current && list.isSuccess && (single.isError || (single.isFetched && !single.data))

  const options = useMemo(() => (list.data?.items ?? []).filter((v) => matches(v, term)), [list.data, term])

  /** The value as the system shows a reference: the NAME first and the code after it (rule 17). */
  const refLabel = (v: DictionaryValue): string =>
    `${dictionaryValueName(v, locale)} – ${v.code}${v.active ? '' : ` (${msg('hidden')})`}`

  const shown = (): string => {
    if (editing) return term
    if (current) return refLabel(current)
    if (unmatched && allowUnmatched && code) return msg('unmatched', { text: code })
    return ''
  }

  const pick = (v: DictionaryValue) => {
    onChange(v.code)
    setEditing(false)
    setTerm('')
    setOpen(false)
  }

  const clear = () => {
    onChange(null)
    setEditing(false)
    setTerm('')
    setOpen(false)
  }

  // The popup follows the field (scroll, resize).
  useEffect(() => {
    if (!open) return
    const move = () => setRect(inputRef.current?.getBoundingClientRect() ?? null)
    move()
    window.addEventListener('scroll', move, true)
    window.addEventListener('resize', move)
    return () => {
      window.removeEventListener('scroll', move, true)
      window.removeEventListener('resize', move)
    }
  }, [open])

  const onKeyDown = (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'ArrowDown') {
      e.preventDefault()
      if (!open) setOpen(true)
      else setActive((i) => Math.min(i + 1, Math.max(options.length - 1, 0)))
    } else if (e.key === 'ArrowUp') {
      e.preventDefault()
      setActive((i) => Math.max(i - 1, 0))
    } else if (e.key === 'Enter' && open) {
      e.preventDefault()
      const v = options[active]
      if (v) pick(v)
    } else if (e.key === 'Escape' && open) {
      e.stopPropagation()
      setOpen(false)
      setEditing(false)
      setTerm('')
    }
  }

  const hasValue = !!code
  const unmatchedShown = unmatched && allowUnmatched && !editing
  const above = rect !== null && rect.top > window.innerHeight - rect.bottom
  const popupWidth = Math.min(Math.max(rect?.width ?? 0, 280), window.innerWidth)

  const popup = open && rect && (
    createPortal(
      <div
        className="lf-ref-pop"
        id={listId}
        role="listbox"
        aria-label={props.label}
        style={{
          ...(above ? { bottom: window.innerHeight - rect.top + 2 } : { top: rect.bottom + 2 }),
          left: Math.max(0, Math.min(rect.left, window.innerWidth - popupWidth)),
          width: popupWidth,
          maxHeight: `min(calc(var(--row-h) * 6), ${Math.max(0, (above ? rect.top : window.innerHeight - rect.bottom) - 2)}px)`,
        }}
        onMouseDown={(e) => e.preventDefault()}
      >
        <div className="lf-ref-pop__list" data-testid={`${testId}-list`}>
          {list.isLoading && (
            <div className="lf-ref-pop__state" role="status">{msg('loading')}</div>
          )}
          {list.isError && (
            <div className="lf-ref-pop__state lf-ref-pop__state--error" role="alert">{msg('loadError')}</div>
          )}
          {list.isSuccess && options.length === 0 && (
            <div className="lf-ref-pop__state" role="status" data-testid={`${testId}-empty`}>{msg('empty')}</div>
          )}
          {options.map((v, i) => (
            <div
              key={v.code}
              id={`${listId}-${v.code}`}
              className={`lf-ref-opt${i === active ? ' is-active' : ''}`}
              role="option"
              aria-selected={v.code === code}
              data-testid={`${testId}-option-${v.code}`}
              onClick={() => pick(v)}
            >
              <span className="lf-ref">
                <span className="lf-ref__title">{dictionaryValueName(v, locale)}</span>
                <span className="lf-ref__sep" aria-hidden="true">–</span>
                <span className="lf-ref__code">{v.code}</span>
              </span>
            </div>
          ))}
        </div>
      </div>,
      document.body,
    )
  )

  return (
    <div className="lf-dictpicker" data-testid={testId} onBlur={(e) => {
      const next = e.relatedTarget as Node | null
      if (!next || !e.currentTarget.contains(next)) {
        setOpen(false)
        setEditing(false)
        setTerm('')
      }
    }}>
      <div className="lf-dictpicker__anchor">
      <Field
        label={props.label}
        hint={props.hint}
        error={props.error}
        optional={props.optional}
        disabled={props.disabled}
        width={props.width}
      >
        <input
          ref={inputRef}
          type="text"
          role="combobox"
          aria-expanded={open}
          aria-controls={open ? listId : undefined}
          aria-activedescendant={open && options[active] ? `${listId}-${options[active].code}` : undefined}
          aria-autocomplete="list"
          autoComplete="off"
          data-testid={`${testId}-input`}
          data-unmatched={unmatchedShown ? 'true' : undefined}
          placeholder={msg('placeholder')}
          value={shown()}
          onFocus={() => {
            setOpen(true)
            // A search field: the shown value is replaced by the typed term, never appended to.
            if (!editing) {
              setEditing(true)
              setTerm('')
            }
          }}
          onChange={(e) => {
            setEditing(true)
            setTerm(e.target.value)
            setActive(0)
            setOpen(true)
          }}
          onKeyDown={onKeyDown}
        />
      </Field>
      </div>
      {hasValue && !props.disabled && (
        <Button
          variant="ghost"
          size="sm"
          iconOnly
          label={msg('clear')}
          icon={<X className="lf-icon" aria-hidden="true" />}
          data-testid={`${testId}-clear`}
          onClick={clear}
        />
      )}
      {popup}
    </div>
  )
}
