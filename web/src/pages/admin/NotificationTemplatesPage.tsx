/** NotificationTemplatesPage — BP-TENANT-ADMIN-26 (TA-B9, part 1): list, edit and preview the company's
 *  notification templates over the REQ-563 routes. The key list is the COMPILED catalogue (a key exists only
 *  if the platform registers it); the company's own text is the override read from `GET /notification-templates`.
 *  Server errors are never echoed: the page shows one fixed line (the server answers fixed text per reason).
 *  The delivery log is part 2 (a later task).
 *
 *  T-5433: the page uses the shared header and fields (GUI audit of 29 Dec, G5 and F13). The text opens in the
 *  language of the person (F13); a language without the company's own text says so and offers the languages
 *  that have one; a change of the language with unsaved text asks first.
 */
import React, { useEffect, useMemo, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { classifyError } from '@/utils/classifyError'
import { notificationTemplatesApi } from '@/api/notificationTemplates'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { NotificationTemplatePreview } from '@/types/api'
import {
  notificationTemplateNames,
  notificationTemplatesMessages,
  type NotificationTemplatesStrings,
} from './notificationTemplatesMessages'

const TEMPLATE_LOCALES = ['en', 'ru', 'kk'] as const

/** The name of a language in the chooser: the name of the language, in its own language. */
function localeLabel(locale: string, msg: NotificationTemplatesStrings): string {
  const names: Record<string, string> = { en: msg.localeEn, ru: msg.localeRu, kk: msg.localeKk }
  return names[locale] ?? locale
}

/** The name of a template: the list shows names, not codes (T-5433). A key that the message file does not
 *  name (a key of a later version of the registry) shows its code. */
function templateName(key: string, locale: string): string {
  return notificationTemplateNames[locale as 'en' | 'ru' | 'kk']?.[key] ?? key
}

export default function NotificationTemplatesPage(): React.ReactElement {
  const qc = useQueryClient()
  const uiLocale = useUiLocale()
  const msg = notificationTemplatesMessages[uiLocale]
  const tenantKeys = useTenantScopedQueryKeys()
  const [selectedKey, setSelectedKey] = useState<string | null>(null)
  // F13: the page opens in the language of the person. A later change is the person's own choice.
  const [locale, setLocale] = useState<string>(uiLocale)
  const [subject, setSubject] = useState('')
  const [body, setBody] = useState('')
  const [values, setValues] = useState<Record<string, string>>({})
  const [preview, setPreview] = useState<NotificationTemplatePreview | null>(null)
  const [note, setNote] = useState<string | null>(null)
  const [failed, setFailed] = useState(false)
  // The language the person asks for; the change waits for the answer about the text that is not saved.
  const [pendingLocale, setPendingLocale] = useState<string | null>(null)

  const catalogue = useQuery({
    queryKey: tenantKeys.notificationTemplates.catalogue(),
    queryFn: () => notificationTemplatesApi.catalogue(),
  })
  const list = useQuery({
    queryKey: tenantKeys.notificationTemplates.list(),
    queryFn: () => notificationTemplatesApi.list(),
  })

  const items = useMemo(() => catalogue.data?.items ?? [], [catalogue.data?.items])
  const rows = useMemo(() => list.data?.templates ?? [], [list.data?.templates])
  const key = selectedKey ?? items[0]?.template_key ?? null
  const entry = items.find((i) => i.template_key === key)
  const stored = rows.find((r) => r.template_key === key && r.locale === locale)

  // The languages in which the company has its own text for this template.
  const languagesWithText = useMemo(
    () => [...new Set(rows.filter((r) => r.template_key === key).map((r) => r.locale))],
    [rows, key],
  )

  // The text on the screen differs from the saved one: the person has written something and not saved it.
  const unsaved = subject !== (stored?.subject ?? '') || body !== (stored?.body ?? '')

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

  /** A change of the language with text that is not saved asks first (the design of T-5433). */
  function askLocale(next: string): void {
    if (next === locale) return
    if (unsaved) {
      setPendingLocale(next)
      return
    }
    setLocale(next)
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
    <div className="lf-templates">
      <PageHeader title={msg.title} />
      <div className="lf-templates__stack">
        <p data-testid="notification-templates-scope-note" className="lf-muted lf-templates__scope">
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
            <div className="lf-templates__layout">
              {/* The chooser is a list, not green buttons: the chosen template is the selected row, as in
                  the other list-and-detail screens (T-5433). */}
              <div className="lf-templates__list" aria-label={msg.keys} data-testid="template-keys">
                <DataTable
                  columns={[
                    { id: 'template', header: msg.colTemplate, accessor: (i) => templateName(i.template_key, uiLocale) },
                    {
                      id: 'state',
                      header: msg.colState,
                      accessor: (i) => (
                        <span className="lf-muted">{customised(i.template_key) ? msg.customised : msg.platformDefault}</span>
                      ),
                    },
                  ]}
                  data={items}
                  getRowId={(i) => i.template_key}
                  selectedId={key}
                  onRowClick={(i) => {
                    setSelectedKey(i.template_key)
                    setNote(null)
                    setFailed(false)
                  }}
                  rowProps={(i) => ({ 'data-testid': `template-key-${i.template_key}` })}
                  density="compact"
                  emptyMessage={msg.empty}
                />
              </div>

              {entry && (
                <section className="lf-card lf-templates__editor" data-testid="template-editor">
                  <div className="lf-card__body lf-templates__stack">
                    <Select
                      label={msg.locale}
                      width="s"
                      options={TEMPLATE_LOCALES.map((l) => ({ value: l, label: localeLabel(l, msg) }))}
                      value={locale}
                      onChange={askLocale}
                    />
                    {stored == null && (
                      <div data-testid="template-no-text" className="lf-templates__stack">
                        <Banner tone="info">{msg.noText}</Banner>
                        {languagesWithText.length > 0 && (
                          <div className="lf-templates__langs">
                            <span className="lf-muted">{msg.languagesWithText}</span>
                            {languagesWithText.map((l) => (
                              <Button key={l} variant="secondary" size="sm" onClick={() => askLocale(l)}>
                                {localeLabel(l, msg)}
                              </Button>
                            ))}
                          </div>
                        )}
                      </div>
                    )}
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
                            <code key={p} className="mono lf-templates__placeholder">{`{${p}}`}</code>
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
                    <div className="lf-templates__actions">
                      {/* The only filled button of the page (T-5433). */}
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
                        <Banner tone="success">{note}</Banner>
                      </div>
                    )}
                    {failed && (
                      <div role="alert" data-testid="template-error">
                        <Banner tone="danger">{msg.saveFailed}</Banner>
                      </div>
                    )}
                    {preview && (
                      <div data-testid="template-preview-result">
                        <h2 className="lf-templates__preview-title">{msg.previewTitle}</h2>
                        <p data-testid="template-preview-subject">{preview.subject}</p>
                        <p data-testid="template-preview-body">{preview.body}</p>
                      </div>
                    )}
                  </div>
                </section>
              )}
            </div>
          )}
        </QueryStateBoundary>
      </div>

      {/* A change of the language with text that is not saved asks first. */}
      <Dialog
        open={pendingLocale != null}
        title={msg.unsavedTitle}
        confirmText={msg.changeLanguage}
        cancelText={msg.keepEditing}
        onConfirm={() => {
          if (pendingLocale) setLocale(pendingLocale)
          setPendingLocale(null)
        }}
        onCancel={() => setPendingLocale(null)}
      >
        <p>{msg.unsavedText}</p>
      </Dialog>
    </div>
  )
}
