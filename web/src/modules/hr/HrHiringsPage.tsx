/** HrHiringsPage — the hirings list (HR slice H3, build row B8; design `docs/bp/hr/h3-hiring.md` 7,
 *  BP-HR-31). The hiring processes of the company: the date it started, its state and the step that is
 *  open.
 *
 *  The list is the list of the design system's ListDetail (the rule 2a: one record is read in the pane
 *  of the list, never on a page of its own): the list pane holds the hirings, the detail pane holds the
 *  hiring that is open — the one the route names, the one the reader clicks or the new hiring the
 *  officer starts. The route of the hiring is the way back to it.
 *
 *  A hiring shows no name of a person: the candidate is bound to the hiring at its first step, and the
 *  list of the server carries the card id, not the names. The step column therefore names the step that
 *  is open, and the reader opens the hiring to see the card of the candidate.
 */
import { useEffect, useState } from 'react'
import { useMutation, useQuery, keepPreviousData } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { hrApi, type HrHiring } from './hr.api'
import HrHiringPage from './HrHiringPage'
import { HrIntlProvider } from './hrMessages'

/** The states of a hiring (the server's own words) and the tone of their pill. */
const TONES: Record<string, StatusTone> = {
  open: 'current',
  closed: 'neutral',
  cancelled: 'danger',
  error: 'danger',
}

/** The cap of the server's list; the notice says it when more rows exist. */
const LIST_CAP = 200

/** The refusal the server names in the problem detail; the code is its own word. */
function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: string } } | null | undefined
  if (e?.status === 403) return 'hr.hiring.refusal.failed'
  const detail = e?.details?.detail
  const known = ['definition_not_active', 'field_invalid', 'step_required']
  if (detail && known.includes(detail)) return `hr.hiring.refusal.${detail}`
  return 'hr.hiring.refusal.failed'
}

function HrHiringsInner({ hiringId }: { hiringId?: string }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useTenantScopedQueryKeys()
  const navigate = useNavigate()
  /** The hiring that is open in the detail pane: the one the route names, the one the reader clicks. */
  const [picked, setPicked] = useState<string | null>(hiringId ?? null)
  /** True while the form of the panel holds an unsaved change: the Escape key belongs to the form then, not
   *  to the pane (a close would drop what the officer wrote). */
  const [formDirty, setFormDirty] = useState(false)

  // The route names the hiring that is open.
  useEffect(() => {
    if (hiringId) setPicked(hiringId)
  }, [hiringId])

  const list = useQuery({
    queryKey: keys.hr.hirings(),
    queryFn: () => hrApi.hirings(),
    placeholderData: keepPreviousData,
    retry: false,
  })

  const hirings: HrHiring[] = list.data?.items ?? []
  const status = (list.error as { status?: number } | null | undefined)?.status
  const forbidden = list.isError && (status === 401 || status === 403)

  const start = useMutation({
    mutationFn: () => hrApi.startHiring(),
    onSuccess: (hiring: HrHiring) => {
      void list.refetch()
      setPicked(hiring.id)
      navigate(`/admin/hr/hirings/${hiring.id}`)
    },
  })

  /** The hiring of a row opens in the detail pane, and the route names it. */
  const open = (id: string): void => {
    setPicked(id)
    navigate(`/admin/hr/hirings/${id}`)
  }
  /** The detail pane closes: the route names the list alone. */
  const close = (): void => {
    setPicked(null)
    navigate('/admin/hr/hirings')
  }

  return (
    <>
      <PageHeader
        eyebrow={t('hr.eyebrow')}
        title={t('hr.hirings.title')}
        lede={t('hr.hirings.lede')}
        actions={
          // A refused screen shows no action (the rule 3 of the design system, the owner checklist 13: no
          // dead button): the officer without the HR permission cannot start a hiring, so the button that
          // starts one is not offered next to the refusal of the server.
          forbidden ? undefined : (
            <Button
              variant="primary"
              onClick={() => start.mutate()}
              loading={start.isPending}
              data-testid="hr-hirings-new"
            >
              {t('hr.hirings.new')}
            </Button>
          )
        }
      />
      <QueryStateBoundary state={forbidden ? 'permission-denied' : 'success'}>
        {start.isError && <Banner tone="danger">{t(refusalId(start.error))}</Banner>}
        <ListDetail
          screen="hr.hirings"
          listLabel={t('hr.hirings.listPane')}
          listDefault={55}
          listMin={360}
          defaultSelectId={hirings[0]?.id ?? null}
          onDefaultSelect={(id) => setPicked(id)}
          detailOpen={picked != null}
          onClose={close}
          // An unsaved form owns the Escape key: the pane stays open while the officer writes, so nothing he
          // typed is dropped by a key he pressed to leave a field.
          escapeCloses={!formDirty}
          list={
            <QueryStateBoundary state={list.isLoading ? 'loading' : 'success'} onRetry={() => void list.refetch()}>
              {list.isError ? (
                <Banner
                  tone="danger"
                  action={
                    <Button variant="secondary" size="sm" onClick={() => void list.refetch()}>
                      {t('hr.hirings.retry')}
                    </Button>
                  }
                >
                  {t('hr.hirings.loadError')}
                </Banner>
              ) : (
                <DataTable
                  data={hirings}
                  getRowId={(row) => row.id}
                  onRowClick={(row) => open(row.id)}
                  emptyMessage={t('hr.hirings.empty.title')}
                  emptyText={t('hr.hirings.empty.text')}
                  columns={[
                    {
                      key: 'started_at',
                      label: t('hr.hirings.column.started'),
                      mono: true,
                      render: (row) => row.started_at.slice(0, 10),
                    },
                    {
                      key: 'state',
                      label: t('hr.hirings.column.state'),
                      render: (row) => (
                        <StatusPill tone={TONES[row.state] ?? 'neutral'} data-testid={`hr-hiring-state-${row.id}`}>
                          {t(`hr.hirings.state.${row.state}`)}
                        </StatusPill>
                      ),
                    },
                    {
                      key: 'next_step',
                      label: t('hr.hirings.column.step'),
                      render: (row) => (row.next_step ? t(`hr.hiring.step.${row.next_step}`) : '—'),
                    },
                  ]}
                />
              )}
            </QueryStateBoundary>
          }
          listFooter={
            list.data?.truncated ? <TruncatedNotice messageId="hr.hirings.truncated" count={LIST_CAP} /> : undefined
          }
          detail={
            picked != null ? (
              // The key is the hiring that is open: the panel is remounted for the next hiring, so the
              // application the officer has not sent never carries into the next hiring (the form of the
              // panel keeps its own state).
              <HrHiringPage key={picked} hiringId={picked} onDirtyChange={setFormDirty} />
            ) : null
          }
        />
      </QueryStateBoundary>
    </>
  )
}

export default function HrHiringsPage(props: { hiringId?: string }) {
  return (
    <HrIntlProvider>
      <HrHiringsInner {...props} />
    </HrIntlProvider>
  )
}
