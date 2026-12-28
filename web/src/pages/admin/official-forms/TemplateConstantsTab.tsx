/** TemplateConstantsTab — T-5365 (design T-5359 part b). The company's name -> value table of the Official forms
 *  screen: every company copy of a form prints the value of a constant where the Word file names it. A set cell
 *  wins over the system value of the same name (the row is marked); an empty cell never does.
 *  Server: /api/v1/documents/official-form-constants. `initialConstant`, `initialDelete`, `initialName` and `submitOnMount`
 *  are HARNESS-ONLY props (the screenshot tool cannot click). */
import React, { useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { constantRefusalOf, type TemplateConstant, type TemplateConstantInput } from '@/api/officialFormTemplates'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { EmptyState } from '@/components/ui/EmptyState'
import { Field } from '@/components/ui/Field'
import { ListDetail, useListSelection } from '@/components/ui/listDetail'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill } from '@/components/ui/StatusPill'
import { useDeleteTemplateConstant, useSaveTemplateConstant, useTemplateConstants } from '@/hooks/useOfficialFormTemplates'
import { useToast } from '@/hooks/useToast'
import { classifyError } from '@/utils/classifyError'

const NEW = 'new'
const CELLS = [
  { key: 'value', label: 'officialForms.constants.col.value' },
  { key: 'value_kk', label: 'officialForms.constants.col.kk' },
  { key: 'value_ru', label: 'officialForms.constants.col.ru' },
] as const

export interface TemplateConstantsTabProps {
  initialConstant?: string
  initialDelete?: boolean
  initialName?: string
  submitOnMount?: boolean
}

export function TemplateConstantsTab(props: TemplateConstantsTabProps): React.ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const q = useTemplateConstants()
  const rows = q.data?.constants ?? []
  const sel = useListSelection(
    props.initialConstant && props.initialConstant !== NEW ? props.initialConstant : null,
    props.initialConstant === NEW ? true : null,
  )
  const [deleting, setDeleting] = useState<boolean>(props.initialDelete ?? false)
  const remove = useDeleteTemplateConstant()
  const toast = useToast()
  const selected = rows.find((r) => r.id === sel.selectedId) ?? null
  const creating = sel.creating !== null
  const open = creating || selected !== null

  const addButton = (
    <Button variant="primary" size="sm" onClick={() => sel.startCreate()} data-testid="constants-add">
      {t('officialForms.constants.add')}
    </Button>
  )

  const columns: DataTableColumn<TemplateConstant>[] = [
    { id: 'name', header: t('officialForms.constants.col.name'), render: (c) => <span className="mono">{c.name}</span> },
    ...CELLS.map(({ key, label }): DataTableColumn<TemplateConstant> => ({ id: key, header: t(label), render: (c) => c[key] ?? '' })),
    {
      id: 'mark',
      header: t('officialForms.constants.col.mark'),
      render: (c) =>
        c.replaces_system_value ? (
          <span className="lf-const-mark">
            <StatusPill tone="warning" glyph="dot">
              {t('officialForms.constants.replaces')}
            </StatusPill>
          </span>
        ) : null,
    },
  ]

  const confirmDelete = async () => {
    if (!selected) return
    try {
      await remove.mutateAsync(selected.id)
      toast.success(t('officialForms.constants.deleted'))
      setDeleting(false)
      sel.saved({ kind: 'delete' })
    } catch {
      // The dialog stays open with the error.
    }
  }

  const empty = !q.isLoading && !q.isError && rows.length === 0

  return (
    <>
      <p className="caption lf-faint" data-testid="constants-hint">
        {t('officialForms.constants.hint')}
      </p>
      <QueryStateBoundary state={q.isError ? classifyError(q.error) : 'success'} onRetry={() => void q.refetch()}>
        {empty && !creating ? (
          <EmptyState title={t('officialForms.constants.empty')} action={addButton} data-testid="constants-empty" />
        ) : (
          <ListDetail
            screen="admin.official-forms.constants"
            listLabel={t('officialForms.constants.list.label')}
            listDefault={60}
            listHeader={<div className="lf-btn-row">{addButton}</div>}
            detailOpen={open}
            onClose={sel.close}
            escapeCloses={!deleting}
            list={
              <DataTable
                density="compact"
                columns={columns}
                data={rows}
                isLoading={q.isLoading}
                getRowId={(c) => c.id}
                rowProps={(c) => ({ 'data-testid': `constant-row-${c.name}` })}
                selectedId={sel.selectedId}
                onRowClick={(c) => sel.select(c.id)}
                emptyMessage={t('officialForms.constants.empty')}
                labels={{ loading: t('officialForms.constants.loading'), retry: t('officialForms.retry') }}
              />
            }
            detail={
              open ? (
                <ConstantForm
                  key={creating ? NEW : selected!.id}
                  row={creating ? null : selected}
                  initialName={props.initialName}
                  submitOnMount={props.submitOnMount}
                  onSaved={(id) => sel.saved(creating ? { kind: 'create', id } : { kind: 'edit' })}
                  onDelete={() => {
                    remove.reset()
                    setDeleting(true)
                  }}
                />
              ) : (
                <></>
              )
            }
            empty={
              <div className="lf-card__body">
                <EmptyState title={t('officialForms.constants.pick')} data-testid="constants-pick" />
              </div>
            }
          />
        )}
      </QueryStateBoundary>
      <ConfirmDialog
        open={deleting && selected !== null}
        title={t('officialForms.constants.delete.title')}
        body={t('officialForms.constants.delete.body', { name: selected?.name ?? '' })}
        confirmText={t('officialForms.constants.delete')}
        cancelText={t('officialForms.constants.cancel')}
        confirmVariant="danger"
        isLoading={remove.isPending}
        error={remove.isError ? t('officialForms.constants.error.generic') : null}
        onConfirm={() => void confirmDelete()}
        onCancel={() => setDeleting(false)}
      />
    </>
  )
}

