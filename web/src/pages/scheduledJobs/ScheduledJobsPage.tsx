/** ScheduledJobsPage — BP-DESIGNER-20. Route /admin/scheduled-jobs, permission ScheduledJobsManage.
 *  List of the tenant's timed jobs (ListDetail); the detail panel creates or edits one and switches it on or off.
 *  Server: GET/POST /api/v1/scheduled-jobs, PATCH /:id, POST /:id/enable|disable. While the platform flag is off
 *  the server answers 404 to every call and the screen says so ("off") instead of an error. */
import React, { useState } from 'react'
import { useIntl } from 'react-intl'
import { X } from 'lucide-react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { DateTimeField } from '@/components/ui/DateField'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill } from '@/components/ui/StatusPill'
import { ListDetail, useListSelection } from '@/components/ui/listDetail'
import { useToast } from '@/hooks/useToast'
import { useScheduledJobMutations, useScheduledJobsList } from '@/hooks/useScheduledJobs'
import { createModuleIntlProvider } from '@/i18n/createModuleIntlProvider'
import { formatDateTime } from '@/i18n/format'
import { classifyError } from '@/utils/classifyError'
import type { ScheduledJob } from '@/api/scheduledJobs'
import { localToUtcIso, utcIsoToLocal } from './scheduledJobsTime'
import { scheduledJobsMessages } from './scheduledJobsMessages'

const Provider = createModuleIntlProvider(scheduledJobsMessages)
const NEW = '__new__'

/** Message id of a failed write: the server code is `details.detail` (RFC 9457 body kept by the client). */
export function writeErrorKey(err: unknown): string {
  const e = err as { status?: unknown; details?: { detail?: unknown } } | null
  const d = typeof e?.details?.detail === 'string' ? e.details.detail : ''
  if (d === 'invalid_scope_node' || d === 'api_token_not_allowed' || d === 'forbidden') return `scheduledJobs.error.${d}`
  if (e?.status === 403) return 'scheduledJobs.error.forbidden'
  return 'scheduledJobs.error.generic'
}

/** Parse the variables box: empty means no variables; anything but a JSON object is refused. */
export function parseVariables(text: string): Record<string, unknown> | null {
  if (text.trim() === '') return {}
  try {
    const v: unknown = JSON.parse(text)
    return v !== null && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : null
  } catch {
    return null
  }
}

/** `initialSelected` is HARNESS-ONLY (the screenshot tool cannot click): a job id, or NEW_JOB_ID for the create form. */
export const NEW_JOB_ID = NEW

export default function ScheduledJobsPage({ initialSelected }: { initialSelected?: string } = {}): React.ReactElement {
  return (
    <Provider>
      <Inner initialSelected={initialSelected} />
    </Provider>
  )
}

