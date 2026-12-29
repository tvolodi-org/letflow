/** RefPicker — the one search-and-choose field of the product (REQ-964).
 *
 *  A reference (a link to another record: an org unit, a place, a person, an item, a lot, a counterparty) is
 *  searched and chosen in ONE control: the user types in the field where the value is shown. The field is a
 *  combobox with the keyboard of the design system; the popup is ONE listbox in a portal (`lf-ref-pop`, the rows
 *  `lf-ref-opt`), so no panel and no divider clips it, and it follows the field when the page scrolls.
 *
 *  The display is rule 17 of the design system: the translated NAME first and the code small (mono) after it;
 *  the display `codeName` is `CODE – Title` (the kinds people type and search by: the item codes, the document
 *  numbers, the org unit codes). Never an internal id and never a UUID: the name and the code are the only two
 *  things the component shows. The search matches the name AND the code, whichever is shown first
 *  (web/src/lib/references/refMatch.ts).
 *
 *  The empty states are the shared ones (web/src/components/ui/EmptyState.tsx): `noMatch` when the term matches
 *  nothing (with the action that clears the search), `prerequisite` when the list holds nothing to choose (the
 *  words of the screen's own picker come from the prop `emptyState`, REQ-959's). The loading state and the load
 *  error are the shared words of web/src/components/ui/uiMessages.ts. Every one of them stands UNDER THE CONTROL
 *  (the way the shared Select draws the prerequisite state): the popup stands in a portal at the end of the
 *  body, so a control that lives there is out of the reach of the Tab key.
 *
 *  The list comes from the screen: `options` for a list the screen has already loaded (filtered in the client),
 *  `loadOptions` for a list the screen has NOT loaded (asked of the server as the user types; the list it shows
 *  is then partial, and the picker says so). A screen passes one of the two, never both.
 *
 *  The label, the error, the hint and the mark of a required field are the shared Field's (REQ-961): the picker
 *  holds no rule of its own. */
