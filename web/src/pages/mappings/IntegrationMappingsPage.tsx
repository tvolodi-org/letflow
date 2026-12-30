/** IntegrationMappingsPage — BP-DESIGNER-19: tenant administrator maps an outside system's field names.
 *
 * Route /admin/integration-mappings, permission IntegrationMappingsManage. List on the left (ListDetail), the selected
 * mapping (or a new one) in the panel on the right; five routes: list, create, read-through-list, replace, delete.
 */
import React, { useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { PageHeader } from '@/components/ui/PageHeader'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { StatusPill } from '@/components/ui/StatusPill'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { Checkbox } from '@/components/ui/Checkbox'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { EmptyState } from '@/components/ui/EmptyState'
import { FormSection } from '@/components/ui/FormSection'
import { ListDetail } from '@/components/ui/listDetail'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { useToast } from '@/hooks/useToast'
import { classifyError } from '@/utils/classifyError'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { IntegrationMappingsIntlProvider } from '@/i18n/IntegrationMappingsIntlProvider'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { formatDate } from '@/i18n/format'
import {
  integrationMappingsApi,
  type IntegrationMapping,
  type IntegrationMappingBody,
  type MappingDirection,
  type MappingRule,
} from '@/api/integrationMappings'

/** A rule row as edited: the kind chooses between `from` and `const`. */
interface RuleDraft {
  to: string
  kind: 'from' | 'const'
  value: string
  required: boolean
  /** The stored constant as loaded: re-sent as is while the text is untouched, so false, 0 and null keep their type. */
  original?: MappingRule['const']
}

interface Draft {
  id: string | null
  name: string
  direction: MappingDirection
  rules: RuleDraft[]
}

const EMPTY_RULE: RuleDraft = { to: '', kind: 'from', value: '', required: false }
const NEW_DRAFT: Draft = { id: null, name: '', direction: 'inbound', rules: [EMPTY_RULE] }

export function toDraft(m: IntegrationMapping): Draft {
  return {
    id: m.id,
    name: m.name,
    direction: m.direction,
    rules: m.rules.map((r) =>
      r.from !== undefined
        ? { to: r.to, kind: 'from', value: r.from, required: r.required === true }
        : { to: r.to, kind: 'const', value: String(r.const ?? ''), required: false, original: r.const },
    ),
  }
}

/** The request body of a draft; a fixed value is sent as text, `required` only on a `from` rule. */
export function toBody(d: Draft): IntegrationMappingBody {
  const rules: MappingRule[] = d.rules.map((r) =>
    r.kind === 'from'
      ? { to: r.to.trim(), from: r.value.trim(), required: r.required }
      : {
          to: r.to.trim(),
          const: r.original !== undefined && String(r.original ?? '') === r.value ? r.original : r.value,
        },
  )
  return { name: d.name.trim(), direction: d.direction, rules }
}

function errorStatus(err: unknown): number | null {
  const s = (err as { status?: unknown } | null)?.status
  return typeof s === 'number' ? s : null
}

/** `initialSelectedId`, `initialNew`, `initialErrorKey` and `initialConfirmDelete` are HARNESS-ONLY (the screenshot tool cannot click). */
export interface IntegrationMappingsPageProps {
  locale?: UiLocale
  initialSelectedId?: string
  initialNew?: boolean
  initialErrorKey?: string
  initialConfirmDelete?: boolean
}

export default function IntegrationMappingsPage({
  locale,
  ...rest
}: IntegrationMappingsPageProps): React.ReactElement {
  return (
    <IntegrationMappingsIntlProvider locale={locale}>
      <Inner {...rest} />
    </IntegrationMappingsIntlProvider>
  )
}

function Inner({
  initialSelectedId,
  initialNew,
  initialErrorKey,
  initialConfirmDelete,
}: Omit<IntegrationMappingsPageProps, 'locale'>): React.ReactElement {
  const { formatMessage: f } = useIntl()
  const qc = useQueryClient()
  const toast = useToast()
  const keys = useTenantScopedQueryKeys()
  const [draft, setDraft] = useState<Draft | null>(initialNew ? NEW_DRAFT : null)
  const [errorKey, setErrorKey] = useState<string | null>(initialErrorKey ?? null)
  const [confirmDelete, setConfirmDelete] = useState(initialConfirmDelete ?? false)

  const listQuery = useQuery({
    queryKey: keys.integrationMappings.list(),
    queryFn: () => integrationMappingsApi.list(),
  })

  const onError = (err: unknown) => {
    const status = errorStatus(err)
    setErrorKey(status === 422 ? 'mappings.error.invalid' : status === 409 ? 'mappings.error.in_use' : 'mappings.error.generic')
  }
  const refresh = () => qc.invalidateQueries({ queryKey: keys.integrationMappings.all() })

  const save = useMutation({
    mutationFn: (d: Draft) =>
      d.id ? integrationMappingsApi.update(d.id, toBody(d)) : integrationMappingsApi.create(toBody(d)),
    onSuccess: (saved) => {
      setErrorKey(null)
      setDraft(toDraft(saved))
      toast.success(f({ id: 'mappings.toast.saved' }))
      void refresh()
    },
    onError,
  })

  const remove = useMutation({
    mutationFn: (id: string) => integrationMappingsApi.remove(id),
    onSuccess: () => {
      setConfirmDelete(false)
      setErrorKey(null)
      setDraft(null)
      toast.success(f({ id: 'mappings.toast.deleted' }))
      void refresh()
    },
    onError: (err: unknown) => {
      setConfirmDelete(false)
      onError(err)
    },
  })

  const items = listQuery.data?.items ?? []
  useEffect(() => {
    const m = initialSelectedId ? items.find((x) => x.id === initialSelectedId) : undefined
    if (m) setDraft(toDraft(m))
    // eslint-disable-next-line react-hooks/exhaustive-deps -- seeds the draft once, when the list first arrives
  }, [listQuery.data])
  const dirLabel = (d: MappingDirection) => f({ id: `mappings.direction.${d}` })

  const columns: DataTableColumn<IntegrationMapping>[] = [
    { id: 'name', header: f({ id: 'mappings.col.name' }), render: (m) => m.name },
    {
      id: 'direction',
      header: f({ id: 'mappings.col.direction' }),
      render: (m) => (
        <StatusPill tone={m.direction === 'inbound' ? 'current' : 'neutral'} glyph="dot">
          {dirLabel(m.direction)}
        </StatusPill>
      ),
    },
    { id: 'rules', header: f({ id: 'mappings.col.rules' }), mono: true, render: (m) => String(m.rules.length) },
    { id: 'updated', header: f({ id: 'mappings.col.updated' }), mono: true, render: (m) => formatDate(m.updated_at) || '—' },
  ]

  const patchRule = (i: number, patch: Partial<RuleDraft>) =>
    setDraft((d) => (d ? { ...d, rules: d.rules.map((r, j) => (j === i ? { ...r, ...patch } : r)) } : d))

  const panel = draft ? (
        <section data-testid="mapping-panel" aria-label={draft.name || f({ id: 'mappings.new' })}>
          {errorKey && (
            <div data-testid="mapping-error">
              <Banner tone="danger">{f({ id: errorKey })}</Banner>
            </div>
          )}
          <FormSection>
          <Field label={f({ id: 'mappings.form.name' })} width="m">
            <input
              data-testid="mapping-name"
              value={draft.name}
              maxLength={100}
              onChange={(e) => setDraft({ ...draft, name: e.target.value })}
            />
          </Field>
          <Select
            label={f({ id: 'mappings.form.direction' })}
            width="s"
            value={draft.direction}
            options={[
              { value: 'inbound', label: dirLabel('inbound') },
              { value: 'outbound', label: dirLabel('outbound') },
            ]}
            onChange={(v) => setDraft({ ...draft, direction: v as MappingDirection })}
          />
          </FormSection>
          <FormSection title={f({ id: 'mappings.rules.heading' })}>
          {draft.rules.map((r, i) => (
            <div className="lf-form__row" key={i} data-testid={`mapping-rule-${i}`}>
              <Field label={f({ id: 'mappings.rule.to' })} width="m" mono>
                <input data-testid={`rule-to-${i}`} value={r.to} onChange={(e) => patchRule(i, { to: e.target.value })} />
              </Field>
              <Select
                label={f({ id: 'mappings.rule.kind' })}
                width="s"
                value={r.kind}
                options={[
                  { value: 'from', label: f({ id: 'mappings.rule.kind.from' }) },
                  { value: 'const', label: f({ id: 'mappings.rule.kind.const' }) },
                ]}
                onChange={(v) => patchRule(i, { kind: v as RuleDraft['kind'], required: false })}
              />
              <Field label={f({ id: 'mappings.rule.value' })} width="m" mono={r.kind === 'from'}>
                <input data-testid={`rule-value-${i}`} value={r.value} onChange={(e) => patchRule(i, { value: e.target.value })} />
              </Field>
              <Checkbox
                label={f({ id: 'mappings.rule.required' })}
                checked={r.kind === 'from' && r.required}
                disabled={r.kind !== 'from'}
                onChange={(c) => patchRule(i, { required: c })}
              />
              <Button
                variant="ghost"
                size="sm"
                data-testid={`rule-remove-${i}`}
                onClick={() => setDraft({ ...draft, rules: draft.rules.filter((_, j) => j !== i) })}
              >
                {f({ id: 'mappings.rule.remove' })}
              </Button>
            </div>
          ))}
          <div className="lf-btn-row">
            <Button
              variant="ghost"
              data-testid="rule-add"
              onClick={() => setDraft({ ...draft, rules: [...draft.rules, EMPTY_RULE] })}
            >
              {f({ id: 'mappings.rule.add' })}
            </Button>
          </div>
          </FormSection>
          <div className="lf-form__actions">
            <Button variant="primary" data-testid="mapping-save" loading={save.isPending} onClick={() => save.mutate(draft)}>
              {f({ id: 'mappings.save' })}
            </Button>
            {draft.id && (
              <Button variant="danger" data-testid="mapping-delete" onClick={() => setConfirmDelete(true)}>
                {f({ id: 'mappings.delete' })}
              </Button>
            )}
            <Button variant="ghost" data-testid="mapping-close" onClick={() => setDraft(null)}>
              {f({ id: 'mappings.close' })}
            </Button>
          </div>
        </section>
      ) : (
    <></>
  )

  // Rule 3: no permission = hidden action (the list answered 401/403).
  const denied = listQuery.isError && classifyError(listQuery.error) === 'permission-denied'

  return (
    <>
      <PageHeader
        eyebrow={f({ id: 'mappings.eyebrow' })}
        title={f({ id: 'mappings.title' })}
        lede={f({ id: 'mappings.lede' })}
        actions={
          denied ? undefined : (
          <Button
            variant="primary"
            data-testid="mapping-new"
            onClick={() => {
              setErrorKey(null)
              setDraft(NEW_DRAFT)
            }}
          >
            {f({ id: 'mappings.new' })}
          </Button>
          )
        }
      />

      <QueryStateBoundary
        state={listQuery.isLoading ? 'loading' : listQuery.isError ? classifyError(listQuery.error) : 'success'}
        onRetry={() => void listQuery.refetch()}
      >
        <ListDetail
          screen="admin.integration-mappings"
          listLabel={f({ id: 'mappings.list.label' })}
          listDefault={45}
          defaultSelectId={items[0]?.id ?? null}
          onDefaultSelect={(id) => {
            const m = items.find((x) => x.id === id)
            if (m) setDraft(toDraft(m))
          }}
          detailOpen={draft !== null}
          onClose={() => setDraft(null)}
          escapeCloses={!confirmDelete}
          list={
            <div data-testid={listQuery.isLoading ? 'mappings-loading' : 'mappings-table'}>
              <DataTable
                density="compact"
                columns={columns}
                data={items}
                labels={{ loading: f({ id: 'mappings.loading' }), retry: f({ id: 'mappings.retry' }) }}
                getRowId={(m) => m.id}
                selectedId={draft?.id ?? null}
                onRowClick={(m) => {
                  setErrorKey(null)
                  setDraft(toDraft(m))
                }}
                emptyMessage={f({ id: 'mappings.empty' })}
              />
            </div>
          }
          detail={panel}
          empty={
            <div className="lf-card__body">
              <EmptyState title={f({ id: 'mappings.pick' })} data-testid="mappings-pick" />
            </div>
          }
        />
      </QueryStateBoundary>

      <ConfirmDialog
        open={confirmDelete}
        title={f({ id: 'mappings.delete.title' })}
        body={f({ id: 'mappings.delete.body' })}
        confirmText={f({ id: 'mappings.delete' })}
        cancelText={f({ id: 'mappings.cancel' })}
        confirmVariant="danger"
        isLoading={remove.isPending}
        onConfirm={() => draft?.id && remove.mutate(draft.id)}
        onCancel={() => setConfirmDelete(false)}
      />
    </>
  )
}
