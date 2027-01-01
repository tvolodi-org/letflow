/** LegalEntitiesPage — GH 3609 / REQ-669, style S1. Legal companies (module org): the list on the left, the record in
 *  the detail panel on the right (create, edit, retire). Styling only: the writes and their rules are unchanged.
 *
 *  The record carries the tabs that other modules contribute to it (T-4411, the owner rule of 15 Dec 2026): the
 *  Company signer is a SETTING of the company, so its dated table is the tab `Signers` of this record. The org
 *  module reads the list of the contributions from the provider of the registry
 *  (`web/src/components/routing/RecordPanelsProvider.tsx`, the value comes from `web/src/modules/registry.ts`)
 *  and never the panel itself, so it imports no code of the contributing module. It may not import the
 *  registry either: the registry imports every module, so the import would close a cycle and the route
 *  table of every module would come out empty. */
import { useRef, useState } from 'react'
import { Archive } from 'lucide-react'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { DictionaryPicker } from '@/components/ui/DictionaryPicker'
import { DetailTabs } from '@/components/ui/listDetail'
import { useRecordPanels } from '@/components/routing/RecordPanelsProvider'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { useKeptRecord } from '@/hooks/useKeptRecord'
import { useToast } from '@/hooks/useToast'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { TreeNode } from '@/components/ui/TreeView'
import type { EntityRecord } from '@/types/api'
import { orgApi, type LegalEntityCreate, type LegalEntityUpdate } from './org.api'
import { OrgIntlProvider } from './OrgIntlProvider'
import { OrgErrorAlert, OrgTextField, fieldMarked, useOrgRequired, useOrgRows } from './OrgListShell'
import { OrgDetail, OrgEmptyList, OrgForm, OrgScreen, OrgStatus, OrgTree } from './OrgScreen'
import {
  LEGAL_ENTITY,
  LEGAL_REQUISITES,
  binValid,
  emailValid,
  filterNodes,
  isActive,
  textOf,
  reasonOf,
  type LegalRequisiteKey,
} from './orgModel'
import { ORG_STRUCTURE_WRITE } from './orgPermissions'
import { useOrgWrite } from './useOrgWrite'

/** The fields that exist once per language: each says what prints when it is empty. */
const LANGUAGE_FIELD = /_(kk|ru)$/

type Cmd =
  | { op: 'create'; body: LegalEntityCreate }
  | { op: 'update'; id: string; body: LegalEntityUpdate }
  | { op: 'retire'; id: string }

function run(cmd: Cmd, key: string) {
  if (cmd.op === 'create') return orgApi.createLegalEntity(cmd.body, key)
  if (cmd.op === 'update') return orgApi.updateLegalEntity(cmd.id, cmd.body, key)
  return orgApi.retireLegalEntity(cmd.id, key)
}

type LegalValues = { code: string; name: string; bin: string } & Record<LegalRequisiteKey, string>

/** The values of the form for a record (all empty for a new company). */
function legalValues(record: EntityRecord | null): LegalValues {
  const of = (key: string) => (record ? textOf(record, key) : '')
  return {
    code: of('code'),
    name: of('name'),
    bin: of('bin'),
    name_kk: of('name_kk'),
    name_ru: of('name_ru'),
    country: of('country'),
    post_code: of('post_code'),
    legal_address: of('legal_address'),
    legal_address_kk: of('legal_address_kk'),
    legal_address_ru: of('legal_address_ru'),
    contract_place_kk: of('contract_place_kk'),
    contract_place_ru: of('contract_place_ru'),
    bank_bik: of('bank_bik'),
    bank_name: of('bank_name'),
    bank_account: of('bank_account'),
    contact_email: of('contact_email'),
  }
}

/** The requisites the officer changed: only these are sent, so an untouched field is never rewritten. */
function changedRequisites(form: LegalValues, record: EntityRecord | null) {
  const before = legalValues(record)
  return Object.fromEntries(
    LEGAL_REQUISITES.filter(({ key }) => form[key] !== before[key]).map(({ key }) => [
      key,
      // the e-mail is checked trimmed (`emailValid`), so it is sent trimmed; the server refuses spaces
      key === 'contact_email' ? form[key].trim() : form[key],
    ]),
  )
}

