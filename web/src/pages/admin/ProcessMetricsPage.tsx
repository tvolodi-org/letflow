/** ProcessMetricsPage — P-02 (D-242): cycle time (median, p90, count) per process over the read API
 *  `GET /process-metrics/cycle-time` (P-01). Tenant comes from the session server-side; the page sends no tenant id.
 *  Follows the common cycle-time / lead-time practice (median and 90th percentile, not the mean).
 *  The period switch picks the window (7/30/90 days); the bucket is day up to 30 days, week beyond.
 */
import React, { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { PageHeader } from '@/components/ui/PageHeader'
import { Select } from '@/components/ui/Select'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import { client } from '@/api/client'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { formatDate } from '@/i18n/format'

interface CycleRow { process: string; bucket_start: string; count: number; median_seconds: number; p90_seconds: number }

const MESSAGES = {
  en: { title: 'Process metrics', eyebrow: 'Company administration',
    lede: 'Median and 90th-percentile time from start to completion of each process in the chosen period.', period: 'Period', d7: 'Last 7 days', d30: 'Last 30 days', d90: 'Last 90 days',
    process: 'Process (code)', from: 'Period start', count: 'Completed', median: 'Median', p90: '90th percentile',
    empty: 'No process was completed in this period.',
    units: { s: 's', min: 'min', h: 'h', d: 'd' }, decimal: '.' },
  ru: { title: 'Метрики процессов', eyebrow: 'Администрирование',
    lede: 'Медианное и 90-е процентильное время от запуска до завершения каждого процесса за выбранный период.', period: 'Период', d7: 'Последние 7 дней', d30: 'Последние 30 дней', d90: 'Последние 90 дней',
    process: 'Процесс (код)', from: 'Начало периода', count: 'Завершено', median: 'Медиана', p90: '90-й процентиль',
    empty: 'За этот период ни один процесс не завершён.',
    units: { s: 'с', min: 'мин', h: 'ч', d: 'сут' }, decimal: ',' },
  kk: { title: 'Процесс метрикалары', eyebrow: 'Әкімшілік',
    lede: 'Таңдалған кезеңдегі әр процестің басталуынан аяқталуына дейінгі медиана және 90-шы процентиль уақыты.', period: 'Кезең', d7: 'Соңғы 7 күн', d30: 'Соңғы 30 күн', d90: 'Соңғы 90 күн',
    process: 'Процесс (код)', from: 'Кезең басы', count: 'Аяқталды', median: 'Медиана', p90: '90-шы процентиль',
    empty: 'Бұл кезеңде бірде-бір процесс аяқталған жоқ.',
    units: { s: 'с', min: 'мин', h: 'сағ', d: 'тәулік' }, decimal: ',' },
} as const

type DurationLabels = { units: { s: string; min: string; h: string; d: string }; decimal: string }
const EN_DURATION: DurationLabels = MESSAGES.en

/** Seconds as the largest fitting unit (s, min, h, d), one decimal at most; unit words and the decimal mark come from the locale. */
export function formatDuration(sec: number, l: DurationLabels = EN_DURATION): string {
  const [v, u] = sec < 60 ? [sec, l.units.s] : sec < 3600 ? [sec / 60, l.units.min] : sec < 86400 ? [sec / 3600, l.units.h] : [sec / 86400, l.units.d]
  return `${String(Math.round(v * 10) / 10).replace('.', l.decimal)}\u00A0${u}`
}

export default function ProcessMetricsPage(): React.ReactElement {
  const m = MESSAGES[useUiLocale()]
  const keys = useTenantScopedQueryKeys()
  const [days, setDays] = useState('30')
  const q = useQuery({
    queryKey: keys.admin.processMetrics(Number(days)),
    queryFn: () =>
      client.get<{ items: CycleRow[] }>('/api/v1/process-metrics/cycle-time', { days: Number(days), bucket: Number(days) > 30 ? 'week' : 'day' }),
  })
  const rows = q.data?.items ?? []
  const columns: DataTableColumn<CycleRow>[] = [
    { id: 'process', header: m.process, mono: true, accessor: (r) => r.process },
    { id: 'from', header: m.from, accessor: (r) => <span className="mono">{formatDate(r.bucket_start) || '—'}</span> },
    { id: 'count', header: m.count, accessor: (r) => <span className="mono">{r.count}</span> },
    { id: 'median', header: m.median, accessor: (r) => <span className="mono">{formatDuration(r.median_seconds, m)}</span> },
    { id: 'p90', header: m.p90, accessor: (r) => <span className="mono">{formatDuration(r.p90_seconds, m)}</span> },
  ]
  const state = q.isLoading ? 'loading' : q.isError ? classifyError(q.error) : 'success'
  return (
    <>
      <PageHeader eyebrow={m.eyebrow} title={m.title} lede={m.lede}
        actions={
          <Select label={m.period} width="m" value={days} onChange={setDays}
            options={[{ value: '7', label: m.d7 }, { value: '30', label: m.d30 }, { value: '90', label: m.d90 }]} />
        } />
      <QueryStateBoundary state={state} onRetry={() => { void q.refetch() }}
        columns={[{ widthPercent: 30 }, { widthPercent: 20 }, { widthPercent: 15 }, { widthPercent: 15 }, { widthPercent: 20 }]}>
        <DataTable columns={columns} data={rows} emptyMessage={m.empty} />
      </QueryStateBoundary>
    </>
  )
}
