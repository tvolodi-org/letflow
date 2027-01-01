/** DocumentActions — T-1334 / C14. The action bar of the asset document view: Issue and Discard (draft), Reverse
 *  (posted), Edit (draft, opens the form in the view), Retry posting and Cancel document (REQ-756 criterion 4: an
 *  issued document whose posting was never started, and a reversed document). A button shows only when the user's access
 *  lists the atom of its route and the state allows it; the server stays the authority. Confirm dialogs for discard and
 *  issue, a reason dialog for reverse and for cancel. A refusal keeps its sentence: the bar stays while it has a refusal
 *  to show or a dialog open, even when the re-read after someone was faster leaves no action at all. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { assetsQueryKeys } from '../assetsQueryKeys'
import { assetDocumentsApi, type AssetDocument } from './assetDocuments.api'
import { checkMessages, openingReasonMessageId } from './openingForm'
import { REVERSE_REASONS, TEXT_MAX, actionsFor, documentErrorInfo, documentErrorMessageId, reasonTextError } from './documentsModel'

type Dlg = 'discard' | 'issue' | 'reverse' | 'cancel' | null

/** The refusals of the retry and the cancel routes that mean someone was faster: the document is read again. */
const RACED = ['posting_pending', 'document_posted', 'document_cancelled']

