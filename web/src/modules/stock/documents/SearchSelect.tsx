/** SearchSelect — T-3809 (STOCK-55). A Select whose list can be narrowed by typing a name or a code: with many places the
 *  storekeeper types instead of scrolling. The filter shows from SEARCH_FROM options on (a short list needs none) and
 *  matches the option label, which carries the code and the name; the chosen option always stays in the list. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { ChevronDown } from 'lucide-react'
import { Field } from '@/components/ui/Field'
import { Select, type SelectProps } from '@/components/ui/Select'

export const SEARCH_FROM = 8

export function filterOptions<T extends { value: string; label: string }>(options: readonly T[], query: string, keep: string): T[] {
  const q = query.trim().toLowerCase()
  if (q === '') return [...options]
  return options.filter((o) => o.value === keep || o.label.toLowerCase().includes(q))
}

/** Inline variant for a grid cell (one row high): the shared Field chrome with the Select chevron; the input is the drop-down
 *  itself and a native list narrows by name or code (no searchable-select component exists in the design system yet). */
export function SearchCell(props: { id?: string; label: string; value: string; options: readonly { value: string; label: string }[]; placeholder: string; onChange: (v: string) => void }) {
  const [text, setText] = useState<string | null>(null)
  const listId = `${props.id ?? 'sc'}-list`
  const chosen = props.options.find((o) => o.value === props.value)?.label ?? ''
  return (
    <>
    <Field label={props.label} hideLabel trailing={<ChevronDown className="lf-icon lf-control__chev" aria-hidden="true" />}>
      <input
        id={props.id}
        className="lf-search-cell"
        list={listId}
        autoComplete="off"
        aria-label={props.label}
        placeholder={props.placeholder}
        value={text ?? chosen}
        onChange={(e) => {
          const v = e.target.value
          const hit = props.options.find((o) => o.label === v)
          if (hit) { setText(null); props.onChange(hit.value) } else if (v === '') { setText(null); props.onChange('') } else setText(v)
        }}
        onBlur={() => setText(null)}
      />
    </Field>
    <datalist id={listId}>{props.options.map((o) => <option key={o.value} value={o.label} />)}</datalist>
    </>
  )
}

export function SearchSelect(props: SelectProps) {
  const intl = useIntl()
  const [query, setQuery] = useState('')
  const searchable = props.options.length >= SEARCH_FROM && !props.disabled
  const shown = searchable ? filterOptions(props.options, query, props.value) : props.options
  const q = query.trim().toLowerCase()
  const anyMatch = props.options.some((o) => o.value !== '' && o.label.toLowerCase().includes(q))
  const label = intl.formatMessage({ id: 'stock.doc.search' }, { field: String(props.label ?? '') })
  return (
    <>
      {searchable && (
        <Field label={label} hideLabel>
          <input type="search" autoComplete="off" aria-label={label} value={query} placeholder={label} onChange={(e) => setQuery(e.target.value)} />
        </Field>
      )}
      {searchable && q !== '' && !anyMatch && <p role="status" className="lf-hint">{intl.formatMessage({ id: 'stock.doc.searchNone' })}</p>}
      <Select {...props} options={shown} />
    </>
  )
}
