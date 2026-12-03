/** NotificationTemplatesPage — BP-TENANT-ADMIN-26 (TA-B9, part 1): list, edit and preview the company's
 *  notification templates over the REQ-563 routes. The key list is the COMPILED catalogue (a key exists only
 *  if the platform registers it); the company's own text is the override read from `GET /notification-templates`.
 *  Server errors are never echoed: the page shows one fixed line (the server answers fixed text per reason).
 *  The delivery log is part 2 (a later task).
 */
import React, { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { PageLayout } from '@/components/ui/PageLayout'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import { notificationTemplatesApi } from '@/api/notificationTemplates'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { NotificationTemplatePreview } from '@/types/api'
import { notificationTemplatesMessages } from './notificationTemplatesMessages'

const TEMPLATE_LOCALES = ['en', 'ru', 'kk'] as const

export default function NotificationTemplatesPage(): React.ReactElement {
  const qc = useQueryClient()
  const msg = notificationTemplatesMessages[useUiLocale()]
  const tenantKeys = useTenantScopedQueryKeys()
  const [selectedKey, setSelectedKey] = useState<string | null>(null)
  const [locale, setLocale] = useState<string>('en')
  const [subject, setSubject] = useState('')
  const [body, setBody] = useState('')
  const [values, setValues] = useState<Record<string, string>>({})
  const [preview, setPreview] = useState<NotificationTemplatePreview | null>(null)
  const [note, setNote] = useState<string | null>(null)
  const [failed, setFailed] = useState(false)

  const catalogue = useQuery({
    queryKey: tenantKeys.notificationTemplates.catalogue(),
    queryFn: () => notificationTemplatesApi.catalogue(),
  })
  const list = useQuery({
    queryKey: tenantKeys.notificationTemplates.list(),
    queryFn: () => notificationTemplatesApi.list(),
  })

  const items = catalogue.data?.items ?? []
  const rows = list.data?.templates ?? []
  const key = selectedKey ?? items[0]?.template_key ?? null
  const entry = items.find((i) => i.template_key === key)
  const stored = rows.find((r) => r.template_key === key && r.locale === locale)

  // Load the stored text (or empty, meaning "platform default") when the key, the language or the rows change.
  useEffect(() => {
    setSubject(stored?.subject ?? '')
    setBody(stored?.body ?? '')
    setPreview(null)
  }, [key, locale, stored?.subject, stored?.body])

  const refresh = () => qc.invalidateQueries({ queryKey: tenantKeys.notificationTemplates.all() })
  const fail = () => {
    setFailed(true)
    setNote(null)
  }

  const save = useMutation({
    mutationFn: () => notificationTemplatesApi.put(key as string, { locale, subject, body }),
    onSuccess: () => {
      setFailed(false)
      setNote(msg.saved)
      void refresh()
    },
    onError: fail,
  })
  const remove = useMutation({
    mutationFn: () => notificationTemplatesApi.remove(key as string, locale),
    onSuccess: () => {
      setFailed(false)
      setNote(msg.removed)
      void refresh()
    },
    onError: fail,
  })
  const previewMutation = useMutation({
    mutationFn: () => notificationTemplatesApi.preview(key as string, { locale, subject, body, values }),
    onSuccess: (p) => {
      setFailed(false)
      setPreview(p)
    },
    onError: fail,
  })

  const state = catalogue.isLoading || list.isLoading
    ? 'loading'
    : catalogue.isError
      ? classifyError(catalogue.error)
      : list.isError
        ? classifyError(list.error)
        : 'success'
  const customised = (k: string) => rows.some((r) => r.template_key === k)

  return (
    <PageLayout title={msg.title}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: 'var(--space-4)', minWidth: 0 }}>
        <p data-testid="notification-templates-scope-note" style={{ margin: 0 }}>
          {msg.scope}
        </p>
        <QueryStateBoundary
          state={state}
          onRetry={() => {
            void catalogue.refetch()
            void list.refetch()
          }}
        >
          {items.length === 0 ? (
            <p data-testid="notification-templates-empty">{msg.empty}</p>
          ) : (
            <div style={{ display: 'flex', gap: 'var(--space-4)', flexWrap: 'wrap', alignItems: 'flex-start' }}>
              <ul aria-label={msg.keys} data-testid="template-keys" style={{ listStyle: 'none', margin: 0, padding: 0 }}>
                {items.map((i) => (
                  <li key={i.template_key}>
                    <Button
                      variant={i.template_key === key ? 'primary' : 'ghost'}
                      size="sm"
                      data-testid={`template-key-${i.template_key}`}
                      onClick={() => {
                        setSelectedKey(i.template_key)
                        setNote(null)
                        setFailed(false)
                      }}
                    >
                      <span className="mono">{i.template_key}</span>
                      {' · '}
                      {customised(i.template_key) ? msg.customised : msg.platformDefault}
                    </Button>
                  </li>
                ))}
              </ul>

              {entry && (
                <div data-testid="template-editor" style={{ display: 'flex', flexDirection: 'column', gap: 'var(--space-3)', flex: '1 1 20rem', minWidth: 0 }}>
                  <Field label={msg.locale} width="s">
                    <select data-testid="template-locale" value={locale} onChange={(e) => setLocale(e.target.value)}>
                      {TEMPLATE_LOCALES.map((l) => (
                        <option key={l} value={l}>
                          {l}
                        </option>
                      ))}
                    </select>
                  </Field>
                  <Field label={msg.subject} width="l">
                    <input data-testid="template-subject" value={subject} onChange={(e) => setSubject(e.target.value)} />
                  </Field>
                  <Field label={msg.body} width="l">
                    <textarea data-testid="template-body" rows={6} value={body} onChange={(e) => setBody(e.target.value)} />
                  </Field>
                  <div data-testid="template-placeholders">
                    {msg.placeholders}:{' '}
                    {entry.placeholders.length === 0
                      ? msg.noPlaceholders
                      : entry.placeholders.map((p) => (
                          <code key={p} className="mono" style={{ marginRight: 'var(--space-2)' }}>{`{${p}}`}</code>
                        ))}
                  </div>
                  {entry.placeholders.map((p) => (
                    <Field key={p} label={`${msg.previewValue} ${p}`} width="m">
                      <input
                        data-testid={`preview-value-${p}`}
                        value={values[p] ?? ''}
                        onChange={(e) => setValues({ ...values, [p]: e.target.value })}
                      />
                    </Field>
                  ))}
                  <div style={{ display: 'flex', gap: 'var(--space-2)', flexWrap: 'wrap' }}>
                    <Button variant="primary" size="sm" data-testid="template-save" loading={save.isPending} onClick={() => save.mutate()}>
                      {msg.save}
                    </Button>
                    <Button variant="secondary" size="sm" data-testid="template-preview" loading={previewMutation.isPending} onClick={() => previewMutation.mutate()}>
                      {msg.preview}
                    </Button>
                    {stored && (
                      <Button variant="danger" size="sm" data-testid="template-remove" loading={remove.isPending} onClick={() => remove.mutate()}>
                        {msg.remove}
                      </Button>
                    )}
                  </div>
                  {note && (
                    <div role="status" data-testid="template-note">
                      {note}
                    </div>
                  )}
                  {failed && (
                    <div role="alert" data-testid="template-error">
                      {msg.saveFailed}
                    </div>
                  )}
                  {preview && (
                    <div data-testid="template-preview-result">
                      <h2 style={{ margin: 0 }}>{msg.previewTitle}</h2>
                      <p data-testid="template-preview-subject">{preview.subject}</p>
                      <p data-testid="template-preview-body">{preview.body}</p>
                    </div>
                  )}
                </div>
              )}
            </div>
          )}
        </QueryStateBoundary>
      </div>
    </PageLayout>
  )
}
