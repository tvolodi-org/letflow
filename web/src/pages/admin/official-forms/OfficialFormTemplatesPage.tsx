/** OfficialFormTemplatesPage — T-1983 (form-template editor S5, docs/design/form-template-editor.md).
 *  Route /admin/official-forms, permission OfficialFormTemplatesManage. A list of the shipped official forms
 *  (ListDetail; the registry of `officialFormsModel.ts`, one row per form of `priv/print_forms`) and,
 *  in the detail panel, the starter download, upload with the refusal list, preview, activate, retire, rollback and the
 *  version history. Server: /api/v1/documents/official-form-templates.
 *  `initialSelectedKey`, `initialUploadOpen`, `initialFile`, `submitUploadOnMount`, `initialDialog`, `initialReason` and
 *  `submitDialogOnMount` are HARNESS-ONLY props (the screenshot tool cannot click); the router never passes them. */
import React, { useEffect, useMemo, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import {
  officialFormTemplatesApi,
  refusalsOf,
  type FetchedTemplateFile,
  type OfficialFormTemplateMeta,
  type TemplateAction,
  type TemplateLocale,
  type TemplateRefusal,
} from '@/api/officialFormTemplates'
import { Banner } from '@/components/ui/Banner'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { EmptyState } from '@/components/ui/EmptyState'
import { ListDetail, useListSelection } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Tabs } from '@/components/ui/Tabs'
import { StatusPill } from '@/components/ui/StatusPill'
import {
  useOfficialFormTemplateTransition,
  useOfficialFormTemplatesList,
  useCopyOfficialFormDefault,
  useUploadOfficialFormTemplate,
} from '@/hooks/useOfficialFormTemplates'
import { useToast } from '@/hooks/useToast'
import { saveBlob } from '@/lib/saveBlob'
import { classifyError } from '@/utils/classifyError'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { OfficialFormDetail, type CopyNewStandardResult, type CopyResult, type UploadResult } from './OfficialFormDetail'
import { OfficialFormsIntlProvider } from './OfficialFormsIntlProvider'
import { ReasonDialog } from './ReasonDialog'
import { TemplateConstantsTab } from './TemplateConstantsTab'
import {
  OFFICIAL_TEMPLATE_FORMS,
  conflictKey,
  currentCopy,
  fileNameOf,
  formState,
  rowsOf,
  standardState,
  uploadErrorKey,
  usesCompanyTemplate,
  type OfficialTemplateForm,
  isShippedTemplateForm,
} from './officialFormsModel'

export interface OfficialFormTemplatesPageProps {
  locale?: UiLocale
  /** Harness only. */
  initialTab?: 'forms' | 'constants'
  /** Harness only: the constant open in the panel, or 'new'. */
  initialConstant?: string
  /** Harness only. */
  initialConstantDelete?: boolean
  /** Harness only: the name typed into a new constant. */
  initialConstantName?: string
  /** Harness only: submit the open constant form once. */
  submitConstantOnMount?: boolean
  /** Harness only. */
  initialSelectedKey?: string
  /** Harness only. */
  initialUploadOpen?: boolean
  /** Harness only. */
  initialCopyOpen?: boolean
  /** Harness only. */
  initialCopyError?: string
  /** Harness only. */
  initialFile?: File
  /** Harness only. */
  submitUploadOnMount?: boolean
  /** Harness only. */
  initialDialog?: { action: TemplateAction; id: string }
  /** Harness only. */
  initialReason?: string
  /** Harness only. */
  submitDialogOnMount?: boolean
}

export default function OfficialFormTemplatesPage(props: OfficialFormTemplatesPageProps): React.ReactElement {
  return (
    <OfficialFormsIntlProvider locale={props.locale}>
      <OfficialFormTemplatesInner {...props} />
    </OfficialFormsIntlProvider>
  )
}

interface DialogState {
  action: TemplateAction
  id: string
  reason: string
  errorKey: string | null
  refusals: TemplateRefusal[] | null
}

