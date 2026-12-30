/** PrintTemplatesPage — REQ-614 (decision 0068 D8 S4): authoring screen for print-template overrides.
 *
 *  List, open, save-as-new-draft, activate and retire over the five REQ-579
 *  routes. The list never shows a layout; the opened row's layout fills the editor.
 *  Server errors go through describePrintOverrideError (safe text only).
 */
import React, { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { PageLayout } from '@/components/ui/PageLayout'
import { Button } from '@/components/ui/Button'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import {
  PRINT_OVERRIDE_LOCALES,
  describePrintOverrideError,
  documentPrintOverridesApi,
  isValidReasonCode,
  type PrintOverrideMeta,
  type PrintOverrideSaveBody,
} from '@/api/documentPrintOverrides'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useGlossary } from '@/i18n/glossary'
import { printTemplatesMessages } from './printTemplatesMessages'
import { Link } from 'react-router-dom'
import { P, useAccess } from '@/auth/access'
import { navMessages } from '@/components/layout/navMessages'
import { PrintLayoutEditor } from '@/components/admin/PrintLayoutEditor'
import { formatDateTime } from '@/i18n/format'

const th: React.CSSProperties = { textAlign: 'left', padding: '.5rem .75rem', borderBottom: '2px solid var(--border-default)' }
const td: React.CSSProperties = { padding: '.5rem .75rem', borderBottom: '1px solid var(--border-default)' }

type Transition = 'activate' | 'retire'