function ConstantForm(props: {
  row: TemplateConstant | null
  initialName?: string
  submitOnMount?: boolean
  onSaved: (id: string) => void
  onDelete: () => void
}): React.ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const save = useSaveTemplateConstant()
  const [name, setName] = useState(props.row?.name ?? props.initialName ?? '')
  const [cells, setCells] = useState({
    value: props.row?.value ?? '',
    value_kk: props.row?.value_kk ?? '',
    value_ru: props.row?.value_ru ?? '',
  })
  const refusal = save.isError ? constantRefusalOf(save.error) : null
  const errorOf = (field: string) =>
    refusal?.field === field ? t(`officialForms.constants.error.${refusal.code}`) : undefined

  const submit = async (event?: React.FormEvent) => {
    event?.preventDefault()
    const input: TemplateConstantInput = {
      name,
      value: cells.value || null,
      value_kk: cells.value_kk || null,
      value_ru: cells.value_ru || null,
    }
    try {
      const saved = await save.mutateAsync({ id: props.row?.id ?? null, input })
      toast.success(t(saved.replaces_system_value ? 'officialForms.constants.savedReplaces' : 'officialForms.constants.saved'))
      props.onSaved(saved.id)
    } catch {
      // The field or the banner below says why.
    }
  }

  // Harness only: submit the form once, one frame after it is drawn.
  const autoDone = useRef(false)
  useEffect(() => {
    if (!props.submitOnMount) return
    // The flag is set inside the frame: StrictMode cancels the first frame and runs the effect again.
    const frame = requestAnimationFrame(() => {
      if (autoDone.current) return
      autoDone.current = true
      void submit()
    })
    return () => cancelAnimationFrame(frame)
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  return (
    <form className="lf-form lf-card__body" data-testid="constant-form" noValidate onSubmit={(e) => void submit(e)}>
      <h3>{props.row ? <span className="mono">{props.row.name}</span> : t('officialForms.constants.newTitle')}</h3>
      {props.row?.replaces_system_value && (
        <Banner tone="warning">{t('officialForms.constants.replaces')}</Banner>
      )}
      {save.isError && (!refusal || !['name', 'value', 'value_kk', 'value_ru'].includes(refusal.field)) && (
        <Banner tone="danger">{t('officialForms.constants.error.generic')}</Banner>
      )}
      <Field
        label={t('officialForms.constants.col.name')}
        hint={t('officialForms.constants.name.hint', { example: '{{name}}' })}
        error={errorOf('name')}
        required
        width="m"
        mono
      >
        <input type="text" value={name} onChange={(e) => setName(e.target.value)} />
      </Field>
      {CELLS.map(({ key, label }) => (
        <Field
          key={key}
          label={t(label)}
          hint={key === 'value' ? t('officialForms.constants.value.hint') : undefined}
          error={errorOf(key)}
        >
          <textarea
            rows={3}
            value={cells[key]}
            onChange={(e) => setCells((c) => ({ ...c, [key]: e.target.value }))}
          />
        </Field>
      ))}
      <div className="lf-btn-row">
        <Button type="submit" variant="primary" loading={save.isPending} data-testid="constant-save">
          {t('officialForms.constants.save')}
        </Button>
        {props.row && (
          <Button type="button" variant="danger" onClick={props.onDelete} data-testid="constant-delete">
            {t('officialForms.constants.delete')}
          </Button>
        )}
      </div>
    </form>
  )
}