export function DocumentActions({ doc, onEdit }: { doc: AssetDocument; onEdit?: () => void }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const qc = useQueryClient()
  const navigate = useNavigate()
  const [dlg, setDlg] = useState<Dlg>(null)
  const [error, setError] = useState<string | null>(null)
  const [code, setCode] = useState('')
  const [text, setText] = useState('')
  const [touched, setTouched] = useState(false)
  const acts = actionsFor(doc.state, can, doc.kind, doc.posting_missing === true)
  const opening = doc.kind === 'opening'
  const [checkResult, setCheckResult] = useState<string[] | null>(null)
  const [checkError, setCheckError] = useState(false)

  const close = () => {
    setDlg(null)
    setError(null)
    setCode('')
    setText('')
    setTouched(false)
  }
  /** A fresh dialog starts without the refusal of the last one: its sentence belongs to that action. */
  const openDlg = (which: Dlg) => {
    setError(null)
    setDlg(which)
  }
  const refresh = async () => {
    await qc.invalidateQueries({ queryKey: assetsQueryKeys.document(tenantId, doc.id) })
    await qc.invalidateQueries({ queryKey: assetsQueryKeys.documentsAll(tenantId) })
  }
  const run = useMutation({
    mutationFn: async (what: 'discard' | 'issue' | 'reverse' | 'retry' | 'cancel') => {
      switch (what) {
        case 'discard': return assetDocumentsApi.discard(doc.id)
        case 'issue': return assetDocumentsApi.issue(doc.id)
        case 'reverse': return assetDocumentsApi.reverse(doc.id, { reason_code: code, ...(text.trim() !== '' ? { reason_text: text } : {}) })
        case 'retry': return assetDocumentsApi.post(doc.id)
        case 'cancel': return assetDocumentsApi.cancel(doc.id, { reason: text.trim() })
      }
    },
    onSuccess: async (_d, what) => {
      close()
      if (what === 'discard') {
        await qc.invalidateQueries({ queryKey: assetsQueryKeys.documentsAll(tenantId) })
        navigate('/admin/assets/documents')
        return
      }
      await refresh()
    },
    onError: async (e) => {
      const info = documentErrorInfo(e)
      const line = info.lineNo
      // An opening has its own texts for the line reasons (`not_linked` is about the location there).
      const own = opening && info.reason !== undefined ? openingReasonMessageId(info.reason, info.field) : null
      const msg = t(own ?? documentErrorMessageId(e))
      // A header-level refusal (the document's location is not linked to its department) names no line.
      const headerLevel = own === null && info.reason === 'not_linked'
      setError(line !== undefined && !headerLevel ? `${intl.formatMessage({ id: 'assets.doc.error.line' }, { line })} ${msg}` : msg)
      // Someone was faster: the document is read again, so the screen shows what it is now.
      if (info.reason !== undefined && RACED.includes(info.reason)) await refresh()
    },
  })

  const check = useMutation({
    mutationFn: () => assetDocumentsApi.check(doc.id),
    onSuccess: (r) => {
      setCheckError(false)
      setCheckResult(checkMessages(r, (id, values) => intl.formatMessage({ id }, values)))
    },
    onError: () => {
      setCheckResult(null)
      setCheckError(true)
    },
  })

  const reasonError = dlg === 'reverse'
    ? (code === '' ? 'assets.doc.error.field_required' : reasonTextError(code, text))
    : dlg === 'cancel'
      ? (text.trim() === '' ? 'assets.doc.error.reasonRequired' : reasonTextError('', text))
      : null
  const shownReasonError = touched && reasonError ? t(reasonError) : undefined
  const submitReason = () => {
    setTouched(true)
    if (reasonError) return
    run.mutate(dlg === 'reverse' ? 'reverse' : 'cancel')
  }

  if (!acts.edit && !acts.discard && !acts.issue && !acts.reverse && !acts.retry && !acts.cancel && !error && dlg === null) return null
  return (
    <div className="lf-btn-row" data-testid="document-actions">
      {acts.edit && onEdit && <Button variant="secondary" onClick={onEdit}>{t('assets.doc.action.edit')}</Button>}
      {acts.issue && opening && (
        <Button variant="secondary" loading={check.isPending} onClick={() => check.mutate()}>{t('assets.doc.action.check')}</Button>
      )}
      {acts.issue && <Button variant="primary" onClick={() => openDlg('issue')}>{t('assets.doc.action.issue')}</Button>}
      {acts.discard && <Button variant="danger" onClick={() => openDlg('discard')}>{t('assets.doc.action.discard')}</Button>}
      {acts.retry && (
        <Button variant="primary" loading={run.isPending && run.variables === 'retry'} onClick={() => { setError(null); run.mutate('retry') }}>
          {t('assets.doc.action.retry')}
        </Button>
      )}
      {acts.reverse && <Button variant="danger" onClick={() => openDlg('reverse')}>{t('assets.doc.action.reverse')}</Button>}
      {acts.cancel && <Button variant="danger" onClick={() => openDlg('cancel')}>{t('assets.doc.action.cancel')}</Button>}
      {error && dlg === null && <span role="alert" data-testid="action-error">{error}</span>}
      {checkError && <span role="alert" data-testid="check-error">{t('assets.doc.check.failed')}</span>}
      {checkResult !== null && (
        <div role="status" data-testid="check-result">
          {checkResult.length === 0 ? (
            <p>{t('assets.doc.check.ok')}</p>
          ) : (
            <ul>
              {checkResult.map((m, i) => <li key={i}>{m}</li>)}
            </ul>
          )}
        </div>
      )}

      <ConfirmDialog
        open={dlg === 'discard'}
        title={t('assets.doc.discard.title')}
        body={t('assets.doc.discard.body')}
        confirmText={t('assets.doc.action.discard')}
        cancelText={t('assets.doc.dialog.back')}
        confirmVariant="danger"
        isLoading={run.isPending}
        error={error}
        onConfirm={() => run.mutate('discard')}
        onCancel={close}
      />
      <ConfirmDialog
        open={dlg === 'issue'}
        title={t('assets.doc.issue.title')}
        body={t(opening ? 'assets.doc.issue.bodyOpening' : 'assets.doc.issue.body')}
        confirmText={t('assets.doc.action.issue')}
        cancelText={t('assets.doc.dialog.back')}
        isLoading={run.isPending}
        error={error}
        onConfirm={() => run.mutate('issue')}
        onCancel={close}
      />
      <Dialog
        open={dlg === 'reverse'}
        title={t('assets.doc.reverse.title')}
        confirmText={t('assets.doc.action.reverse')}
        cancelText={t('assets.doc.dialog.back')}
        confirmVariant="danger"
        isLoading={run.isPending}
        error={error}
        onConfirm={submitReason}
        onCancel={close}
        testId="reason-dialog"
      >
        {/* REQ-761: a change of kind moves two registers, so its reversal says what happens to both. */}
        {doc.kind === 'kind_change' && <p data-testid="reverse-kind-change-note">{t('assets.doc.reverse.kindChangeNote')}</p>}
        <Select
          label={t('assets.doc.reason.code')}
          value={code}
          onChange={setCode}
          options={REVERSE_REASONS.map((r) => ({ value: r, label: t(`assets.doc.reverseReason.${r}`) }))}
          placeholder={t('assets.doc.reason.choose')}
          error={touched && code === '' ? t('assets.doc.error.field_required') : undefined}
        />
        <Field label={t('assets.doc.reason.text')} error={shownReasonError} hint={t('assets.doc.reason.hint')}>
          <textarea value={text} maxLength={TEXT_MAX + 1} rows={3} onChange={(e) => setText(e.target.value)} />
        </Field>
      </Dialog>
      <Dialog
        open={dlg === 'cancel'}
        title={t('assets.doc.cancel.title')}
        subtitle={t('assets.doc.cancel.body')}
        confirmText={t('assets.doc.action.cancel')}
        cancelText={t('assets.doc.dialog.back')}
        confirmVariant="danger"
        isLoading={run.isPending}
        error={error}
        onConfirm={submitReason}
        onCancel={close}
        testId="cancel-dialog"
      >
        <Field label={t('assets.doc.cancel.reason')} error={shownReasonError} hint={t('assets.doc.cancel.reasonHint')}>
          <textarea value={text} maxLength={TEXT_MAX + 1} rows={3} onChange={(e) => setText(e.target.value)} />
        </Field>
      </Dialog>
    </div>
  )
}
