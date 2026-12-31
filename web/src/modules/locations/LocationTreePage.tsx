/** LocationTreePage — GH 3607 / REQ-671, restyled by T-1172 (style S3), migrated to ListDetail by T-1890 (slice 4).
 *  The location tree on the left, the chosen record on the right (ListDetail kind=tree; owner rule 2026-11-03:
 *  viewing and editing one record happens in the detail panel, not in a modal). Create (root or child, free or
 *  composed address), edit, move, retire. The tree is built here from the loaded nodes (`parent_id`). With the
 *  retired switch off only active rows are loaded, so an active child of a retired parent shows as a root; the
 *  move picker is built from the loaded active rows and the server's cycle answer stays the authority. Move and
 *  retire are short single-answer actions, so they are dialogs. */
import { RecordCodes } from "@/components/record-codes/RecordCodes"
import { useCodesAvailable, useRecordCodes } from "@/hooks/useRecordCodes"
import { DetailTabs } from "@/components/ui/listDetail/DetailTabs"
import { Fragment, useMemo, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { Plus, X } from 'lucide-react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox, Radio } from '@/components/ui/Checkbox'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { Dialog } from '@/components/ui/Dialog'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { Field } from '@/components/ui/Field'
import { FormErrorSummary } from '@/components/ui/FormErrorSummary'
import { fieldErrorText, useFormRequired } from '@/components/ui/formRequired'
import { useFormMessages, useSummaryTitle } from '@/components/ui/formMessages'
import { ModuleNotInstalledBanner } from '@/components/ui/ModuleNotInstalledBanner'
import { FormActions, FormRow, FormSection } from '@/components/ui/FormSection'
import { ListDetail, useListSelection } from '@/components/ui/listDetail'
import { Select } from '@/components/ui/Select'
import { StatusPill } from '@/components/ui/StatusPill'
import { TreeView } from '@/components/ui/TreeView'
import { useKeptRecord } from '@/hooks/useKeptRecord'
import { COMPANY_TIME_ZONE, formatDateTimeInZone } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useToast } from '@/hooks/useToast'
import type { EntityRecord } from '@/types/api'
import { ACTIVE_TRUE, DELETED_FALSE, locationsApi, type FrozenLocation, type NodeCreate, type NodeUpdate } from './locations.api'
import { LocationsIntlProvider } from './LocationsIntlProvider'
import { LocationsPickerField, LocationsShell, fieldMarked, useErrorText, useFrozenLocations, useLocationRows } from './LocationsShell'
import {
  LOCATION_NODE,
  LOCATION_TYPES,
  freezesByPlace,
  isActive,
  kindSuggestions,
  moveTargetOptions,
  pathOf,
  placeOptions,
  reasonOf,
  soonestFreeze,
  textOf,
  toTreeNodes,
} from './locationsModel'
import { useLocationsWrite, type LocationsWriteResult } from './useLocationsWrite'

type Cmd =
  | { op: 'create'; body: NodeCreate }
  | { op: 'update'; id: string; body: NodeUpdate }
  | { op: 'move'; id: string; parentId: string | null }
  | { op: 'retire'; id: string }

function run(cmd: Cmd, key: string) {
  if (cmd.op === 'create') return locationsApi.createNode(cmd.body, key)
  if (cmd.op === 'update') return locationsApi.updateNode(cmd.id, cmd.body, key)
  if (cmd.op === 'move') return locationsApi.moveNode(cmd.id, cmd.parentId, key)
  return locationsApi.retireNode(cmd.id, key)
}

interface Form {
  code: string
  name: string
  node_kind: string
  segment: string
  mode: 'free' | 'compose'
  address: string
  location_type: string
  parent_id: string
}
const EMPTY: Form = { code: '', name: '', node_kind: '', segment: '', mode: 'free', address: '', location_type: '', parent_id: '' }

/** The message id of the label of every field of the form. The error of a field names it (REQ-961). */
const FIELD_LABELS: Record<string, string> = {
  code: 'locations.common.code',
  name: 'locations.common.name',
  node_kind: 'locations.common.kind',
  segment: 'locations.common.segment',
  parent_id: 'locations.common.parent',
  location_type: 'locations.common.locationType',
  address: 'locations.common.address',
}