function Inner({ initialSelected }: { initialSelected?: string }) {
  const intl = useIntl()
  const t = (id: string, v?: Record<string, string | number>) => intl.formatMessage({ id }, v)
  const toast = useToast()
  const list = useScheduledJobsList()
  const m = useScheduledJobMutations()
  const sel = useListSelection(initialSelected ?? null)
  const items = list.data?.items ?? []
  const selected = items.find((j) => j.id === sel.selectedId) ?? null
  const creating = sel.selectedId === NEW
  const listStatus = (list.error as { status?: number } | null)?.status
  const flagOff = listStatus === 404
  const denied = listStatus === 403
  const writeError = [m.create, m.update, m.setEnabled].find((x) => x.isError)
  const errorKey = writeError ? writeErrorKey(writeError.error) : null
  const reset = () => [m.create, m.update, m.setEnabled].forEach((x) => x.reset())

  const columns: DataTableColumn<ScheduledJob>[] = [
    {
      id: 'title',
      header: t('scheduledJobs.col.title'),
      render: (j) => (
        <>
          {j.title}
          <br />
          <span className="mono caption lf-faint">{j.key}</span>
        </>
      ),
    },
    { id: 'interval', header: t('scheduledJobs.col.interval'), render: (j) => <span className="mono">{t('scheduledJobs.minutes', { n: j.interval_minutes })}</span> },
    { id: 'next', header: t('scheduledJobs.col.next'), render: (j) => (j.enabled && j.next_run_at ? formatDateTime(j.next_run_at) : '—') },
    {
      id: 'state',
      header: t('scheduledJobs.col.state'),
      render: (j) => (
        <StatusPill tone={j.enabled ? 'success' : 'neutral'} glyph={j.enabled ? 'dot' : 'ring'}>
          {t(j.enabled ? 'scheduledJobs.state.on' : 'scheduledJobs.state.off')}
        </StatusPill>
      ),
    },
  ]

  const close = () => {
    reset()
    sel.close()
  }

  const toggle = (j: ScheduledJob) =>
    m.setEnabled.mutate(
      { id: j.id, enabled: !j.enabled },
      { onSuccess: () => toast.success(t(j.enabled ? 'scheduledJobs.toast.off' : 'scheduledJobs.toast.on')) },
    )

  const detail =
    creating || selected ? (
      <JobForm
        key={creating ? NEW : `${selected?.id}|${selected?.updated_at ?? ''}|${selected?.enabled}`}
        job={selected}
        t={t}
        saving={m.create.isPending || m.update.isPending}
        toggling={m.setEnabled.isPending}
        errorKey={errorKey}
        onClose={close}
        onToggle={toggle}
        onSubmit={(body) => {
          const done = (id: string | null) => {
            toast.success(t('scheduledJobs.toast.saved'))
            sel.saved(id === null ? { kind: 'edit' } : { kind: 'create', id })
          }
          if (selected) m.update.mutate({ id: selected.id, body }, { onSuccess: () => done(null) })
          else m.create.mutate(body as Required<typeof body>, { onSuccess: (j) => done(j.id) })
        }}
      />
    ) : (
      <></>
    )

  return (
    <>
      <PageHeader
        eyebrow={t('scheduledJobs.eyebrow')}
        title={t('scheduledJobs.title')}
        lede={t('scheduledJobs.lede')}
        actions={
          flagOff || denied ? undefined : (
            <Button
              variant="primary"
              data-testid="scheduled-job-new"
              onClick={() => {
                reset()
                sel.select(NEW)
              }}
            >
              {t('scheduledJobs.new')}
            </Button>
          )
        }
      />
      {flagOff ? (
        <Banner tone="info" title={t('scheduledJobs.flagOff.title')}>
          <span data-testid="scheduled-jobs-off">{t('scheduledJobs.flagOff.text')}</span>
        </Banner>
      ) : (
        <QueryStateBoundary state={list.isError ? classifyError(list.error) : 'success'} onRetry={() => void list.refetch()}>
          <ListDetail
            screen="admin.scheduled-jobs"
            listLabel={t('scheduledJobs.list.label')}
            listDefault={50}
            defaultSelectId={items[0]?.id ?? null}
            onDefaultSelect={sel.select}
            detailOpen={creating || selected !== null}
            onClose={close}
            list={
              <DataTable
                density="compact"
                columns={columns}
                data={items}
                isLoading={list.isLoading}
                getRowId={(j) => j.id}
                selectedId={sel.selectedId}
                onRowClick={(j) => {
                  reset()
                  sel.select(j.id)
                }}
                emptyMessage={t('scheduledJobs.empty')}
                emptyText={t('scheduledJobs.emptyText')}
                labels={{ loading: t('scheduledJobs.loading'), retry: t('scheduledJobs.retry') }}
              />
            }
            detail={detail}
            empty={
              <div className="lf-card__body">
                <EmptyState title={t('scheduledJobs.pick')} data-testid="scheduled-jobs-pick" />
              </div>
            }
          />
        </QueryStateBoundary>
      )}
    </>
  )
}

interface Body {
  key?: string
  title: string
  definition_name?: string
  interval_minutes: number
  anchor_at: string
  variables: Record<string, unknown>
}

interface FormProps {
  job: ScheduledJob | null
  t: (id: string, v?: Record<string, string | number>) => string
  saving: boolean
  toggling: boolean
  errorKey: string | null
  onClose: () => void
  onToggle: (j: ScheduledJob) => void
  onSubmit: (body: Body) => void
}

