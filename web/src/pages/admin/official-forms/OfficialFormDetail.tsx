/** OfficialFormDetail — T-1983. The detail panel of one official form: header actions (starter, upload), the current
 *  state per language, the upload section with the refusal list, and the version history with the row actions.
 *  No modal for editing (design-system rule 2a); the reason dialog is the page's. */
import { useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { X } from 'lucide-react'
import type { OfficialFormTemplateMeta, TemplateAction, TemplateLocale, TemplateRefusal, TemplateWarning } from '@/api/officialFormTemplates'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { DropZone } from '@/components/ui/DropZone'
import { FormSection } from '@/components/ui/FormSection'
import { RowMenu, type RowMenuItem } from '@/components/ui/RowMenu'
import { Select } from '@/components/ui/Select'
import { StatusPill } from '@/components/ui/StatusPill'
import { formatDate } from '@/i18n/format'
import { CopyDefaultDialog } from './CopyDefaultDialog'
import { FieldPicker } from './FieldPicker'
import { RefusalList } from './RefusalList'
import {
  TEMPLATE_LOCALES,
  currentCopy,
  formState,
  knownReasonId,
  rollbackable,
  rowsOf,
  standardState,
  usesCompanyTemplate,
  isShippedTemplateForm,
} from './officialFormsModel'
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface CopyResult {
  ok: boolean
  errorKey: string | null
}

/** The answer of the one click that copies the new standard (REQ-944 part 5): the two calls are
 *  the copy of the standard and the retire of the copy that is behind; nothing is activated. */
export interface CopyNewStandardResult {
  ok: boolean
  /** The message id of the refusal; null when the two calls went through. */
  errorKey: string | null
  /** The id of the new draft, when the copy went through (it stands even when the retire failed). */
  draftId: string | null
}

export interface UploadResult {
  ok: boolean
  refusals: TemplateRefusal[] | null
  errorKey: string | null
  /** The warnings of an accepted template: names that print blank, marks that print as typed. */
  warnings?: TemplateWarning[]
}

interface Props {
  form: string
  rows: OfficialFormTemplateMeta[]
  /** T-5464: the languages of this form that come out of ONE file (the labour contract: one
   *  Word file with a Kazakh and a Russian column). The server says it. An empty list means
   *  the form prints a file per language, so the screen speaks of every language apart. */
  printLanguages?: string[]
  busy: boolean
  /** The list is still loading: no "standard" claim and no empty text yet. */
  loading: boolean
  onClose: () => void
  onStarter: () => void
  onDownload: (row: OfficialFormTemplateMeta) => void
  onPreview: (row: OfficialFormTemplateMeta, lang: 'ru' | 'kk') => void
  onAction: (row: OfficialFormTemplateMeta, action: TemplateAction) => void
  onUpload: (locale: TemplateLocale, file: File) => Promise<UploadResult>
  onCopyDefault: (locale: TemplateLocale) => Promise<CopyResult>
  /** One click that copies the new standard of the form and retires the copy that is behind
   *  (REQ-944 part 5). The new row is a draft; nothing is activated. */
  onCopyNewStandard: (row: OfficialFormTemplateMeta) => Promise<CopyNewStandardResult>
  /** Harness only. */
  initialUploadOpen?: boolean
  initialCopyOpen?: boolean
  initialCopyError?: string
  initialFile?: File
  submitUploadOnMount?: boolean
}

const PREVIEW_LABEL = { ru: 'officialForms.row.previewRu', kk: 'officialForms.row.previewKk' } as const
const TONE = { draft: ['info', 'ring'], active: ['success', 'dot'], retired: ['neutral', 'dash'] } as const

export function OfficialFormDetail(props: Props) {
  const { form, rows, busy, loading, onClose, onStarter, onDownload, onPreview, onAction, onUpload, onCopyDefault, onCopyNewStandard } = props
  /** T-5464: the paper of this form does not change with the language, so "Current" is ONE
   *  line naming the two languages, not a line per language. */
  const onePaper = (props.printLanguages ?? []).length > 1
  const intl = useIntl()
  const locale = intl.locale
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const formRows = rowsOf(rows, form)
  const state = formState(formRows)
  const [open, setOpen] = useState(props.initialUploadOpen ?? false)
  const [file, setFile] = useState<File | null>(props.initialFile ?? null)
  const [uploadLocale, setUploadLocale] = useState<TemplateLocale>('default')
  const [uploading, setUploading] = useState(false)
  const [result, setResult] = useState<UploadResult | null>(null)
  const [accepted, setAccepted] = useState<{ form: string; warnings: TemplateWarning[] } | null>(null)
  const [copyOpen, setCopyOpen] = useState(props.initialCopyOpen ?? false)
  const [copying, setCopying] = useState(false)
  const [copyError, setCopyError] = useState<string | null>(props.initialCopyError ?? null)
  const [copyingNew, setCopyingNew] = useState(false)
  const [newStandardError, setNewStandardError] = useState<string | null>(null)
  /** The row of the version history that is selected: after the one click it is the new draft. */
  const [selectedRowId, setSelectedRowId] = useState<string | null>(null)

  const submit = async (f: File) => {
    setUploading(true)
    setResult(null)
    setAccepted(null)
    const r = await onUpload(uploadLocale, f)
    setUploading(false)
    if (r.ok) {
      setOpen(false)
      setFile(null)
      if (r.warnings?.length) setAccepted({ form, warnings: r.warnings })
    } else {
      setResult(r)
    }
  }
  // Harness only: submit the initial file once, one frame after mount (the screenshot tool cannot click).
  useEffect(() => {
    if (!props.submitUploadOnMount || !file) return
    const frame = requestAnimationFrame(() => void submit(file))
    return () => cancelAnimationFrame(frame)
    // Once on mount: the harness file is fixed.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  const date = (v: string | null) => (v ? formatDate(v, { year: 'numeric', month: 'numeric', day: 'numeric' }, locale) : '—')
  const langName = (l: string) => t(`officialForms.locale.${l}`)
  const byId = new Map(formRows.map((r) => [r.id, r]))
  /** A form the platform prints itself (the month sheet, T-4415): the print reads the shipped
   *  layout and never an own copy of the template, so the panel offers no template action and
   *  says why (owner checklist 13 and 23: no dead button, no promise the print does not keep). */
  const ownTemplate = usesCompanyTemplate(form)
  /** The copy the print reads (REQ-944): the screen speaks of ONE row per form, and the standard
   *  of that row is what the button of the new standard is about. */
  const uiLocale: UiLocale = locale === 'ru' || locale === 'kk' ? locale : 'en'
  const current = ownTemplate ? currentCopy(rows, form, uiLocale) : null
  const standard = current ? standardState(current) : null
  /** The standard of the current copy moved (or is not known): the company can take the new one. */
  const standardMoved = standard === 'outdated' || standard === 'unknown'
  /** ONE line beside the button: what the print uses until the new draft is activated. It is muted
   *  text, not the faint ink: the design system forbids the faint ink for readable text. */
  const newStandardNote = standardMoved ? 'officialForms.standard.printBetween' : null

  /** The one click (REQ-944 part 5): the new standard is copied as a draft and the copy that is
   *  behind is retired. Nothing is activated, and nothing is undone when the retire fails. */
  const copyNewStandard = async () => {
    if (!current || copyingNew) return
    setCopyingNew(true)
    setNewStandardError(null)
    const r = await onCopyNewStandard(current)
    setCopyingNew(false)
    // The new draft stands even when the retire failed: the screen points at it either way.
    if (r.draftId) setSelectedRowId(r.draftId)
    if (!r.ok) setNewStandardError(r.errorKey)
  }

  /** The preview shown in the row: the language of the row; for the language-free row, the screen's (ru for en). */
  const previewLang = (r: OfficialFormTemplateMeta): 'ru' | 'kk' =>
    r.locale === 'kk' || (r.locale === 'default' && locale === 'kk') ? 'kk' : 'ru'

  const rowActions = (r: OfficialFormTemplateMeta): RowMenuItem[] => {
    const items: RowMenuItem[] = []
    if (r.locale === 'default') {
      const other = previewLang(r) === 'ru' ? 'kk' : 'ru'
      items.push({ id: 'preview', label: t(PREVIEW_LABEL[other]), testId: 'official-form-preview-other', busy, onSelect: () => onPreview(r, other) })
    }
    items.push(
      { id: 'download', label: t('officialForms.row.download'), testId: 'official-form-download', busy, onSelect: () => onDownload(r) },
      {
        // T-5434: the menu of the version holds the other language of the preview, Download, Retire
        // and Restore (the approved table), and the two destructive acts stand last, after the
        // line, in red. "Discard", "Switch back to standard" and "Retire" are the SAME act: the
        // product asks before it with the danger variant of the dialog (ReasonDialog.tsx:50) and
        // writes it as the retire action (OfficialFormTemplatesPage.tsx:244), so all three names
        // stand in the danger group, in the order of the table.
        id: 'retire',
        label: t(r.status === 'draft' ? 'officialForms.row.discard' : r.status === 'active' ? 'officialForms.row.switchBack' : 'officialForms.dialog.retire'),
        testId: 'official-form-retire',
        danger: true,
        lockedReason: r.status === 'retired' ? t('officialForms.lock.retired') : undefined,
        onSelect: () => onAction(r, 'retire'),
      },
      {
        id: 'rollback',
        label: t('officialForms.row.rollback'),
        testId: 'official-form-rollback',
        danger: true,
        lockedReason: rollbackable(r) ? undefined : t('officialForms.lock.rollback'),
        onSelect: () => onAction(r, 'rollback'),
      },
    )
    return items
  }

  const columns: DataTableColumn<OfficialFormTemplateMeta>[] = [
    {
      id: 'version',
      header: t('officialForms.col.version'),
      render: (r) => {
        const src = r.rollback_of ? byId.get(r.rollback_of) : undefined
        return (
          <>
            <span className="mono">v{r.version_no}</span>
            <br />
            <span className="caption lf-faint">{langName(r.locale)}</span>
            {src && (
              <>
                <br />
                <span className="caption lf-faint">{t('officialForms.note.copyOf', { n: src.version_no })}</span>
              </>
            )}
          </>
        )
      },
    },
    {
      id: 'status',
      header: t('officialForms.col.status'),
      render: (r) => {
        const reasonId = r.reason_code == null ? null : knownReasonId(r.reason_code)
        return (
          <>
            <StatusPill tone={TONE[r.status][0]} glyph={TONE[r.status][1]}>
              {t(`officialForms.status.${r.status}`)}
            </StatusPill>
            {r.reason_code != null && (
              <>
                <br />
                <span className="caption lf-faint" title={t('officialForms.col.reason')}>
                  {reasonId ? t(reasonId) : <span className="mono">{r.reason_code}</span>}
                </span>
              </>
            )}
          </>
        )
      },
    },
    {
      id: 'dates',
      header: t('officialForms.col.dates'),
      render: (r) => (
        <>
          <span className="mono">{date(r.inserted_at)}</span> <span className="caption lf-faint">{t('officialForms.col.uploaded')}</span>
          {r.activated_at && (
            <>
              <br />
              <span className="mono">{date(r.activated_at)}</span> <span className="caption lf-faint">{t('officialForms.col.activeFrom')}</span>
            </>
          )}
          {r.retired_at && (
            <>
              <br />
              <span className="mono">{date(r.retired_at)}</span> <span className="caption lf-faint">{t('officialForms.col.retired')}</span>
            </>
          )}
        </>
      ),
    },
    {
      id: 'actions',
      header: t('officialForms.col.actions'),
      // T-5434: the row shows Preview and Activate (a draft); the rest stands in the row menu.
      render: (r) => {
        const lang = previewLang(r)
        return (
          <div className="lf-btn-row lf-of-actions">
            <Button variant="ghost" size="sm" disabled={busy} onClick={() => onPreview(r, lang)}>
              {t(r.locale === 'default' ? PREVIEW_LABEL[lang] : 'officialForms.row.preview')}
            </Button>
            {r.status === 'draft' && (
              <Button variant="secondary" size="sm" onClick={() => onAction(r, 'activate')}>
                {t('officialForms.row.activate')}
              </Button>
            )}
            <RowMenu row={`v${r.version_no}, ${langName(r.locale)}`} testId={`official-form-actions-${r.id}`} items={rowActions(r)} />
          </div>
        )
      },
    },
  ]

  const shipped = isShippedTemplateForm(form)

  return (
    <>
      <DetailHeader
        title={t(`officialForms.form.${form}.name`)}
        path={t(`officialForms.form.${form}.code`)}
        status={
          newStandardNote ? (
            <span
              id="official-form-new-standard-note"
              className="caption lf-muted"
              data-testid="official-form-new-standard-note"
            >
              {t(newStandardNote)}
            </span>
          ) : undefined
        }
        actions={
          <>
            {ownTemplate && (
              <>
                <Button variant="secondary" size="sm" disabled={busy} onClick={onStarter} data-testid="official-forms-starter">
                  {t(shipped ? 'officialForms.action.downloadTemplate' : 'officialForms.action.downloadStarter')}
                </Button>
                {!shipped && (
                  <Button variant="secondary" size="sm" disabled={busy} onClick={() => { setCopyError(null); setCopyOpen(true) }} data-testid="official-forms-copy-default">
                    {t('officialForms.action.copyDefault')}
                  </Button>
                )}
                {/* The one click that takes the new standard (REQ-944 part 5): the button shows only
                    when the standard of the CURRENT COPY moved (or is not known). */}
                {standardMoved && (
                  <Button
                    variant="secondary"
                    size="sm"
                    disabled={busy || copyingNew}
                    loading={copyingNew}
                    onClick={() => void copyNewStandard()}
                    aria-describedby={newStandardNote ? 'official-form-new-standard-note' : undefined}
                    data-testid="official-form-copy-new-standard"
                  >
                    {t('officialForms.standard.copyNew')}
                  </Button>
                )}
                <Button variant="primary" size="sm" onClick={() => setOpen((o) => !o)} data-testid="official-forms-upload-toggle">
                  {t('officialForms.action.upload')}
                </Button>
              </>
            )}
            <Button variant="ghost" size="sm" iconOnly label={t('officialForms.close')} icon={<X className="lf-icon" aria-hidden="true" />} onClick={onClose} />
          </>
        }
      />
      <div className="lf-card__body lf-form">
        {/* The refusal of the one click is a write error the user must act on: it is a danger
            Banner (role="alert"), so a screen reader is told that the pair is half done. */}
        {newStandardError && (
          <Banner tone="danger">
            <span data-testid="official-form-new-standard-error">{t(newStandardError)}</span>
          </Banner>
        )}
        {!ownTemplate && (
          <Banner tone="info">
            <span data-testid="official-forms-platform-rendered">{t('officialForms.notice.platformRendered')}</span>
          </Banner>
        )}
        {accepted?.form === form && (
          <Banner tone="warning" title={t('officialForms.warning.lead')}>
            <ul data-testid="official-forms-warnings">
              {accepted.warnings.map((w, i) => (
                <li key={i} data-testid="official-forms-warning">
                  {t(`officialForms.warning.${w.code}`)}
                  {w.name && (
                    <>
                      {' '}
                      <span className="mono">{`{{${w.name}}}`}</span>
                    </>
                  )}
                </li>
              ))}
            </ul>
          </Banner>
        )}
        <FormSection title={t('officialForms.section.current')}>
          <ul data-testid="official-forms-current" aria-busy={loading || undefined}>
            {!loading &&
              (onePaper ? (
                // The languages share one file: one line, and the copy of the company is the row of
                // the locale `default` (the row that serves every language).
                <li key="both">
                  {ownTemplate && state.active.some((r) => r.locale === 'default')
                    ? t('officialForms.current.own', {
                        lang: langName('both'),
                        n: state.active.find((r) => r.locale === 'default')?.version_no ?? 0,
                        date: date(state.active.find((r) => r.locale === 'default')?.activated_at ?? null),
                      })
                    : t(shipped ? 'officialForms.current.standardForm' : 'officialForms.current.standard', {
                        lang: langName('both'),
                      })}
                </li>
              ) : (
                TEMPLATE_LOCALES.filter((l) => l !== 'default' || state.active.some((r) => r.locale === 'default')).map((l) => {
                  const a = state.active.find((r) => r.locale === l)
                  return (
                    <li key={l}>
                      {a && ownTemplate
                        ? t('officialForms.current.own', { lang: langName(l), n: a.version_no, date: date(a.activated_at) })
                        : t(shipped ? 'officialForms.current.standardForm' : 'officialForms.current.standard', {
                            lang: langName(l),
                          })}
                    </li>
                  )
                })
              ))}
          </ul>
        </FormSection>

        {ownTemplate && (
          <FormSection title={t('officialForms.howto.title')}>
            <ol className="lf-of-howto" data-testid="official-forms-howto">
              {/* A shipped Word form has no copy step: the download is the template (T-5358). Its
                  steps 3 and 4 speak about that template ("Скачайте шаблон"), so they carry their
                  own wording (T-5464, the chief designer, 30 Dec 2026). */}
              {(shipped
                ? ['download', 'shipped.3', 'shipped.4', '5', '6']
                : ['1', '2', '3', '4', '5', '6']
              ).map((n) => (
                <li key={n}>{t(`officialForms.howto.${n}`)}</li>
              ))}
            </ol>
          </FormSection>
        )}

        {ownTemplate && (
          <FormSection title={t('officialForms.fields.title')}>
            <FieldPicker form={form} />
          </FormSection>
        )}

        {ownTemplate && open && (
          <FormSection title={t('officialForms.section.upload')}>
            <div data-testid="official-forms-upload">
              <Select
                label={t('officialForms.upload.language')}
                value={uploadLocale}
                onChange={(v) => setUploadLocale(v as TemplateLocale)}
                options={TEMPLATE_LOCALES.map((l) => ({ value: l, label: langName(l) }))}
              />
              <DropZone
                accept=".docx"
                maxBytes={1048576}
                title={t('officialForms.upload.drop')}
                limits={t('officialForms.upload.limits')}
                invalidText={t('officialForms.upload.invalid')}
                chosen={file ? { file } : null}
                onFile={(f) => {
                  setFile(f)
                  setResult(null)
                }}
              />
              {result?.refusals && <RefusalList refusals={result.refusals} />}
              {result && !result.refusals && result.errorKey && (
                <Banner tone="danger">
                  <span data-testid="official-forms-upload-error">{t(result.errorKey)}</span>
                </Banner>
              )}
              <div className="lf-btn-row">
                <Button variant="primary" disabled={!file} loading={uploading} onClick={() => file && void submit(file)} data-testid="official-forms-upload-submit">
                  {t('officialForms.upload.submit')}
                </Button>
                <Button variant="secondary" disabled={uploading} onClick={() => setOpen(false)}>
                  {t('officialForms.upload.cancel')}
                </Button>
              </div>
            </div>
          </FormSection>
        )}

        {ownTemplate && (
          <FormSection title={t('officialForms.section.versions')}>
            <DataTable
              density="compact"
              columns={columns}
              data={formRows}
              isLoading={loading}
              getRowId={(r) => r.id}
              selectedId={selectedRowId}
              emptyMessage={t('officialForms.versions.empty')}
              emptyText={t('officialForms.versions.emptyText')}
              labels={{ loading: t('officialForms.loading'), retry: t('officialForms.retry') }}
            />
          </FormSection>
        )}
      </div>
      {copyOpen && (
        <CopyDefaultDialog
          loading={copying}
          errorKey={copyError}
          onCancel={() => setCopyOpen(false)}
          onConfirm={(l) => {
            setCopying(true)
            setCopyError(null)
            void onCopyDefault(l).then((r) => {
              setCopying(false)
              if (r.ok) setCopyOpen(false)
              else setCopyError(r.errorKey)
            })
          }}
        />
      )}
    </>
  )
}