function formOf(record: EntityRecord | null, parent: string): Form {
  if (record === null) return { ...EMPTY, parent_id: parent }
  return {
    code: textOf(record, 'code'),
    name: textOf(record, 'name'),
    node_kind: textOf(record, 'node_kind'),
    segment: textOf(record, 'segment'),
    mode: 'free',
    address: textOf(record, 'address'),
    location_type: textOf(record, 'location_type'),
    parent_id: textOf(record, 'parent_id'),
  }
}

type Write = ReturnType<typeof useLocationsWrite<Cmd>>

/** The create / edit form of the detail panel. Keyed by the record, so a new selection starts from its values. */
function NodeForm(props: {
  record: EntityRecord | null
  parent: string
  nodes: EntityRecord[]
  write: Write
  onDone: (result: LocationsWriteResult) => void
  onCancel: () => void
}) {
  const { record, nodes, write } = props
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const [form, setForm] = useState<Form>(() => formOf(record, props.parent))
  const initial = formOf(record, props.parent)
  const dirty = JSON.stringify(form) !== JSON.stringify(initial)
  const isNew = record === null
  const kinds = kindSuggestions(nodes)
  const locale = useUiLocale()
  const msgs = useFormMessages(locale)
  const formRef = useRef<HTMLFormElement>(null)
  // REQ-961: the fields the form declares and the rule of the required ones. The server refuses a node
  // without a kind, a code and a name (lib/letflow/modules/locations/tree.ex::check_required); the parent,
  // the segment, the type and the address are optional, so the form holds more optional fields than
  // required ones and no field of it carries the word 'optional'.
  const rule = useFormRequired(
    [
      { name: 'code', label: t('locations.common.code'), required: true },
      { name: 'name', label: t('locations.common.name'), required: true },
      { name: 'node_kind', label: t('locations.common.kind'), required: true },
      { name: 'parent_id', label: t('locations.common.parent'), required: false },
      { name: 'location_type', label: t('locations.common.locationType'), required: false },
      { name: 'segment', label: t('locations.common.segment'), required: false },
      { name: 'address', label: t('locations.common.address'), required: false },
    ],
    {
      code: form.code,
      name: form.name,
      node_kind: form.node_kind,
      parent_id: form.parent_id,
      location_type: form.location_type,
      segment: form.segment,
      address: form.address,
    },
    formRef,
  )
  const summaryTitle = useSummaryTitle(rule.missing.length, locale)
  // The error of a field names the field and the reason of that field (REQ-961).
  const invalid = (name: string) =>
    fieldMarked(write.error, name)
      ? fieldErrorText(t(FIELD_LABELS[name] ?? ''), t('locations.common.fieldInvalid'))
      : undefined
  const errorOf = (name: string) => rule.errorFor(name) ?? invalid(name)

  async function save() {
    // The Save is never inert (REQ-961): a press on a form whose required field is empty writes nothing;
    // the focus moves to the first wrong field and the summary is drawn.
    if (!rule.check()) return
    const result = await write.submit(
      record === null
        ? {
            op: 'create',
            body: {
              code: form.code,
              name: form.name,
              node_kind: form.node_kind,
              ...(form.parent_id !== '' ? { parent_id: form.parent_id } : {}),
              ...(form.segment.trim() !== '' ? { segment: form.segment } : {}),
              ...(form.location_type !== '' ? { location_type: form.location_type } : {}),
              ...(form.mode === 'compose'
                ? { address_pattern: 'segments' as const }
                : form.address.trim() !== ''
                  ? { address: form.address }
                  : {}),
            },
          }
        : {
            op: 'update',
            id: record.record_id,
            body: {
              name: form.name,
              node_kind: form.node_kind,
              segment: form.segment === '' ? null : form.segment,
              address: form.address === '' ? null : form.address,
              location_type: form.location_type === '' ? null : form.location_type,
            },
          },
    )
    props.onDone(result)
  }

  return (
    <form
      className="lf-form"
      aria-label={isNew ? t('locations.tree.createTitle') : form.name || form.code}
      ref={formRef}
      onSubmit={(e) => {
        e.preventDefault()
        void save()
      }}
    >
      {rule.attempted && rule.count > 5 && (
        <FormErrorSummary
          title={summaryTitle}
          errors={rule.missing.map((f) => ({ name: f.name, text: fieldErrorText(f.label, msgs.requiredReason) }))}
          formRef={formRef}
        />
      )}
      <FormSection>
        <FormRow>
          <Field label={t('locations.common.code')} width="s" mono readOnly={!isNew} permanent required error={errorOf('code')}>
            <input name="code" value={form.code} onChange={(e) => setForm({ ...form, code: e.target.value })} />
          </Field>
          <Field label={t('locations.common.name')} width="m" required error={errorOf('name')}>
            <input name="name" value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
          </Field>
        </FormRow>
        <FormRow>
          <Field label={t('locations.common.kind')} width="m" required error={errorOf('node_kind')}>
            <input name="node_kind" list="locations-kinds" value={form.node_kind} onChange={(e) => setForm({ ...form, node_kind: e.target.value })} />
          </Field>
          <datalist id="locations-kinds">
            {kinds.map((k) => (
              <option key={k} value={k} />
            ))}
          </datalist>
          <Field label={t('locations.common.segment')} width="s" mono error={errorOf('segment')}>
            <input name="segment" value={form.segment} onChange={(e) => setForm({ ...form, segment: e.target.value })} />
          </Field>
        </FormRow>
      </FormSection>
      <FormSection title={t('locations.tree.sectionPlace')}>
        {isNew && (
          <FormRow>
            <LocationsPickerField
              name="parent_id"
              label={t('locations.common.parent')}
              width="l"
              value={form.parent_id}
              options={placeOptions(nodes)}
              emptyChoice={t('locations.tree.noParent')}
              error={errorOf('parent_id')}
              emptyState={{ text: t('locations.tree.emptyTitle'), reason: t('locations.tree.emptyText') }}
              onChange={(v) => setForm({ ...form, parent_id: v })}
            />
          </FormRow>
        )}
        <FormRow>
          <Select
            label={t('locations.common.locationType')}
            width="m"
            name="location_type"
            value={form.location_type}
            options={LOCATION_TYPES.map((v) => ({ value: v, label: t(`locations.type.${v}`) }))}
            placeholder={t('locations.tree.noType')}
            error={errorOf('location_type')}
            onChange={(v) => setForm({ ...form, location_type: v })}
          />
        </FormRow>
      </FormSection>
      <FormSection title={t('locations.tree.addressMode')}>
        {isNew && (
          <div className="lf-btn-row">
            <Radio name="address_mode" label={t('locations.tree.addressFree')} checked={form.mode === 'free'} onChange={() => setForm({ ...form, mode: 'free' })} />
            <Radio name="address_mode" label={t('locations.tree.addressCompose')} checked={form.mode === 'compose'} onChange={() => setForm({ ...form, mode: 'compose' })} />
          </div>
        )}
        {(!isNew || form.mode === 'free') && (
          <FormRow>
            <Field label={t('locations.common.address')} width="l" mono error={errorOf('address')}>
              <input name="address" value={form.address} onChange={(e) => setForm({ ...form, address: e.target.value })} />
            </Field>
          </FormRow>
        )}
      </FormSection>
      <FormActions
        dirty={dirty}
        saving={write.isPending}
        primary={
          <Button variant="primary" size="md" type="submit" loading={write.isPending} disabled={write.isPending} data-testid="loc-save">
            {t('locations.common.save')}
          </Button>
        }
        secondary={
          <Button variant="ghost" size="md" onClick={props.onCancel}>
            {t('locations.common.cancel')}
          </Button>
        }
      />
    </form>
  )
}

