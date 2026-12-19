/** DictionaryUsedBy — the "Used by" panel of the Dictionaries screen (reference dictionaries, slice 3, T-4788):
 *  the module fields whose manifest names this dictionary (`dictionary_fields`), or "not used by any module yet".
 *  Server: GET /api/v1/dictionaries/usage/:dictionary (TenantSettingsManage); it reads manifests and the seed only. */
import React from 'react'
import { useIntl } from 'react-intl'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useDictionaryUsage } from '@/hooks/useDictionaries'
import type { DictionaryUsageField } from '@/api/dictionaries'
import { classifyError } from '@/utils/classifyError'

export function DictionaryUsedBy({ dictionary }: { dictionary: string }): React.ReactElement {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const usage = useDictionaryUsage(dictionary)
  const fields = usage.data?.fields ?? []
  const countries = usage.data?.countries ?? []

  const columns: DataTableColumn<DictionaryUsageField>[] = [
    { id: 'module', header: t('dictionaries.usedBy.col.module'), mono: true, render: (r) => r.module },
    { id: 'entity', header: t('dictionaries.usedBy.col.entity'), mono: true, render: (r) => r.entity_type },
    { id: 'field', header: t('dictionaries.usedBy.col.field'), mono: true, render: (r) => r.field },
  ]

  return (
    <section className="lf-dictusedby" data-testid="dictionary-used-by" aria-label={t('dictionaries.usedBy.title')}>
      <h3 className="lf-h3">{t('dictionaries.usedBy.title')}</h3>
      <QueryStateBoundary
        state={usage.isLoading ? 'loading' : usage.isError ? classifyError(usage.error) : 'success'}
        onRetry={() => void usage.refetch()}
      >
        {fields.length === 0 ? (
          <p className="caption lf-faint" data-testid="dictionary-used-by-none">{t('dictionaries.usedBy.none')}</p>
        ) : (
          <DataTable
            density="compact"
            columns={columns}
            data={fields}
            getRowId={(r) => `${r.module}/${r.entity_type}/${r.field}`}
            emptyMessage={t('dictionaries.usedBy.none')}
            emptyText=""
            labels={{ loading: t('dictionaries.loading'), retry: t('dictionaries.retry') }}
          />
        )}
        {countries.length > 0 && (
          <p className="caption" data-testid="dictionary-used-by-countries">
            {t('dictionaries.usedBy.countries')}: <span className="mono">{countries.join(', ')}</span>
          </p>
        )}
      </QueryStateBoundary>
    </section>
  )
}
