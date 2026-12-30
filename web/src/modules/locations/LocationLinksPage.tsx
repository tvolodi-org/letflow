/** LocationLinksPage — GH 3607 / REQ-671. Links between departments and locations, seen by department or by location.
 *  On ListDetail (rule 2a, T-4747): the list on the left holds the departments (or the locations), the panel on the
 *  right holds the links of the one that is selected - the links, the link-another select, unlink. The address
 *  follows the selection (`?unit=` / `?location=`); the panel is keyed by the id so a half-chosen link never
 *  carries into the next record, and a switch away from one asks first (dirty-form guard). The list stays mounted. Departments are read through the generic query route
 *  (no org module code is imported). A 403 on the department read is an error state of the page. */
import { useState } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { Dialog } from '@/components/ui/Dialog'
import { EmptyState } from '@/components/ui/EmptyState'
import { FormActions, FormRow, FormSection } from '@/components/ui/FormSection'
import { ListDetail } from '@/components/ui/listDetail'
import { Tabs } from '@/components/ui/Tabs'
import { useToast } from '@/hooks/useToast'
import type { EntityRecord } from '@/types/api'
import { ACTIVE_TRUE, DELETED_FALSE, locationsApi, type LinkBody } from './locations.api'
import { LocationsIntlProvider } from './LocationsIntlProvider'
import { LocationsErrorAlert, LocationsPickerField, LocationsShell, labelOf, useLocationRows } from './LocationsShell'
import { LINK, LOCATION_NODE, ORG_UNIT, isActive, placeOptions, textOf, unitOptions } from './locationsModel'
import { LOCATIONS_WRITE, ORG_STRUCTURE_WRITE } from './locationsPermissions'
import { useLocationsWrite } from './useLocationsWrite'

type Cmd = { op: 'link' | 'unlink'; body: LinkBody }

function run(cmd: Cmd, key: string) {
  return cmd.op === 'link' ? locationsApi.linkUnit(cmd.body, key) : locationsApi.unlinkUnit(cmd.body, key)
}

type Mode = 'unit' | 'location'

