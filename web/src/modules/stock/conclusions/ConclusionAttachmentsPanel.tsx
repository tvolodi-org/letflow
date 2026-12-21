/** ConclusionAttachmentsPanel — BP-STOCK-59 / X4 slice X2 (design `docs/bp/stock/conclusions-x4-attachment.md`
 *  section 1): the Documents tab of the conclusion panel — the files kept with the conclusion (the scan of the paper
 *  the authority gave and its annexes). Four actions: Add, Open, Replace, Delete.
 *
 *  The rules are the server's: the list says what the caller may do (`can_write`), the state of the conclusion
 *  decides the write (a registered conclusion takes a new file, never a replaced or a deleted one — EEC Decision
 *  45, item 3: an issued conclusion is not changed), and a refusal is shown at the Add button in the user's
 *  language. The panel draws no rule of its own: what the server refuses is written down, not decided here. */
import { useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { ExternalLink, RefreshCw, Trash2 } from 'lucide-react'
import { useAuth } from '@/auth/AuthContext'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { EmptyState } from '@/components/ui/EmptyState'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill } from '@/components/ui/StatusPill'
import { useToast } from '@/hooks/useToast'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { formatStockDateTime } from '../register/stockRegisterModel'
import { conclusionFilesApi, type ConclusionFile } from './conclusionAttachments.api'

/** The reasons of the server this panel knows by name; anything else is the generic refusal. */
const REASONS = [
  'document_too_large', 'document_type_not_allowed', 'document_malformed', 'file_required',
  'file_name_invalid', 'owner_cap_reached', 'field_not_allowed', 'conclusion_registered',
  'conclusion_cancelled', 'photo_locked', 'storage_quota_exceeded', 'upload_rate_exceeded',
  'scan_unavailable', 'gone', 'forbidden', 'generic',
]

/** The reason of a refusal, as the server wrote it. */
export function reasonOf(error: unknown): string {
  const e = error as { status?: number; details?: { reason?: string } } | null
  const reason = e?.details?.reason
  if (reason && REASONS.includes(reason)) return reason
  if (e?.status === 404) return 'gone'
  if (e?.status === 403) return 'forbidden'
  return 'generic'
}

/** The object URL of the file opened last: the new tab reads it, so it lives until the next file is opened. */
let lastOpenedUrl: string | null = null

/** Opens the fetched bytes in a new tab (an anchor with `target="_blank"`, clicked once). */
function openInNewTab(blob: Blob) {
  if (lastOpenedUrl) URL.revokeObjectURL(lastOpenedUrl)
  lastOpenedUrl = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = lastOpenedUrl
  a.target = '_blank'
  a.rel = 'noopener noreferrer'
  document.body.appendChild(a)
  a.click()
  document.body.removeChild(a)
}

function useT() {
  const intl = useIntl()
  return (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id: `stock.concl.${id}` }, values)
}

