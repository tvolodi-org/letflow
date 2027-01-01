/** UnitsPage — GH 3609 / REQ-669, style S1. The department tree: the TreeView on the left, the unit in the detail
 *  panel on the right (create root or child, edit, move, retire). The tree is built here from all loaded units
 *  (`parent` is not a queried column). With the retired switch off only active rows are loaded, so an active child
 *  of a retired parent shows as a root; the move picker is built from the loaded active rows and the server's
 *  cycle answer stays the authority. Move is a short single-answer action, so it is a dialog; everything else is
 *  the panel (skill rule 2a). Styling only: the writes and their rules are unchanged. */
import { useRef, useState } from 'react'
import { Archive, Move, Plus } from 'lucide-react'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { Banner } from '@/components/ui/Banner'
import { useAccess } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { Dialog } from '@/components/ui/Dialog'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { useKeptRecord } from '@/hooks/useKeptRecord'
import { useToast } from '@/hooks/useToast'
import type { EntityRecord } from '@/types/api'
import { orgApi, type UnitCreate, type UnitUpdate } from './org.api'
import { OrgIntlProvider } from './OrgIntlProvider'
import {
  OrgErrorAlert,
  OrgSelectField,
  OrgTextField,
  fieldMarked,
  useOrgErrorText,
  useOrgRequired,
  useOrgRows,
} from './OrgListShell'
import { OrgDetail, OrgEmptyList, OrgForm, OrgScreen, OrgStatus, OrgTree } from './OrgScreen'
import {
  LEGAL_ENTITY,
  SITE,
  UNIT,
  branchIds,
  countNodes,
  filterNodes,
  isActive,
  moveTargets,
  reasonOf,
  recordOption,
  textOf,
  unitOptions,
  unitPath,
  unitTreeNodes,
  withCurrent,
} from './orgModel'
import { ORG_STRUCTURE_WRITE } from './orgPermissions'
import { useOrgWrite } from './useOrgWrite'

type Cmd =
  | { op: 'create'; body: UnitCreate }
  | { op: 'update'; id: string; body: UnitUpdate }
  | { op: 'move'; id: string; parentId: string | null }
  | { op: 'retire'; id: string }

function run(cmd: Cmd, key: string) {
  if (cmd.op === 'create') return orgApi.createUnit(cmd.body, key)
  if (cmd.op === 'update') return orgApi.updateUnit(cmd.id, cmd.body, key)
  if (cmd.op === 'move') return orgApi.moveUnit(cmd.id, cmd.parentId, key)
  return orgApi.retireUnit(cmd.id, key)
}

type Panel = { kind: 'new'; parent: string } | { kind: 'record'; id: string } | null

function UnitsInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const canWrite = useAccess().can(ORG_STRUCTURE_WRITE)
  const [showRetired, setShowRetired] = useState(false)
  const [search, setSearch] = useState('')
  const rows = useOrgRows(UNIT, showRetired)
  const companies = useOrgRows(LEGAL_ENTITY, true)
  const sites = useOrgRows(SITE, true)
  const write = useOrgWrite<Cmd>(run)
  const moveErrorText = useOrgErrorText(write.error)
  const [panel, setPanel] = useState<Panel>(null)
  const [moving, setMoving] = useState<EntityRecord | null>(null)
  const [moveTo, setMoveTo] = useState('')
  const [retiring, setRetiring] = useState<EntityRecord | null>(null)
  const [collapsed, setCollapsed] = useState<string[]>([])

  const unitRows = rows.data ?? []
  const companyRows = companies.data ?? []
  const siteRows = sites.data ?? []
  const parentField = (field: string) =>
    panel?.kind === 'new' && panel.parent !== ''
      ? textOf(unitRows.find((u) => u.record_id === panel.parent) ?? ({} as EntityRecord), field)
      : ''
  const openId = panel?.kind === 'record' ? panel.id : null
  const selected = useKeptRecord(
    unitRows.find((r) => r.record_id === openId),
    openId,
    write.isPending || reasonOf(write.error).status === 404,
  )
  const nodes = unitTreeNodes(unitRows)
  // The search filters the rows that are already in the browser (no server call). The branch of a match
  // is opened, so the match itself is visible: while a search is on, the branches of the result are open
  // even where the user had collapsed them (a collapsed branch would hide the match).
  const shown = filterNodes(nodes, search)
  const expandedIds =
    search.trim() === '' ? branchIds(shown).filter((id) => !collapsed.includes(id)) : branchIds(shown)

  function openPanel(next: Panel) {
    write.clearError()
    setPanel(next)
  }

  async function save(form: { code: string; name: string; legal_entity_id: string; site_id: string; parent: string }) {
    const isNew = panel?.kind === 'new'
    const result = await write.submit(
      isNew || !selected
        ? {
            op: 'create',
            body: {
              code: form.code,
              name: form.name,
              legal_entity_id: form.legal_entity_id,
              site_id: form.site_id,
              ...(form.parent !== '' ? { parent: form.parent } : {}),
            },
          }
        : {
            op: 'update',
            id: selected.record_id,
            body: { name: form.name, legal_entity_id: form.legal_entity_id, site_id: form.site_id },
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

  async function confirmMove() {
    if (!moving) return
    const result = await write.submit({ op: 'move', id: moving.record_id, parentId: moveTo === '' ? null : moveTo })
    if (result !== 'error') setMoving(null)
    if (result === 'ok') toast.success(t('org.units.moved'))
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

  const createLabel = t('org.units.create')
  const activeSelected = selected !== undefined && isActive(selected)
  const detail =
    panel?.kind === 'new' || selected ? (
      <OrgDetail
        title={selected ? textOf(selected, 'name') || textOf(selected, 'code') : t('org.units.new')}
        path={selected ? unitPath(unitRows, selected.record_id) || undefined : undefined}
        status={selected ? <OrgStatus active={isActive(selected)} /> : undefined}
        actions={
          canWrite && selected && activeSelected ? (
            <>
              <Button
                variant="secondary"
                size="sm"
                icon={<Plus className="lf-icon" aria-hidden="true" />}
                onClick={() => openPanel({ kind: 'new', parent: selected.record_id })}
                data-testid="org-add-child"
              >
                {t('org.units.addChild')}
              </Button>
              <Button
                variant="secondary"
                size="sm"
                icon={<Move className="lf-icon" aria-hidden="true" />}
                onClick={() => {
                  write.clearError()
                  setMoveTo(textOf(selected, 'parent'))
                  setMoving(selected)
                }}
                data-testid="org-move-open"
              >
                {t('org.units.move')}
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
        <UnitForm
          key={selected?.record_id ?? `new-${panel?.kind === 'new' ? panel.parent : ''}`}
          record={selected ?? null}
          parent={panel?.kind === 'new' ? panel.parent : ''}
          parentCompany={parentField('legal_entity_id')}
          parentSite={parentField('site_id')}
          readOnly={!canWrite || (selected !== undefined && !activeSelected)}
          units={unitRows}
          companies={companyRows}
          sites={siteRows}
          writeError={moving === null ? write.error : null}
          saving={write.isPending}
          onSubmit={(f) => void save(f)}
          onCancel={() => openPanel(null)}
        />
      </OrgDetail>
    ) : null

  return (
    <OrgScreen
      title={t('org.units.title')}
      lede={t('org.units.lede')}
      createLabel={createLabel}
      screen="org.units"
      canWrite={canWrite}
      onCreate={() => openPanel({ kind: 'new', parent: '' })}
      queries={[rows, companies, sites]}
      showRetired={showRetired}
      onShowRetired={setShowRetired}
      count={countNodes(shown)}
      detail={detail}
      escapeCloses={retiring === null && moving === null}
      onClosePanel={() => openPanel(null)}
      defaultSelectId={shown[0]?.id ?? null}
      onDefaultSelect={(id) => openPanel({ kind: 'record', id })}
      search={search}
      onSearch={setSearch}
      master={
        shown.length === 0 ? (
          // The tree has no row to show (no unit at all, or a cycle in the loaded units, which the tree
          // cannot draw): the state of the empty list, decided by its cause (a search that matched
          // nothing says so and offers to clear it; nothing filtered the list offers the create action).
          <OrgEmptyList
            title={t('org.units.empty')}
            search={search}
            canWrite={canWrite}
            createLabel={createLabel}
            onCreate={() => openPanel({ kind: 'new', parent: '' })}
            onClearSearch={() => setSearch('')}
          />
        ) : (
          <OrgTree
            label={t('org.units.title')}
            nodes={shown}
            selectedId={selected?.record_id ?? null}
            showRetired={showRetired}
            expandedIds={expandedIds}
            onSelect={(id) => openPanel({ kind: 'record', id })}
            onToggle={(id) => setCollapsed((c) => (c.includes(id) ? c.filter((x) => x !== id) : [...c, id]))}
          />
        )
      }
    >
      <Dialog
        open={moving !== null}
        title={t('org.units.moveTitle', { name: moving ? textOf(moving, 'name') : '' })}
        confirmText={t('org.units.move')}
        cancelText={t('org.common.cancel')}
        onConfirm={() => void confirmMove()}
        onCancel={() => setMoving(null)}
        isLoading={write.isPending}
        error={moving !== null && write.error ? t(moveErrorText, { fields: (reasonOf(write.error).fields ?? []).join(', ') }) : null}
        testId="org-move"
      >
        {moving !== null && (
          <OrgSelectField
            name="move_to"
            label={t('org.units.moveTarget')}
            value={moveTo}
            options={unitOptions(withCurrent(moveTargets(unitRows, moving.record_id), unitRows, moveTo), unitRows)}
            emptyChoice={t('org.units.moveRoot')}
            display="codeName"
            invalid={fieldMarked(write.error, 'parent_id')}
            onChange={setMoveTo}
          />
        )}
      </Dialog>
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

function UnitForm(props: {
  record: EntityRecord | null
  parent: string
  /** Legal company a new child unit starts with (the parent's); empty for a root. */
  parentCompany: string
  /** Site a new child unit starts with (the parent's); empty for a root. */
  parentSite: string
  readOnly: boolean
  units: EntityRecord[]
  /** All loaded companies and sites; the pickers offer the live ones and the one the form holds. */
  companies: EntityRecord[]
  sites: EntityRecord[]
  writeError: unknown
  saving: boolean
  onSubmit: (form: { code: string; name: string; legal_entity_id: string; site_id: string; parent: string }) => void
  onCancel: () => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const r = props.record
  const initial = {
    code: r ? textOf(r, 'code') : '',
    name: r ? textOf(r, 'name') : '',
    legal_entity_id: r ? textOf(r, 'legal_entity_id') : props.parentCompany,
    site_id: r ? textOf(r, 'site_id') : props.parentSite,
    parent: r ? textOf(r, 'parent') : props.parent,
  }
  const [form, setForm] = useState(initial)
  const isNew = r === null
  const formRef = useRef<HTMLFormElement>(null)
  // REQ-961: the fields the form declares and the rule of the required ones. The server refuses a unit
  // without a code, a name, a legal company and a site (lib/letflow/modules/org/units.ex::create_unit);
  // the parent unit is optional (a unit without one is a root).
  const rule = useOrgRequired(
    [
      { name: 'code', label: t('org.common.code'), required: true },
      { name: 'name', label: t('org.common.name'), required: true },
      { name: 'legal_entity_id', label: t('org.units.company'), required: true },
      { name: 'site_id', label: t('org.units.site'), required: true },
      { name: 'parent', label: t('org.units.parent'), required: false },
    ],
    {
      code: form.code,
      name: form.name,
      legal_entity_id: form.legal_entity_id,
      site_id: form.site_id,
      parent: form.parent,
    },
    formRef,
  )

  // The Save is never inert (REQ-961): a press on a form whose required field holds no value writes
  // nothing and moves the focus to the first wrong field.
  function submit() {
    if (!rule.check()) return
    props.onSubmit(form)
  }

  // T-4554: a create needs a legal company and a site; the server answers an unknown or empty one as a plain 404
  const missingCompany = isNew && !props.readOnly && form.legal_entity_id === ''
  const missingSite = isNew && !props.readOnly && form.site_id === ''
  const liveCompanies = props.companies.filter(isActive)
  const liveSites = props.sites.filter(isActive)
  const noCompanies = missingCompany && liveCompanies.length === 0
  const noSites = missingSite && liveSites.length === 0
  const createNotFound = isNew && reasonOf(props.writeError).status === 404
  const dirty = (Object.keys(initial) as (keyof typeof initial)[]).some((k) => form[k] !== initial[k])
  return (
    <OrgForm
      label={t(isNew ? 'org.common.create' : 'org.common.edit')}
      error={
        <>
          {createNotFound ? (
            <Banner tone="danger">{t('org.units.refMissingError')}</Banner>
          ) : (
            <OrgErrorAlert error={props.writeError} />
          )}
          {(missingCompany || missingSite) && (
            <Banner tone="warning" title={t('org.units.refMissing')}>
              {missingCompany && (
                <div data-testid="org-missing-company">
                  {t('org.units.refMissingCompany')}{' '}
                  {noCompanies && <Link to="/admin/org/legal-entities">{t('org.units.refCreateCompany')}</Link>}
                </div>
              )}
              {missingSite && (
                <div data-testid="org-missing-site">
                  {t('org.units.refMissingSite')}{' '}
                  {noSites && <Link to="/admin/org/sites">{t('org.units.refCreateSite')}</Link>}
                </div>
              )}
            </Banner>
          )}
        </>
      }
      readOnly={props.readOnly}
      saveDisabled={missingCompany || missingSite}
      rule={rule}
      formRef={formRef}
      dirty={dirty}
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
            onChange={(v) => setForm({ ...form, code: v })}
          />
          <OrgTextField
            name="name"
            label={t('org.common.name')}
            value={form.name}
            readOnly={props.readOnly}
            width="m"
            rule={rule}
            invalid={fieldMarked(props.writeError, 'name')}
            onChange={(v) => setForm({ ...form, name: v })}
          />
        </FormRow>
      </FormSection>
      <FormSection title={t('org.units.place')}>
        <FormRow>
          <OrgSelectField
            name="parent"
            label={t('org.units.parent')}
            value={form.parent}
            options={unitOptions(isNew ? props.units.filter(isActive) : props.units, props.units)}
            emptyChoice={t('org.units.noParent')}
            display="codeName"
            disabled={!isNew || props.readOnly}
            hint={isNew ? undefined : t('org.units.parentHint')}
            width="m"
            rule={rule}
            invalid={fieldMarked(props.writeError, 'parent')}
            onChange={(v) => setForm({ ...form, parent: v })}
          />
          <OrgSelectField
            name="legal_entity_id"
            label={t('org.units.company')}
            value={form.legal_entity_id}
            options={withCurrent(liveCompanies, props.companies, form.legal_entity_id).map(recordOption)}
            disabled={props.readOnly}
            width="m"
            rule={rule}
            invalid={fieldMarked(props.writeError, 'legal_entity_id')}
            onChange={(v) => setForm({ ...form, legal_entity_id: v })}
          />
        </FormRow>
        <FormRow>
          <OrgSelectField
            name="site_id"
            label={t('org.units.site')}
            value={form.site_id}
            options={withCurrent(liveSites, props.sites, form.site_id).map(recordOption)}
            disabled={props.readOnly}
            width="m"
            rule={rule}
            invalid={fieldMarked(props.writeError, 'site_id')}
            onChange={(v) => setForm({ ...form, site_id: v })}
          />
        </FormRow>
      </FormSection>
    </OrgForm>
  )
}

export default function UnitsPage() {
  return (
    <OrgIntlProvider>
      <UnitsInner />
    </OrgIntlProvider>
  )
}