function OfficialFormTemplatesInner(props: OfficialFormTemplatesPageProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const list = useOfficialFormTemplatesList()
  const upload = useUploadOfficialFormTemplate()
  const copyDefault = useCopyOfficialFormDefault()
  const transition = useOfficialFormTemplateTransition()
  const sel = useListSelection(props.initialSelectedKey ?? null)
  const [dialog, setDialog] = useState<DialogState | null>(
    props.initialDialog
      ? { ...props.initialDialog, reason: props.initialReason ?? '', errorKey: null, refusals: null }
      : null,
  )
  const [busy, setBusy] = useState(false)
  const [tab, setTab] = useState<string>(props.initialTab ?? 'forms')
  const flying = useRef(false)

  const rows = useMemo(() => list.data?.templates ?? [], [list.data])
  // T-5464: the languages of every form that come out of ONE file (the labour contract: one
  // Word file with a Kazakh and a Russian column). The server says it; the screen carries no
  // list of form names.
  const printLanguages = useMemo(() => list.data?.print_languages ?? {}, [list.data])
  const selected = OFFICIAL_TEMPLATE_FORMS.find((f) => f.id === sel.selectedId) ?? null
  const formLabel = (id: string) => `${t(`officialForms.form.${id}.code`)} ${t(`officialForms.form.${id}.name`)}`
  const dialogRow = dialog ? rows.find((r) => r.id === dialog.id) ?? null : null
  /** The language of the screen: the copy the print reads is the one of that language. */
  const uiLocale: UiLocale = intl.locale === 'ru' || intl.locale === 'kk' ? intl.locale : 'en'

  const columns: DataTableColumn<OfficialTemplateForm>[] = [
    {
      id: 'form',
      header: t('officialForms.col.form'),
      render: (f) => (
        <>
          <span className="mono">{t(`officialForms.form.${f.id}.code`)}</span>
          <br />
          <span className="caption lf-faint">{t(`officialForms.form.${f.id}.name`)}</span>
        </>
      ),
    },
    { id: 'module', header: t('officialForms.col.module'), render: (f) => t(`officialForms.module.${f.module}`) },
    {
      id: 'state',
      header: t('officialForms.col.state'),
      render: (f) => {
        const s = formState(rowsOf(rows, f.id))
        const versions = s.active.map((r) => (r.locale === 'default' ? `v${r.version_no}` : `${r.locale} v${r.version_no}`)).join(' · ')
        // The current copy of the form speaks about its standard (REQ-944): a form the platform
        // prints itself has no copy, and a retired row keeps its own flag as history.
        const copy = usesCompanyTemplate(f.id) ? currentCopy(rows, f.id, uiLocale) : null
        const standard = copy ? standardState(copy) : null
        return (
          <div>
            <div>
              {s.active.length === 0 ? (
                <StatusPill tone="neutral" glyph="dash">
                  {t('officialForms.state.standard')}
                </StatusPill>
              ) : (
                <StatusPill tone="success" glyph="dot">
                  {t('officialForms.state.own', { versions })}
                </StatusPill>
              )}
              {s.draft && (
                <>
                  {' '}
                  <StatusPill tone="info" glyph="ring">
                    {t('officialForms.state.draft', { n: s.draft.version_no })}
                  </StatusPill>
                </>
              )}
            </div>
            {standard === 'outdated' && (
              <div className="caption lf-faint" data-testid={`official-form-standard-changed-${f.id}`}>
                {t('officialForms.standard.changed')}
              </div>
            )}
            {standard === 'unknown' && (
              <div className="caption lf-faint" data-testid={`official-form-standard-unknown-${f.id}`}>
                {t('officialForms.standard.unknown')}
              </div>
            )}
          </div>
        )
      },
    },
  ]

  /** One download at a time; a refusal shows a toast and never leaves a half state. */
  const download = async (fetchFile: () => Promise<FetchedTemplateFile>, fallback: string) => {
    if (flying.current) return
    flying.current = true
    setBusy(true)
    try {
      const { blob, contentDisposition } = await fetchFile()
      saveBlob(blob, fileNameOf(contentDisposition, fallback))
    } catch {
      toast.error(t('officialForms.toast.noFile'))
    } finally {
      flying.current = false
      setBusy(false)
    }
  }
  const nameOf = (r: OfficialFormTemplateMeta) => `${r.form}-${r.locale}-v${r.version_no}`

  const doUpload = async (form: string, locale: TemplateLocale, file: File): Promise<UploadResult> => {
    try {
      const row = await upload.mutateAsync({ form, locale, file })
      toast.success(t('officialForms.toast.accepted', { n: row.version_no }))
      sel.saved({ kind: 'edit' })
      return { ok: true, refusals: null, errorKey: null, warnings: row.summary?.warnings }
    } catch (err) {
      const refusals = refusalsOf(err)
      return { ok: false, refusals, errorKey: refusals ? null : uploadErrorKey(err) }
    }
  }

  const doCopyDefault = async (form: string, locale: TemplateLocale): Promise<CopyResult> => {
    try {
      const row = await copyDefault.mutateAsync({ form, locale })
      toast.success(t('officialForms.toast.copied', { n: row.version_no }))
      sel.saved({ kind: 'edit' })
      return { ok: true, errorKey: null }
    } catch (err) {
      const status = (err as { status?: unknown } | null)?.status
      return { ok: false, errorKey: status === 404 ? 'officialForms.copy.noDefault' : conflictKey(err) }
    }
  }

  /** The one click that takes the new standard (REQ-944 part 5): the copy of the standard as it is
   *  shipped today in the locale of the copy that is behind, and then the retire of that copy with
   *  the reason 'back_to_standard'. The new row is a DRAFT and nothing is activated. When the
   *  retire fails, the new draft stands and the copy that is behind stays as it was. */
  const doCopyNewStandard = async (row: OfficialFormTemplateMeta): Promise<CopyNewStandardResult> => {
    let draft: OfficialFormTemplateMeta
    try {
      draft = await copyDefault.mutateAsync({ form: row.form, locale: row.locale })
      toast.success(t('officialForms.toast.copied', { n: draft.version_no }))
    } catch (err) {
      // Nothing was written: the refusal of the copy is shown by the mapping of the screen.
      const status = (err as { status?: unknown } | null)?.status
      return { ok: false, errorKey: status === 404 ? 'officialForms.copy.noDefault' : conflictKey(err), draftId: null }
    }
    try {
      await transition.mutateAsync({ id: row.id, action: 'retire', reasonCode: 'back_to_standard' })
      toast.success(t('officialForms.toast.retired', { n: row.version_no }))
      sel.saved({ kind: 'edit' })
      return { ok: true, errorKey: null, draftId: draft.id }
    } catch {
      // The new draft stands; the copy that is behind stays as it was. Nothing is undone.
      return { ok: false, errorKey: 'officialForms.standard.retireFailed', draftId: draft.id }
    }
  }

  const confirm = async () => {
    if (!dialog || !dialogRow || dialog.reason === '') return
    try {
      const row = await transition.mutateAsync({ id: dialog.id, action: dialog.action, reasonCode: dialog.reason })
      const toastId = { activate: 'activated', retire: 'retired', rollback: 'rolledBack' }[dialog.action]
      toast.success(t(`officialForms.toast.${toastId}`, { n: row.version_no }))
      setDialog(null)
      sel.saved({ kind: 'edit' })
    } catch (err) {
      const refusals = refusalsOf(err)
      setDialog((d) => (d ? { ...d, refusals, errorKey: refusals ? null : conflictKey(err) } : d))
    }
  }

  // Harness only: confirm the initial dialog once, one frame after the list has loaded.
  const autoDone = useRef(false)
  useEffect(() => {
    if (!props.submitDialogOnMount || autoDone.current || !dialog || !dialogRow) return
    autoDone.current = true
    const frame = requestAnimationFrame(() => void confirm())
    return () => cancelAnimationFrame(frame)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [dialogRow])

  const detail = selected ? (
    <OfficialFormDetail
      key={selected.id}
      form={selected.id}
      rows={rows}
      printLanguages={printLanguages[selected.id] ?? []}
      busy={busy}
      loading={list.isLoading}
      onClose={sel.close}
      onStarter={() => void download(() => officialFormTemplatesApi.starter(selected.id), `${selected.id}-starter.docx`)}
      onDownload={(r) => void download(() => officialFormTemplatesApi.download(r.id), `${nameOf(r)}.docx`)}
      onPreview={(r, lang) =>
        void download(() => officialFormTemplatesApi.preview(r.id, lang), `${nameOf(r)}-preview-${lang}.docx`)
      }
      onAction={(r, action) => {
        transition.reset()
        setDialog({ action, id: r.id, reason: '', errorKey: null, refusals: null })
      }}
      onUpload={(locale, file) => doUpload(selected.id, locale, file)}
      onCopyDefault={(locale) => doCopyDefault(selected.id, locale)}
      onCopyNewStandard={(row) => doCopyNewStandard(row)}
      initialUploadOpen={props.initialUploadOpen}
      initialCopyOpen={props.initialCopyOpen}
      initialCopyError={props.initialCopyError}
      initialFile={props.initialFile}
      submitUploadOnMount={props.submitUploadOnMount}
    />
  ) : (
    <></>
  )

  return (
    <>
      <PageHeader eyebrow={t('officialForms.eyebrow')} title={t('officialForms.title')} lede={t('officialForms.lede')} />
      <Tabs
        idPrefix="official-forms"
        aria-label={t('officialForms.tabs.label')}
        items={[
          { id: 'forms', label: t('officialForms.tabs.forms') },
          { id: 'constants', label: t('officialForms.tabs.constants') },
        ]}
        selected={tab}
        onChange={setTab}
      />
      {tab === 'constants' ? (
        <div className="lf-tabpanel" role="tabpanel" id="official-forms-panel-constants" aria-labelledby="official-forms-tab-constants">
          <TemplateConstantsTab
            initialConstant={props.initialConstant}
            initialDelete={props.initialConstantDelete}
            initialName={props.initialConstantName}
            submitOnMount={props.submitConstantOnMount}
          />
        </div>
      ) : (
        <div className="lf-tabpanel" role="tabpanel" id="official-forms-panel-forms" aria-labelledby="official-forms-tab-forms">
        {/* T-5472: "Word only" is said only while it is true. With the Word-to-PDF converter on
         *  (`word_pdf` of the list) the two sentences about it are not shown; the platform-rendered one is. */}
        {(list.data?.word_pdf !== true || (selected !== null && !usesCompanyTemplate(selected.id))) && (
          <Banner tone="info">
            <span data-testid="official-forms-notice">
              {selected && !usesCompanyTemplate(selected.id)
                ? t('officialForms.notice.platformRenderedShort')
                : selected && isShippedTemplateForm(selected.id)
                  ? t('officialForms.notice.wordOnly')
                  : t('officialForms.notice.printsPending')}
            </span>
          </Banner>
        )}
        <QueryStateBoundary
          state={list.isError ? classifyError(list.error) : 'success'}
          onRetry={() => void list.refetch()}
        >
          <ListDetail
            screen="admin.official-forms"
            listLabel={t('officialForms.list.label')}
            listDefault={45}
            defaultSelectId={OFFICIAL_TEMPLATE_FORMS[0].id}
            onDefaultSelect={sel.select}
            detailOpen={selected !== null}
            onClose={sel.close}
            escapeCloses={dialog === null}
            list={
              <DataTable
                density="compact"
                columns={columns}
                data={[...OFFICIAL_TEMPLATE_FORMS]}
                isLoading={list.isLoading}
                getRowId={(f) => f.id}
                rowProps={(f) => ({ 'data-testid': `official-form-row-${f.id}` })}
                selectedId={sel.selectedId}
                onRowClick={(f) => sel.select(f.id)}
                emptyMessage={t('officialForms.pick')}
                labels={{ loading: t('officialForms.loading'), retry: t('officialForms.retry') }}
              />
            }
            detail={detail}
            empty={
              <div className="lf-card__body">
                <EmptyState title={t('officialForms.pick')} data-testid="official-forms-pick" />
              </div>
            }
          />
        </QueryStateBoundary>
        </div>
      )}
      {dialog && dialogRow && (
        <ReasonDialog
          action={dialog.action}
          row={dialogRow}
          rows={rowsOf(rows, dialogRow.form)}
          formLabel={formLabel(dialogRow.form)}
          reason={dialog.reason}
          onReason={(reason) => setDialog((d) => (d ? { ...d, reason } : d))}
          loading={transition.isPending}
          errorKey={dialog.errorKey}
          refusals={dialog.refusals}
          onConfirm={() => void confirm()}
          onCancel={() => setDialog(null)}
        />
      )}
    </>
  )
}