function LinksInner({ initialUnitId }: { initialUnitId?: string }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const toast = useToast()
  const [params, setParams] = useSearchParams()
  const [addId, setAddId] = useState('')
  /** The row the reader asked for while the link form held an unsaved choice: it waits for the answer. */
  const [pending, setPending] = useState<{ mode: Mode; id: string } | null>(null)
  const unitParam = params.get('unit') ?? initialUnitId ?? ''
  const locationParam = params.get('location') ?? ''
  const mode: Mode = locationParam !== '' && unitParam === '' ? 'location' : params.get('mode') === 'location' ? 'location' : 'unit'
  const chosen = mode === 'unit' ? unitParam : locationParam
  const dirty = addId !== ''
  const units = useLocationRows(ORG_UNIT, 'active', [DELETED_FALSE, ACTIVE_TRUE])
  const locations = useLocationRows(LOCATION_NODE, 'links-all', [DELETED_FALSE])
  const links = useLocationRows(
    LINK,
    `${mode}:${chosen}`,
    [
      DELETED_FALSE,
      ACTIVE_TRUE,
      { field: mode === 'unit' ? 'org_unit_id' : 'location_id', op: 'eq', value: chosen },
    ],
    { sortField: mode === 'unit' ? 'location_id' : 'org_unit_id', enabled: chosen !== '' },
  )
  const write = useLocationsWrite<Cmd>(run)
  const access = useAccess()

  const unitRows = units.data ?? []
  const locationRows = locations.data ?? []
  const linkRows = chosen !== '' ? (links.data ?? []) : []
  const dash = t('locations.common.dash')
  // The departments and the places come first: with none of either (once both lists are read) the list
  // pane says so and links to the two screens that create them, each only for a person who may (REQ-959).
  const noPrerequisite = units.data !== undefined && locations.data !== undefined && (unitRows.length === 0 || locationRows.length === 0)
  const prerequisiteLinks = [
    access.can(ORG_STRUCTURE_WRITE) && (
      <Link key="units" to="/admin/org/units">
        {t('locations.links.createUnit')}
      </Link>
    ),
    access.can(LOCATIONS_WRITE) && (
      <Link key="places" to="/admin/locations">
        {t('locations.links.createPlace')}
      </Link>
    ),
  ].filter(Boolean)

  // the other end of every link of the chosen end
  const otherKey = mode === 'unit' ? 'location_id' : 'org_unit_id'
  const otherRows: EntityRecord[] = mode === 'unit' ? locationRows : unitRows
  const endRows: EntityRecord[] = mode === 'unit' ? unitRows : locationRows
  const linkedIds = new Set(linkRows.map((l) => textOf(l, otherKey)))
  // The other end of the link: the places of the tree in the mode by department, the departments of
  // their tree in the mode by location. The ends that are linked already are left out.
  const pickable =
    mode === 'unit'
      ? placeOptions(locationRows).filter((o) => !linkedIds.has(o.value))
      : unitOptions(unitRows).filter((o) => !linkedIds.has(o.value))

  function bodyFor(otherId: string): LinkBody {
    return mode === 'unit' ? { org_unit_id: chosen, location_id: otherId } : { org_unit_id: otherId, location_id: chosen }
  }

  async function submit(op: Cmd['op'], otherId: string) {
    const result = await write.submit({ op, body: bodyFor(otherId) })
    if (result === 'ok') {
      if (op === 'link') setAddId('')
      toast.success(t(op === 'link' ? 'locations.toast.linked' : 'locations.toast.unlinked'))
    }
  }

  /** The address names the selection: the unit or the location (and the mode when nothing is chosen yet). */
  function go(next: Mode, id: string) {
    write.clearError()
    setAddId('')
    setPending(null)
    setParams(id === '' ? (next === 'location' ? { mode: 'location' } : {}) : { [next]: id }, { replace: true })
  }
  /** A request to leave the record: it goes through the guard while the link form holds a choice. */
  function request(next: Mode, id: string) {
    if (next === mode && id === chosen) return
    if (dirty) setPending({ mode: next, id })
    else go(next, id)
  }

  const otherOf = (l: EntityRecord) => otherRows.find((r) => r.record_id === textOf(l, otherKey))
  const columns: DataTableColumn<EntityRecord>[] = [
    { key: 'code', label: t('locations.common.code'), mono: true, render: (l) => textOf(otherOf(l) ?? l, 'code') || dash },
    { key: 'name', label: t('locations.common.name'), render: (l) => labelOf(otherRows, textOf(l, otherKey), dash) },
    ...(mode === 'unit'
      ? [{ key: 'address', label: t('locations.common.address'), mono: true, render: (l: EntityRecord) => textOf(otherOf(l) ?? l, 'address') || dash }]
      : []),
    {
      key: 'actions',
      label: t('locations.common.actions'),
      render: (l) => (
        <Button variant="danger" size="sm" disabled={write.isPending} onClick={() => void submit('unlink', textOf(l, otherKey))}>
          {t('locations.common.unlink')}
        </Button>
      ),
    },
  ]
  const listColumns: DataTableColumn<EntityRecord>[] = [
    { key: 'code', label: t('locations.common.code'), mono: true, render: (r) => textOf(r, 'code') || dash },
    { key: 'name', label: t('locations.common.name'), render: (r) => textOf(r, 'name') || dash },
  ]

  const detail =
    chosen === '' ? null : (
      <div className="lf-card" key={`${mode}:${chosen}`} data-testid="links-panel">
        <div className="lf-card__body">
          <LocationsErrorAlert error={write.error} link />
          <FormSection title={t(mode === 'unit' ? 'locations.links.linkedLocations' : 'locations.links.linkedUnits')}>
            <DataTable columns={columns} data={linkRows} getRowId={(l) => l.record_id} emptyMessage={t('locations.links.nothingLinked')} />
          </FormSection>
          <FormSection>
            <FormRow>
              <LocationsPickerField
                name="add"
                label={t(mode === 'unit' ? 'locations.links.addLocation' : 'locations.links.addUnit')}
                width="l"
                value={addId}
                options={pickable}
                display={mode === 'unit' ? 'name' : 'codeName'}
                emptyState={{ text: t('locations.links.nothingToPick') }}
                onChange={setAddId}
              />
            </FormRow>
            <FormActions
              primary={
                <Button
                  variant="primary"
                  size="md"
                  loading={write.isPending}
                  disabled={write.isPending || addId === '' || !otherRows.some((r) => r.record_id === addId && isActive(r))}
                  onClick={() => void submit('link', addId)}
                  data-testid="link-add"
                >
                  {t('locations.common.link')}
                </Button>
              }
            />
          </FormSection>
        </div>
      </div>
    )

  return (
    <LocationsShell title={t('locations.links.title')} eyebrow={t('locations.links.eyebrow')} lede={t('locations.links.lede')} queries={[units, locations, links]}>
      <ListDetail
        screen="locations.links"
        listLabel={t('locations.links.listPane')}
        listDefault={45}
        listMin={320}
        detailOpen={detail !== null}
        onClose={() => request(mode, '')}
        escapeCloses={!dirty}
        empty={noPrerequisite ? <></> : <EmptyState title={t(mode === 'unit' ? 'locations.links.chooseUnitHint' : 'locations.links.chooseLocationHint')} />}
        tools={
          <Tabs
            aria-label={t('locations.links.modeLabel')}
            selected={mode}
            onChange={(id) => request(id as Mode, '')}
            items={[
              { id: 'unit', label: t('locations.links.modeUnit') },
              { id: 'location', label: t('locations.links.modeLocation') },
            ]}
          />
        }
        list={
          noPrerequisite ? (
            <EmptyState
              kind="prerequisite"
              title={t('locations.links.prereqTitle')}
              action={prerequisiteLinks.length > 0 ? <>{prerequisiteLinks}</> : undefined}
              data-testid="links-prerequisite"
            />
          ) : (
          <DataTable
            columns={listColumns}
            data={endRows}
            getRowId={(r) => r.record_id}
            selectedId={chosen === '' ? null : chosen}
            onRowClick={(r) => request(mode, r.record_id)}
            emptyMessage={t('locations.links.nothingToPick')}
          />
          )
        }
        detail={detail}
      />
      <Dialog
        open={pending !== null}
        title={t('locations.links.discardTitle')}
        confirmText={t('locations.links.discardConfirm')}
        cancelText={t('locations.common.cancel')}
        onConfirm={() => pending && go(pending.mode, pending.id)}
        onCancel={() => setPending(null)}
        testId="links-discard"
      >
        <p>{t('locations.links.discardText')}</p>
      </Dialog>
    </LocationsShell>
  )
}

/** `initialUnitId` shows the links of a department at first render (the screen harness uses it). */
export default function LocationLinksPage({ initialUnitId }: { initialUnitId?: string } = {}) {
  return (
    <LocationsIntlProvider>
      <LinksInner initialUnitId={initialUnitId} />
    </LocationsIntlProvider>
  )
}
