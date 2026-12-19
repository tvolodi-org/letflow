/** DictionaryPicker — reference dictionaries, slice 2 (T-4774; BP-PLATFORM-68/69).
 *
 *  A value picker over one of the platform's dictionaries. It searches the active values by name (any of the
 *  three languages) or code, shows the name in the UI language and STORES THE VALUE CODE: `value` and `onChange`
 *  carry the code, never the name. A value that was hidden later (or is not in the active list) is still shown
 *  with its name, read by code (the server keeps a hidden value readable). With `allowUnmatched` an old free-text
 *  value that matches no code is shown as "unmatched: <text>" (the migration of the HR card fields uses it).
 *  Keyboard: the input is a combobox; ArrowDown/ArrowUp move in the list, Enter picks, Escape closes.
 *  The list is a portal (PortalMenu), so no panel or divider clips it. */
import React, { useId, useMemo, useRef, useState } from 'react'
import { X } from 'lucide-react'
import { Field } from './Field'
import { PortalMenu } from './PortalMenu'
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
  const anchor = useRef<HTMLDivElement>(null)
  const menuRef = useRef<HTMLDivElement>(null)
  const [term, setTerm] = useState<string | null>(null)
  const [open, setOpen] = useState(props.initialOpen ?? false)
  const [active, setActive] = useState(0)

  const list = useDictionaryValues(dictionary)
  const code = value ? value : null
  const inList = code ? (list.data?.items ?? []).find((v) => v.code === code) : undefined
  // A value the active list does not hold (hidden later, or old free text): ask the server by code.
  const single = useDictionaryValue(dictionary, code, !!code && list.isSuccess && !inList)
  const current = inList ?? single.data
  const unmatched = !!code && !current && list.isSuccess && (single.isError || (single.isFetched && !single.data))

  const options = useMemo(() => (list.data?.items ?? []).filter((v) => matches(v, term ?? '')), [list.data, term])

  const shown = (): string => {
    if (term !== null) return term
    if (current) return dictionaryValueName(current, locale) + (current.active ? '' : ` (${msg('hidden')})`)
    if (unmatched && allowUnmatched && code) return msg('unmatched', { text: code })
    return ''
  }

  const pick = (v: DictionaryValue) => {
    onChange(v.code)
    setTerm(null)
    setOpen(false)
  }

  const clear = () => {
    onChange(null)
    setTerm(null)
    setOpen(false)
  }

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
      setTerm(null)
    }
  }

  const hasValue = !!code
  const unmatchedShown = unmatched && allowUnmatched && term === null

  return (
    <div className="lf-dictpicker" data-testid={testId} onBlur={(e) => {
      const next = e.relatedTarget as Node | null
      if (!next || (!anchor.current?.contains(next) && !menuRef.current?.contains(next))) {
        setOpen(false)
        setTerm(null)
      }
    }}>
      <div ref={anchor} className="lf-dictpicker__anchor">
      <Field
        label={props.label}
        hint={props.hint}
        error={props.error}
        optional={props.optional}
        disabled={props.disabled}
        width={props.width}
      >
        <input
          type="text"
          role="combobox"
          aria-expanded={open}
          aria-controls={open ? listId : undefined}
          aria-autocomplete="list"
          autoComplete="off"
          data-testid={`${testId}-input`}
          data-unmatched={unmatchedShown ? 'true' : undefined}
          placeholder={msg('placeholder')}
          value={shown()}
          onFocus={() => setOpen(true)}
          onChange={(e) => {
            setTerm(e.target.value)
            setActive(0)
            setOpen(true)
          }}
          onKeyDown={onKeyDown}
        />
      </Field>
      </div>
      {hasValue && !props.disabled && (
        <button
          type="button"
          className="lf-btn lf-btn--ghost lf-btn--sm"
          aria-label={msg('clear')}
          data-testid={`${testId}-clear`}
          onClick={clear}
        >
          <X className="lf-icon" aria-hidden="true" />
        </button>
      )}
      {open && !props.disabled && (
        <PortalMenu anchor={anchor} menuRef={menuRef} label={props.label}>
          <div id={listId} role="listbox" aria-label={props.label} data-testid={`${testId}-list`}>
            {list.isLoading && <div className="lf-faint" role="status">{msg('loading')}</div>}
            {list.isError && <div role="alert">{msg('loadError')}</div>}
            {list.isSuccess && options.length === 0 && (
              <div className="lf-faint" role="status" data-testid={`${testId}-empty`}>{msg('empty')}</div>
            )}
            {options.map((v, i) => (
              <div
                key={v.code}
                role="option"
                aria-selected={v.code === code}
                tabIndex={-1}
                data-testid={`${testId}-option-${v.code}`}
                className={i === active ? 'lf-formmenu__item is-active' : 'lf-formmenu__item'}
                onMouseDown={(e) => e.preventDefault()}
                onClick={() => pick(v)}
              >
                {dictionaryValueName(v, locale)} <span className="mono caption lf-faint">{v.code}</span>
              </div>
            ))}
          </div>
        </PortalMenu>
      )}
    </div>
  )
}