function JobForm({ job, t, saving, toggling, errorKey, onClose, onToggle, onSubmit }: FormProps) {
  const [key, setKey] = useState('')
  const [title, setTitle] = useState(job?.title ?? '')
  const [definition, setDefinition] = useState('')
  const [interval, setIntervalText] = useState(job ? String(job.interval_minutes) : '')
  const [anchor, setAnchor] = useState(job ? utcIsoToLocal(job.anchor_at) : '')
  const [vars, setVars] = useState(job ? JSON.stringify(job.variables) : '')
  const [shown, setShown] = useState(false)

  const minutes = /^\d+$/.test(interval.trim()) ? Number(interval.trim()) : 0
  const parsed = parseVariables(vars)
  const req = (v: string) => (shown && v.trim() === '' ? t('scheduledJobs.err.required') : undefined)
  const valid =
    title.trim() !== '' && localToUtcIso(anchor) !== null && minutes >= 5 && minutes <= 10080 && parsed !== null && (job !== null || (key.trim() !== '' && definition.trim() !== ''))

  const submit = () => {
    setShown(true)
    if (!valid || saving || parsed === null) return
    const base = { title: title.trim(), interval_minutes: minutes, anchor_at: job && anchor === utcIsoToLocal(job.anchor_at) ? job.anchor_at : (localToUtcIso(anchor) ?? ''), variables: parsed }
    onSubmit(job ? base : { ...base, key: key.trim(), definition_name: definition.trim() })
  }

  return (
    <>
      <DetailHeader
        title={job ? job.title : t('scheduledJobs.form.newTitle')}
        path={job?.key}
        status={
          job ? (
            <StatusPill tone={job.enabled ? 'success' : 'neutral'} glyph={job.enabled ? 'dot' : 'ring'}>
              {t(job.enabled ? 'scheduledJobs.state.on' : 'scheduledJobs.state.off')}
            </StatusPill>
          ) : undefined
        }
        actions={<Button variant="ghost" size="sm" iconOnly label={t('scheduledJobs.close')} icon={<X className="lf-icon" aria-hidden="true" />} onClick={onClose} />}
      />
      <div className="lf-card__body lf-form">
        {job && (
          <dl className="lf-dl" data-testid="scheduled-job-facts">
            <dt>{t('scheduledJobs.field.definition')}</dt>
            <dd className="mono">{job.definition_name}</dd>
            <dt>{t('scheduledJobs.col.next')}</dt>
            <dd>{job.enabled && job.next_run_at ? formatDateTime(job.next_run_at) : '—'}</dd>
            <dt>{t('scheduledJobs.detail.lastRun')}</dt>
            <dd>{job.last_run_at ? `${formatDateTime(job.last_run_at)} · ${job.last_outcome ?? ''}` : t('scheduledJobs.detail.never')}</dd>
            <dt>{t('scheduledJobs.detail.failures')}</dt>
            <dd className="mono">{job.consecutive_failures}</dd>
          </dl>
        )}
        <form
          className="lf-form"
          data-testid="scheduled-job-form"
          onSubmit={(e) => {
            e.preventDefault()
            submit()
          }}
        >
          {!job && (
            <>
              <Field label={t('scheduledJobs.field.key')} hint={t('scheduledJobs.field.keyHint')} error={req(key)} mono width="m">
                <input data-testid="scheduled-job-key" maxLength={100} value={key} onChange={(e) => setKey(e.target.value)} />
              </Field>
              <Field label={t('scheduledJobs.field.definition')} error={req(definition)} mono width="m">
                <input data-testid="scheduled-job-definition" value={definition} onChange={(e) => setDefinition(e.target.value)} />
              </Field>
            </>
          )}
          <Field label={t('scheduledJobs.field.title')} error={req(title)}>
            <input data-testid="scheduled-job-title" maxLength={200} value={title} onChange={(e) => setTitle(e.target.value)} />
          </Field>
          <Field label={t('scheduledJobs.field.interval')} error={shown && (minutes < 5 || minutes > 10080) ? t('scheduledJobs.err.interval') : undefined} mono width="s">
            <input data-testid="scheduled-job-interval" inputMode="numeric" value={interval} onChange={(e) => setIntervalText(e.target.value)} />
          </Field>
          <DateTimeField
            label={t('scheduledJobs.field.anchor')}
            value={anchor}
            onChange={setAnchor}
            showErrors={shown}
            error={shown && anchor === '' ? t('scheduledJobs.err.required') : undefined}
            data-testid="scheduled-job-anchor"
          />
          <Field label={t('scheduledJobs.field.variables')} error={shown && parsed === null ? t('scheduledJobs.err.variables') : undefined} mono>
            <textarea data-testid="scheduled-job-variables" rows={3} value={vars} onChange={(e) => setVars(e.target.value)} />
          </Field>
          {errorKey && (
            <div data-testid="scheduled-job-error">
              <Banner tone="danger">{t(errorKey)}</Banner>
            </div>
          )}
          <div className="lf-btn-row">
            <Button variant="primary" type="submit" loading={saving} data-testid="scheduled-job-save">
              {t('scheduledJobs.save')}
            </Button>
            {job && (
              <Button variant="secondary" loading={toggling} data-testid="scheduled-job-toggle" onClick={() => onToggle(job)}>
                {t(job.enabled ? 'scheduledJobs.disable' : 'scheduledJobs.enable')}
              </Button>
            )}
          </div>
        </form>
      </div>
    </>
  )
}
