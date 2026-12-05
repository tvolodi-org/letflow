/** NumberSequencesPage — T-3813 (BP-TENANT-ADMIN-29). Route /admin/number-sequences, permission NumberSequencesManage.
 *  Lists the number format definitions of the tenant and creates one in a short dialog (design-system rule 2a:
 *  a single-answer action; definitions are insert-only on the server, so there is no edit).
 *  Server: GET and POST /api/v1/number-sequences. `initialOpen` is a HARNESS-ONLY prop. */
import React, { useState } from 'react'
import { useIntl } from 'react-intl'
import { PageHeader } from '@/components/ui/PageHeader'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useToast } from '@/hooks/useToast'
import { useCreateNumberSequence, useNumberSequencesList } from '@/hooks/useNumberSequences'
import { classifyError } from '@/utils/classifyError'
import { formatDateTime } from '@/i18n/format'
import type { NumberSequenceDefinition, NumberSequencePeriod } from '@/api/numberSequences'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { NumberSequencesIntlProvider } from './NumberSequencesIntlProvider'
import { PREFIX_RE, createErrorKey, exampleNumber, validPadding } from './numberSequencesModel'

export interface NumberSequencesPageProps {
  locale?: UiLocale
  /** Harness only: open the dialog on mount. */
  initialOpen?: boolean
}

export default function NumberSequencesPage(props: NumberSequencesPageProps): React.ReactElement {
  return (
    <NumberSequencesIntlProvider locale={props.locale}>
      <NumberSequencesInner {...props} />
    </NumberSequencesIntlProvider>
  )
}

function NumberSequencesInner({ initialOpen }: NumberSequencesPageProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const list = useNumberSequencesList()
  const create = useCreateNumberSequence()
  const [open, setOpen] = useState(initialOpen ?? false)
  const [key, setKey] = useState('')
  const [entityType, setEntityType] = useState('')
  const [prefix, setPrefix] = useState('')
  const [padding, setPadding] = useState('6')
  const [period, setPeriod] = useState<NumberSequencePeriod>('year')
  const [submitted, setSubmitted] = useState(false)

  const items = list.data?.items ?? []
  const prefixOk = PREFIX_RE.test(prefix)
  const paddingOk = validPadding(padding)
  const errorText = create.isError ? t(createErrorKey(create.error)) : null

  const close = () => {
    if (create.isPending) return
    create.reset()
    setOpen(false)
  }
  const openDialog = () => {
    create.reset()
    setKey('')
    setEntityType('')
    setPrefix('')
    setPadding('6')
    setPeriod('year')
    setSubmitted(false)
    setOpen(true)
  }
  const submit = () => {
    if (create.isPending) return
    setSubmitted(true)
    if (key.trim() === '' || entityType.trim() === '' || !prefixOk || !paddingOk) return
    create.mutate(
      { key: key.trim(), entity_type: entityType.trim(), prefix, padding: Number(padding), period },
      {
        onSuccess: () => {
          setOpen(false)
          toast.success(t('numberSequences.toast.saved'))
        },
      },
    )
  }
  const required = (v: string) => (submitted && v.trim() === '' ? t('numberSequences.required') : undefined)

  const columns: DataTableColumn<NumberSequenceDefinition>[] = [
    { id: 'key', header: t('numberSequences.col.key'), mono: true, render: (r) => r.key },
    { id: 'entityType', header: t('numberSequences.col.entityType'), mono: true, render: (r) => r.entity_type },
    { id: 'example', header: t('numberSequences.col.example'), mono: true, render: (r) => exampleNumber(r.prefix, r.padding, r.period) },
    { id: 'period', header: t('numberSequences.col.period'), render: (r) => t(`numberSequences.period.${r.period}`) },
    { id: 'created', header: t('numberSequences.col.created'), render: (r) => formatDateTime(r.inserted_at) },
  ]

  return (
    <>
      <PageHeader
        eyebrow={t('numberSequences.eyebrow')}
        title={t('numberSequences.title')}
        lede={t('numberSequences.lede')}
        actions={
          <Button variant="primary" data-testid="number-sequence-new" onClick={openDialog}>
            {t('numberSequences.new')}
          </Button>
        }
      />
      <QueryStateBoundary
        state={list.isError ? classifyError(list.error) : 'success'}
        onRetry={() => void list.refetch()}
      >
        <DataTable
          density="compact"
          columns={columns}
          data={items}
          isLoading={list.isLoading}
          getRowId={(r) => r.id}
          emptyMessage={t('numberSequences.empty')}
          emptyText={t('numberSequences.emptyText')}
          labels={{ loading: t('numberSequences.loading'), retry: t('numberSequences.retry') }}
        />
      </QueryStateBoundary>
      <Dialog
        open={open}
        testId="number-sequence-dialog"
        title={t('numberSequences.dialog.title')}
        confirmText={t('numberSequences.confirm')}
        cancelText={t('numberSequences.cancel')}
        isLoading={create.isPending}
        error={errorText}
        onConfirm={submit}
        onCancel={close}
      >
        <Field label={t('numberSequences.field.key')} error={required(key)}>
          <input data-testid="number-sequence-key" maxLength={64} value={key} onChange={(e) => setKey(e.target.value)} />
        </Field>
        <Field label={t('numberSequences.field.entityType')} error={required(entityType)}>
          <input data-testid="number-sequence-entity-type" maxLength={64} value={entityType} onChange={(e) => setEntityType(e.target.value)} />
        </Field>
        <Field
          label={t('numberSequences.field.prefix')}
          hint={t('numberSequences.field.prefixHint')}
          width="s"
          mono
          error={submitted && !prefixOk ? t('numberSequences.invalidPrefix') : undefined}
        >
          <input data-testid="number-sequence-prefix" maxLength={8} value={prefix} onChange={(e) => setPrefix(e.target.value)} />
        </Field>
        <Field
          label={t('numberSequences.field.padding')}
          hint={t('numberSequences.field.paddingHint')}
          width="s"
          mono
          error={submitted && !paddingOk ? t('numberSequences.invalidPadding') : undefined}
        >
          <input data-testid="number-sequence-padding" inputMode="numeric" maxLength={2} value={padding} onChange={(e) => setPadding(e.target.value)} />
        </Field>
        <Select
          label={t('numberSequences.field.period')}
          width="m"
          value={period}
          onChange={(v) => setPeriod(v === 'none' ? 'none' : 'year')}
          options={[
            { value: 'year', label: t('numberSequences.period.year') },
            { value: 'none', label: t('numberSequences.period.none') },
          ]}
        />
        {prefixOk && paddingOk && (
          <p className="mono caption" data-testid="number-sequence-preview">
            {t('numberSequences.preview', { example: exampleNumber(prefix, Number(padding), period) })}
          </p>
        )}
      </Dialog>
    </>
  )
}