/** The read-only facts of a retired location. */
function NodeFacts({ record, nodes }: { record: EntityRecord; nodes: EntityRecord[] }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const dash = t('locations.common.dash')
  const type = textOf(record, 'location_type')
  const parent = nodes.find((n) => n.record_id === textOf(record, 'parent_id'))
  const rows: [string, string, boolean][] = [
    [t('locations.common.code'), textOf(record, 'code'), true],
    [t('locations.common.kind'), textOf(record, 'node_kind'), false],
    [t('locations.common.segment'), textOf(record, 'segment'), true],
    [t('locations.common.address'), textOf(record, 'address'), true],
    [t('locations.common.locationType'), type === '' ? '' : t(`locations.type.${type}`), false],
    [t('locations.common.parent'), parent ? textOf(parent, 'name') || textOf(parent, 'code') : '', false],
  ]
  return (
    <dl className="lf-dl">
      {rows.map(([label, value, mono]) => (
        <Fragment key={label}>
          <dt>{label}</dt>
          <dd className={mono ? 'mono' : undefined}>{value === '' ? dash : value}</dd>
        </Fragment>
      ))}
    </dl>
  )
}

/** REQ-766: the Frozen mark of a place a count holds. The pill carries the word; the number of the count and the
 *  end time are in its accessible name and in its tooltip, not in the row: the tree is narrow and the detail
 *  says them in full. */
