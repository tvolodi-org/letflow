/** TimeCodesPage — HR slice 5, build row B3 (design docs/bp/hr/codes-table.md sections 4-6; BP-PLATFORM-51/52).
 *
 *  The settings screen of the tenant's table of the kinds of time: every system kind with the code this
 *  company writes it with, the legend of the code and the two flags. The system stores the KIND; the code is
 *  only how a kind is written on the timesheet (the timesheet itself is the later row H6).
 *
 *  Server: GET /api/v1/time-codes, PUT and DELETE /api/v1/time-codes/:kind (`Letflow.Routers.TimeCodes`,
 *  permission TimeCodesManage). Every rule of a row is checked by the server; the refusal names the field it
 *  belongs to and the screen shows the message under that field. The table is configuration, not personal data:
 *  nothing is masked (D-277).
 *
 *  States: loading (the skeleton), load error with a retry, empty, the table, the editing of one row, the
 *  refusal of the save under its field, the confirmation of the reset and the saved toast.
 */
import React, { useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { Button } from '@/components/ui/Button'
import { Banner } from '@/components/ui/Banner'
import { Checkbox } from '@/components/ui/Checkbox'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill } from '@/components/ui/StatusPill'
import { useToast } from '@/hooks/useToast'
import type { RendererState } from '@/utils/classifyError'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { TimeCodesIntlProvider } from './timeCodesMessages'
import { useResetTimeCode, useSaveTimeCode, useTimeCodesList } from '@/hooks/useTimeCodes'
import type { TimeCodeItem } from '@/api/timeCodes'

export interface TimeCodesPageProps {
  locale?: UiLocale
  /** Harness only: the row that starts in the edit mode (the screenshot tool cannot click). */
  initialEditKind?: string
  /** Harness only: save that row once it is loaded (the screenshot tool cannot click). */
  submitOnMount?: boolean
}

/** The refusal of the server: its reason (`details.detail`), the field it names (`details.field`) and the
 *  other kind that holds the code (`details.other_kind`). The client keeps the whole problem body. */
function refusal(err: unknown): { reason: string | null; field: string | null; otherKind: string | null } {
  const e = err as { details?: { detail?: unknown; field?: unknown; other_kind?: unknown } } | null
  const detail = typeof e?.details?.detail === 'string' ? e.details.detail : null
  const field = typeof e?.details?.field === 'string' ? e.details.field : null
  const other = typeof e?.details?.other_kind === 'string' ? e.details.other_kind : null
  return { reason: detail, field, otherKind: other }
}

/** The reason codes of the server (`lib/letflow/time_codes.ex`) and the message id of each. */
const REASON_KEY: Record<string, string> = {
  time_kind_unknown: 'timeCodes.error.kindUnknown',
  time_code_invalid: 'timeCodes.error.codeInvalid',
  time_code_taken: 'timeCodes.error.codeTaken',
  time_legend_too_long: 'timeCodes.error.legendTooLong',
  time_code_required_for_totals: 'timeCodes.error.codeRequiredForTotals',
}

interface Draft {
  code: string
  legend: string
  counts_as_worked: boolean
  in_totals: boolean
}

