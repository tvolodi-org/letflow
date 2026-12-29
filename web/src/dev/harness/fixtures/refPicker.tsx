/** Harness fixture of the shared search-and-choose picker (REQ-964): the states of the picker — the closed
 *  field with the chosen value, the code-first display with the error and the hint of the field, the search
 *  that matched nothing, the empty list (the prerequisite), the value that matches no record, the disabled
 *  picker, the loading state, the load error, the busy server and the open list with the active row. The
 *  list of the server is the third screen. Invented data only; no names of persons. */
import { useState } from 'react'
import { RefPicker, type RefPickerLoader, type RefPickerOption } from '@/components/ui/RefPicker'
import { Button } from '@/components/ui/Button'
import { entitiesApi } from '@/api/entities'
import { matchReference } from '@/lib/references/refMatch'
import type { FixtureRoute, HarnessScreen } from '../types'

const PLACES: RefPickerOption[] = [
  { value: 'loc-1', name: 'Central warehouse', code: 'RACK-01' },
  { value: 'loc-2', name: 'Spare parts store', code: 'RACK-02' },
  // A name long enough to be cut: the row shows the name and the code of a reference that does not fit.
  { value: 'loc-3', name: 'Long-term storage of spare parts and consumables', code: 'RACK-03' },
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

/** The loader of a list the screen has not loaded: it asks the server for the matching places. The list the
 *  server answers is partial: the picker says so. */
const loadPlaces: RefPickerLoader = async (term) => {
  const res = await entitiesApi.queryRecords('location_node', { filters: [] })
  const options: RefPickerOption[] = res.items.map((r) => ({
    value: r.record_id,
    name: String(r.field_values['name'] ?? ''),
    code: String(r.field_values['code'] ?? ''),
  }))
  return { options: options.filter((o) => matchReference(o, term)), truncated: true }
}

/** The loader that never answers: the list of the picker stays loading. */
const neverAnswers: RefPickerLoader = async () => new Promise(() => {})

/** The loader that fails: the load error with the action that tries again. */
const fails: RefPickerLoader = async () => {
  throw { status: 500 }
}

/** The loader that meets a busy server (the 503 of web/src/api/busyRetry.ts). */
const busy: RefPickerLoader = async () => {
  throw { status: 503, serverBusy: true }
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
  emptyState?: { text?: string; reason?: string; link?: React.ReactNode }
  loader?: RefPickerLoader
  disabled?: boolean
  readOnly?: boolean
  error?: string
  hint?: string
  allowUnmatched?: boolean
  required?: boolean
}): React.ReactElement {
  const [value, setValue] = useState<string | null>(props.value ?? null)
  return (
    // The width of the wrapper is the width of the row of the field: the state of the picker that stands
    // under the control belongs to the field, not to the whole form. The row is wider than the text of the
    // field, so the capture shows the rule of the width: a field that asks for no width takes the row.
    <div className="lf-field" style={{ width: '100%', maxWidth: '480px', minWidth: 0 }}>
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
        disabled={props.disabled}
        readOnly={props.readOnly}
        permanent={props.readOnly}
        error={props.error}
        hint={props.hint}
        allowUnmatched={props.allowUnmatched}
        required={props.required}
      />
    </div>
  )
}

/** A tree of places: the parents are the second line of a row. */
const TREE: RefPickerOption[] = [
  { value: 'w', name: 'Central warehouse', code: 'WH-1' },
  { value: 'z', name: 'Zone B', code: 'WH-1-B', parents: 'Central warehouse' },
  { value: 'r', name: 'Rack 4 of the zone for spare parts and consumables', code: 'WH-1-B-04', parents: 'Central warehouse / Zone B' },
]

/** The current value is not in the list the server answers: the loader carries its option apart. */
const withCurrent: RefPickerLoader = async () => ({
  options: PLACES,
  current: { value: 'old', name: 'Closed warehouse', code: 'RACK-00' },
})

/** The pickers of a page stand in a grid: one column on a phone, several on a wide screen. */
const grid = {
  display: 'grid',
  gridTemplateColumns: 'repeat(auto-fill, minmax(min(480px, 100%), 1fr))',
  gap: '1rem',
} as const

