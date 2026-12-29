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
 *  It never stores a value the person did not choose (the design of the shared picker, points 1-4): with a
 *  typed text the active row is the first real match (an exact code before the others), without one it is the
 *  current value and with no value no row is active; while the server has not answered the typed text Enter
 *  waits for that answer. The empty choice and the kept current value are never active by their place.
 *
 *  Nothing found, nothing to choose, loading and the load error are ONE SHORT LINE under the field with the
 *  action beside it, never a large block: a form must not jump while a person types. The words of the loading
 *  state, of the load error and of "nothing found" are the shared ones (uiMessages.ts); the words of an empty
 *  list are the screen's own (the prop `emptyState`, REQ-959) or the shared line of the picker. Every line
 *  stands UNDER THE CONTROL: the popup stands in a portal at the end of the body, so a control that lives there
 *  is out of the reach of the Tab key. The popup opens below the line, so it does not cover it.
 *
 *  The list comes from the screen: `options` for a list the screen has already loaded (filtered in the client),
 *  `loadOptions` for a list the screen has NOT loaded (asked of the server as the user types; the list it shows
 *  is then partial, and the picker says so). A screen passes one of the two, never both.
 *
 *  The label, the error, the hint and the mark of a required field are the shared Field's (REQ-961): the picker
 *  holds no rule of its own. */