export default function PrintTemplatesPage(): React.ReactElement {
  const qc = useQueryClient()
  const locale = useUiLocale()
  const msg = printTemplatesMessages[locale]
  const words = useGlossary()
  const tenantKeys = useTenantScopedQueryKeys()
  const [typeKeyFilter, setTypeKeyFilter] = useState('')
  const [localeFilter, setLocaleFilter] = useState('')
  const [openId, setOpenId] = useState<string | null>(null)
  const [transition, setTransition] = useState<Transition | null>(null)
  const [reasonCode, setReasonCode] = useState('')
  const [reasonError, setReasonError] = useState(false)
  const [errorLines, setErrorLines] = useState<string[]>([])
  const [advancedOpen, setAdvancedOpen] = useState(false)
  const mayOfficialForms = useAccess().can(P.OfficialFormTemplatesManage)
  const officialFormsName = navMessages[locale].items['/admin/official-forms']

  const filters = { type_key: typeKeyFilter.trim(), locale: localeFilter }
  const listQuery = useQuery({
    queryKey: tenantKeys.printOverrides.list(filters),
    queryFn: () => documentPrintOverridesApi.list(filters),
  })
  const detailQuery = useQuery({
    queryKey: tenantKeys.printOverrides.detail(openId ?? ''),
    queryFn: () => documentPrintOverridesApi.get(openId as string),
    enabled: openId !== null,
  })

  const refresh = () => qc.invalidateQueries({ queryKey: tenantKeys.printOverrides.all() })
  const onError = (err: unknown) =>
    setErrorLines(describePrintOverrideError(err, { generic: msg.errorGeneric, notFound: msg.errorNotFound }))

  const saveMutation = useMutation({
    mutationFn: (body: PrintOverrideSaveBody) => documentPrintOverridesApi.save(body),
    onSuccess: (saved) => {
      setErrorLines([])
      setOpenId(saved.id)
      void refresh()
    },
    onError,
  })
  const transitionMutation = useMutation({
    mutationFn: (v: { kind: Transition; id: string; reason: string }) =>
      v.kind === 'activate'
        ? documentPrintOverridesApi.activate(v.id, v.reason)
        : documentPrintOverridesApi.retire(v.id, v.reason),
    onSuccess: () => {
      setErrorLines([])
      setTransition(null)
      setReasonCode('')
      void refresh()
    },
    onError,
  })

  const open = (id: string) => {
    setOpenId(id)
    setTransition(null)
    setReasonCode('')
    setReasonError(false)
    setErrorLines([])
  }

  const submitTransition = () => {
    if (transition === null || openId === null) return
    if (!isValidReasonCode(reasonCode)) {
      setReasonError(true)
      return
    }
    setReasonError(false)
    transitionMutation.mutate({ kind: transition, id: openId, reason: reasonCode })
  }

  const rows: PrintOverrideMeta[] = listQuery.data?.overrides ?? []
  const state = listQuery.isLoading ? 'loading' : listQuery.isError ? classifyError(listQuery.error) : 'success'
  const detail = detailQuery.data

  return (
    <PageLayout title={msg.title}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: '1.5rem', minWidth: 0 }}>
        <p data-testid="print-templates-scope-note" style={{ margin: 0 }}>
          {msg.scope}
        </p>
        <div style={{ display: 'flex', gap: '1rem', alignItems: 'center', flexWrap: 'wrap' }}>
          <label>
            {words['admin.typeKey']}{' '}
            <input data-testid="filter-type-key" value={typeKeyFilter} onChange={(e) => setTypeKeyFilter(e.target.value)} />
          </label>
          <label>
            {words['admin.locale']}{' '}
            <select data-testid="filter-locale" value={localeFilter} onChange={(e) => setLocaleFilter(e.target.value)}>
              <option value="">{msg.filterAll}</option>
              {PRINT_OVERRIDE_LOCALES.map((l) => (
                <option key={l} value={l}>
                  {l}
                </option>
              ))}
            </select>
          </label>
        </div>

        <QueryStateBoundary state={state} onRetry={() => void listQuery.refetch()}>
          <div style={{ overflowX: 'auto', maxWidth: '100%' }}>
          <table data-testid="overrides-table" style={{ width: '100%', borderCollapse: 'collapse', fontSize: '.85rem' }}>
            <thead>
              <tr>
                {[
                  words['admin.typeKey'],
                  words['admin.locale'],
                  words['admin.version'],
                  msg.statusHeader,
                  msg.layoutHashHeader,
                  msg.createdByHeader,
                  msg.activatedByHeader,
                  msg.activatedAtHeader,
                  msg.retiredAtHeader,
                ].map((h) => (
                  <th key={h} style={th}>
                    {h}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {rows.map((r) => (
                <tr
                  key={r.id}
                  data-testid={`override-row-${r.id}`}
                  onClick={() => open(r.id)}
                  style={{ cursor: 'pointer' }}
                >
                  <td style={td}>{r.type_key}</td>
                  <td style={td}>{r.locale}</td>
                  <td style={td}>{r.version_no}</td>
                  <td style={td}>{r.status}</td>
                  <td style={{ ...td, fontFamily: 'var(--font-mono)' }}>{r.layout_hash ?? '—'}</td>
                  <td style={td}>{r.created_by ?? '—'}</td>
                  <td style={td}>{r.activated_by ?? '—'}</td>
                  <td style={td}>{formatDateTime(r.activated_at) || '—'}</td>
                  <td style={td}>{formatDateTime(r.retired_at) || '—'}</td>
                </tr>
              ))}
            </tbody>
          </table>
          </div>
        </QueryStateBoundary>

        {openId !== null && detail && (
          <div data-testid="override-detail" style={{ display: 'flex', flexDirection: 'column', gap: '.75rem' }}>
            <h2 style={{ margin: 0 }}>
              {detail.type_key} / {detail.locale} / v{detail.version_no} ({detail.status})
            </h2>
            <div style={{ display: 'flex', gap: '.5rem' }}>
              {detail.status === 'draft' && (
                <Button variant="primary" size="sm" data-testid="activate-btn" onClick={() => setTransition('activate')}>
                  {msg.activate}
                </Button>
              )}
              {detail.status === 'active' && (
                <Button variant="danger" size="sm" data-testid="retire-btn" onClick={() => setTransition('retire')}>
                  {msg.retire}
                </Button>
              )}
            </div>
            {transition !== null && (
              <div style={{ display: 'flex', gap: '.5rem', alignItems: 'center' }}>
                <label>
                  {msg.reasonCodeLabel}{' '}
                  <input data-testid="reason-code" value={reasonCode} onChange={(e) => setReasonCode(e.target.value)} />
                </label>
                <Button
                  variant="primary"
                  size="sm"
                  data-testid="reason-submit"
                  loading={transitionMutation.isPending}
                  onClick={submitTransition}
                >
                  {transition === 'activate' ? msg.confirmActivate : msg.confirmRetire}
                </Button>
                <Button variant="ghost" size="sm" onClick={() => setTransition(null)}>
                  {words['action.cancel']}
                </Button>
              </div>
            )}
            {reasonError && (
              <div role="alert" data-testid="reason-error">
                {msg.reasonCodeInvalid}
              </div>
            )}
          </div>
        )}

        <p data-testid="print-official-forms-note" style={{ margin: 0 }}>
          {msg.useOfficialForms.split('{name}').flatMap((part, n) =>
            n === 0
              ? [part]
              : [
                  mayOfficialForms ? (
                    <Link key="official-forms" to="/admin/official-forms" data-testid="print-official-forms-link">
                      {officialFormsName}
                    </Link>
                  ) : (
                    officialFormsName
                  ),
                  part,
                ],
          )}
        </p>
        <div style={{ display: 'flex', flexDirection: 'column', gap: '.75rem' }}>
          <div>
            <Button
              variant="ghost"
              data-testid="print-advanced-toggle"
              aria-expanded={advancedOpen}
              aria-controls="print-advanced-body"
              onClick={() => setAdvancedOpen((v) => !v)}
            >
              {advancedOpen ? msg.advancedHide : words['action.advanced']}
            </Button>
          </div>
          {advancedOpen && (
            <div id="print-advanced-body" data-testid="print-advanced-body" style={{ display: 'flex', flexDirection: 'column', gap: '.75rem' }}>
              <p data-testid="print-advanced-caution" style={{ margin: 0 }}>
                {msg.advancedCaution}
              </p>
              <PrintLayoutEditor
                key={detail && openId !== null ? detail.id : 'new'}
                initial={
                  detail && openId !== null
                    ? { type_key: detail.type_key, locale: detail.locale, layoutText: JSON.stringify(detail.layout, null, 2) }
                    : undefined
                }
                onSave={(body) => saveMutation.mutate(body)}
                saving={saveMutation.isPending}
                errorLines={errorLines}
              />
            </div>
          )}
        </div>
      </div>
    </PageLayout>
  )
}
