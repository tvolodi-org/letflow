import { useEffect, useMemo, useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useSearchParams } from 'react-router-dom'
import { webhooksApi } from '@/api/dlq'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { WebhookSubscriptionDetailPanel } from '@/components/webhooks/WebhookSubscriptionDetailPanel'
import type { WebhookSubscription } from '@/types/api'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { formatDateTime } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useGlossary } from '@/i18n/glossary'
import { PageLayout } from '@/components/ui/PageLayout'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { StatusBadge } from '@/components/ui/StatusBadge'
import { ListDetail } from '@/components/ui/listDetail'
import { WEBHOOK_EVENT_TYPES, webhooksMessages } from './webhooksMessages'

type CreateFormState = {
  targetUrl: string
  secret: string
  eventTypes: string[]
}


function resolveSubscriptionId(item: WebhookSubscription): string {
  return item.subscription_id ?? item.id
}

function resolveTargetUrl(item: WebhookSubscription): string {
  return item.target_url ?? item.url ?? ''
}

function resolveStatus(item: WebhookSubscription): 'ACTIVE' | 'PAUSED' {
  if (item.status === 'ACTIVE' || item.status === 'PAUSED') return item.status
  return item.is_active === false ? 'PAUSED' : 'ACTIVE'
}

function isValidHttpUrl(value: string): boolean {
  try {
    const url = new URL(value)
    return url.protocol === 'http:' || url.protocol === 'https:'
  } catch {
    return false
  }
}