export function ConclusionAttachmentsPanel({ conclusionId }: { conclusionId: string }) {
  const intl = useIntl()
  const t = useT()
  const toast = useToast()
  const qc = useQueryClient()
  const tenantId = useAuth().session?.tenant_id ?? ''
  const key = stockQueryKeys.conclusionFiles(tenantId, conclusionId)
  const query = useQuery({
    queryKey: key,
    queryFn: () => conclusionFilesApi.list(conclusionId),
    retry: false,
  })
  const data = query.data
  const files = data?.attachments ?? []
  const state: RendererState = query.isError ? classifyError(query.error) : query.isPending ? 'loading' : 'success'

  const [busy, setBusy] = useState<string | null>(null)
  const [refusal, setRefusal] = useState<string | null>(null)
  const [deleting, setDeleting] = useState<ConclusionFile | null>(null)
  // the row a picked file belongs to; null = the file is added
  const pending = useRef<string | null>(null)
  const input = useRef<HTMLInputElement | null>(null)

  // the size limit of a file, in MB, as the server states it (the design takes 10 MiB, assumption A-2)
  const maxMb = data?.limits ? Math.round(data.limits.max_bytes / (1024 * 1024)) : 10
  const refusalText = (reason: string | null) =>
    reason === null
      ? null
      : reason === 'document_too_large'
        ? t('err.document_too_large', { max: maxMb })
        : t(`err.${reason}`)

  const refresh = async () => {
    await qc.invalidateQueries({ queryKey: key })
  }
  const fail = (error: unknown) => setRefusal(reasonOf(error))

  const pick = (attachmentId: string | null) => {
    pending.current = attachmentId
    input.current?.click()
  }

  const onPicked = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    e.target.value = ''
    const target = pending.current
    pending.current = null
    if (!file) return
    setBusy(target ? `replace:${target}` : 'add')
    setRefusal(null)
    try {
      if (target) await conclusionFilesApi.replace(conclusionId, target, file)
      else await conclusionFilesApi.add(conclusionId, file)
      toast.success(t(target ? 'docs.done.replace' : 'docs.done.add'))
      await refresh()
    } catch (error) {
      fail(error)
    } finally {
      setBusy(null)
    }
  }

  const openFile = async (file: ConclusionFile) => {
    setBusy(`open:${file.id}`)
    setRefusal(null)
    try {
      const { blob } = await conclusionFilesApi.content(conclusionId, file.id)
      openInNewTab(blob)
    } catch (error) {
      fail(error)
    } finally {
      setBusy(null)
    }
  }

  const confirmDelete = async () => {
    const target = deleting
    if (!target) return
    setBusy(`delete:${target.id}`)
    setRefusal(null)
    try {
      await conclusionFilesApi.remove(conclusionId, target.id)
      setDeleting(null)
      toast.success(t('docs.done.delete'))
      await refresh()
    } catch (error) {
      setDeleting(null)
      fail(error)
    } finally {
      setBusy(null)
    }
  }

  // the server says what the caller may do; the state of the conclusion decides the write
  const canWrite = data?.can_write === true
  const draft = data?.state === 'draft'
  const registered = data?.state === 'registered'
  const cancelled = data?.state === 'cancelled'
  const addAllowed = canWrite && !cancelled
  const changeAllowed = canWrite && draft

  const kind = (contentType: string | null) => {
    if (!contentType) return '—'
    if (contentType === 'application/pdf') return t('docs.kind.pdf')
    if (contentType.startsWith('image/')) return t('docs.kind.picture')
    return contentType
  }

  const size = (bytes: number | null) => {
    if (bytes == null) return '—'
    if (bytes < 1024 * 1024) return `${intl.formatNumber(bytes / 1024, { maximumFractionDigits: 0 })} KB`
    return `${intl.formatNumber(bytes / (1024 * 1024), { maximumFractionDigits: 1 })} MB`
  }

  const columns: DataTableColumn<ConclusionFile>[] = [
    {
      key: 'name',
      label: t('docs.col.name'),
      render: (f) => (
        <span className="lf-btn-row">
          <span>{f.file_name ?? '—'}</span>
          {f.is_main && <StatusPill tone="info">{t('docs.main')}</StatusPill>}
        </span>
      ),
    },
    { key: 'kind', label: t('docs.col.kind'), render: (f) => kind(f.content_type) },
    { key: 'size', label: t('docs.col.size'), mono: true, align: 'end', render: (f) => size(f.byte_size) },
    {
      key: 'added',
      label: t('docs.col.added'),
      mono: true,
      render: (f) => formatStockDateTime(f.inserted_at, { locale: intl.locale }),
    },
    { key: 'who', label: t('docs.col.who'), render: (f) => f.uploaded_by_label ?? '—' },
    {
      key: 'actions',
      label: '',
      align: 'end',
      // The panel of a record is narrow, so the three actions of a row are icon buttons with their name
      // as the accessible name and as the tooltip (the texts of the catalog, never a picture alone).
      render: (f) => (
        <span className="lf-btn-row">
          <Button
            variant="secondary"
            size="sm"
            iconOnly
            label={t('docs.open')}
            title={t('docs.open')}
            icon={<ExternalLink className="lf-icon" aria-hidden="true" />}
            disabled={busy !== null}
            onClick={() => void openFile(f)}
            data-testid={`conclusion-docs-open-${f.id}`}
          />
          {changeAllowed && (
            <Button
              variant="secondary"
              size="sm"
              iconOnly
              label={t('docs.replace')}
              title={t('docs.replace')}
              icon={<RefreshCw className="lf-icon" aria-hidden="true" />}
              disabled={busy !== null}
              onClick={() => pick(f.id)}
              data-testid={`conclusion-docs-replace-${f.id}`}
            />
          )}
          {changeAllowed && (
            <Button
              variant="danger"
              size="sm"
              iconOnly
              label={t('docs.delete')}
              title={t('docs.delete')}
              icon={<Trash2 className="lf-icon" aria-hidden="true" />}
              disabled={busy !== null}
              onClick={() => setDeleting(f)}
              data-testid={`conclusion-docs-delete-${f.id}`}
            />
          )}
        </span>
      ),
    },
  ]

  return (
    <section className="lf-form__section" data-testid="conclusion-documents">
      <div className="lf-btn-row">
        {addAllowed && (
          <Button variant="primary" size="sm" disabled={busy !== null} onClick={() => pick(null)} data-testid="conclusion-docs-add">
            {t('docs.add')}
          </Button>
        )}
        <input
          ref={input}
          type="file"
          className="sr-only"
          tabIndex={-1}
          aria-hidden="true"
          accept="application/pdf,image/*"
          onChange={(e) => void onPicked(e)}
          data-testid="conclusion-docs-file"
        />
      </div>
      {refusal && (
        <Banner tone="danger">
          <span data-testid="conclusion-docs-refusal">{refusalText(refusal)}</span>
        </Banner>
      )}
      {!canWrite && <Banner tone="info">{t('docs.readOnly')}</Banner>}
      {registered && <p className="caption lf-faint">{t('docs.state.registered')}</p>}
      {cancelled && <p className="caption lf-faint">{t('docs.state.cancelled')}</p>}
      <QueryStateBoundary state={state} onRetry={() => void query.refetch()}>
        {files.length === 0 ? (
          <EmptyState title={t('docs.empty.title')} text={t('docs.empty.text')} data-testid="conclusion-docs-empty" />
        ) : (
          <DataTable
            data={files}
            getRowId={(f) => f.id}
            columns={columns}
            emptyMessage={t('docs.empty.title')}
            labels={{
              loading: intl.formatMessage({ id: 'stock.common.loading' }),
              retry: intl.formatMessage({ id: 'stock.common.retry' }),
            }}
          />
        )}
      </QueryStateBoundary>
      <ConfirmDialog
        open={deleting !== null}
        title={t('docs.delete.title')}
        body={t('docs.delete.body')}
        confirmText={t('docs.delete')}
        cancelText={t('action.close')}
        confirmVariant="danger"
        isLoading={busy !== null}
        onConfirm={() => void confirmDelete()}
        onCancel={() => setDeleting(null)}
      />
    </section>
  )
}
