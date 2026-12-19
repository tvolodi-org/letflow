/** HrSeriesPage — the order numbering (HR slice H2, build row W2; design
 *  `docs/bp/hr/h2-order-engine.md` 6 and 7, BP-HR-24). The three HR series (Л/С, К, П) with their last
 *  used number and the number that follows it, the action that sets the last used number with a
 *  reason, and the gap log of the HR series.
 *
 *  The Chief HR Officer holds the HR permission, not the administrator's permission of the number
 *  sequences: the server answers `GET /api/v1/modules/hr/series` (the counters and the gap log of the
 *  three HR series) and takes the change through the counter route of the number sequences, which the
 *  officer holds. A number below one already issued is refused by the server and nothing is changed.
 *
 *  States: loading, load error with a retry, the module not installed (the company has no HR module),
 *  the missing permission, the three series, the dialog of the change with its refusal, and the gap log
 *  (empty when every number of the series was used and returned).
 */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useHrQueryKeys } from './hrQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { useToast } from '@/hooks/useToast'
import type { RendererState } from '@/utils/classifyError'
import { hrApi, type HrGapLine, type HrSeries } from './hr.api'
import { HrIntlProvider } from './hrMessages'

/** The refusal the server names in the problem detail. */
function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: string } } | null | undefined
  if (e?.status === 403) return 'hr.series.refusal.forbidden'
  if (e?.status === 404) return 'hr.series.refusal.notFound'
  const detail = e?.details?.detail
  if (detail === 'invalid_counter') return 'hr.series.refusal.invalid_counter'
  if (detail === 'invalid_reason') return 'hr.series.refusal.invalid_reason'
  if (detail === 'below_issued') return 'hr.series.refusal.below_issued'
  return 'hr.series.refusal.failed'
}

/** The number the officer wrote: a whole number of at least zero, or nothing. */
function counterOf(text: string): number | null {
  const trimmed = text.trim()
  if (!/^\d+$/.test(trimmed)) return null
  const value = Number(trimmed)
  return Number.isSafeInteger(value) ? value : null
}

function HrSeriesInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const keys = useHrQueryKeys()
  const queryClient = useQueryClient()

  const numbering = useQuery({
    queryKey: keys.series(),
    queryFn: () => hrApi.series(),
    retry: false,
  })

  /** The series whose last used number the officer changes; null while no dialog is open. */
  const [editing, setEditing] = useState<HrSeries | null>(null)
  const [value, setValue] = useState('')
  const [reason, setReason] = useState('')

  const save = useMutation({
    mutationFn: ({ key, counter }: { key: string; counter: number }) =>
      hrApi.setCounter(key, counter, reason.trim()),
    onSuccess: () => {
      setEditing(null)
      setValue('')
      setReason('')
      toast.success(t('hr.series.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.series() })
    },
  })

  const series: HrSeries[] = numbering.data?.series ?? []
  const gapLog: HrGapLine[] = numbering.data?.gap_log ?? []
  const status = (numbering.error as { status?: number } | null | undefined)?.status
  const notInstalled = numbering.isError && status === 404
  const forbidden = numbering.isError && (status === 401 || status === 403)
  const state: RendererState = numbering.isLoading
    ? 'loading'
    : forbidden
      ? 'permission-denied'
      : 'success'

  const counter = counterOf(value)
  const reasonMissing = reason.trim() === ''
  /** The refusals that concern the number field are shown next to it, the others in the dialog. */
  const refusal = save.isError ? refusalId(save.error) : null
  const numberRefusal =
    refusal === 'hr.series.refusal.below_issued' || refusal === 'hr.series.refusal.invalid_counter'
  const open = (row: HrSeries): void => {
    setEditing(row)
    setValue(String(row.counter))
    setReason('')
    save.reset()
  }
  const close = (): void => {
    setEditing(null)
    setValue('')
    setReason('')
    save.reset()
  }

  return (
    <>
      <PageHeader
        eyebrow={t('hr.eyebrow')}
        title={t('hr.series.title')}
        lede={t('hr.series.lede')}
      />
      <QueryStateBoundary state={state} onRetry={() => void numbering.refetch()}>
        {notInstalled && <Banner tone="info">{t('hr.series.notInstalled')}</Banner>}
        {numbering.isError && !notInstalled && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void numbering.refetch()}>
                {t('hr.series.retry')}
              </Button>
            }
          >
            {t('hr.series.loadError')}
          </Banner>
        )}

        {!numbering.isError && (
          <section className="lf-card" aria-labelledby="hr-series-list-title">
            <div className="lf-card__head">
              <h3 className="lf-card__title" id="hr-series-list-title">
                {t('hr.series.listTitle')}
              </h3>
            </div>
            <div className="lf-card__body">
              <DataTable
                data={series}
                getRowId={(row) => row.series}
                emptyMessage={t('hr.series.empty.title')}
                emptyText={t('hr.series.empty.text')}
                columns={[
                  {
                    key: 'letters',
                    label: t('hr.series.column.letters'),
                    render: (row) => row.letters,
                  },
                  {
                    key: 'counter',
                    label: t('hr.series.column.counter'),
                    mono: true,
                    render: (row) => String(row.counter),
                  },
                  {
                    key: 'next_number',
                    label: t('hr.series.column.next'),
                    mono: true,
                    render: (row) => String(row.next_number),
                  },
                  {
                    key: 'actions',
                    label: '',
                    align: 'end',
                    render: (row) => (
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => open(row)}
                        aria-label={`${t('hr.series.set')}, ${row.letters}`}
                        data-testid={`hr-series-set-${row.series}`}
                      >
                        {t('hr.series.set')}
                      </Button>
                    ),
                  },
                ]}
              />
            </div>
          </section>
        )}

        {!numbering.isError && (
          <section className="lf-card" aria-labelledby="hr-series-gap-title">
            <div className="lf-card__head">
              <h3 className="lf-card__title" id="hr-series-gap-title">
                {t('hr.series.gap.title')}
              </h3>
            </div>
            <div className="lf-card__body">
              {gapLog.length >= GAP_LOG_CAP && <TruncatedNotice messageId="hr.series.gap.truncated" count={GAP_LOG_CAP} />}
              <DataTable
                data={gapLog}
                getRowId={(row) => `${row.series}-${row.number}-${row.inserted_at ?? ''}`}
                emptyMessage={t('hr.series.gap.empty.title')}
                emptyText={t('hr.series.gap.empty.text')}
                columns={[
                  {
                    key: 'formatted',
                    label: t('hr.series.column.number'),
                    mono: true,
                    render: (row) => row.formatted ?? String(row.number),
                  },
                  {
                    key: 'series',
                    label: t('hr.series.column.series'),
                    render: (row) => t(`hr.series.letters.${row.series}`),
                  },
                  {
                    key: 'outcome',
                    label: t('hr.series.column.outcome'),
                    render: (row) => t(`hr.series.outcome.${row.outcome}`),
                  },
                ]}
              />
            </div>
          </section>
        )}
      </QueryStateBoundary>

      <Dialog
        open={editing != null}
        title={t('hr.series.set.title')}
        subtitle={editing ? t('hr.series.set.subtitle', { letters: editing.letters }) : undefined}
        confirmText={t('hr.series.set.confirm')}
        onConfirm={() => {
          if (editing && counter != null) save.mutate({ key: editing.key, counter })
        }}
        onCancel={close}
        isLoading={save.isPending}
        confirmDisabled={counter == null || reasonMissing}
        error={save.isError && !numberRefusal ? t(refusalId(save.error)) : null}
        testId="hr-series-set-dialog"
      >
        <Field
          label={t('hr.series.field.number')}
          hint={t('hr.series.hint.number')}
          width="m"
          error={
            counter == null
              ? t('hr.series.refusal.invalid_counter')
              : numberRefusal
                ? t(refusalId(save.error))
                : undefined
          }
        >
          <input
            id="hr-series-number"
            name="counter"
            type="number"
            min={0}
            value={value}
            onChange={(e) => setValue(e.target.value)}
            data-testid="hr-series-number"
          />
        </Field>
        <Field
          label={t('hr.series.field.reason')}
          hint={t('hr.series.hint.reason')}
          width="m"
          error={reasonMissing ? t('hr.series.refusal.invalid_reason') : undefined}
        >
          <input
            id="hr-series-reason"
            name="reason"
            value={reason}
            maxLength={500}
            onChange={(e) => setReason(e.target.value)}
            data-testid="hr-series-reason"
          />
        </Field>
      </Dialog>
    </>
  )
}

/** The server returns at most this many lines of the gap log (`@gap_log_cap` in series.ex). */
const GAP_LOG_CAP = 50

export default function HrSeriesPage() {
  return (
    <HrIntlProvider>
      <HrSeriesInner />
    </HrIntlProvider>
  )
}
