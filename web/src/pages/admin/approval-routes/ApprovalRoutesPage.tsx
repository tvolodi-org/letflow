/** ApprovalRoutesPage — BP-PLATFORM-39 part C (design: state/tasks/T-4303/design.md).
 *  Route /admin/approval-routes, permission ApprovalRoutesManage. Modules on the left (ListDetail), the route of the
 *  selected module on the right. Server: GET /api/v1/approval-routes, PUT /api/v1/approval-routes/:module.
 *  `initialSelectedKey`, `initialDraft` and `submitOnMount` are HARNESS-ONLY props (the screenshot tool cannot click);
 *  the router never passes them. */
import React, { useCallback, useMemo, useState } from 'react'
import { useIntl } from 'react-intl'
import { PageHeader } from '@/components/ui/PageHeader'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { EmptyState } from '@/components/ui/EmptyState'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { ListDetail, useListSelection } from '@/components/ui/listDetail'
import { useToast } from '@/hooks/useToast'
import { useApprovalRoutesList, useSaveApprovalRoute } from '@/hooks/useApprovalRoutes'
import { classifyError } from '@/utils/classifyError'
import type { ApprovalRoute } from '@/api/approvalRoutes'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { ApprovalRoutesIntlProvider } from './ApprovalRoutesIntlProvider'
import { ApprovalRouteDetail } from './ApprovalRouteDetail'
import { RoutePill } from './RoutePill'
import { moduleName, routeSummary, saveError, type RouteDraftPatch } from './approvalRoutesModel'

export interface ApprovalRoutesPageProps {
  locale?: UiLocale
  /** Harness only. */
  initialSelectedKey?: string
  /** Harness only. */
  initialDraft?: RouteDraftPatch
  /** Harness only. */
  submitOnMount?: boolean
}

export default function ApprovalRoutesPage(props: ApprovalRoutesPageProps): React.ReactElement {
  return (
    <ApprovalRoutesIntlProvider locale={props.locale}>
      <ApprovalRoutesInner {...props} />
    </ApprovalRoutesIntlProvider>
  )
}

function ApprovalRoutesInner({ initialSelectedKey, initialDraft, submitOnMount }: ApprovalRoutesPageProps) {
  const intl = useIntl()
  const locale = intl.locale as UiLocale
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const list = useApprovalRoutesList()
  const save = useSaveApprovalRoute()
  const sel = useListSelection(initialSelectedKey ?? null)
  const [dirty, setDirty] = useState(false)
  const onDirtyChange = useCallback((d: boolean) => setDirty(d), [])

  const items = useMemo(() => list.data?.items ?? [], [list.data])
  const selected = items.find((r) => r.module_id === sel.selectedId) ?? null
  const error = save.isError ? saveError(save.error) : null

  const columns: DataTableColumn<ApprovalRoute>[] = [
    {
      id: 'module',
      header: t('approvalRoutes.col.module'),
      render: (r) => (
        <>
          {moduleName(r.module_id, locale)}
          <br />
          <span className="mono caption lf-faint">{r.module_id}</span>
        </>
      ),
    },
    { id: 'route', header: t('approvalRoutes.col.route'), render: (r) => <RoutePill on={r.stages.length > 0} /> },
    { id: 'who', header: t('approvalRoutes.col.who'), render: (r) => routeSummary(r, t) },
  ]

  const select = (id: string) => {
    save.reset()
    sel.select(id)
  }
  const close = () => {
    save.reset()
    sel.close()
  }

  const detail = selected ? (
    <ApprovalRouteDetail
      key={`${selected.module_id}|${selected.changed_at ?? ''}|${JSON.stringify(selected.stages)}`}
      route={selected}
      locale={locale}
      saving={save.isPending}
      error={error}
      onClose={close}
      onDirtyChange={onDirtyChange}
      initialDraft={initialDraft}
      submitOnMount={submitOnMount}
      onSave={(body) =>
        save.mutate(
          { moduleId: selected.module_id, body },
          {
            onSuccess: () => {
              sel.saved({ kind: 'edit' })
              toast.success(t('approvalRoutes.toast.saved'))
            },
          },
        )
      }
    />
  ) : (
    <></>
  )

  return (
    <>
      <PageHeader eyebrow={t('approvalRoutes.eyebrow')} title={t('approvalRoutes.title')} lede={t('approvalRoutes.lede')} />
      <QueryStateBoundary state={list.isError ? classifyError(list.error) : 'success'} onRetry={() => void list.refetch()}>
        <ListDetail
          screen="admin.approval-routes"
          listLabel={t('approvalRoutes.list.label')}
          listDefault={45}
          defaultSelectId={items[0] ? items[0].module_id : null}
          onDefaultSelect={sel.select}
          detailOpen={selected !== null}
          onClose={close}
          escapeCloses={!dirty}
          list={
            <DataTable
              density="compact"
              columns={columns}
              data={items}
              isLoading={list.isLoading}
              getRowId={(r) => r.module_id}
              selectedId={sel.selectedId}
              onRowClick={(r) => select(r.module_id)}
              emptyMessage={t('approvalRoutes.empty')}
              emptyText={t('approvalRoutes.emptyText')}
              labels={{ loading: t('approvalRoutes.loading'), retry: t('approvalRoutes.retry') }}
            />
          }
          detail={detail}
          empty={
            <div className="lf-card__body">
              <EmptyState title={t('approvalRoutes.pick')} data-testid="approval-routes-pick" />
            </div>
          }
        />
      </QueryStateBoundary>
    </>
  )
}