import React, { useEffect, useId, useMemo, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { X } from 'lucide-react'
import { Button } from './Button'
import { EmptyState } from './EmptyState'
import { Field } from './Field'
import { useRefPickerMessage } from './refPickerMessages'
import { useUiMessages } from './uiMessages'
import type { PickerEmptyState } from './Select'
import { matchReference } from '@/lib/references/refMatch'
import { isUuid } from '@/lib/references/referenceLabel'
import { isServerBusy } from '@/api/busyRetry'

/** One choice of the picker: the id of the record (or the code of a dictionary value), its translated name and,
 *  when it has one, its code. The name and the code are apart: the component builds the display of the kind. */
export interface RefPickerOption {
  value: string
  name: string
  code?: string
}

/** The display of a reference: `name` (the default) is the translated name first and the code small;
 *  `codeName` is `CODE – Title`. */
export type RefPickerDisplay = 'name' | 'codeName'

/** One part of a reference row: the code, the name or the separator between them. */
type RefPart = { kind: 'code' | 'sep' | 'title'; text: string }

/** What the loader of a list the screen has not loaded answers. */
export interface RefPickerLoaderResult {
  options: RefPickerOption[]
  /** True when the list the server answered is partial (the cap of the loader cut it). */
  truncated?: boolean
}

/** The loader of a list the screen has NOT loaded: it takes the typed term and answers the matching options. */
export type RefPickerLoader = (term: string) => Promise<RefPickerLoaderResult>

export interface RefPickerProps {
  /** The label of the field (the word comes from the shared Field). */
  label: string
  /** The id of the chosen record, or its code for a dictionary value. */
  value: string | null
  /** The new value (null when the value was cleared). */
  onChange: (value: string | null) => void
  /** The list the screen has already loaded. */
  options?: RefPickerOption[]
  /** The loader of a list the screen has NOT loaded; the picker asks it as the user types. */
  loadOptions?: RefPickerLoader
  /** The display of the reference; the default is the translated name first and the code small. */
  display?: RefPickerDisplay
  optional?: boolean
  /** The mark of a required field is the Field's (REQ-961): the label carries the `*` and the word for the
   *  speech reader, and the control carries `aria-required`. The picker holds no rule of its own. */
  required?: boolean
  error?: string
  hint?: string
  disabled?: boolean
  width?: 's' | 'm' | 'l'
  /** The name attribute of the field. */
  name?: string
  /** A control that stands after the input INSIDE the box of the field (the microphone of the stock
   *  document form, REQ-965). The shared Field's own slot. */
  trailing?: React.ReactNode
  /** The word that stands in the empty field. The default is the shared word of the picker ("Search by
   *  name or code"); a field that carries a control inside its box (the microphone of the voice) and a cell
   *  of a grid have no room for it and pass a shorter word of their own. */
  placeholder?: string
  /** Hide the label visually (it stays in the accessibility tree): a cell of a grid has no room for one. */
  hideLabel?: boolean
  /** The value cannot be changed after saving: the Field says so under the control. */
  permanent?: boolean
  /** The value cannot be edited (the Field's `readOnly`): no typing, no list, no clear action. `permanent`
   *  only says so under the control; a screen that locks a saved value passes both, as with any Field. */
  readOnly?: boolean
  /** The empty state of a picker whose list holds nothing to choose (REQ-959's prop): the text, the reason and
   *  the link to the screen that creates the missing record. */
  emptyState?: PickerEmptyState
  /** Show a stored value that matches no option as "unmatched: <text>" instead of dropping it. The stored value
   *  of an unmatched reference carries a code or a free text: a record id (a uuid) is never shown, because the
   *  component shows no internal id (the caller passes the record in the option list). */
  allowUnmatched?: boolean
  /** Harness only: the list starts open (the screenshot tool cannot click). */
  initialOpen?: boolean
  /** Harness only: the term the search field starts with (a term that matches nothing shows the empty result). */
  initialTerm?: string
  'data-testid'?: string
}

const NO_OPTIONS: RefPickerOption[] = []

export function RefPicker(props: RefPickerProps): React.ReactElement {
  const { value, onChange, display = 'name', allowUnmatched = false, disabled = false, readOnly = false } = props
  const testId = props['data-testid'] ?? 'ref-picker'
  const msg = useRefPickerMessage()
  const ui = useUiMessages()
  const listId = useId()
  const inputRef = useRef<HTMLInputElement>(null)
  // The typed term and the shown value are two things: the field shows the value until the user types.
  const [editing, setEditing] = useState(!!props.initialTerm)
  const [term, setTerm] = useState(props.initialTerm ?? '')
  const [open, setOpen] = useState(props.initialOpen ?? false)
  const [active, setActive] = useState(0)
  const [rect, setRect] = useState<DOMRect | null>(null)
  const [loaded, setLoaded] = useState<{ options: RefPickerOption[]; truncated: boolean }>({ options: NO_OPTIONS, truncated: false })
  const [loadError, setLoadError] = useState<{ busy: boolean } | null>(null)
  const requestRef = useRef(0)
  // The option of the chosen value, remembered: a value that is not in the list is still shown.
  const pinnedRef = useRef<RefPickerOption | null>(null)

  // A screen passes either the list it has loaded or the loader of a list it has not (criterion 1).
  const server = props.loadOptions !== undefined
  // A picker with a loader asks the server at once: it is loading before the first answer.
  const [loading, setLoading] = useState(server)
  // The loader is kept in a ref: a screen that writes it inline (a new function on every render) must not ask
  // the server again on every render.
  const loaderRef = useRef<RefPickerLoader | undefined>(props.loadOptions)
  useEffect(() => {
    loaderRef.current = props.loadOptions
  }, [props.loadOptions])

  // The loader is asked as the user types; only the newest answer counts.
  useEffect(() => {
    const load = loaderRef.current
    if (!load) return
    const seq = (requestRef.current += 1)
    setLoading(true)
    setLoadError(null)
    load(term).then(
      (res) => {
        if (seq !== requestRef.current) return
        setLoaded({ options: res?.options ?? NO_OPTIONS, truncated: res?.truncated === true })
        setLoading(false)
      },
      (err) => {
        if (seq !== requestRef.current) return
        setLoading(false)
        setLoadError({ busy: isServerBusy(err) })
      },
    )
  }, [term])

  const allOptions = server ? loaded.options : props.options ?? NO_OPTIONS

  // The chosen option: from the list the screen passed, or the one remembered from an earlier answer. The
  // remembered one counts only for its own value: the screen may reset the value or set another one.
  const chosen = useMemo(
    () => allOptions.find((o) => o.value === value) ?? (pinnedRef.current?.value === value ? pinnedRef.current : null),
    [allOptions, value],
  )
  useEffect(() => {
    const found = allOptions.find((o) => o.value === value)
    if (found) pinnedRef.current = found
  }, [allOptions, value])

  // The visible list: the ones that match the term, and the chosen one, which always stays in the list even
  // when the term does not match it (the rule of the picker this one replaces). The option of the EMPTY value
  // stays as well: it is the `All` of a filter over a record, and the user must be able to go back to it
  // without clearing the field (REQ-965: the filter of the item of the conclusions list).
  const visible = useMemo(() => {
    const kept = server ? allOptions : allOptions.filter((o) => matchReference(o, term) || o.value === value || o.value === '')
    if (chosen && !kept.some((o) => o.value === chosen.value)) return [...kept, chosen]
    return kept
  }, [allOptions, chosen, server, term, value])

  /** The parts of a reference in the order the display shows them: the code and the name, and the
   *  separator between them only when both are there (a lot has a code and no name at all). */
  const rowParts = (o: RefPickerOption): RefPart[] => {
    const code = o.code ?? ''
    const title = o.name ?? ''
    if (!title) return code ? [{ kind: 'code', text: code }] : []
    if (!code) return [{ kind: 'title', text: title }]
    return display === 'codeName'
      ? [{ kind: 'code', text: code }, { kind: 'sep', text: '–' }, { kind: 'title', text: title }]
      : [{ kind: 'title', text: title }, { kind: 'sep', text: '–' }, { kind: 'code', text: code }]
  }

  /** The reference as it is shown: the translated name first and the code small, or `CODE – Title`. */
  const optionText = (o: RefPickerOption): string =>
    rowParts(o)
      .filter((p) => p.kind !== 'sep')
      .map((p) => p.text)
      .join(' – ')

  const shown = (): string => {
    if (editing) return term
    if (chosen) return optionText(chosen)
    // An unmatched value is shown as it is: a code of a dictionary or a free text. A record id is
    // never shown (rule 9 of the reference): the caller passes the record in the option list.
    if (allowUnmatched && value && !isUuid(value)) return msg('unmatched', { text: value })
    return ''
  }

  const pick = (o: RefPickerOption) => {
    onChange(o.value)
    pinnedRef.current = o
    setEditing(false)
    setTerm('')
    setOpen(false)
  }

  const clear = () => {
    onChange(null)
    pinnedRef.current = null
    setEditing(false)
    setTerm('')
    setOpen(false)
  }

  /** The search is cleared and the list is asked again. */
  const clearSearch = () => {
    setEditing(true)
    setTerm('')
    setActive(0)
  }

  /** The list is asked again (the action of the load error). */
  const reload = () => {
    const seq = (requestRef.current += 1)
    setLoading(true)
    setLoadError(null)
    const load = loaderRef.current
    if (!load) return
    load(term).then(
      (res) => {
        if (seq !== requestRef.current) return
        setLoaded({ options: res?.options ?? NO_OPTIONS, truncated: res?.truncated === true })
        setLoading(false)
      },
      (err) => {
        if (seq !== requestRef.current) return
        setLoading(false)
        setLoadError({ busy: isServerBusy(err) })
      },
    )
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
    if (readOnly) return
    if (e.key === 'ArrowDown') {
      e.preventDefault()
      if (!open) {
        setActive(0)
        setOpen(true)
      } else setActive((i) => Math.min(i + 1, Math.max(visible.length - 1, 0)))
    } else if (e.key === 'ArrowUp') {
      e.preventDefault()
      setActive((i) => Math.max(i - 1, 0))
    } else if (e.key === 'Enter' && open) {
      e.preventDefault()
      const o = visible[active]
      if (o) pick(o)
    } else if (e.key === 'Escape') {
      e.stopPropagation()
      // The list closes first; the field is cleared only when the list is closed already.
      if (open) setOpen(false)
      else {
        setEditing(false)
        setTerm('')
      }
    } else if (e.key === 'Tab') {
      // Tab leaves the field: the list closes (the focus goes on to the next control, in or out of
      // the picker). The typed term stays only while the focus is inside the picker: the blur handler of the
      // wrapper drops it when the focus leaves.
      setOpen(false)
    }
  }

  // The flag of the unmatched value: it stands on the value that is shown as unmatched, so a value
  // that is not shown at all (a record id) carries no flag.
  const unmatchedShown = !editing && !chosen && allowUnmatched && !!value && !isUuid(value)
  const above = rect !== null && rect.top > window.innerHeight - rect.bottom
  const popupWidth = Math.min(Math.max(rect?.width ?? 0, 280), window.innerWidth)
  const nothingToChoose = visible.length === 0 && term.trim() === ''
  const noMatch = visible.length === 0 && term.trim() !== ''

  // The list stands open when it holds something to show. A state with nothing to choose (the loading, the
  // load error, the search that matched nothing, the list the screen has not filled) stands UNDER THE
  // CONTROL: the popup is portaled to the end of the body, so a control that lives there is out of the
  // reach of the Tab key (rule 6: every control of the screen is reachable with the keyboard).
  const listOpen = open && rect !== null && visible.length > 0

  const popup = listOpen && (
    createPortal(
      <div
        className="lf-ref-pop lf-refpicker__pop"
        data-testid={`${testId}-pop`}
        style={{
          ...(above ? { bottom: window.innerHeight - rect.top + 2 } : { top: rect.bottom + 2 }),
          left: Math.max(0, Math.min(rect.left, window.innerWidth - popupWidth)),
          width: popupWidth,
          maxHeight: `min(calc(var(--row-h) * 6), ${Math.max(0, (above ? rect.top : window.innerHeight - rect.bottom) - 2)}px)`,
        }}
        onMouseDown={(e) => e.preventDefault()}
      >
        {loaded.truncated && !loading && !loadError && (
          <div className="lf-ref-pop__state" data-testid={`${testId}-partial`}>{msg('partial')}</div>
        )}
        {/* The listbox holds the option rows and nothing else (the ARIA of a listbox: the elements it owns
            are options). The notice of the partial list stands in its own container above the rows. */}
        <div
          className="lf-ref-pop__list"
          id={listId}
          role="listbox"
          aria-label={msg('accessibleName')}
          data-testid={`${testId}-list`}
        >
          {visible.map((o, i) => (
            <div
              key={o.value}
              id={`${listId}-opt-${i}`}
              className={`lf-ref-opt${i === active ? ' is-active' : ''}`}
              role="option"
              aria-selected={o.value === value}
              data-testid={`${testId}-option-${o.value}`}
              onClick={() => pick(o)}
            >
              <span className={`lf-ref${display === 'name' ? ' lf-ref--name' : ''}`}>
                {rowParts(o).map((p) =>
                  p.kind === 'sep' ? (
                    <span key="sep" className="lf-ref__sep" aria-hidden="true">–</span>
                  ) : (
                    <span key={p.kind} className={`lf-ref__${p.kind}`}>{p.text}</span>
                  ),
                )}
              </span>
            </div>
          ))}
        </div>
      </div>,
      document.body,
    )
  )

  return (
    <div
      className={`lf-refpicker${props.width ? '' : ' lf-refpicker--fill'}`}
      data-testid={testId}
      onBlur={(e) => {
        const next = e.relatedTarget as Node | null
        if (!next || !e.currentTarget.contains(next)) {
          setOpen(false)
          setEditing(false)
          setTerm('')
        }
      }}
    >
      <div className="lf-refpicker__row">
        <div className="lf-refpicker__anchor">
          <Field
            label={props.label}
            hint={props.hint}
            error={props.error}
            optional={props.optional}
            required={props.required}
            permanent={props.permanent}
            disabled={disabled}
            readOnly={readOnly}
            width={props.width}
            hideLabel={props.hideLabel}
            trailing={props.trailing !== undefined && props.trailing !== null ? <span className="lf-trail">{props.trailing}</span> : undefined}
          >
            <input
              ref={inputRef}
              name={props.name}
              type="text"
              role="combobox"
              aria-expanded={listOpen}
              aria-controls={listOpen ? listId : undefined}
              aria-activedescendant={listOpen && visible[active] ? `${listId}-opt-${active}` : undefined}
              aria-autocomplete="list"
              autoComplete="off"
              data-testid={`${testId}-input`}
              data-unmatched={unmatchedShown ? 'true' : undefined}
              placeholder={props.placeholder ?? msg('placeholder')}
              value={shown()}
              onFocus={() => {
                if (readOnly) return
                setActive(0)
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
        {value && !disabled && !readOnly && (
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
      </div>
      {/* The states of the list stand under the control, the way the shared Select draws the prerequisite
       *  state (rule 25): the Retry of the load error and the action that clears the search are in the
       *  ordinary Tab order of the screen, so a keyboard user reaches them (what lives in the portal at
       *  the end of the body does not). */}
      {loading && (
        <div className="lf-refpicker__state" role="status" data-testid={`${testId}-loading`}>{msg('loading')}</div>
      )}
      {loadError && (
        <div className="lf-refpicker__state lf-refpicker__state--error" role="alert" data-testid={`${testId}-error`}>
          <span>{loadError.busy ? msg('serverBusy') : msg('loadError')}</span>
          <Button variant="ghost" size="sm" data-testid={`${testId}-retry`} onClick={reload}>{ui.retry}</Button>
        </div>
      )}
      {noMatch && !loading && !loadError && (
        <EmptyState
          kind="noMatch"
          action={
            <Button variant="ghost" size="sm" data-testid={`${testId}-clear-search`} onClick={clearSearch}>{msg('clearSearch')}</Button>
          }
          data-testid={`${testId}-no-match`}
        />
      )}
      {nothingToChoose && !loading && !loadError && props.emptyState && (
        <EmptyState
          kind="prerequisite"
          title={props.emptyState.text}
          text={props.emptyState.reason}
          action={props.emptyState.link}
          data-testid={`${testId}-empty`}
        />
      )}
      {popup}
    </div>
  )
}