export const refPickerScreens: HarnessScreen[] = [
  {
    name: 'ref-picker-states',
    routes: refPickerRoutes,
    render: () => (
      <div className="lf-main">
        <main className="lf-content">
          <div className="lf-form" style={grid}>
            <Picker label="Place" value="loc-1" />
            <Picker
              label="Place, the code first, with the error of the field"
              value="loc-3"
              display="codeName"
              error="The place is required"
            />
            <Picker label="Place, with the hint of the field" hint="Where the goods are stored" />
            <Picker label="Place, the search matched nothing" initialTerm="nothing matches this" initialOpen />
            {/* The empty list, closed: the prerequisite state stands under the control, the way the shared
             *  Select draws it (the link to the screen that creates the missing record is part of it). */}
            <Picker
              label="Place, the list is empty"
              options={[]}
              emptyState={{
                text: 'No place is registered',
                reason: 'A document needs a place',
                link: <Button variant="ghost" size="sm">Create a place</Button>,
              }}
            />
          </div>
        </main>
      </div>
    ),
  },
  {
    name: 'ref-picker-states-more',
    routes: refPickerRoutes,
    render: () => (
      <div className="lf-main">
        <main className="lf-content">
          <div className="lf-form" style={grid}>
            {/* A stored value that matches no record: the field shows it as unmatched. */}
            <Picker label="Place, the value matches no record" value="Kazakhstan, old text" allowUnmatched />
            <Picker label="Place, the picker is disabled" disabled />
            <Picker label="Place, the saved value cannot be changed" value="loc-1" readOnly />
            <Picker label="Place, the list is loading" loader={neverAnswers} />
            <Picker label="Place, the list did not load" loader={fails} />
            <Picker label="Place, the server is busy" loader={busy} />
            <Picker label="Place, the list open" value="loc-2" initialOpen />
          </div>
        </main>
      </div>
    ),
  },
  {
    // T-5417: closed and empty, a required field with its error, a value that is no longer in the list.
    name: 'ref-picker-closed',
    routes: refPickerRoutes,
    render: () => (
      <div className="lf-main">
        <main className="lf-content">
          <div className="lf-form" style={grid}>
            <Picker label="Place, empty" />
            <Picker label="Place, with a value" value="loc-2" />
            <Picker label="Place, required" required error="The place is required" />
            <Picker label="Place, required with a value" required value="loc-1" />
            <Picker label="Place, no longer in the list" value="old" loader={withCurrent} />
            <Picker label="Place, a long value that is cut" value="loc-3" />
          </div>
        </main>
      </div>
    ),
  },
  {
    // T-5417: a typed text with matches, the parents as the second line.
    name: 'ref-picker-tree',
    routes: refPickerRoutes,
    render: () => (
      <div className="lf-main">
        <main className="lf-content">
          <div className="lf-form" style={grid}>
            <Picker label="Place in the tree" options={TREE} initialTerm="zone" initialOpen />
          </div>
        </main>
      </div>
    ),
  },
  {
    // T-5417: only the empty choice is left: the line "nothing found" shows above the open list.
    name: 'ref-picker-nothing',
    routes: refPickerRoutes,
    render: () => (
      <div className="lf-main">
        <main className="lf-content">
          <div className="lf-form" style={grid}>
            <Picker label="Place of the filter" value="" options={[{ value: '', name: 'All' }, ...PLACES]} initialTerm="nothing matches this" initialOpen />
          </div>
        </main>
      </div>
    ),
  },
  {
    // T-5417: an empty list without words of the screen.
    name: 'ref-picker-nothing-to-choose',
    routes: refPickerRoutes,
    render: () => (
      <div className="lf-main">
        <main className="lf-content">
          <div className="lf-form" style={grid}>
            <Picker label="Place, nothing to choose" options={[]} initialOpen />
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
          <div className="lf-form" style={grid}>
            <Picker label="Place, loaded from the server" loader={loadPlaces} initialOpen />
          </div>
        </main>
      </div>
    ),
  },
]
