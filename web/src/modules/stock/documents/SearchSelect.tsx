/** SearchSelect — T-3809 (STOCK-55). A Select whose list can be narrowed by typing a name or a code: with many places the
 *  storekeeper types instead of scrolling. The filter shows from SEARCH_FROM options on (a short list needs none) and
 *  matches the option label, which carries the code and the name; the chosen option always stays in the list. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Field } from '@/components/ui/Field'
import { Select, type SelectProps } from '@/components/ui/Select'

export const SEARCH_FROM = 8

export function filterOptions<T extends { value: string; label: string }>(options: readonly T[], query: string, keep: string): T[] {
  const q = query.trim().toLowerCase()
  if (q === '') return [...options]
  return options.filter((o) => o.value === keep || o.label.toLowerCase().includes(q))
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
      {/* the empty state of the picker belongs to the whole list, not to a search that
          filtered it empty: that case has its own hint above */}
      <Select {...props} options={shown} emptyState={props.options.length === 0 ? props.emptyState : undefined} />
    </>
  )
}
