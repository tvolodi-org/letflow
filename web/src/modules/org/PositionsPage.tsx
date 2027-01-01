/** PositionsPage — GH 3608 / REQ-670, style S2. Positions of the departments: the list (optionally of one unit) on the
 *  left, the record in the detail panel on the right (create, edit the name, retire). Code and unit are fixed after
 *  creation. Styling only: the writes and their rules are unchanged. */
import { useRef, useState } from 'react'
import { Archive } from 'lucide-react'
import type { UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import type { RefPickerOption } from '@/components/ui/RefPicker'
import type { TreeNode } from '@/components/ui/TreeView'
import { useKeptRecord } from '@/hooks/useKeptRecord'
import { useToast } from '@/hooks/useToast'
import type { EntityRecord } from '@/types/api'
import { orgApi, type PositionCreate, type PositionExtras, type PositionUpdate } from './org.api'
import { OrgIntlProvider } from './OrgIntlProvider'
import {
  OrgErrorAlert,
  OrgSelectField,
  OrgTextField,
  OrgUnitFilter,
  fieldMarked,
  labelOf,
  pickerEmptyState,
  pickerMissingHint,
  useOrgRequired,
  useOrgRows,
} from './OrgListShell'
import { OrgDetail, OrgEmptyList, OrgForm, OrgScreen, OrgStatus, OrgTree } from './OrgScreen'
import { POSITION, UNIT, filterNodes, isActive, textOf, unitOptions, reasonOf } from './orgModel'
import { ORG_EMPLOYEES_WRITE, ORG_STRUCTURE_WRITE } from './orgPermissions'
import { useOrgWrite } from './useOrgWrite'

type Cmd =
  | { op: 'create'; body: PositionCreate }
  | { op: 'update'; id: string; body: PositionUpdate }
  | { op: 'retire'; id: string }

/** The length of the name of a position, in characters (the server's rule:
 *  lib/letflow/modules/org/people.ex::@position_name_max). The input carries it and the error of the
 *  field names it, so the error says what is allowed (T-5435) and the limit is declared once. */
const POSITION_NAME_MAX = 200

function run(cmd: Cmd, key: string) {
  if (cmd.op === 'create') return orgApi.createPosition(cmd.body, key)
  if (cmd.op === 'update') return orgApi.updatePosition(cmd.id, cmd.body, key)
  return orgApi.retirePosition(cmd.id, key)
}

interface PositionValues {
  code: string
  name: string
  name_kk: string
  name_ru: string
  materially_liable: boolean
  org_unit_id: string
}

/** The keys of the optional facts that differ from what the form opened with: a key the user did not
 *  touch is not sent, so a company that has not upgraded the module can still save a position. */
function changedExtras(form: PositionValues, before: PositionValues): PositionExtras {
  const out: PositionExtras = {}
  if (form.name_kk !== before.name_kk) out.name_kk = form.name_kk
  if (form.name_ru !== before.name_ru) out.name_ru = form.name_ru
  if (form.materially_liable !== before.materially_liable) out.materially_liable = form.materially_liable
  return out
}

function valuesOf(record: EntityRecord | null, presetUnit: string): PositionValues {
  return {
    code: record ? textOf(record, 'code') : '',
    name: record ? textOf(record, 'name') : '',
    name_kk: record ? textOf(record, 'name_kk') : '',
    name_ru: record ? textOf(record, 'name_ru') : '',
    materially_liable: record?.field_values['materially_liable'] === true,
    org_unit_id: record ? textOf(record, 'org_unit_id') : presetUnit,
  }
}

type Panel = { kind: 'new' } | { kind: 'record'; id: string } | null

function PositionsInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const canWrite = useAccess().can(ORG_EMPLOYEES_WRITE)
  // REQ-959: the empty picker of the unit links to the screen that creates it, and only for a
  // person who may create a department (OrgStructureWrite).
  const canCreateUnit = useAccess().can(ORG_STRUCTURE_WRITE)
  const [showRetired, setShowRetired] = useState(false)
  const [search, setSearch] = useState('')
  const [unitFilter, setUnitFilter] = useState('')
  const rows = useOrgRows(POSITION, showRetired, unitFilter)
  const units = useOrgRows(UNIT, true)
  const write = useOrgWrite<Cmd>(run)
  const [panel, setPanel] = useState<Panel>(null)
  const [retiring, setRetiring] = useState<EntityRecord | null>(null)

  const items = rows.data ?? []
  const unitRows = units.data ?? []
  const openId = panel?.kind === 'record' ? panel.id : null
  const selected = useKeptRecord(
    items.find((r) => r.record_id === openId),
    openId,
    write.isPending || reasonOf(write.error).status === 404,
  )
  const dash = t('org.common.dash')
  const nodes: TreeNode[] = items.map((r) => ({
    id: r.record_id,
    name: textOf(r, 'name') || textOf(r, 'code'),
    code: textOf(r, 'code'),
    meta: labelOf(unitRows, textOf(r, 'org_unit_id'), dash),
    retired: !isActive(r),
  }))
  // The search filters the rows that are already in the browser (no server call).
  const shown = filterNodes(nodes, search)

  function openPanel(next: Panel) {
    write.clearError()
    setPanel(next)
  }

  async function save(form: PositionValues) {
    const isNew = panel?.kind === 'new'
    const extras = changedExtras(form, valuesOf(isNew ? null : (selected ?? null), ''))
    const result = await write.submit(
      isNew || !selected
        ? { op: 'create', body: { code: form.code, name: form.name, org_unit_id: form.org_unit_id, ...extras } }
        : { op: 'update', id: selected.record_id, body: { name: form.name, ...extras } },
    )
    if (result === 'ok') {
      toast.success(t(isNew ? 'org.common.created' : 'org.common.saved'))
      // T-1946: create selects the new record (its detail opens); edit keeps the same record selected
      if (isNew) {
        const id = write.lastId()
        setPanel(id ? { kind: 'record', id } : null)
      }
    }
  }

  async function confirmRetire() {
    if (!retiring) return
    const target = retiring
    setRetiring(null)
    const result = await write.submit({ op: 'retire', id: target.record_id })
    if (result === 'ok') {
      toast.success(t('org.common.retiredDone'))
      setPanel(null)
    }
  }

  const createLabel = t('org.positions.create')
  const detail =
    panel?.kind === 'new' || selected ? (
      <OrgDetail
        title={selected ? textOf(selected, 'name') || textOf(selected, 'code') : t('org.positions.new')}
        path={selected ? labelOf(unitRows, textOf(selected, 'org_unit_id'), dash) : undefined}
        status={selected ? <OrgStatus active={isActive(selected)} /> : undefined}
        actions={
          canWrite && selected && isActive(selected) ? (
            <Button
              variant="danger"
              size="sm"
              icon={<Archive className="lf-icon" aria-hidden="true" />}
              onClick={() => setRetiring(selected)}
              data-testid="org-retire"
            >
              {t('org.common.retire')}
            </Button>
          ) : undefined
        }
        onClose={() => openPanel(null)}
      >
        <PositionForm
          key={selected?.record_id ?? 'new'}
          record={selected ?? null}
          readOnly={!canWrite || (selected !== undefined && !isActive(selected))}
          units={unitOptions(unitRows.filter(isActive), unitRows)}
          unitsList={units}
          unitLabel={selected ? labelOf(unitRows, textOf(selected, 'org_unit_id'), dash) : ''}
          presetUnit={unitFilter}
          canCreateUnit={canCreateUnit}
          writeError={write.error}
          saving={write.isPending}
          onSubmit={(f) => void save(f)}
          onCancel={() => openPanel(null)}
        />
      </OrgDetail>
    ) : null

  return (
    <OrgScreen
      title={t('org.positions.title')}
      lede={t('org.positions.lede')}
      createLabel={createLabel}
      screen="org.positions"
      canWrite={canWrite}
      onCreate={() => openPanel({ kind: 'new' })}
      queries={[rows, units]}
      showRetired={showRetired}
      onShowRetired={setShowRetired}
      count={shown.length}
      detail={detail}
      escapeCloses={retiring === null}
      onClosePanel={() => openPanel(null)}
      defaultSelectId={shown[0]?.id ?? null}
      onDefaultSelect={(id) => openPanel({ kind: 'record', id })}
      search={search}
      onSearch={setSearch}
      master={
        <>
          <OrgUnitFilter value={unitFilter} onChange={setUnitFilter} options={unitOptions(unitRows)} />
          {shown.length === 0 ? (
            <OrgEmptyList
              title={t('org.positions.empty')}
              search={search}
              unit={unitFilter === '' ? undefined : { id: unitFilter, name: labelOf(unitRows, unitFilter, '') }}
              canWrite={canWrite}
              createLabel={createLabel}
              onCreate={() => openPanel({ kind: 'new' })}
              onClearSearch={() => setSearch('')}
              onClearUnit={() => setUnitFilter('')}
            />
          ) : (
            <OrgTree
              label={t('org.positions.title')}
              nodes={shown}
              selectedId={selected?.record_id ?? null}
              showRetired={showRetired}
              expandedIds={[]}
              onSelect={(id) => openPanel({ kind: 'record', id })}
              onToggle={() => undefined}
            />
          )}
        </>
      }
    >
      <ConfirmDialog
        open={retiring !== null}
        title={t('org.common.retireTitle')}
        body={t('org.common.retireBody', { name: retiring ? textOf(retiring, 'name') : '' })}
        confirmText={t('org.common.retire')}
        cancelText={t('org.common.cancel')}
        confirmVariant="danger"
        onConfirm={() => void confirmRetire()}
        onCancel={() => setRetiring(null)}
      />
    </OrgScreen>
  )
}

