/** EmployeesPage — GH 3608 / REQ-670, style S2. Employees of the departments: the list (optionally of one unit) on the
 *  left, the record in the detail panel on the right (create, edit name and user link, retire); the transfer to a unit
 *  and position is a short single-answer dialog. The user picker searches the tenant's users on the server; without
 *  UsersGroupsRolesManage that call is refused and the picker degrades to a note. Styling only: the writes and their rules are unchanged. */
import { useRef, useState } from 'react'
import { Archive, ArrowRightLeft } from 'lucide-react'
import type { UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { P, useAccess } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { Dialog } from '@/components/ui/Dialog'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import type { TreeNode } from '@/components/ui/TreeView'
import { useKeptRecord } from '@/hooks/useKeptRecord'
import { useToast } from '@/hooks/useToast'
import type { EntityRecord } from '@/types/api'
import { orgApi, type EmployeeCreate, type EmployeeTransfer, type EmployeeUpdate } from './org.api'
import { OrgIntlProvider } from './OrgIntlProvider'
import {
  OrgErrorAlert,
  OrgSelectField,
  OrgTextField,
  OrgUnitFilter,
  fieldMarked,
  labelOf,
  useOrgErrorText,
  pickerEmptyState,
  pickerMissingHint,
  useOrgRequired,
  useOrgRows,
  useUserLoader,
  useUserSearch,
} from './OrgListShell'
import { OrgDetail, OrgEmptyList, OrgForm, OrgScreen, OrgStatus, OrgTree } from './OrgScreen'
import {
  EMPLOYEE,
  POSITION,
  UNIT,
  filterNodes,
  isActive,
  positionsOfUnit,
  reasonOf,
  recordOption,
  textOf,
  unitOptions,
  withCurrent,
} from './orgModel'
import { ORG_EMPLOYEES_WRITE, ORG_STRUCTURE_WRITE } from './orgPermissions'
import { useOrgWrite } from './useOrgWrite'

type Cmd =
  | { op: 'create'; body: EmployeeCreate }
  | { op: 'update'; id: string; body: EmployeeUpdate }
  | { op: 'transfer'; id: string; body: EmployeeTransfer }
  | { op: 'retire'; id: string }

function run(cmd: Cmd, key: string) {
  if (cmd.op === 'create') return orgApi.createEmployee(cmd.body, key)
  if (cmd.op === 'update') return orgApi.updateEmployee(cmd.id, cmd.body, key)
  if (cmd.op === 'transfer') return orgApi.transferEmployee(cmd.id, cmd.body, key)
  return orgApi.retireEmployee(cmd.id, key)
}

type Panel = { kind: 'new' } | { kind: 'record'; id: string } | null

interface EmployeeValues {
  code: string
  full_name: string
  org_unit_id: string
  position_id: string
  user_id: string
}

function EmployeesInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const canWrite = useAccess().can(ORG_EMPLOYEES_WRITE)
  // REQ-959: the empty pickers link to the screen that creates the missing record, and only for a
  // person who may create it: a department (OrgStructureWrite), a position (OrgEmployeesWrite) and
  // a user account (UsersGroupsRolesManage).
  const canCreateUnit = useAccess().can(ORG_STRUCTURE_WRITE)
  const canReadUsers = useAccess().can(P.UsersGroupsRolesManage)
  const [showRetired, setShowRetired] = useState(false)
  const [search, setSearch] = useState('')
  const [unitFilter, setUnitFilter] = useState('')
  const rows = useOrgRows(EMPLOYEE, showRetired, unitFilter)
  const units = useOrgRows(UNIT, true)
  const positions = useOrgRows(POSITION, true)
  const write = useOrgWrite<Cmd>(run)
  const transferErrorText = useOrgErrorText(write.error)
  const [panel, setPanel] = useState<Panel>(null)
  const [userLinked, setUserLinked] = useState(false)
  const [transferring, setTransferring] = useState<EntityRecord | null>(null)
  const [transferTo, setTransferTo] = useState({ org_unit_id: '', position_id: '' })
  const [retiring, setRetiring] = useState<EntityRecord | null>(null)

  const items = rows.data ?? []
  const unitRows = units.data ?? []
  const positionRows = positions.data ?? []
  const openId = panel?.kind === 'record' ? panel.id : null
  const selected = useKeptRecord(
    items.find((r) => r.record_id === openId),
    openId,
    write.isPending || reasonOf(write.error).status === 404,
  )
  const dash = t('org.common.dash')
  const nameOf = (r: EntityRecord) => textOf(r, 'full_name') || textOf(r, 'code')
  const nodes: TreeNode[] = items.map((r) => ({
    id: r.record_id,
    name: nameOf(r),
    code: textOf(r, 'code'),
    meta: labelOf(unitRows, textOf(r, 'org_unit_id'), dash),
    retired: !isActive(r),
  }))
  // The search filters the rows that are already in the browser (no server call).
  const shown = filterNodes(nodes, search)

  function openPanel(next: Panel) {
    write.clearError()
    setUserLinked(false)
    setPanel(next)
  }

  async function save(form: EmployeeValues) {
    const isNew = panel?.kind === 'new'
    setUserLinked(form.user_id !== '')
    const result = await write.submit(
      isNew || !selected
        ? {
            op: 'create',
            body: {
              code: form.code,
              full_name: form.full_name,
              org_unit_id: form.org_unit_id,
              ...(form.position_id !== '' ? { position_id: form.position_id } : {}),
              ...(form.user_id !== '' ? { user_id: form.user_id } : {}),
            },
          }
        : {
            op: 'update',
            id: selected.record_id,
            body: { full_name: form.full_name, user_id: form.user_id === '' ? null : form.user_id },
          },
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

  async function confirmTransfer() {
    if (!transferring) return
    setUserLinked(false)
    const result = await write.submit({
      op: 'transfer',
      id: transferring.record_id,
      body: {
        org_unit_id: transferTo.org_unit_id,
        position_id: transferTo.position_id === '' ? null : transferTo.position_id,
      },
    })
    if (result !== 'error') setTransferring(null)
    if (result === 'ok') toast.success(t('org.employees.transferred'))
  }

  async function confirmRetire() {
    if (!retiring) return
    const target = retiring
    setRetiring(null)
    setUserLinked(false)
    const result = await write.submit({ op: 'retire', id: target.record_id })
    if (result === 'ok') {
      toast.success(t('org.common.retiredDone'))
      setPanel(null)
    }
  }

  const createLabel = t('org.employees.create')
  const activeSelected = selected !== undefined && isActive(selected)
  const pathOf = (r: EntityRecord) => {
    const unit = labelOf(unitRows, textOf(r, 'org_unit_id'), dash)
    const position = textOf(r, 'position_id')
    return position === '' ? unit : `${unit} / ${labelOf(positionRows, position, dash)}`
  }
  const detail =
    panel?.kind === 'new' || selected ? (
      <OrgDetail
        title={selected ? nameOf(selected) : t('org.employees.new')}
        path={selected ? pathOf(selected) : undefined}
        status={selected ? <OrgStatus active={isActive(selected)} /> : undefined}
        actions={
          canWrite && selected && activeSelected ? (
            <>
              <Button
                variant="secondary"
                size="sm"
                icon={<ArrowRightLeft className="lf-icon" aria-hidden="true" />}
                onClick={() => {
                  write.clearError()
                  setTransferTo({ org_unit_id: textOf(selected, 'org_unit_id'), position_id: textOf(selected, 'position_id') })
                  setTransferring(selected)
                }}
                data-testid="org-transfer-open"
              >
                {t('org.employees.transfer')}
              </Button>
              <Button
                variant="danger"
                size="sm"
                icon={<Archive className="lf-icon" aria-hidden="true" />}
                onClick={() => setRetiring(selected)}
                data-testid="org-retire"
              >
                {t('org.common.retire')}
              </Button>
            </>
          ) : undefined
        }
        onClose={() => openPanel(null)}
      >
        <EmployeeForm
          key={selected?.record_id ?? 'new'}
          record={selected ?? null}
          readOnly={!canWrite || (selected !== undefined && !activeSelected)}
          units={unitRows}
          unitsList={units}
          positions={positionRows}
          positionsList={positions}
          presetUnit={unitFilter}
          canCreateUnit={canCreateUnit}
          canCreatePosition={canWrite}
          canReadUsers={canReadUsers}
          writeError={transferring === null ? write.error : null}
          userLinked={userLinked}
          saving={write.isPending}
          onSubmit={(f) => void save(f)}
          onCancel={() => openPanel(null)}
        />
      </OrgDetail>
    ) : null

  return (
    <OrgScreen
      title={t('org.employees.title')}
      lede={t('org.employees.lede')}
      createLabel={createLabel}
      screen="org.employees"
      canWrite={canWrite}
      onCreate={() => openPanel({ kind: 'new' })}
      queries={[rows, units, positions]}
      showRetired={showRetired}
      onShowRetired={setShowRetired}
      count={shown.length}
      detail={detail}
      escapeCloses={retiring === null && transferring === null}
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
              title={t('org.employees.empty')}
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
              label={t('org.employees.title')}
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
      <Dialog
        open={transferring !== null}
        title={transferring ? t('org.employees.transferTitle', { name: nameOf(transferring) }) : ''}
        confirmText={t('org.employees.transfer')}
        cancelText={t('org.common.cancel')}
        onConfirm={() => void confirmTransfer()}
        onCancel={() => setTransferring(null)}
        isLoading={write.isPending}
        error={
          transferring !== null && write.error
            ? t(transferErrorText, { fields: (reasonOf(write.error).fields ?? []).join(', ') })
            : null
        }
        testId="org-transfer"
      >
        {transferring !== null && (
          <FormSection>
            <OrgSelectField
              name="transfer_unit"
              label={t('org.employees.unit')}
              value={transferTo.org_unit_id}
              options={unitOptions(withCurrent(unitRows.filter(isActive), unitRows, transferTo.org_unit_id), unitRows)}
              display="codeName"
              required
              invalid={fieldMarked(write.error, 'org_unit_id')}
              onChange={(v) => setTransferTo({ org_unit_id: v, position_id: '' })}
            />
            <OrgSelectField
              name="transfer_position"
              label={t('org.employees.position')}
              value={transferTo.position_id}
              options={withCurrent(
                positionsOfUnit(positionRows, transferTo.org_unit_id),
                positionRows,
                transferTo.position_id,
              ).map(recordOption)}
              emptyChoice={t('org.employees.noPosition')}
              disabled={transferTo.org_unit_id === ''}
              hint={transferTo.org_unit_id === '' ? t('org.employees.chooseUnitFirst') : undefined}
              invalid={fieldMarked(write.error, 'position_id')}
              onChange={(v) => setTransferTo({ ...transferTo, position_id: v })}
            />
          </FormSection>
        )}
      </Dialog>
      <ConfirmDialog
        open={retiring !== null}
        title={t('org.common.retireTitle')}
        body={t('org.common.retireBody', { name: retiring ? nameOf(retiring) : '' })}
        confirmText={t('org.common.retire')}
        cancelText={t('org.common.cancel')}
        confirmVariant="danger"
        onConfirm={() => void confirmRetire()}
        onCancel={() => setRetiring(null)}
      />
    </OrgScreen>
  )
}

function EmployeeForm(props: {
  record: EntityRecord | null
  readOnly: boolean
  units: EntityRecord[]
  /** The query the units come from: its state decides whether the empty state is drawn. */
  unitsList: UseQueryResult<EntityRecord[]>
  positions: EntityRecord[]
  /** The query the positions come from: its state decides whether the empty state is drawn. */
  positionsList: UseQueryResult<EntityRecord[]>
  presetUnit: string
  /** The person may create a department: the empty picker links to the screen that creates it. */
  canCreateUnit: boolean
  /** The person may create a position: the empty picker links to the screen that creates it. */
  canCreatePosition: boolean
  /** The person may read the users: the empty picker links to the screen of the users. */
  canReadUsers: boolean
  writeError: unknown
  userLinked: boolean
  saving: boolean
  onSubmit: (form: EmployeeValues) => void
  onCancel: () => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const dash = t('org.common.dash')
  const r = props.record
  const initial: EmployeeValues = {
    code: r ? textOf(r, 'code') : '',
    full_name: r ? textOf(r, 'full_name') : '',
    org_unit_id: r ? textOf(r, 'org_unit_id') : props.presetUnit,
    position_id: r ? textOf(r, 'position_id') : '',
    user_id: r ? textOf(r, 'user_id') : '',
  }
  const [form, setForm] = useState(initial)
  const users = useUserSearch(!props.readOnly)
  // A refused read cannot be mended by a Retry: the picker then offers no search, and the note says why.
  const usersRefused = (users.error as { status?: number } | null)?.status === 403
  const loadUsers = useUserLoader(form.user_id, t('org.employees.noUser'))
  const isNew = r === null
  const formRef = useRef<HTMLFormElement>(null)
  // REQ-961: the fields the form declares and the rule of the required ones. The server refuses an
  // employee without a code, a full name and a department (lib/letflow/modules/org/people.ex::create_employee);
  // the position and the user account are optional.
  const rule = useOrgRequired(
    [
      { name: 'code', label: t('org.employees.personnelNumber'), required: true },
      { name: 'full_name', label: t('org.employees.fullName'), required: true },
      { name: 'org_unit_id', label: t('org.employees.unit'), required: true },
      { name: 'position_id', label: t('org.employees.position'), required: false },
      { name: 'user_id', label: t('org.employees.user'), required: false },
    ],
    { code: form.code, full_name: form.full_name, org_unit_id: form.org_unit_id, position_id: form.position_id, user_id: form.user_id },
    formRef,
  )

  // The Save is never inert (REQ-961): a press on a form whose required field is empty writes nothing and
  // moves the focus to the first wrong field.
  function submit() {
    if (!rule.check()) return
    props.onSubmit(form)
  }
  // REQ-959: an employee needs a department. While it is missing the Save is blocked, and the field
  // says why: the empty picker (nothing to choose) or the hint (something to choose, none picked).
  // The position and the user account are optional: they block nothing.
  const unitOptionsOf = unitOptions(props.units.filter(isActive), props.units)
  // The department the form holds: one the picker can offer. The filter may name a retired unit, and a
  // retired unit is not among the options: the picker shows the placeholder, so nothing is chosen.
  const unitAvailable = unitOptionsOf.some((o) => o.value === form.org_unit_id)
  const unitListReady = !props.unitsList.isPending && props.unitsList.error === null
  const chosenUnit = unitAvailable ? form.org_unit_id : ''
  // The Save is blocked while no live department is held. A unit that the list has not answered yet is
  // kept: the preset may be a live one, so it is not dropped before the list is ready.
  const missingUnit = isNew && !props.readOnly && (form.org_unit_id === '' || (unitListReady && !unitAvailable))
  const positionOptions = positionsOfUnit(props.positions, chosenUnit).map(recordOption)
  // The empty state of a picker is drawn only when its list is loaded and holds nothing to choose.
  // A list that loads, or that failed, is not an empty list: the unit field says so in its own hint
  // (the rule the stock document form states); the position and user pickers draw nothing then.
  const unitEmpty = pickerEmptyState({
    list: props.unitsList,
    optionCount: unitOptionsOf.length,
    text: t('org.employees.pickerUnitMissing'),
    reason: t('org.employees.pickerUnitReason'),
    to: props.canCreateUnit ? '/admin/org/units' : undefined,
    label: t('org.employees.pickerUnitLink'),
  })
  const unitHint = missingUnit
    ? pickerMissingHint({
        list: props.unitsList,
        optionCount: unitOptionsOf.length,
        loading: t('org.common.loading'),
        failed: t('org.common.loadError'),
        missing: t('org.employees.refMissing'),
      })
    : undefined
  // The position picker says what is missing only about a unit that is chosen: without one there is
  // nothing to say about the positions of a unit nobody picked.
  const positionEmpty =
    chosenUnit === ''
      ? undefined
      : pickerEmptyState({
          list: props.positionsList,
          optionCount: positionOptions.length,
          text: t('org.employees.pickerPositionMissing'),
          reason: t('org.employees.pickerPositionReason'),
          to: props.canCreatePosition ? '/admin/org/positions' : undefined,
          label: t('org.employees.pickerPositionLink'),
        })
  // The link to the users is drawn only for a person who may read them; without the atom the note of
  // the refused list stays (org.employees.usersUnavailable). The state is about the users of the tenant
  // (the first page, no search), and the picker draws it only while nothing is typed.
  const userEmpty = props.canReadUsers
    ? pickerEmptyState({
        list: users,
        optionCount: users.data?.length ?? 0,
        text: t('org.employees.pickerUserMissing'),
        reason: t('org.employees.pickerUserReason'),
        to: '/admin/users',
        label: t('org.employees.pickerUserLink'),
      })
    : undefined
  return (
    <OrgForm
      label={t(isNew ? 'org.common.create' : 'org.common.edit')}
      error={<OrgErrorAlert error={props.writeError} userLinked={props.userLinked} create={isNew} />}
      readOnly={props.readOnly}
      saveDisabled={missingUnit}
      rule={rule}
      formRef={formRef}
      dirty={(Object.keys(initial) as (keyof EmployeeValues)[]).some((k) => form[k] !== initial[k])}
      saving={props.saving}
      onSubmit={submit}
      onCancel={props.onCancel}
    >
      <FormSection>
        <FormRow>
          <OrgTextField
            name="code"
            label={t('org.employees.personnelNumber')}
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
            name="full_name"
            label={t('org.employees.fullName')}
            value={form.full_name}
            readOnly={props.readOnly}
            width="m"
            rule={rule}
            invalid={fieldMarked(props.writeError, 'full_name')}
            onChange={(v) => setForm({ ...form, full_name: v })}
          />
        </FormRow>
        <FormRow>
          {isNew ? (
            <>
              <OrgSelectField
                name="org_unit_id"
                label={t('org.employees.unit')}
                value={form.org_unit_id}
                options={unitOptionsOf}
                display="codeName"
                disabled={props.readOnly}
                width="m"
                rule={rule}
                invalid={fieldMarked(props.writeError, 'org_unit_id')}
                hint={unitHint}
                emptyState={unitEmpty}
                onChange={(v) => setForm({ ...form, org_unit_id: v, position_id: '' })}
              />
              <OrgSelectField
                name="position_id"
                label={t('org.employees.position')}
                value={form.position_id}
                options={positionOptions}
                emptyChoice={t('org.employees.noPosition')}
                disabled={props.readOnly || chosenUnit === ''}
                hint={!props.readOnly && chosenUnit === '' ? t('org.employees.chooseUnitFirst') : undefined}
                width="m"
                rule={rule}
                invalid={fieldMarked(props.writeError, 'position_id')}
                emptyState={positionEmpty}
                onChange={(v) => setForm({ ...form, position_id: v })}
              />
            </>
          ) : (
            <>
              <OrgTextField
                name="org_unit_id"
                label={t('org.employees.unit')}
                value={labelOf(props.units, form.org_unit_id, dash)}
                readOnly
                width="m"
                rule={rule}
                onChange={() => undefined}
              />
              <OrgTextField
                name="position_id"
                label={t('org.employees.position')}
                value={labelOf(props.positions, form.position_id, dash)}
                readOnly
                width="m"
                rule={rule}
                onChange={() => undefined}
              />
            </>
          )}
        </FormRow>
        {!props.readOnly && (
          <FormRow>
            <OrgSelectField
              name="user_id"
              label={t('org.employees.user')}
              value={form.user_id}
              // Without the right to read the users there is nothing to search: only the empty choice.
              options={usersRefused ? [] : undefined}
              loadOptions={usersRefused ? undefined : loadUsers}
              emptyChoice={t('org.employees.noUser')}
              width="m"
              rule={rule}
              invalid={fieldMarked(props.writeError, 'user_id')}
              emptyState={usersRefused ? undefined : userEmpty}
              onChange={(v) => setForm({ ...form, user_id: v })}
            />
          </FormRow>
        )}
        {!props.readOnly && usersRefused && (
          <p className="lf-hint" role="status">
            {t('org.employees.usersUnavailable')}
          </p>
        )}
        {!props.readOnly && form.user_id !== '' && (
          <div className="lf-btn-row">
            <Button variant="secondary" size="sm" onClick={() => setForm({ ...form, user_id: '' })} data-testid="org-remove-user">
              {t('org.employees.removeUser')}
            </Button>
          </div>
        )}
      </FormSection>
    </OrgForm>
  )
}

export default function EmployeesPage() {
  return (
    <OrgIntlProvider>
      <EmployeesInner />
    </OrgIntlProvider>
  )
}
