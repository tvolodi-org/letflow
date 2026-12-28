/** Harness fixture of the shared search-and-choose picker (REQ-964): the closed field, the open list with the
 *  active row, the search that matched nothing, the empty list (the prerequisite), the loading state and the
 *  load error. The last two are the states of the harness itself (the route of the loader never answers in the
 *  `loading` state and answers 500 in the `error` state). Invented data only; no names of persons. */
import { useState } from 'react'
import { RefPicker, type RefPickerLoader, type RefPickerOption } from '@/components/ui/RefPicker'
import { entitiesApi } from '@/api/entities'
import { matchReference } from '@/lib/references/refMatch'
import type { FixtureRoute, HarnessScreen } from '../types'

const PLACES: RefPickerOption[] = [
  { value: 'loc-1', name: 'Central warehouse', code: 'RACK-01' },
  { value: 'loc-2', name: 'Spare parts store', code: 'RACK-02' },
  { value: 'loc-3', name: 'Long-term storage', code: 'RACK-03' },
]

/** The routes of the loader of the picker: the query of the places. */
export const refPickerRoutes: FixtureRoute[] = [
  {
    match: (path, method) => path === '/api/v1/entities/query' && method === 'POST',
    reply: () => ({
      status: 200,
      body: {
        items: PLACES.map((p) => ({
          record_id: p.value,
          entity_type: 'location_node',
          field_values: { active: true, name: p.name, code: p.code },
          deleted: false,
          entity_def_version: '1',
          last_event_global_seq: 1,
        })),
        next_cursor: null,
      },
    }),
  },
]

/** The loader of a list the screen has not loaded: it asks the server for the matching places. */
const loadPlaces: RefPickerLoader = async (term) => {
  const res = await entitiesApi.queryRecords('location_node', { filters: [] })
  const options: RefPickerOption[] = res.items.map((r) => ({
    value: r.record_id,
    name: String(r.field_values['name'] ?? ''),
    code: String(r.field_values['code'] ?? ''),
  }))
  return { options: options.filter((o) => matchReference(o, term)) }
}

/** One picker of the page, with the value it holds. The picker takes EITHER the list the screen has
 *  loaded OR the loader of a list it has not (criterion 1 of REQ-964: never both). */
function Picker(props: {
  label: string
  value?: string | null
  options?: RefPickerOption[]
  display?: 'name' | 'codeName'
  initialOpen?: boolean
  initialTerm?: string
  emptyState?: { text?: string; reason?: string }
  loader?: RefPickerLoader
}): React.ReactElement {
  const [value, setValue] = useState<string | null>(props.value ?? null)
  return (
    // The width of the wrapper is the width of the field: the state of the picker that stands under the
    // control belongs to the field, not to the whole form.
    <div className="lf-field" style={{ maxWidth: '280px' }}>
      <RefPicker
        label={props.label}
        value={value}
        onChange={setValue}
        options={props.loader ? undefined : props.options ?? PLACES}
        display={props.display}
        initialOpen={props.initialOpen}
        initialTerm={props.initialTerm}
        emptyState={props.emptyState}
        loadOptions={props.loader}
      />
    </div>
  )
}

export const refPickerScreens: HarnessScreen[] = [
  {
    name: 'ref-picker-states',
    routes: refPickerRoutes,
    render: () => (
      <div className="lf-main">
        <main className="lf-content">
          {/* The gap leaves room for the popup of a picker: the list of a combobox is drawn over the
           *  content below it, so the states are readable one by one in the capture. */}
          <div className="lf-form" style={{ display: 'flex', flexDirection: 'column', gap: '4rem' }}>
            <Picker label="Place" value="loc-1" />
            <Picker label="Place, the search matched nothing" initialTerm="nothing matches this" initialOpen />
            {/* The empty list, closed: the prerequisite state stands under the control, the way the shared
             *  Select draws it (the copy inside the open list is the one the user reads while the list is
             *  open; the case RP-5 of the component covers it). */}
            <Picker
              label="Place, the list is empty"
              options={[]}
              emptyState={{ text: 'No place is registered', reason: 'A document needs a place' }}
            />
            <Picker label="Place, the code first" value="loc-3" display="codeName" />
            <Picker label="Place, the list open" value="loc-2" initialOpen />
          </div>
        </main>
      </div>
    ),
  },
  {
    name: 'ref-picker-server',
    routes: refPickerRoutes,
    render: () => (
      <div className="lf-main">
        <main className="lf-content">
          <div className="lf-form">
            <Picker label="Place, loaded from the server" loader={loadPlaces} initialOpen />
          </div>
        </main>
      </div>
    ),
  },
]