function PositionForm(props: {
  record: EntityRecord | null
  readOnly: boolean
  units: RefPickerOption[]
  /** The query the options come from: its state decides whether the empty state is drawn. */
  unitsList: UseQueryResult<EntityRecord[]>
  unitLabel: string
  presetUnit: string
  /** The person may create a department: the empty picker links to the screen that creates it. */
  canCreateUnit: boolean
  writeError: unknown
  saving: boolean
  onSubmit: (form: PositionValues) => void
  onCancel: () => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const initial = valuesOf(props.record, props.presetUnit)
  const [form, setForm] = useState(initial)
  const isNew = props.record === null
  const formRef = useRef<HTMLFormElement>(null)
  // REQ-961: the fields the form declares and the rule of the required ones. The server refuses a
  // position without a code, a name and a department (lib/letflow/modules/org/people.ex::create_position).
  const rule = useOrgRequired(
    [
      { name: 'code', label: t('org.common.code'), required: true },
      { name: 'name', label: t('org.common.name'), required: true, maxLength: POSITION_NAME_MAX },
      { name: 'org_unit_id', label: t('org.positions.unit'), required: true },
    ],
    { code: form.code, name: form.name, org_unit_id: form.org_unit_id },
    formRef,
  )

  // The Save is never inert (REQ-961): a press on a form whose required field holds no value writes
  // nothing and moves the focus to the first wrong field.
  function submit() {
    if (!rule.check()) return
    props.onSubmit(form)
  }

  // REQ-959: a position needs a department. While it is missing the Save is blocked, and the field
  // says why: the empty picker (nothing to choose) or the hint (something to choose, none picked).
  // The department the form holds is one the picker can offer: the filter may name a retired unit, and a
  // retired unit is not among the options, so the picker shows the placeholder and nothing is chosen.
  const unitAvailable = props.units.some((o) => o.value === form.org_unit_id)
  const unitListReady = !props.unitsList.isPending && props.unitsList.error === null
  // A unit that the list has not answered yet is kept: the preset may be a live one, so it is not
  // dropped before the list is ready.
  const missingUnit = isNew && !props.readOnly && (form.org_unit_id === '' || (unitListReady && !unitAvailable))
  // The empty state of the picker is drawn only when the list of the departments is loaded and holds
  // nothing to choose. A list that loads, or that failed, is not an empty list: the field says so in
  // its own hint (the rule the stock document form states).
  const unitEmpty = pickerEmptyState({
    list: props.unitsList,
    optionCount: props.units.length,
    text: t('org.positions.pickerUnitMissing'),
    reason: t('org.positions.pickerUnitReason'),
    to: props.canCreateUnit ? '/admin/org/units' : undefined,
    label: t('org.positions.pickerUnitLink'),
  })
  const unitHint = missingUnit
    ? pickerMissingHint({
        list: props.unitsList,
        optionCount: props.units.length,
        loading: t('org.common.loading'),
        failed: t('org.common.loadError'),
        missing: t('org.positions.refMissing'),
      })
    : undefined
  return (
    <OrgForm
      label={t(isNew ? 'org.common.create' : 'org.common.edit')}
      error={<OrgErrorAlert error={props.writeError} create={isNew} />}
      readOnly={props.readOnly}
      saveDisabled={missingUnit}
      rule={rule}
      formRef={formRef}
      dirty={
        form.code !== initial.code ||
        form.name !== initial.name ||
        form.org_unit_id !== initial.org_unit_id ||
        Object.keys(changedExtras(form, initial)).length > 0
      }
      saving={props.saving}
      onSubmit={submit}
      onCancel={props.onCancel}
    >
      <FormSection>
        <FormRow>
          <OrgTextField
            name="code"
            label={t('org.common.code')}
            value={form.code}
            readOnly={!isNew || props.readOnly}
            mono
            width="s"
            permanent
            rule={rule}
            invalid={fieldMarked(props.writeError, 'code')}
            onChange={(v) => setForm({ ...form, code: v })}
          />
          <OrgTextField
            name="name"
            label={t('org.common.name')}
            value={form.name}
            readOnly={props.readOnly}
            width="m"
            maxLength={POSITION_NAME_MAX}
            rule={rule}
            invalid={fieldMarked(props.writeError, 'name')}
            onChange={(v) => setForm({ ...form, name: v })}
          />
        </FormRow>
        <FormRow>
          <OrgTextField
            name="name_kk"
            label={t('org.positions.nameKk')}
            hint={t('org.positions.namesHint')}
            value={form.name_kk}
            readOnly={props.readOnly}
            width="m"
            maxLength={POSITION_NAME_MAX}
            invalid={fieldMarked(props.writeError, 'name_kk')}
            onChange={(v) => setForm({ ...form, name_kk: v })}
          />
          <OrgTextField
            name="name_ru"
            label={t('org.positions.nameRu')}
            hint={t('org.positions.namesHint')}
            value={form.name_ru}
            readOnly={props.readOnly}
            width="m"
            maxLength={POSITION_NAME_MAX}
            invalid={fieldMarked(props.writeError, 'name_ru')}
            onChange={(v) => setForm({ ...form, name_ru: v })}
          />
        </FormRow>
        <FormRow>
          <Checkbox
            name="materially_liable"
            label={t('org.positions.materiallyLiable')}
            checked={form.materially_liable}
            disabled={props.readOnly}
            data-testid="org-field-materially_liable"
            onChange={(v) => setForm({ ...form, materially_liable: v })}
          />
        </FormRow>
        <FormRow>
          {isNew ? (
            <OrgSelectField
              name="org_unit_id"
              label={t('org.positions.unit')}
              value={form.org_unit_id}
              options={props.units}
              display="codeName"
              permanent
              disabled={props.readOnly}
              width="m"
              rule={rule}
              invalid={fieldMarked(props.writeError, 'org_unit_id')}
              hint={unitHint}
              emptyState={unitEmpty}
              onChange={(v) => setForm({ ...form, org_unit_id: v })}
            />
          ) : (
            <OrgTextField
              name="org_unit_id"
              label={t('org.positions.unit')}
              value={props.unitLabel}
              readOnly
              permanent
              width="m"
              rule={rule}
              onChange={() => undefined}
            />
          )}
        </FormRow>
      </FormSection>
    </OrgForm>
  )
}

export default function PositionsPage() {
  return (
    <OrgIntlProvider>
      <PositionsInner />
    </OrgIntlProvider>
  )
}