type Panel = { kind: 'new' } | { kind: 'record'; id: string } | null

function LegalEntitiesInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const access = useAccess()
  const canWrite = access.can(ORG_STRUCTURE_WRITE)
  const { data: installedModules = [] } = useInstalledModules()
  const locale = useUiLocale()
  const [showRetired, setShowRetired] = useState(false)
  const [search, setSearch] = useState('')
  const rows = useOrgRows(LEGAL_ENTITY, showRetired)
  const write = useOrgWrite<Cmd>(run)
  const [panel, setPanel] = useState<Panel>(null)
  const [retiring, setRetiring] = useState<EntityRecord | null>(null)
  const [binError, setBinError] = useState(false)
  const [emailError, setEmailError] = useState(false)
  const [tab, setTab] = useState('main')

  // The panels that other modules contribute to this record (T-4411). A tab shows only when the module
  // that contributes it is installed in this company and the caller holds its permission.
  const panels = useRecordPanels().filter(
    (p) =>
      p.hostType === LEGAL_ENTITY &&
      installedModules.some((m) => m.module_id === p.moduleId) &&
      access.can(p.permission),
  )

  const items = rows.data ?? []
  const openId = panel?.kind === 'record' ? panel.id : null
  const selected = useKeptRecord(
    items.find((r) => r.record_id === openId),
    openId,
    write.isPending || reasonOf(write.error).status === 404,
  )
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
    setBinError(false)
    setEmailError(false)
    setPanel(next)
  }

  async function save(form: LegalValues) {
    const badBin = !binValid(form.bin)
    const badEmail = !emailValid(form.contact_email)
    setBinError(badBin)
    setEmailError(badEmail)
    if (badBin || badEmail) return
    const isNew = panel?.kind === 'new'
    const result = await write.submit(
      isNew || !selected
        ? {
            op: 'create',
            body: { code: form.code, name: form.name, bin: form.bin, ...changedRequisites(form, null) },
          }
        : {
            op: 'update',
            id: selected.record_id,
            body: { name: form.name, bin: form.bin, ...changedRequisites(form, selected) },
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

  async function confirmRetire() {
    if (!retiring) return
    const target = retiring
    setRetiring(null)
    const result = await write.submit({ op: 'retire', id: target.record_id }, target.record_id)
    if (result === 'ok') {
      toast.success(t('org.common.retiredDone'))
      setPanel(null)
    }
  }

  const createLabel = t('org.legal.create')
  const form = (
    <LegalForm
      key={selected?.record_id ?? 'new'}
      record={selected ?? null}
      readOnly={!canWrite || (selected !== undefined && !isActive(selected))}
      writeError={write.error}
      binError={binError}
      emailError={emailError}
      saving={write.isPending}
      onSubmit={(f) => void save(f)}
      onCancel={() => openPanel(null)}
    />
  )
  const detail =
    panel?.kind === 'new' || selected ? (
      <OrgDetail
        title={selected ? textOf(selected, 'name') || textOf(selected, 'code') : t('org.legal.new')}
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
        {selected && panels.length > 0 ? (
          <DetailTabs
            aria-label={t('org.legal.tabs')}
            selected={tab}
            onChange={setTab}
            tabs={[
              { id: 'main', label: t('org.legal.tab.main'), panel: form },
              ...panels.map((p) => ({
                id: p.tabId,
                label: p.label(locale),
                panel: <p.panel recordId={selected.record_id} />,
              })),
            ]}
          />
        ) : (
          form
        )}
      </OrgDetail>
    ) : null

  return (
    <OrgScreen
      title={t('org.legal.title')}
      lede={t('org.legal.lede')}
      createLabel={createLabel}
      screen="org.legal-entities"
      canWrite={canWrite}
      onCreate={() => openPanel({ kind: 'new' })}
      queries={[rows]}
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
            title={t('org.legal.empty')}
            search={search}
            canWrite={canWrite}
            createLabel={createLabel}
            onCreate={() => openPanel({ kind: 'new' })}
            onClearSearch={() => setSearch('')}
          />
        ) : (
          <OrgTree
            label={t('org.legal.title')}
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

function LegalForm(props: {
  record: EntityRecord | null
  readOnly: boolean
  writeError: unknown
  binError: boolean
  emailError: boolean
  saving: boolean
  onSubmit: (form: LegalValues) => void
  onCancel: () => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const initial = legalValues(props.record)
  const [form, setForm] = useState(initial)
  const isNew = props.record === null
  const formRef = useRef<HTMLFormElement>(null)
  // REQ-961: the fields the form declares and the rule of the required ones. The server refuses a legal
  // company without a code, a name and a BIN (lib/letflow/modules/org/masters.ex::create_legal_entity); the
  // requisites of the company are optional on the server, so they carry no mark. The list holds every field
  // the form declares, because the count of the list is the count of the fields of the form (the summary
  // of a form of more than five fields).
  const rule = useOrgRequired(
    [
      { name: 'code', label: t('org.common.code'), required: true },
      { name: 'name', label: t('org.common.name'), required: true },
      { name: 'bin', label: t('org.legal.bin'), required: true },
      ...LEGAL_REQUISITES.map(({ key }) => ({
        name: key,
        label: t(`org.legal.${key}`),
        required: false,
      })),
    ],
    {
      code: form.code,
      name: form.name,
      bin: form.bin,
      ...Object.fromEntries(LEGAL_REQUISITES.map(({ key }) => [key, form[key]])),
    },
    formRef,
  )

  function submit() {
    // The rule of the required fields: a press on a form with an empty required field writes nothing and
    // moves the focus to the first wrong field. The rules of the BIN and of the e-mail (the shape of the
    // value) belong to the write, so the form only hands the values over.
    if (!rule.check()) return
    props.onSubmit(form)
  }

  /** The hint of a requisite: the language fields say what prints when they are empty; the
   *  city of the contracts has no single value, so it says what a contract that names no place
   *  prints (T-5528). */
  function hintOf(key: string): string | undefined {
    if (key.startsWith('contract_place')) return t('org.legal.contractPlaceHint')
    if (LANGUAGE_FIELD.test(key)) return t('org.legal.languageHint')
    return undefined
  }

  return (
    <OrgForm
      label={t(isNew ? 'org.common.create' : 'org.common.edit')}
      error={<OrgErrorAlert error={props.writeError} create={isNew} />}
      readOnly={props.readOnly}
      rule={rule}
      formRef={formRef}
      dirty={Object.entries(form).some(([key, value]) => value !== initial[key as keyof LegalValues])}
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
          <OrgTextField
            name="bin"
            label={t('org.legal.bin')}
            value={form.bin}
            readOnly={props.readOnly}
            numeric
            mono
            maxLength={12}
            width="s"
            hint={t('org.legal.binHint')}
            rule={rule}
            error={props.binError ? t('org.error.binFormat') : undefined}
            invalid={fieldMarked(props.writeError, 'bin')}
            onChange={(v) => setForm({ ...form, bin: v })}
          />
        </FormRow>
      </FormSection>
      <FormSection title={t('org.legal.requisites')}>
        {LEGAL_REQUISITES.map(({ key, maxLength }) => (
          <FormRow key={key}>
            {key === 'country' ? (
              <DictionaryPicker
                dictionary="countries"
                label={t('org.legal.country')}
                value={form.country}
                onChange={(code) => setForm({ ...form, country: code ?? '' })}
                disabled={props.readOnly}
                width="m"
                allowUnmatched
                data-testid="org-legal-country"
              />
            ) : (
              <OrgTextField
                name={key}
                label={t(`org.legal.${key}`)}
                value={form[key]}
                readOnly={props.readOnly}
                maxLength={maxLength}
                mono={key === 'bank_account' || key === 'bank_bik'}
                width={key.startsWith('legal_address') || key.startsWith('name_') ? 'l' : 'm'}
                rule={rule}
                hint={hintOf(key)}
                error={key === 'contact_email' && props.emailError ? t('org.error.emailFormat') : undefined}
                invalid={fieldMarked(props.writeError, key)}
                onChange={(v) => setForm({ ...form, [key]: v })}
              />
            )}
          </FormRow>
        ))}
      </FormSection>
    </OrgForm>
  )
}

export default function LegalEntitiesPage() {
  return (
    <OrgIntlProvider>
      <LegalEntitiesInner />
    </OrgIntlProvider>
  )
}
