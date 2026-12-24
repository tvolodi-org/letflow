/** DictionariesPage — reference dictionaries, slice 2 (T-4774; BP-PLATFORM-69). Route /admin/dictionaries,
 *  permission TenantSettingsManage. A list of the four dictionaries (ListDetail) and, in the detail panel, the
 *  values of the chosen one: the system values read-only, the tenant's own values added, renamed, hidden, shown.
 *  `initialSelectedKey` is HARNESS-ONLY (the screenshot tool cannot click); the router never passes it. */
import React, { useMemo } from 'react'
import { useIntl } from 'react-intl'
import { PageHeader } from '@/components/ui/PageHeader'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { EmptyState } from '@/components/ui/EmptyState'
import { ListDetail, useListSelection } from '@/components/ui/listDetail'
import { DICTIONARIES } from '@/api/dictionaries'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { DictionariesIntlProvider } from './dictionariesMessages'
import { DictionaryValuesPanel } from './DictionaryValuesPanel'

export interface DictionariesPageProps {
  locale?: UiLocale
  /** Harness only. */
  initialSelectedKey?: string
  /** Harness only: the code of the value whose rename row starts open (the shot tool cannot click). */
  initialEditingCode?: string
  /** Harness only: the add form starts open (the shot tool cannot click the button that opens it). */
  initialAddOpen?: boolean
  /** Harness only: the search starts with this text (the shot tool cannot type). */
  initialSearch?: string
}

export default function DictionariesPage(props: DictionariesPageProps): React.ReactElement {
  return (
    <DictionariesIntlProvider locale={props.locale}>
      <DictionariesInner {...props} />
    </DictionariesIntlProvider>
  )
}

function DictionariesInner({ initialSelectedKey, initialEditingCode, initialAddOpen, initialSearch }: DictionariesPageProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const sel = useListSelection(initialSelectedKey ?? null)
  const rows = useMemo(() => DICTIONARIES.map((name) => ({ name })), [])

  const columns: DataTableColumn<{ name: string }>[] = [
    {
      id: 'dictionary',
      header: t('dictionaries.col.dictionary'),
      render: (r) => <span data-testid={`dictionary-row-${r.name}`}>{t(`dictionaries.name.${r.name}`)}</span>,
    },
  ]

  return (
    <>
      <PageHeader eyebrow={t('dictionaries.eyebrow')} title={t('dictionaries.title')} lede={t('dictionaries.lede')} />
      <ListDetail
        screen="admin.dictionaries"
        listLabel={t('dictionaries.list.label')}
        listDefault={30}
        defaultSelectId={rows[0]?.name ?? null}
        onDefaultSelect={sel.select}
        detailOpen={sel.selectedId !== null}
        onClose={sel.close}
        list={
          <DataTable
            density="compact"
            columns={columns}
            data={rows}
            getRowId={(r) => r.name}
            selectedId={sel.selectedId}
            onRowClick={(r) => sel.select(r.name)}
            emptyMessage={t('dictionaries.empty')}
            emptyText={t('dictionaries.emptyText')}
            labels={{ loading: t('dictionaries.loading'), retry: t('dictionaries.retry') }}
          />
        }
        detail={sel.selectedId ? <DictionaryValuesPanel key={sel.selectedId} dictionary={sel.selectedId} initialEditingCode={initialEditingCode} initialAddOpen={initialAddOpen} initialSearch={initialSearch} /> : <></>}
        empty={
          <div className="lf-card__body">
            <EmptyState title={t('dictionaries.pick')} data-testid="dictionaries-pick" />
          </div>
        }
      />
    </>
  )
}