function TimeCodesInner({ initialEditKind, submitOnMount }: TimeCodesPageProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const list = useTimeCodesList()
  const save = useSaveTimeCode()
  const reset = useResetTimeCode()
  const [editing, setEditing] = useState<string | null>(initialEditKind ?? null)
  const [draft, setDraft] = useState<Draft | null>(null)
  const [confirmKind, setConfirmKind] = useState<string | null>(null)

  const items = list.data?.items ?? []

  /** The name of a kind: the catalogue of the screen, the kind key itself when the catalogue has none. */
  const kindLabel = (kind: string): string => {
    const messages = intl.messages as Record<string, string>
    return messages[`timeCodes.kind.${kind}`] ?? kind
  }

  // HARNESS ONLY: the screenshot tool cannot click, so the fixture opens the row and (optionally) saves it.
  const harnessStarted = useRef(false)
  useEffect(() => {
    if (!initialEditKind || harnessStarted.current) return
    const row = (list.data?.items ?? []).find((r) => r.kind === initialEditKind)
    if (!row) return
    harnessStarted.current = true
    const start: Draft = {
      code: row.code ?? '',
      legend: row.legend ?? '',
      counts_as_worked: row.counts_as_worked,
      in_totals: row.in_totals,
    }
    setDraft(start)
    if (submitOnMount) {
      save.mutate({
        kind: initialEditKind,
        body: {
          code: start.code,
          legend: start.legend,
          counts_as_worked: start.counts_as_worked,
          in_totals: start.in_totals,
        },
      })
    }
  }, [initialEditKind, list.data, submitOnMount, save])

  const saveRefusal = refusal(save.error)
  const resetRefusal = refusal(reset.error)

  /** The message of a refusal; the code that is taken names the kind that holds it. */
  const errorText = (err: unknown, ref: { reason: string | null; otherKind: string | null }): string => {
    const status = (err as { status?: number } | null)?.status
    if (status === 403) return t('timeCodes.error.forbidden')
    if (ref.reason === 'time_code_taken') return t('timeCodes.error.codeTaken', { kind: kindLabel(ref.otherKind ?? '') })
    const key = ref.reason ? REASON_KEY[ref.reason] : null
    return key ? t(key) : t('timeCodes.error.generic')
  }

  /** The message under the field the server names; nothing under the other fields. */
  const fieldError = (field: string): string | undefined => {
    if (!save.isError || saveRefusal.field !== field) return undefined
    return errorText(save.error, saveRefusal)
  }

  const startEdit = (row: TimeCodeItem): void => {
    save.reset()
    reset.reset()
    setEditing(row.kind)
    setDraft({
      code: row.code ?? '',
      legend: row.legend ?? '',
      counts_as_worked: row.counts_as_worked,
      in_totals: row.in_totals,
    })
  }

  const cancelEdit = (): void => {
    setEditing(null)
    setDraft(null)
    save.reset()
  }

  const submit = (): void => {
    if (!editing || !draft || save.isPending) return
    save.mutate(
      {
        kind: editing,
        body: {
          code: draft.code,
          legend: draft.legend,
          counts_as_worked: draft.counts_as_worked,
          in_totals: draft.in_totals,
        },
      },
      {
        onSuccess: () => {
          setEditing(null)
          setDraft(null)
          toast.success(t('timeCodes.toast.saved'))
        },
      },
    )
  }

  const doReset = (): void => {
    if (!confirmKind || reset.isPending) return
    reset.mutate(confirmKind, {
      onSuccess: () => {
        setConfirmKind(null)
        toast.success(t('timeCodes.toast.reset'))
      },
    })
  }

  const flagPill = (on: boolean, testId: string) => (
    <StatusPill tone={on ? 'success' : 'neutral'} glyph={on ? 'dot' : 'dash'} data-testid={testId}>
      {t(on ? 'timeCodes.yes' : 'timeCodes.no')}
    </StatusPill>
  )

  const columns: DataTableColumn<TimeCodeItem>[] = [
    {
      id: 'kind',
      header: t('timeCodes.col.kind'),
      render: (row) => (
        <>
          <span data-testid={`time-code-kind-${row.kind}`}>{kindLabel(row.kind)}</span>
          <br />
          <span className="mono caption lf-faint" data-testid={`time-code-source-${row.kind}`}>
            {t(`timeCodes.source.${row.source}`)}
          </span>
        </>
      ),
    },
    {
      id: 'code',
      header: t('timeCodes.col.code'),
      mono: true,
      render: (row) =>
        editing === row.kind ? (
          <Field label={t('timeCodes.field.code')} hint={t('timeCodes.hint.code')} hideLabel width="s" error={fieldError('code')}>
            <input
              data-testid={`time-code-code-input-${row.kind}`}
              // The server takes the word "hours" (five letters) for a kind that counts as worked time and one
              // to four letters otherwise; the cap of the input is the longest code the server accepts.
              maxLength={5}
              value={draft?.code ?? ''}
              onChange={(e) => setDraft((d) => (d ? { ...d, code: e.target.value } : d))}
            />
          </Field>
        ) : row.code ? (
          <span data-testid={`time-code-code-${row.kind}`}>{row.code}</span>
        ) : (
          <StatusPill tone="neutral" glyph="dash" data-testid={`time-code-code-${row.kind}`}>
            {t('timeCodes.noCode')}
          </StatusPill>
        ),
    },
    {
      id: 'legend',
      header: t('timeCodes.col.legend'),
      render: (row) =>
        editing === row.kind ? (
          <Field label={t('timeCodes.field.legend')} hideLabel width="m" error={fieldError('legend')}>
            <input
              data-testid={`time-code-legend-input-${row.kind}`}
              maxLength={200}
              value={draft?.legend ?? ''}
              onChange={(e) => setDraft((d) => (d ? { ...d, legend: e.target.value } : d))}
            />
          </Field>
        ) : (
          <span data-testid={`time-code-legend-${row.kind}`}>{row.legend ?? '—'}</span>
        ),
    },
    {
      id: 'worked',
      header: t('timeCodes.col.worked'),
      render: (row) =>
        editing === row.kind ? (
          <Field label={t('timeCodes.field.worked')} hideLabel width="s" group>
            <div>
              <Checkbox
                data-testid={`time-code-worked-${row.kind}`}
                label={t('timeCodes.field.worked')}
                checked={draft?.counts_as_worked ?? false}
                onChange={(on) => setDraft((d) => (d ? { ...d, counts_as_worked: on } : d))}
              />
            </div>
          </Field>
        ) : (
          flagPill(row.counts_as_worked, `time-code-worked-${row.kind}`)
        ),
    },
    {
      id: 'totals',
      header: t('timeCodes.col.totals'),
      render: (row) =>
        editing === row.kind ? (
          <Field label={t('timeCodes.field.totals')} hideLabel width="s" error={fieldError('in_totals')} group>
            <div>
              <Checkbox
                data-testid={`time-code-totals-${row.kind}`}
                label={t('timeCodes.field.totals')}
                checked={draft?.in_totals ?? false}
                onChange={(on) => setDraft((d) => (d ? { ...d, in_totals: on } : d))}
              />
            </div>
          </Field>
        ) : (
          flagPill(row.in_totals, `time-code-totals-${row.kind}`)
        ),
    },
    {
      id: 'actions',
      header: '',
      align: 'end',
      render: (row) =>
        editing === row.kind ? (
          <div className="lf-btn-row">
            <Button
              variant="primary"
              size="sm"
              data-testid={`time-code-save-${row.kind}`}
              loading={save.isPending}
              onClick={submit}
            >
              {t('timeCodes.save')}
            </Button>
            <Button variant="ghost" size="sm" data-testid={`time-code-cancel-${row.kind}`} onClick={cancelEdit}>
              {t('timeCodes.cancel')}
            </Button>
          </div>
        ) : (
          <div className="lf-btn-row">
            <Button variant="secondary" size="sm" data-testid={`time-code-edit-${row.kind}`} onClick={() => startEdit(row)}>
              {t('timeCodes.edit')}
            </Button>
            {row.source === 'tenant' && (
              <Button
                variant="ghost"
                size="sm"
                data-testid={`time-code-reset-${row.kind}`}
                onClick={() => setConfirmKind(row.kind)}
              >
                {t('timeCodes.reset')}
              </Button>
            )}
          </div>
        ),
    },
  ]

  const resetRow = items.find((row) => row.kind === confirmKind)

  /** The state of the read: a 403 is the not-allowed page, every other failure is the load error of the screen. */
  const listStatus = (list.error as { status?: number } | null | undefined)?.status
  const forbidden = list.isError && (listStatus === 401 || listStatus === 403)
  const state: RendererState = list.isLoading ? 'loading' : forbidden ? 'permission-denied' : 'success'

  return (
    <>
      <PageHeader eyebrow={t('timeCodes.eyebrow')} title={t('timeCodes.title')} lede={t('timeCodes.lede')} />
      <QueryStateBoundary state={state} onRetry={() => void list.refetch()}>
        {list.isError && !forbidden && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void list.refetch()}>
                {t('timeCodes.retry')}
              </Button>
            }
          >
            {t('timeCodes.loadError')}
          </Banner>
        )}
        {/* A save the server refuses without naming a field has no field to sit under: it is a banner of the
            screen (the shape of the sibling role permissions card), so the Save button is never a dead button. */}
        {save.isError && !saveRefusal.field && <Banner tone="danger">{errorText(save.error, saveRefusal)}</Banner>}
        {!list.isError && (
          <DataTable
            density="compact"
            columns={columns}
            data={items}
            isLoading={list.isLoading}
            getRowId={(row) => row.kind}
            emptyMessage={t('timeCodes.empty')}
            emptyText={t('timeCodes.emptyText')}
            labels={{ loading: t('timeCodes.loading'), retry: t('timeCodes.retry') }}
          />
        )}
      </QueryStateBoundary>
      <ConfirmDialog
        open={confirmKind !== null}
        title={t('timeCodes.resetTitle')}
        body={t('timeCodes.resetBody')}
        confirmText={t('timeCodes.resetConfirm')}
        cancelText={t('timeCodes.cancel')}
        confirmVariant="danger"
        isLoading={reset.isPending}
        error={reset.isError ? errorText(reset.error, resetRefusal) : null}
        onConfirm={doReset}
        onCancel={() => setConfirmKind(null)}
      />
      {resetRow && <span className="sr-only" data-testid="time-code-reset-target">{kindLabel(resetRow.kind)}</span>}
    </>
  )
}

export default function TimeCodesPage(props: TimeCodesPageProps): React.ReactElement {
  return (
    <TimeCodesIntlProvider locale={props.locale}>
      <TimeCodesInner {...props} />
    </TimeCodesIntlProvider>
  )
}