import React, { useEffect, useId, useMemo, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { ChevronDown, X } from 'lucide-react'
import { Button } from './Button'
import { Field } from './Field'
import { useRefPickerMessage } from './refPickerMessages'
import { useUiMessages } from './uiMessages'
import type { PickerEmptyState } from './Select'
import { foldReference, matchReference } from '@/lib/references/refMatch'
import { isUuid } from '@/lib/references/referenceLabel'
import { isServerBusy } from '@/api/busyRetry'

/** One choice of the picker: the id of the record (or the code of a dictionary value), its translated name and,
 *  when it has one, its code. The name and the code are apart: the component builds the display of the kind. */
export interface RefPickerOption {
  value: string
  name: string
  /** The small code (or e-mail, or technical name); it is not drawn when it is the same as the name. */
  code?: string
  /** The parents of a place or a unit in a tree ("Main warehouse / Zone B"): the small second line of the
   *  row in the list, searched as well. The field shows only the chosen record. */
  parents?: string
  /** Extra text the search matches and never shows (a dictionary name in the other languages). */
  searchText?: string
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
  /** The option of the current value, when the list of this answer does not hold it. */
  current?: RefPickerOption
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
  /** The attributes of a grid cell: the id of the control, the invalid state (without a message of its own),
   *  the id of the element that describes it and the event of the focus leaving the picker. */
  id?: string
  invalid?: boolean
  describedBy?: string
  onBlur?: () => void
  /** Enter on a picked row is consumed by the picker (the default: a scanner types a code and presses Enter).
   *  `false` is the grid cell: a text that is exactly the code or the name of the row is picked and the Enter
   *  goes on to the grid. */
  pickOnEnter?: boolean
  /** Harness only: the list starts open (the screenshot tool cannot click). */
  initialOpen?: boolean
  /** Harness only: the term the search field starts with (a term that matches nothing shows the empty result). */
  initialTerm?: string
  'data-testid'?: string
}

const NO_OPTIONS: RefPickerOption[] = []

/** The pause in typing after which the server is asked. */
export const SEARCH_PAUSE_MS = 250

/** The answer of the loader, with the term it answers. */
type Answer = { term: string; options: RefPickerOption[]; truncated: boolean; current?: RefPickerOption }

/** The box of the field and the lowest edge the popup may start under. */
type Anchor = { top: number; left: number; width: number; bottom: number }

export function RefPicker(props: RefPickerProps): React.ReactElement {
  const { value, onChange, display = 'name', allowUnmatched = false, disabled = false, readOnly = false } = props
  const testId = props['data-testid'] ?? 'ref-picker'
  const msg = useRefPickerMessage()
  const ui = useUiMessages()
  const listId = useId()
  const inputRef = useRef<HTMLInputElement>(null)
  const rootRef = useRef<HTMLDivElement>(null)
  // The typed term and the shown value are two things: the field shows the value until the user types.
  const [editing, setEditing] = useState(!!props.initialTerm)
  const [term, setTerm] = useState(props.initialTerm ?? '')
  const [open, setOpen] = useState(props.initialOpen ?? false)
  // The row the arrow keys moved to; null = the row the term and the value give (see `defaultActive`).
  const [moved, setMoved] = useState<number | null>(null)
  const [rect, setRect] = useState<Anchor | null>(null)
  const [answer, setAnswer] = useState<Answer | null>(null)
  const [failure, setFailure] = useState<{ term: string; busy: boolean } | null>(null)
  const [attempt, setAttempt] = useState(0)
  const requestRef = useRef(0)
  // The term whose answer an Enter waits for.
  const pendingRef = useRef<string | null>(null)
  // The option of the chosen value, remembered: a value that is not in the list is still shown.
  const pinnedRef = useRef<RefPickerOption | null>(null)

  // A screen passes either the list it has loaded or the loader of a list it has not (criterion 1).
  const server = props.loadOptions !== undefined
  // The loader is kept in a ref: a screen that writes it inline (a new function on every render) must not ask
  // the server again on every render.
  const loaderRef = useRef<RefPickerLoader | undefined>(props.loadOptions)
  useEffect(() => {
    loaderRef.current = props.loadOptions
  }, [props.loadOptions])

  // The loader is asked after a pause in typing (at once for the empty term); only the newest answer counts.
  useEffect(() => {
    if (!loaderRef.current) return
    const seq = (requestRef.current += 1)
    setFailure(null)
    const ask = () => {
      loaderRef.current?.(term).then(
        (res) => {
          if (seq !== requestRef.current) return
          setAnswer({ term, options: res?.options ?? NO_OPTIONS, truncated: res?.truncated === true, current: res?.current })
        },
        (err) => {
          if (seq === requestRef.current) setFailure({ term, busy: isServerBusy(err) })
        },
      )
    }
    if (term === '') {
      ask()
      return
    }
    const timer = setTimeout(ask, SEARCH_PAUSE_MS)
    return () => clearTimeout(timer)
  }, [term, attempt])

  const allOptions = server ? answer?.options ?? NO_OPTIONS : props.options ?? NO_OPTIONS
  const loadError = server && failure !== null && failure.term === term ? failure : null
  // The list on the screen does not answer the typed term yet.
  const stale = server && answer?.term !== term
  const loading = stale && loadError === null
  const typed = editing && term.trim() !== ''

  // The chosen option: from the list, from the loader's own field of the current value, or the one remembered
  // from an earlier answer. Each counts only for its own value: the screen may reset or set another one.
  const current = server && answer?.current?.value === value ? answer.current : undefined
  const chosen = useMemo(
    () => allOptions.find((o) => o.value === value) ?? current ?? (pinnedRef.current?.value === value ? pinnedRef.current : null),
    [allOptions, current, value],
  )
  useEffect(() => {
    const found = allOptions.find((o) => o.value === value) ?? current
    if (found) pinnedRef.current = found
  }, [allOptions, current, value])

  // The visible list: the ones that match the term, and the chosen one, which always stays in the list even
  // when the term does not match it. The option of the EMPTY value stays as well: it is the `All` of a filter
  // over a record (REQ-965). Under a typed term the exact code comes first, then the matches of the name and
  // of the code, then the matches of the parents and of the extra text.
  const { visible, firstMatch } = useMemo(() => {
    const kept = server ? [...allOptions] : allOptions.filter((o) => matchReference(o, term) || o.value === value || o.value === '')
    if (chosen && !kept.some((o) => o.value === chosen.value)) kept.push(chosen)
    if (!typed) return { visible: kept, firstMatch: -1 }
    const wanted = foldReference(term)
    // null = no match of the typed term: the empty choice and the kept value keep their place in the list.
    const rank = (o: RefPickerOption): number | null => {
      if (o.value === '') return null
      if (foldReference(o.code ?? '') === wanted) return 0
      if (matchReference({ name: o.name, code: o.code }, term)) return 1
      // The server may match what the client cannot see: every row of its answer is a match.
      return matchReference(o, term) || (server && allOptions.includes(o)) ? 2 : null
    }
    // Only the matches are reordered, among their own places.
    const ranks = new Map(kept.map((o) => [o, rank(o)]))
    const matches = kept.filter((o) => ranks.get(o) !== null).sort((a, b) => ranks.get(a)! - ranks.get(b)!)
    let next = 0
    const ordered = kept.map((o) => (ranks.get(o) !== null ? matches[next++]! : o))
    return { visible: ordered, firstMatch: matches[0] ? ordered.indexOf(matches[0]) : -1 }
  }, [allOptions, chosen, server, term, typed, value])

  // The row Enter picks when the arrow keys moved nowhere: the first real match of the typed text, else the
  // current value; with no value, none. Never a row of an older list.
  const defaultActive = stale ? -1 : typed ? firstMatch : value === null ? -1 : visible.findIndex((o) => o.value === value)
  const active = moved !== null && !stale ? Math.min(moved, visible.length - 1) : defaultActive

  /** The parts of a reference in the order the display shows them: the code and the name, and the
   *  separator between them only when both are there (a lot has a code and no name at all). */
  const rowParts = (o: RefPickerOption): RefPart[] => {
    const title = o.name ?? ''
    const code = o.code && o.code !== title ? o.code : ''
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

  const close = () => {
    pendingRef.current = null
    setOpen(false)
    setMoved(null)
  }

  const reset = () => {
    setEditing(false)
    setTerm('')
    close()
  }

  /** The list opens over the whole list: a search field, so the typed term never appends to the shown value. */
  const openList = () => {
    if (readOnly || disabled) return
    if (!editing) {
      setEditing(true)
      setTerm('')
    }
    setMoved(null)
    setOpen(true)
  }

  const pick = (o: RefPickerOption) => {
    pinnedRef.current = o
    // The same value again changes nothing: a form clears the fields that depend on this one on a change.
    if (o.value !== value) onChange(o.value)
    reset()
  }

  // With an empty choice in the list ("All", "No parent") the cross selects that choice, not a blank.
  const emptyChoice = allOptions.find((o) => o.value === '')
  const clear = () => {
    pinnedRef.current = emptyChoice ?? null
    onChange(emptyChoice ? '' : null)
    reset()
  }

  /** The search is cleared and the list is asked again. */
  const clearSearch = () => {
    setEditing(true)
    setTerm('')
    setMoved(null)
  }

  /** The list is asked again (the action of the load error). */
  const reload = () => {
    setFailure(null)
    setAttempt((n) => n + 1)
  }

  // An Enter that waited for the server picks from the answer to the typed text, and only from that one.
  useEffect(() => {
    const wanted = pendingRef.current
    if (wanted === null) return
    if (wanted !== term || loadError) {
      pendingRef.current = null
      return
    }
    if (stale) return
    pendingRef.current = null
    const o = visible[defaultActive]
    if (o) pick(o)
  })

  // After a choice the field keeps the focus: its text is selected, so the next key replaces it.
  useEffect(() => {
    if (!editing && inputRef.current && document.activeElement === inputRef.current) inputRef.current.select()
  }, [editing, value])

  const real = allOptions.filter((o) => o.value !== '')
  const noMatch = typed && !stale && !loadError && firstMatch < 0
  const nothingToChoose =
    !typed && !stale && !loadError && real.length === 0 && !(chosen && chosen.value !== '') &&
    (props.emptyState ? !readOnly : open && !readOnly && !disabled)
  const stateShown = loading || !!loadError || noMatch || nothingToChoose

  // The popup follows the field (scroll, resize, the keyboard of a phone) and opens below the line of a state.
  useEffect(() => {
    if (!open) return
    const move = () => {
      const box = inputRef.current?.getBoundingClientRect()
      if (!box) return setRect(null)
      const under = stateShown ? rootRef.current?.getBoundingClientRect().bottom ?? 0 : 0
      // The list is as wide as the box of the field, the cross and the arrow included.
      const width = Math.max(box.width, inputRef.current?.parentElement?.getBoundingClientRect().width ?? 0)
      setRect({ top: box.top, left: box.left, width, bottom: Math.max(box.bottom, under) })
    }
    move()
    const view = window.visualViewport
    window.addEventListener('scroll', move, true)
    window.addEventListener('resize', move)
    view?.addEventListener('resize', move)
    view?.addEventListener('scroll', move)
    return () => {
      window.removeEventListener('scroll', move, true)
      window.removeEventListener('resize', move)
      view?.removeEventListener('resize', move)
      view?.removeEventListener('scroll', move)
    }
  }, [open, stateShown])

  // The active row is in view (the current value may stand far down the list).
  useEffect(() => {
    if (open && active >= 0) document.getElementById(`${listId}-opt-${active}`)?.scrollIntoView?.({ block: 'nearest' })
  }, [open, active, listId, rect])

  const onKeyDown = (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (readOnly) return
    if (e.key === 'ArrowDown') {
      e.preventDefault()
      if (!open) openList()
      else if (!stale) setMoved(Math.min(active + 1, visible.length - 1))
    } else if (e.key === 'ArrowUp') {
      e.preventDefault()
      if (!stale) setMoved(Math.max(active - 1, 0))
    } else if (e.key === 'Enter' && open) {
      if (stale) {
        e.preventDefault()
        if (typed) pendingRef.current = term
        return
      }
      const o = visible[active]
      const toGrid =
        props.pickOnEnter === false &&
        (!o || [o.code ?? '', o.name, optionText(o)].map(foldReference).includes(foldReference(term)))
      if (!toGrid) e.preventDefault()
      if (o) pick(o)
    } else if (e.key === 'Escape') {
      e.stopPropagation()
      // The list closes first; the field is cleared only when the list is closed already.
      if (open) close()
      else reset()
    } else if (e.key === 'Tab') {
      // Tab leaves the field: the list closes (the focus goes on to the next control, in or out of
      // the picker). The typed term stays only while the focus is inside the picker: the blur handler of the
      // wrapper drops it when the focus leaves.
      close()
    }
  }

  const currentText = chosen ? optionText(chosen) : allowUnmatched && value && !isUuid(value) ? msg('unmatched', { text: value }) : ''

  // The flag of the unmatched value: it stands on the value that is shown as unmatched, so a value
  // that is not shown at all (a record id) carries no flag.
  const unmatchedShown = !editing && !chosen && allowUnmatched && !!value && !isUuid(value)
  // The part of the window a phone's keyboard leaves free.
  const viewTop = window.visualViewport?.offsetTop ?? 0
  const viewBottom = viewTop + (window.visualViewport?.height ?? window.innerHeight)
  const above = rect !== null && rect.top - viewTop > viewBottom - rect.bottom
  const popupWidth = Math.min(Math.max(rect?.width ?? 0, 280), window.innerWidth)
  // The list stands open when it holds something to show. A state of the list stands UNDER THE CONTROL: the
  // popup is portaled to the end of the body, so a control that lives there is out of the reach of the Tab
  // key (rule 6: every control of the screen is reachable with the keyboard).
  const listOpen = open && rect !== null && visible.length > 0

  // The clear cross and the arrow of the list stand inside the box of the field. A required field has no
  // cross: another value replaces the old one.
  const cross = !!value && !props.required && !disabled && !readOnly
  const arrow = !cross && !readOnly
  const end = (cross || arrow || props.trailing != null) && (
    <>
      {cross && (
        <span className="lf-refpicker__end">
          <Button
            variant="ghost"
            size="sm"
            iconOnly
            label={msg('clear')}
            icon={<X className="lf-icon" aria-hidden="true" />}
            data-testid={`${testId}-clear`}
            onClick={clear}
          />
        </span>
      )}
      {arrow && (
        <span
          className="lf-refpicker__arrow"
          aria-hidden="true"
          data-testid={`${testId}-arrow`}
          onMouseDown={(e) => e.preventDefault()}
          onClick={() => {
            inputRef.current?.focus()
            openList()
          }}
        >
          <ChevronDown className="lf-icon" />
        </span>
      )}
      {props.trailing != null && <span className="lf-trail">{props.trailing}</span>}
    </>
  )

  const popup = listOpen && (
    createPortal(
      <div
        className="lf-ref-pop lf-refpicker__pop"
        data-testid={`${testId}-pop`}
        style={{
          ...(above ? { bottom: window.innerHeight - rect.top + 2 } : { top: rect.bottom + 2 }),
          left: Math.max(0, Math.min(rect.left, window.innerWidth - popupWidth)),
          width: popupWidth,
          maxHeight: `min(calc(var(--row-h) * 6), ${Math.max(0, (above ? rect.top - viewTop : viewBottom - rect.bottom) - 2)}px)`,
        }}
        onMouseDown={(e) => e.preventDefault()}
      >
        {server && answer?.truncated && !loading && !loadError && (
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
              {o.parents && <span className="lf-refpicker__parents">{o.parents}</span>}
            </div>
          ))}
        </div>
      </div>,
      document.body,
    )
  )

  return (
    <div
      ref={rootRef}
      className={`lf-refpicker${props.width ? '' : ' lf-refpicker--fill'}`}
      data-testid={testId}
      onBlur={(e) => {
        const next = e.relatedTarget as Node | null
        if (!next || !e.currentTarget.contains(next)) {
          reset()
          props.onBlur?.()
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
            trailing={end || undefined}
          >
            <input
              ref={inputRef}
              id={props.id}
              name={props.name}
              type="text"
              role="combobox"
              aria-expanded={listOpen}
              aria-controls={listOpen ? listId : undefined}
              aria-activedescendant={listOpen && visible[active] ? `${listId}-opt-${active}` : undefined}
              aria-autocomplete="list"
              aria-invalid={props.invalid || undefined}
              aria-describedby={props.describedBy}
              autoComplete="off"
              data-testid={`${testId}-input`}
              data-unmatched={unmatchedShown ? 'true' : undefined}
              // While the person has typed nothing, the current value stays in view in grey.
              placeholder={(editing && term === '' && currentText) || (props.placeholder ?? msg('placeholder'))}
              title={chosen ? optionText(chosen) : undefined}
              value={shown()}
              onFocus={openList}
              onClick={() => {
                if (!open) openList()
              }}
              onChange={(e) => {
                setEditing(true)
                setTerm(e.target.value)
                setMoved(null)
                setOpen(true)
              }}
              onKeyDown={onKeyDown}
            />
          </Field>
        </div>
      </div>
      {/* The one line of a state, under the control, its action beside it: the action is in the ordinary Tab
       *  order of the screen (what lives in the portal at the end of the body is not). */}
      {loading && (
        <div className="lf-refpicker__state" role="status" data-testid={`${testId}-loading`}>{msg('loading')}</div>
      )}
      {loadError && (
        <div className="lf-refpicker__state lf-refpicker__state--error" role="alert" data-testid={`${testId}-error`}>
          <span>{loadError.busy ? msg('serverBusy') : msg('loadError')}</span>
          <Button variant="ghost" size="sm" data-testid={`${testId}-retry`} onClick={reload}>{ui.retry}</Button>
        </div>
      )}
      {noMatch && (
        <div className="lf-refpicker__state" role="status" data-kind="noMatch" data-testid={`${testId}-no-match`}>
          <span>{ui.emptyNoMatchTitle}</span>
          <Button variant="ghost" size="sm" data-testid={`${testId}-clear-search`} onClick={clearSearch}>{msg('clearSearch')}</Button>
        </div>
      )}
      {nothingToChoose && (
        <div className="lf-refpicker__state" role="status" data-kind="prerequisite" data-testid={`${testId}-empty`}>
          <span>{props.emptyState?.text ?? msg('nothingToChoose')}</span>
          {props.emptyState?.reason && <span>{props.emptyState.reason}</span>}
          {props.emptyState?.link}
        </div>
      )}
      {popup}
    </div>
  )
}
