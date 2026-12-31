/** HrEmployeePicker — chooses the employee card of an order line (HR slice H2, QA report SR-15).
 *
 *  The officer types a personnel number (exact), the start of a surname (the prefix match of the list route,
 *  SR-15) or an IIN (12 digits, exact) and presses Enter or "Search"; the matches come from the EXISTING list of
 *  the module
 *  (`hrEmployeesApi.list`, the same permission and tenant scope as the list page), and the officer picks one with
 *  the mouse or the arrow keys and Enter. The line keeps the card id; the screen shows "surname name, personnel
 *  no., position" and NEVER the IIN (the register shows none, design 6): the typed IIN is cleared on the pick and
 *  the result row does not print it. A card id the URL prefill supplies is read once and shown the same way.
 *  A `disabled` picker shows the chosen name as the value of a locked control bound to the label, with no
 *  "Replace" (T-5393). The value is an `output`, not an input, so that a long name wraps and is never cut. */
import { useState, type ReactElement } from 'react'
import { useIntl } from 'react-intl'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { useHrEmployeePickerQueries } from '@/hooks/useHrEmployeePickerQueries'
import { hrEmployeesApi, hrRefusal, type HrCard, type HrEmployeeFilter } from './hrEmployees.api'
import { useHrQueryKeys } from './hrQueryKeys'

/** Which filter of the list a typed value means: 12 digits are an IIN, anything else is tried as a personnel
 *  number (exact) and as the start of a surname (the prefix, SR-15). */
export function pickerFilters(text: string): HrEmployeeFilter[] {
  const v = text.trim()
  if (v === '') return []
  if (/^\d{12}$/.test(v)) return [{ iin: v }]
  return [{ code: v }, { surname_prefix: v }]
}

async function searchCards(text: string): Promise<HrCard[]> {
  const pages = await Promise.all(pickerFilters(text).map((f) => hrEmployeesApi.list(f, { limit: 10 })))
  const seen = new Set<string>()
  const out: HrCard[] = []
  for (const card of pages.flatMap((p) => p.items ?? [])) {
    if (!seen.has(card.record_id)) {
      seen.add(card.record_id)
      out.push(card)
    }
  }
  return out
}

export function HrEmployeePicker({
  value,
  onChange,
  name,
  label,
  disabled,
}: {
  value: string
  onChange: (cardId: string) => void
  name: string
  label: string
  disabled?: boolean
}): ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useHrQueryKeys()
  const org = useHrOrgOptions(keys)
  const [text, setText] = useState('')
  const [applied, setApplied] = useState('')
  const [active, setActive] = useState(-1)

  // The query key carries a hash of the text, never the IIN itself, so the cache holds no IIN as a key.
  const { chosen, found } = useHrEmployeePickerQueries<HrCard>({
    value,
    applied,
    readKey: keys.employee(value),
    read: (id) => hrEmployeesApi.read(id),
    searchKey: keys.employees(`picker:${applied.length}:${hash(applied)}`),
    search: searchCards,
  })

  const describe = (card: HrCard): string => {
    const nameText = [card.surname, card.name].filter(Boolean).join(' ')
    const position = org.positions.find((p) => p.id === card.position_id)?.label
    return [nameText, card.personnel_number, position].filter(Boolean).join(', ')
  }
  const pick = (card: HrCard): void => {
    onChange(card.record_id)
    setText('')
    setApplied('')
    setActive(-1)
  }
  const clear = (): void => {
    onChange('')
    setText('')
    setApplied('')
    setActive(-1)
  }
  const items = found.data ?? []
  const refused = found.isError ? hrRefusal(found.error).status ?? (found.error as { status?: number })?.status : undefined

  if (value !== '') {
    const shown = chosen.data ? describe(chosen.data) : chosen.isError ? t('hr.picker.unreadable') : '…'
    if (disabled) {
      return (
        <Field label={label} width="l" disabled>
          <output name={name} data-testid={`${name}-chosen`}>
            {shown}
          </output>
        </Field>
      )
    }
    return (
      <Field label={label} width="l">
        <div className="lf-btn-row" data-testid={`${name}-chosen`}>
          <span className="lf-chosen-name">{shown}</span>
          <Button variant="ghost" size="sm" onClick={clear} data-testid={`${name}-clear`}>
            {t('hr.picker.replace')}
          </Button>
        </div>
      </Field>
    )
  }

  return (
    // The field holds the input alone, so the search button stands to the right of it and never lies
    // over the typed text.
    <div className="lf-field lf-field--l">
      <div className="lf-btn-row lf-picker-row">
        <Field label={label} disabled={disabled}>
          <input
            name={name}
            role="combobox"
            aria-expanded={applied !== ''}
            aria-controls={`${name}-list`}
            aria-activedescendant={active >= 0 ? `${name}-opt-${active}` : undefined}
            autoComplete="off"
            disabled={disabled}
            placeholder={t('hr.picker.placeholder')}
            value={text}
            onChange={(e) => {
              setText(e.target.value)
              setApplied('')
              setActive(-1)
            }}
            onKeyDown={(e) => {
              if (e.key === 'ArrowDown' && items.length > 0) {
                e.preventDefault()
                setActive((active + 1) % items.length)
              } else if (e.key === 'ArrowUp' && items.length > 0) {
                e.preventDefault()
                setActive((active - 1 + items.length) % items.length)
              } else if (e.key === 'Enter') {
                e.preventDefault()
                if (active >= 0 && items[active]) pick(items[active])
                else setApplied(text.trim())
              }
            }}
          />
        </Field>
        <Button variant="secondary" size="sm" disabled={disabled || text.trim() === ''} onClick={() => setApplied(text.trim())} data-testid={`${name}-search`}>
          {t('hr.picker.search')}
        </Button>
      </div>
      {applied !== '' && found.isError && (
        <p role="alert" data-testid={`${name}-error`}>
          {t(refused === 403 ? 'hr.picker.forbidden' : 'hr.picker.failed')}
        </p>
      )}
      {applied !== '' && found.isSuccess && items.length === 0 && (
        <p data-testid={`${name}-empty`}>{t('hr.picker.empty')}</p>
      )}
      {items.length > 0 && (
        <ul className="lf-picker-list" role="listbox" id={`${name}-list`} data-testid={`${name}-list`}>
          {items.map((card, i) => (
            <li key={card.record_id} role="option" id={`${name}-opt-${i}`} aria-selected={i === active}>
              <Button variant={i === active ? 'secondary' : 'ghost'} size="sm" onClick={() => pick(card)} data-testid={`${name}-opt-${i}`}>
                {describe(card)}
              </Button>
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}

function hash(s: string): number {
  let h = 0
  for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) | 0
  return h
}
