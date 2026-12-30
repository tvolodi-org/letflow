/** SitesPage — GH 3609 / REQ-669, style S1. Sites (module org): the list on the left, the record in the detail panel
 *  on the right (create, edit, retire). Styling only: the writes and their rules are unchanged. */
import { useRef, useState } from 'react'
import { Archive } from 'lucide-react'
import type { UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import type { TreeNode } from '@/components/ui/TreeView'
import { useKeptRecord } from '@/hooks/useKeptRecord'
import { useToast } from '@/hooks/useToast'
import type { EntityRecord } from '@/types/api'
import { orgApi, type SiteCreate, type SiteUpdate } from './org.api'
import { OrgIntlProvider } from './OrgIntlProvider'
import { OrgErrorAlert, OrgSelectField, OrgTextField, fieldMarked, labelOf, pickerEmptyState, pickerMissingHint, useOrgRequired, useOrgRows } from './OrgListShell'
import { OrgDetail, OrgEmptyList, OrgForm, OrgScreen, OrgStatus, OrgTree } from './OrgScreen'
import { LEGAL_ENTITY, SITE, filterNodes, isActive, textOf, reasonOf, recordOption, withCurrent } from './orgModel'
import { ORG_STRUCTURE_WRITE } from './orgPermissions'
import { useOrgWrite } from './useOrgWrite'

type Cmd =
  | { op: 'create'; body: SiteCreate }
  | { op: 'update'; id: string; body: SiteUpdate }
  | { op: 'retire'; id: string }

function run(cmd: Cmd, key: string) {
  if (cmd.op === 'create') return orgApi.createSite(cmd.body, key)
  if (cmd.op === 'update') return orgApi.updateSite(cmd.id, cmd.body, key)
  return orgApi.retireSite(cmd.id, key)
}

type Panel = { kind: 'new' } | { kind: 'record'; id: string } | null

function SitesInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const canWrite = useAccess().can(ORG_STRUCTURE_WRITE)
  const [showRetired, setShowRetired] = useState(false)
  const [search, setSearch] = useState('')
  const rows = useOrgRows(SITE, showRetired)
  const companies = useOrgRows(LEGAL_ENTITY, true)
  const write = useOrgWrite<Cmd>(run)
  const [panel, setPanel] = useState<Panel>(null)
  const [retiring, setRetiring] = useState<EntityRecord | null>(null)

  const items = rows.data ?? []
  const companyRows = companies.data ?? []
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
    retired: !isActive(r),
  }))
  // The search filters the rows that are already in the browser (no server call).
  const shown = filterNodes(nodes, search)

  function openPanel(next: Panel) {
    write.clearError()
    setPanel(next)
  }

  async function save(form: { code: string; name: string; legal_entity_id: string }) {
    const isNew = panel?.kind === 'new'
    const result = await write.submit(
      isNew || !selected
        ? { op: 'create', body: { code: form.code, name: form.name, legal_entity_id: form.legal_entity_id } }
        : { op: 'update', id: selected.record_id, body: { name: form.name, legal_entity_id: form.legal_entity_id } },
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

  const createLabel = t('org.sites.create')
  const detail =
    panel?.kind === 'new' || selected ? (
      <OrgDetail
        title={selected ? textOf(selected, 'name') || textOf(selected, 'code') : t('org.sites.new')}
        path={selected ? labelOf(companyRows, textOf(selected, 'legal_entity_id'), dash) : undefined}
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
        <SiteForm
          key={selected?.record_id ?? 'new'}
          record={selected ?? null}
          readOnly={!canWrite || (selected !== undefined && !isActive(selected))}
          companies={companyRows}
          companiesList={companies}
          canCreateCompany={canWrite}
          writeError={write.error}
          saving={write.isPending}
          onSubmit={(f) => void save(f)}
          onCancel={() => openPanel(null)}
        />
      </OrgDetail>
    ) : null

  return (
    <OrgScreen
      title={t('org.sites.title')}
      lede={t('org.sites.lede')}
      createLabel={createLabel}
      screen="org.sites"
      canWrite={canWrite}
      onCreate={() => openPanel({ kind: 'new' })}
      queries={[rows, companies]}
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
        shown.length === 0 ? (
          <OrgEmptyList
            title={t('org.sites.empty')}
            search={search}
            canWrite={canWrite}
            createLabel={createLabel}
            onCreate={() => openPanel({ kind: 'new' })}
            onClearSearch={() => setSearch('')}
          />
        ) : (
          <OrgTree
            label={t('org.sites.title')}
            nodes={shown}
            selectedId={selected?.record_id ?? null}
            showRetired={showRetired}
            expandedIds={[]}
            onSelect={(id) => openPanel({ kind: 'record', id })}
            onToggle={() => undefined}
          />
        )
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

function SiteForm(props: {
  record: EntityRecord | null
  readOnly: boolean
  /** All loaded companies; the picker offers the live ones and the one the form holds. */
  companies: EntityRecord[]
  /** The query the options come from: its state decides whether the empty state is drawn. */
  companiesList: UseQueryResult<EntityRecord[]>
  /** The person may create a legal company: the empty picker links to the screen that creates it. */
  canCreateCompany: boolean
  writeError: unknown
  saving: boolean
  onSubmit: (form: { code: string; name: string; legal_entity_id: string }) => void
  onCancel: () => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const initial = {
    code: props.record ? textOf(props.record, 'code') : '',
    name: props.record ? textOf(props.record, 'name') : '',
    legal_entity_id: props.record ? textOf(props.record, 'legal_entity_id') : '',
  }
  const [form, setForm] = useState(initial)
  const isNew = props.record === null
  const formRef = useRef<HTMLFormElement>(null)
  // REQ-961: the fields the form declares and the rule of the required ones. The server refuses a site
  // without a code, a name and a legal company (lib/letflow/modules/org/masters.ex::create_site).
  const rule = useOrgRequired(
    [
      { name: 'code', label: t('org.common.code'), required: true },
      { name: 'name', label: t('org.common.name'), required: true },
      { name: 'legal_entity_id', label: t('org.sites.company'), required: true },
    ],
    { code: form.code, name: form.name, legal_entity_id: form.legal_entity_id },
    formRef,
  )

  // The Save is never inert (REQ-961): a press on a form whose required field holds no value writes
  // nothing and moves the focus to the first wrong field.
  function submit() {
    if (!rule.check()) return
    props.onSubmit(form)
  }

  // REQ-959: a site needs a legal company. While it is missing the Save is blocked, and the field
  // says why: the empty picker (nothing to choose) or the hint (something to choose, none picked).
  const missingCompany = isNew && !props.readOnly && form.legal_entity_id === ''
  // The empty state of the picker is drawn only when the list of the legal companies is loaded and holds
  // nothing to choose. A list that loads, or that failed, is not an empty list: the field says so in
  // its own hint (the rule the stock document form states).
  const liveCompanies = props.companies.filter(isActive)
  const companyEmpty = pickerEmptyState({
    list: props.companiesList,
    optionCount: liveCompanies.length,
    text: t('org.sites.pickerCompanyMissing'),
    reason: t('org.sites.pickerCompanyReason'),
    to: props.canCreateCompany ? '/admin/org/legal-entities' : undefined,
    label: t('org.sites.pickerCompanyLink'),
  })
  const companyHint = missingCompany
    ? pickerMissingHint({
        list: props.companiesList,
        optionCount: liveCompanies.length,
        loading: t('org.common.loading'),
        failed: t('org.common.loadError'),
        missing: t('org.sites.refMissing'),
      })
    : undefined
  return (
    <OrgForm
      label={t(isNew ? 'org.common.create' : 'org.common.edit')}
      error={<OrgErrorAlert error={props.writeError} create={isNew} />}
      readOnly={props.readOnly}
      saveDisabled={missingCompany}
      rule={rule}
      formRef={formRef}
      dirty={form.code !== initial.code || form.name !== initial.name || form.legal_entity_id !== initial.legal_entity_id}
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
        <FormRow>
          <OrgSelectField
            name="legal_entity_id"
            label={t('org.sites.company')}
            value={form.legal_entity_id}
            options={withCurrent(liveCompanies, props.companies, form.legal_entity_id).map(recordOption)}
            disabled={props.readOnly}
            width="m"
            rule={rule}
            invalid={fieldMarked(props.writeError, 'legal_entity_id')}
            hint={companyHint}
            emptyState={companyEmpty}
            onChange={(v) => setForm({ ...form, legal_entity_id: v })}
          />
        </FormRow>
      </FormSection>
    </OrgForm>
  )
}

export default function SitesPage() {
  return (
    <OrgIntlProvider>
      <SitesInner />
    </OrgIntlProvider>
  )
}
