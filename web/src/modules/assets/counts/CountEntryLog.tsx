/** CountEntryLog — REQ-822 (K7b). The append-only log of the count: every typed input and every accepted scan. */
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access/useAccess'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { FormSection } from '@/components/ui/FormSection'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { actorLabel } from '@/lib/references/actorLabel'
import { REFERENCE_MESSAGES } from '@/lib/references/referenceMessages'
import { formatEventTime } from '../documents/documentsModel'
import { useNames } from '../assetsNames'
import { LoadMore, RegisterError } from '../register/RegisterShell'
import type { CountEntry } from './assetCounts.api'
import type { useCountEntries } from './useCountSheet'

export function CountEntryLog({ entries }: { entries: ReturnType<typeof useCountEntries> }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const locale = useUiLocale()
  const { userId } = useAccess()
  const { query, rows } = entries
  const dash = t('assets.common.dash')
  const name = useNames(
    (query.data?.pages ?? []).map((p) => ({ org_employee: p.rows.map((r) => r.entered_by_employee_id).filter((v): v is string => !!v) })),
  )
  const who = (r: CountEntry) =>
    (r.entered_by_employee_id ? name('org_employee', r.entered_by_employee_id) : '') ||
    actorLabel(r.entered_by, userId, REFERENCE_MESSAGES[locale]) ||
    dash
  const columns: DataTableColumn<CountEntry>[] = [
    { key: 'no', label: t('assets.sheet.entries.col.no'), render: (r) => r.entry_no, mono: true },
    { key: 'who', label: t('assets.sheet.entries.col.who'), render: who },
    { key: 'time', label: t('assets.sheet.entries.col.time'), render: (r) => formatEventTime(r.entered_at, locale, dash), mono: true },
    { key: 'line', label: t('assets.sheet.entries.col.line'), render: (r) => r.line_no ?? dash, mono: true },
    { key: 'how', label: t('assets.sheet.entries.col.how'), render: (r) => t(r.method === 'scan' ? 'assets.sheet.entries.scan' : 'assets.sheet.entries.typed') },
  ]
  return (
    <FormSection title={t('assets.sheet.entries.title')}>
      {query.isError ? (
        <RegisterError error={query.error} onRetry={() => void query.refetch()} />
      ) : (
        <div data-testid="count-entries">
          <DataTable
            columns={columns}
            data={rows}
            isLoading={query.isPending}
            getRowId={(r) => String(r.entry_no)}
            emptyMessage={t('assets.sheet.entries.empty')}
            emptyText={t('assets.sheet.entries.emptyText')}
            labels={{ loading: t('assets.count.loading'), retry: t('assets.count.retry') }}
          />
          <LoadMore visible={query.hasNextPage} loading={query.isFetchingNextPage} onClick={() => void query.fetchNextPage()} />
        </div>
      )}
    </FormSection>
  )
}