function FrozenPill({ freeze, time }: { freeze: FrozenLocation; time: string }) {
  const intl = useIntl()
  const label = intl.formatMessage({ id: 'locations.freeze.pillLabel' }, { number: freeze.count_number, time })
  return (
    <span title={label} data-testid="loc-frozen">
      <StatusPill tone="warning" glyph="triangle" data-testid="loc-frozen-pill">
        <span className="sr-only">{label}</span>
        <span aria-hidden="true">{intl.formatMessage({ id: 'locations.freeze.pill' })}</span>
      </StatusPill>
    </span>
  )
}

interface LocationProps { initialSelectedId?: string; initialTab?: "details" | "codes"; initialCodesDialog?: "new" | "pick" }

function LocationTreeInner({ initialSelectedId, initialTab, initialCodesDialog }: LocationProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const errorText = useErrorText()
  const [showRetired, setShowRetired] = useState(false)
  const rows = useLocationRows(LOCATION_NODE, showRetired ? 'all' : 'active', [
    DELETED_FALSE,
    ...(showRetired ? [] : [ACTIVE_TRUE]),
  ])
  const write = useLocationsWrite<Cmd>(run)
  const sel = useListSelection<{ parent: string }>(initialSelectedId ?? null)
  const { selectedId, creating } = sel
  const [collapsed, setCollapsed] = useState<ReadonlySet<string>>(new Set())
  const [moving, setMoving] = useState<EntityRecord | null>(null)
  const [moveTo, setMoveTo] = useState('')
  const [retiring, setRetiring] = useState<EntityRecord | null>(null)
  const codesAvailable = useCodesAvailable()
  const [tab, setTab] = useState<'details' | 'codes'>(initialTab ?? 'details')
  const [codesDialogOpen, setCodesDialogOpen] = useState(false)

  const nodes = rows.data ?? []
  // REQ-766: the places a stock count has frozen. Only the places the server lists are marked; a branch that
  // holds a frozen place is not marked itself, because it is not frozen.
  const locale = useUiLocale()
  const frozen = useFrozenLocations()
  const frozenByPlace = useMemo(() => freezesByPlace(frozen), [frozen])
  const freezeTime = (iso: string) => formatDateTimeInZone(iso, { timeZone: COMPANY_TIME_ZONE, locale })
  const treeNodes = toTreeNodes(nodes, 'parent_id', (record) => {
    const held = frozenByPlace.get(record.record_id)
    if (!held || held.length === 0) return undefined
    const soonest = soonestFreeze(held)
    return soonest ? <FrozenPill freeze={soonest} time={freezeTime(soonest.freeze_until)} /> : undefined
  })
  const expandable = new Set(nodes.map((n) => textOf(n, 'parent_id')).filter((p) => p !== ''))
  const expandedIds = [...expandable].filter((id) => !collapsed.has(id))
  const selected =
    useKeptRecord(
      nodes.find((n) => n.record_id === selectedId),
      selectedId,
      write.isPending || reasonOf(write.error).status === 404,
    ) ?? null
  const codes = useRecordCodes("location_node", selectedId ?? "", codesAvailable && selected !== null && creating === null)
  const panelOpen = creating !== null || selected !== null

  function select(id: string) {
    write.clearError()
    sel.select(id)
  }
  function startCreate(parent = '') {
    write.clearError()
    sel.startCreate({ parent })
  }
  function closePanel() {
    write.clearError()
    sel.close()
  }
  function toggle(id: string) {
    setCollapsed((prev) => {
      const next = new Set(prev)
      if (next.has(id)) next.delete(id)
      else next.add(id)
      return next
    })
  }

  function formDone(result: LocationsWriteResult) {
    if (result === 'ok') {
      toast.success(t(creating !== null ? 'locations.toast.created' : 'locations.toast.updated'))
      // T-1946: create selects the new node, edit keeps the same node selected
      sel.saved(creating !== null ? { kind: 'create', id: write.lastId() } : { kind: 'edit' })
    }
  }

  async function confirmMove() {
    if (!moving) return
    const result = await write.submit({ op: 'move', id: moving.record_id, parentId: moveTo === '' ? null : moveTo })
    if (result !== 'error') {
      if (result === 'ok') toast.success(t('locations.toast.moved'))
      setMoving(null)
    }
  }

  async function confirmRetire() {
    if (!retiring) return
    const target = retiring
    const result = await write.submit({ op: 'retire', id: target.record_id })
    if (result !== 'error') {
      if (result === 'ok') toast.success(t('locations.toast.retired'))
      if (result === 'ok' && selectedId === target.record_id) sel.saved({ kind: 'delete' })
      setRetiring(null)
    }
  }

  const dialogOpen = moving !== null || retiring !== null
  const createButton = (
    <Button variant="primary" size="md" icon={<Plus className="lf-icon" aria-hidden="true" />} onClick={() => startCreate()} data-testid="loc-create">
      {t('locations.common.create')}
    </Button>
  )

  let detail
  if (creating !== null) {
    detail = (
      <>
        <DetailHeader
          title={t('locations.tree.createTitle')}
          path={creating.parent !== '' ? pathOf(nodes, creating.parent) || undefined : undefined}
          actions={<Button variant="ghost" size="sm" iconOnly label={t('locations.tree.close')} icon={<X className="lf-icon" aria-hidden="true" />} onClick={closePanel} />}
        />
        <div className="lf-card__body">
          <NodeForm key={`new:${creating.parent}`} record={null} parent={creating.parent} nodes={nodes} write={write} onDone={formDone} onCancel={closePanel} />
        </div>
      </>
    )
  } else if (selected !== null) {
    const active = isActive(selected)
    // REQ-766: the counts that hold this place. One sentence per count; the place stays active and editable.
    const held = frozenByPlace.get(selected.record_id) ?? []
    const facts = active ? <NodeForm key={selected.record_id} record={selected} parent="" nodes={nodes} write={write} onDone={formDone} onCancel={closePanel} /> : <NodeFacts record={selected} nodes={nodes} />
    detail = (
      <>
        <DetailHeader
          title={textOf(selected, 'name') || textOf(selected, 'code')}
          path={pathOf(nodes, selected.record_id) || undefined}
          status={
            <StatusPill tone={active ? 'success' : 'neutral'} glyph={active ? 'dot' : 'dash'}>
              {t(active ? 'locations.common.active' : 'locations.common.retired')}
            </StatusPill>
          }
          actions={
            <>
              {active && (
                <>
                  <Button variant="secondary" size="sm" icon={<Plus className="lf-icon" aria-hidden="true" />} onClick={() => startCreate(selected.record_id)}>
                    {t('locations.tree.addChild')}
                  </Button>
                  <Button
                    variant="secondary"
                    size="sm"
                    data-testid="loc-move-open"
                    onClick={() => {
                      write.clearError()
                      setMoveTo(textOf(selected, 'parent_id'))
                      setMoving(selected)
                    }}
                  >
                    {t('locations.common.move')}
                  </Button>
                  <Button variant="danger" size="sm" onClick={() => setRetiring(selected)}>
                    {t('locations.common.retire')}
                  </Button>
                </>
              )}
              <Button variant="ghost" size="sm" iconOnly label={t('locations.tree.close')} icon={<X className="lf-icon" aria-hidden="true" />} onClick={closePanel} />
            </>
          }
        />
        {held.length > 0 && (
          <div data-testid="loc-frozen-banner">
            <Banner tone="warning">
              {held.map((freeze) => (
                <div key={freeze.count_order_id}>
                  {t('locations.freeze.banner', { number: freeze.count_number, time: freezeTime(freeze.freeze_until) })}
                </div>
              ))}
            </Banner>
          </div>
        )}
        {codesAvailable ? <DetailTabs selected={tab} onChange={(id) => setTab(id as "details" | "codes")} aria-label={t("locations.tree.tabsLabel")} tabs={[
          { id: "details", label: t("locations.tree.tabDetails"), panel: <div className="lf-card__body">{facts}</div> },
          { id: "codes", label: t("locations.tree.tabCodes"), count: codes.data?.rows.length, panel: <RecordCodes key={selected.record_id} targetType="location_node" targetId={selected.record_id} targetActive={active} data={codes} initialDialog={initialCodesDialog} onDialogChange={setCodesDialogOpen} /> },
        ]} /> : <div className="lf-card__body">{facts}</div>}
      </>
    )
  }
  // When neither creating nor selected, detail is null; ListDetail shows `empty` instead (detailOpen=false).

  return (
    <LocationsShell
      title={t('locations.tree.title')}
      eyebrow={t('locations.tree.eyebrow')}
      lede={t('locations.tree.lede')}
      queries={[rows]}
      actions={createButton}
    >
      {write.error && !dialogOpen ? (
        creating !== null && reasonOf(write.error).status === 404 ? (
          <ModuleNotInstalledBanner module="locations" />
        ) : (
          <Banner tone="danger"><span id="locations-error">{errorText(write.error)}</span></Banner>
        )
      ) : null}
      {nodes.length === 0 && !panelOpen ? (
        <EmptyState
          title={t('locations.tree.emptyTitle')}
          text={t('locations.tree.emptyText')}
          action={
            <Button variant="primary" size="md" onClick={() => startCreate()}>
              {t('locations.common.create')}
            </Button>
          }
        />
      ) : (
        <ListDetail
          kind="tree"
          screen="locations.tree"
          defaultSelectId={treeNodes[0]?.id ?? null}
          onDefaultSelect={sel.select}
          detailOpen={panelOpen}
          onClose={closePanel}
          escapeCloses={!dialogOpen && !codesDialogOpen}
          listLabel={t('locations.tree.treeLabel')}
          tools={
            <div className="lf-btn-row lf-btn-row--between" data-testid="locations-retired-row">
              <Checkbox label={t('locations.common.showRetired')} checked={showRetired} onChange={setShowRetired} />
              <span className="caption lf-faint">
                <span className="mono">{nodes.length}</span> {t('locations.tree.countUnit')}
              </span>
            </div>
          }
          list={
            <TreeView
              nodes={treeNodes}
              selectedId={selectedId}
              expandedIds={expandedIds}
              onSelect={select}
              onToggle={toggle}
              showRetired={showRetired}
              aria-label={t('locations.tree.treeLabel')}
              labels={{
                expand: t('locations.tree.expand'),
                collapse: t('locations.tree.collapse'),
                retired: t('locations.common.retired'),
                loading: t('locations.tree.loading'),
              }}
            />
          }
          detail={detail ?? <></>}
          empty={
            <div className="lf-card__body">
              <EmptyState title={t('locations.tree.pickTitle')} text={t('locations.tree.pickHint')} data-testid="loc-pick-hint" />
            </div>
          }
        />
      )}
      <Dialog
        open={moving !== null}
        title={t('locations.tree.moveTitle', { name: moving ? textOf(moving, 'name') : '' })}
        confirmText={t('locations.common.move')}
        cancelText={t('locations.common.cancel')}
        isLoading={write.isPending}
        error={moving !== null && write.error ? errorText(write.error) : null}
        onConfirm={() => void confirmMove()}
        onCancel={() => setMoving(null)}
        testId="loc-move"
      >
        {moving !== null && (
          <LocationsPickerField
            name="move_to"
            label={t('locations.tree.moveTarget')}
            value={moveTo}
            options={moveTargetOptions(nodes, moving.record_id)}
            emptyChoice={t('locations.tree.moveRoot')}
            error={fieldMarked(write.error, 'parent_id') ? t('locations.common.fieldInvalid') : undefined}
            emptyState={{ text: t('locations.tree.emptyTitle'), reason: t('locations.tree.emptyText') }}
            onChange={setMoveTo}
          />
        )}
      </Dialog>
      <ConfirmDialog
        open={retiring !== null}
        title={t('locations.common.retireTitle')}
        body={t('locations.common.retireBody', { name: retiring ? textOf(retiring, 'name') : '' })}
        confirmText={t('locations.common.retire')}
        cancelText={t('locations.common.cancel')}
        confirmVariant="danger"
        isLoading={write.isPending}
        error={retiring !== null && write.error ? errorText(write.error) : null}
        onConfirm={() => void confirmRetire()}
        onCancel={() => setRetiring(null)}
      />
    </LocationsShell>
  )
}

/** `initialSelectedId` opens the detail panel on a record at first render (the screen harness uses it). */
export default function LocationTreePage(props: LocationProps = {}) {
  return (
    <LocationsIntlProvider>
      <LocationTreeInner {...props} />
    </LocationsIntlProvider>
  )
}