export default function WebhooksPage() {
  const qc = useQueryClient()
  const tenantKeys = useTenantScopedQueryKeys()
  const uiLocale = useUiLocale()
  // The words the platform shares (Save, Cancel, Delete, the target and the event-type terms) come from the
  // glossary; the phrases and the sentences of the screen live in the page catalog (webhooksMessages.ts).
  const words = useGlossary(uiLocale)
  const m = webhooksMessages[uiLocale]
  const [searchParams, setSearchParams] = useSearchParams()
  const [creating, setCreating] = useState(false)
  const [form, setForm] = useState<CreateFormState>({ targetUrl: '', secret: '', eventTypes: [] })
  const [formError, setFormError] = useState<string | null>(null)
  const [oneTimeSecret, setOneTimeSecret] = useState<string | null>(null)

  const { data, isLoading, isError, error, refetch } = useQuery({
    queryKey: tenantKeys.webhooks.list(),
    queryFn: () => webhooksApi.list(),
  })

  const subscriptions = useMemo(() => data?.items ?? [], [data])
  const selectedSubscriptionId = searchParams.get('subscription')
  const selectedSubscription = useMemo(
    () => subscriptions.find((item) => resolveSubscriptionId(item) === selectedSubscriptionId) ?? null,
    [selectedSubscriptionId, subscriptions],
  )

  useEffect(() => {
    if (!selectedSubscriptionId || isLoading) return
    if (selectedSubscription) return

    const nextParams = new URLSearchParams(searchParams)
    nextParams.delete('subscription')
    setSearchParams(nextParams, { replace: true })
  }, [isLoading, searchParams, selectedSubscription, selectedSubscriptionId, setSearchParams])

  const createWebhook = useMutation({
    mutationFn: () => webhooksApi.create({
      target_url: form.targetUrl,
      secret: form.secret.trim() ? form.secret : null,
      event_types: form.eventTypes,
    }),
    onSuccess: (created) => {
      qc.invalidateQueries({ queryKey: tenantKeys.webhooks.list() })
      setCreating(false)
      setForm({ targetUrl: '', secret: '', eventTypes: [] })
      setFormError(null)
      setOneTimeSecret(created.hmac_secret_once ?? null)
    },
  })

  const updateWebhook = useMutation({
    mutationFn: ({ id, nextStatus }: { id: string; nextStatus: 'ACTIVE' | 'PAUSED' }) =>
      webhooksApi.update(id, { status: nextStatus, is_active: nextStatus === 'ACTIVE' }),
    onSuccess: () => qc.invalidateQueries({ queryKey: tenantKeys.webhooks.list() }),
  })

  const deleteWebhook = useMutation({
    mutationFn: (id: string) => webhooksApi.delete(id),
    onSuccess: () => qc.invalidateQueries({ queryKey: tenantKeys.webhooks.list() }),
  })

  const handleToggleEventType = (eventType: string): void => {
    setForm((previous) => {
      if (previous.eventTypes.includes(eventType)) {
        return {
          ...previous,
          eventTypes: previous.eventTypes.filter((value) => value !== eventType),
        }
      }
      return {
        ...previous,
        eventTypes: [...previous.eventTypes, eventType],
      }
    })
  }

  const handleCreate = (): void => {
    if (!form.targetUrl.trim() || form.eventTypes.length === 0) {
      setFormError(m.errorRequired)
      return
    }

    if (!isValidHttpUrl(form.targetUrl.trim())) {
      setFormError(m.errorInvalidUrl)
      return
    }

    setFormError(null)
    createWebhook.mutate()
  }

  const handleCopyAndDismiss = async (): Promise<void> => {
    if (oneTimeSecret) {
      try {
        await navigator.clipboard.writeText(oneTimeSecret)
      } catch {
        // Clipboard write can fail in restricted contexts; dismiss still proceeds.
      }
    }
    setOneTimeSecret(null)
  }

  const openDetails = (subscriptionId: string): void => {
    const params = new URLSearchParams(searchParams)
    params.set('subscription', subscriptionId)
    setSearchParams(params)
  }

  const closeDetails = (): void => {
    const params = new URLSearchParams(searchParams)
    params.delete('subscription')
    setSearchParams(params)
  }

  const columns: DataTableColumn<WebhookSubscription>[] = [
    {
      id: 'target_url',
      header: words['admin.targetUrl'],
      accessor: (w) => (
        <span style={{ fontFamily: 'monospace', fontSize: '.8rem', maxWidth: '320px', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', display: 'block' }}>
          {resolveTargetUrl(w) || '—'}
        </span>
      ),
    },
    {
      id: 'event_types',
      header: words['admin.eventTypes'],
      accessor: (w) => w.event_types?.join(', ') ?? '—',
    },
    {
      id: 'status',
      header: m.statusHeader,
      accessor: (w) => <StatusBadge status={resolveStatus(w)} domain="dlq" />,
    },
    {
      id: 'created_at',
      header: m.createdHeader,
      sortable: true,
      sortValue: (w) => w.created_at,
      accessor: (w) => formatDateTime(w.created_at),
    },
    {
      id: 'actions',
      header: m.actionsHeader,
      accessor: (w) => {
        const id = resolveSubscriptionId(w)
        const status = resolveStatus(w)
        const isPaused = status === 'PAUSED'
        const nextStatus: 'ACTIVE' | 'PAUSED' = isPaused ? 'ACTIVE' : 'PAUSED'
        return (
          <div style={{ display: 'flex', gap: '.4rem' }}>
            <Button variant="secondary" size="sm" data-testid={`webhook-view-${id}`} onClick={() => openDetails(id)}>
              {m.viewDetails}
            </Button>
            <Button variant="secondary" size="sm" onClick={() => updateWebhook.mutate({ id, nextStatus })}>
              {isPaused ? m.resume : m.pause}
            </Button>
            <Button variant="danger" size="sm" onClick={() => deleteWebhook.mutate(id)} loading={deleteWebhook.isPending}>
              {words['action.delete']}
            </Button>
          </div>
        )
      },
    },
  ]

  return (
    <PageLayout
      title={m.title}
      actions={
        <Button variant="primary" size="sm" onClick={() => setCreating(true)}>
          {m.newSubscription}
        </Button>
      }
    >
      {oneTimeSecret && (
        <div
          data-testid="webhook-secret-once-panel"
          style={{
            background: 'var(--color-info-light)',
            border: '1px solid var(--color-info)',
            borderRadius: '6px',
            padding: '1rem',
            marginBottom: '1.25rem',
          }}
        >
          <h3 style={{ margin: '0 0 .5rem' }}>{m.oneTimeSecretTitle}</h3>
          <p style={{ margin: '0 0 .5rem', color: 'var(--color-info-text)', fontSize: '.85rem' }}>
            {m.oneTimeSecretText}
          </p>
          <code style={{ display: 'block', background: 'var(--color-info-tint)', padding: '.45rem .6rem', borderRadius: '4px', marginBottom: '.75rem' }}>
            {oneTimeSecret}
          </code>
          <div style={{ display: 'flex', gap: '.5rem' }}>
            <Button variant="primary" size="sm" onClick={() => { void handleCopyAndDismiss() }}>
              {m.copyAndDismiss}
            </Button>
            <Button variant="ghost" size="sm" onClick={() => setOneTimeSecret(null)}>
              {m.dismiss}
            </Button>
          </div>
        </div>
      )}

      {creating && (
        <div style={{ background: 'var(--surface-page)', border: '1px solid var(--border-default)', borderRadius: '6px', padding: '1.25rem', marginBottom: '1.25rem' }}>
          <h3 style={{ margin: '0 0 1rem' }}>{m.createSubscription}</h3>

          <div style={{ marginBottom: '.75rem' }}>
            <label style={{ display: 'block', marginBottom: '.25rem', fontSize: '.875rem', fontWeight: 500 }}>{words['admin.targetUrl']}</label>
            <input
              value={form.targetUrl}
              onChange={(e) => setForm((previous) => ({ ...previous, targetUrl: e.target.value }))}
              placeholder={m.targetUrlPlaceholder}
              style={{ width: '100%', padding: '.45rem .7rem', border: '1px solid var(--border-default)', borderRadius: '4px', fontSize: '.9rem', boxSizing: 'border-box' }}
            />
          </div>

          <div style={{ marginBottom: '.75rem' }}>
            <label style={{ display: 'block', marginBottom: '.25rem', fontSize: '.875rem', fontWeight: 500 }}>{m.secretLabel}</label>
            <input
              value={form.secret}
              onChange={(e) => setForm((previous) => ({ ...previous, secret: e.target.value }))}
              placeholder={m.secretPlaceholder}
              style={{ width: '100%', padding: '.45rem .7rem', border: '1px solid var(--border-default)', borderRadius: '4px', fontSize: '.9rem', boxSizing: 'border-box' }}
            />
          </div>

          <fieldset style={{ margin: '0 0 .75rem', border: '1px solid var(--border-default)', borderRadius: '4px', padding: '.65rem .75rem' }}>
            <legend style={{ fontSize: '.85rem', fontWeight: 600, padding: '0 .25rem' }}>{words['admin.eventTypes']}</legend>
            <div style={{ display: 'grid', gap: '.4rem' }}>
              {WEBHOOK_EVENT_TYPES.map((eventType) => (
                <label key={eventType} style={{ display: 'flex', alignItems: 'center', gap: '.5rem', fontSize: '.85rem' }}>
                  <input
                    type="checkbox"
                    checked={form.eventTypes.includes(eventType)}
                    onChange={() => handleToggleEventType(eventType)}
                  />
                  {m[eventType]}
                </label>
              ))}
            </div>
          </fieldset>

          {formError && (
            <p style={{ margin: '0 0 .75rem', color: 'var(--color-error-dark)', fontSize: '.85rem', fontWeight: 600 }}>
              {formError}
            </p>
          )}

          <div style={{ display: 'flex', gap: '.5rem' }}>
            <Button variant="primary" size="sm" onClick={handleCreate} loading={createWebhook.isPending}>{words['action.save']}</Button>
            <Button variant="secondary" size="sm" onClick={() => setCreating(false)}>{words['action.cancel']}</Button>
          </div>
        </div>
      )}

      <ListDetail
        screen="dlq.webhooks"
        listLabel={m.listLabel}
        listDefault={60}
        listMin={320}
        list={
          <QueryStateBoundary
            state={(isLoading ? 'loading' : isError ? classifyError(error) : 'success') as RendererState}
            onRetry={() => { void refetch() }}
            columns={[{ widthPercent: 35 }, { widthPercent: 25 }, { widthPercent: 10 }, { widthPercent: 15 }, { widthPercent: 15 }]}
          >
            <DataTable<WebhookSubscription>
              columns={columns}
              data={subscriptions}
              emptyMessage={m.emptyList}
            />
          </QueryStateBoundary>
        }
        detailOpen={selectedSubscription != null}
        onClose={closeDetails}
        detail={selectedSubscription ? (
          <WebhookSubscriptionDetailPanel
            subscription={selectedSubscription}
            isOpen={true}
            onClose={closeDetails}
          />
        ) : null}
      />
    </PageLayout>
  )
}
