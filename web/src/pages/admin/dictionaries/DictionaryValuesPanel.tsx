/** DictionaryValuesPanel — the detail of the Dictionaries screen (T-4774): the values of one dictionary, the add form
 *  of the tenant's own values, rename and hide/show of a tenant value, and a preview of the picker. System values are
 *  read-only (the server refuses a write with 409 `system_value_read_only`). Server: GET ?all=true, POST, PUT of
 *  `Letflow.Routers.Dictionaries`, permission TenantSettingsManage. */
import React, { useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { DictionaryPicker } from '@/components/ui/DictionaryPicker'
import { Field } from '@/components/ui/Field'
import { FormActions, FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill } from '@/components/ui/StatusPill'
import { useToast } from '@/hooks/useToast'
import { DictionaryUsedBy } from './DictionaryUsedBy'
import { useCreateDictionaryValue, useDictionaryValues, useUpdateDictionaryValue } from '@/hooks/useDictionaries'
import { dictionaryValueName, type DictionaryNames, type DictionaryValue } from '@/api/dictionaries'
import { classifyError } from '@/utils/classifyError'
import { useUiLocale } from '@/i18n/uiLocaleStore'

/** The reason the server gave (`details.detail`) and the field it names (`details.field`). */
function refusal(err: unknown): { status: number | null; reason: string | null; field: string | null } {
  const e = err as { status?: number; details?: { detail?: unknown; field?: unknown } } | null
  return {
    status: typeof e?.status === 'number' ? e.status : null,
    reason: typeof e?.details?.detail === 'string' ? e.details.detail : null,
    field: typeof e?.details?.field === 'string' ? e.details.field : null,
  }
}

const REASON_KEY: Record<string, string> = {
  value_code_taken: 'dictionaries.error.codeTaken',
  value_code_invalid: 'dictionaries.error.codeInvalid',
  value_names_invalid: 'dictionaries.error.namesInvalid',
  value_sort_invalid: 'dictionaries.error.sortInvalid',
  system_value_read_only: 'dictionaries.error.systemReadOnly',
}

const EMPTY_NAMES: DictionaryNames = { kk: '', ru: '', en: '' }

/** The label of the name field of a language, as the add form names it. */
const NAME_LABEL: Record<'kk' | 'ru' | 'en', string> = {
  kk: 'dictionaries.field.nameKk',
  ru: 'dictionaries.field.nameRu',
  en: 'dictionaries.field.nameEn',
}

export interface DictionaryValuesPanelProps {
  dictionary: string
  /** Harness only: the code of the value whose rename row starts open (the shot tool cannot click). */
  initialEditingCode?: string
}

export function DictionaryValuesPanel({ dictionary, initialEditingCode }: DictionaryValuesPanelProps): React.ReactElement {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const locale = useUiLocale()
  const toast = useToast()
  const list = useDictionaryValues(dictionary, true)
  const create = useCreateDictionaryValue(dictionary)
  const update = useUpdateDictionaryValue(dictionary)
  const [code, setCode] = useState('')
  const [names, setNames] = useState<DictionaryNames>(EMPTY_NAMES)
  const [editing, setEditing] = useState<string | null>(initialEditingCode ?? null)
  const [draft, setDraft] = useState<DictionaryNames>(EMPTY_NAMES)
  const [preview, setPreview] = useState<string | null>(null)

  // The harness opens the rename row of a value: the draft starts with the names of that row (the row is
  // known only when the list has arrived, so the draft is filled here and not in the state).
  useEffect(() => {
    if (!initialEditingCode || !list.data) return
    const row = list.data.items.find((i) => i.code === initialEditingCode)
    if (row) setDraft({ ...row.names })
  }, [initialEditingCode, list.data])

  const items = list.data?.items ?? []
  const createRef = refusal(create.error)
  const updateRef = refusal(update.error)

  const message = (ref: { status: number | null; reason: string | null }): string => {
    if (ref.status === 403) return t('dictionaries.error.forbidden')
    return t((ref.reason && REASON_KEY[ref.reason]) || 'dictionaries.error.generic')
  }
  const codeError = create.isError && createRef.field === 'code' ? message(createRef) : undefined
  const namesError = create.isError && createRef.field === 'names' ? message(createRef) : undefined
  const bannerError = create.isError && !codeError && !namesError ? message(createRef) : null

  const submitAdd = () => {
    if (create.isPending) return
    create.mutate(
      { code: code.trim(), names: { kk: names.kk, ru: names.ru, en: names.en } },
      {
        onSuccess: () => {
          setCode('')
          setNames(EMPTY_NAMES)
          toast.success(t('dictionaries.toast.added'))
        },
      },
    )
  }

  const saveRename = (row: DictionaryValue) => {
    update.mutate(
      { code: row.code, body: { names: draft } },
      {
        onSuccess: () => {
          setEditing(null)
          toast.success(t('dictionaries.toast.saved'))
        },
      },
    )
  }

  const toggle = (row: DictionaryValue) =>
    update.mutate(
      { code: row.code, body: { active: !row.active } },
      { onSuccess: () => toast.success(t('dictionaries.toast.saved')) },
    )

  const columns: DataTableColumn<DictionaryValue>[] = [
    { id: 'code', header: t('dictionaries.col.code'), mono: true, render: (r) => r.code },
    {
      id: 'name',
      header: t('dictionaries.col.name'),
      render: (r) =>
        editing === r.code ? (
          // The three names are three fields, and every one of them carries its VISIBLE label (the name of the
          // language, as the add form names it): the cell of the table holds three fields, so a hidden label
          // would leave the user guessing which name goes into which language (the gui_review of round 2).
          // The fields are narrow (width="s", the width of a field in a table cell) and stand in a column, so
          // the cell does not squeeze the other columns of the table.
          <div className="lf-form" data-testid={`dict-rename-${r.code}`}>
            {(['kk', 'ru', 'en'] as const).map((l) => (
              <Field key={l} label={t(NAME_LABEL[l])} width="s">
                <input
                  data-testid={`dict-rename-${l}-${r.code}`}
                  maxLength={200}
                  value={draft[l]}
                  onChange={(e) => setDraft((d) => ({ ...d, [l]: e.target.value }))}
                />
              </Field>
            ))}
          </div>
        ) : (
          <span data-testid={`dict-name-${r.code}`}>{dictionaryValueName(r, locale)}</span>
        ),
    },
    {
      id: 'origin',
      header: t('dictionaries.col.origin'),
      render: (r) => (
        <StatusPill tone={r.origin === 'system' ? 'neutral' : 'current'} glyph={r.origin === 'system' ? 'dash' : 'dot'} data-testid={`dict-origin-${r.code}`}>
          {t(`dictionaries.origin.${r.origin}`)}
        </StatusPill>
      ),
    },
    {
      id: 'status',
      header: t('dictionaries.col.status'),
      render: (r) => (
        <StatusPill tone={r.active ? 'success' : 'neutral'} glyph={r.active ? 'dot' : 'dash'} data-testid={`dict-status-${r.code}`}>
          {t(r.active ? 'dictionaries.status.active' : 'dictionaries.status.hidden')}
        </StatusPill>
      ),
    },
    {
      id: 'actions',
      header: '',
      align: 'end',
      render: (r) => {
        if (r.origin === 'system') {
          return <span className="caption lf-faint" data-testid={`dict-system-note-${r.code}`}>{t('dictionaries.systemNote')}</span>
        }
        if (editing === r.code) {
          return (
            <div className="lf-btn-row">
              <Button variant="primary" size="sm" data-testid={`dict-save-${r.code}`} loading={update.isPending} onClick={() => saveRename(r)}>
                {t('dictionaries.save')}
              </Button>
              <Button variant="ghost" size="sm" data-testid={`dict-cancel-${r.code}`} onClick={() => setEditing(null)}>
                {t('dictionaries.cancel')}
              </Button>
            </div>
          )
        }
        return (
          <div className="lf-btn-row">
            <Button
              variant="secondary"
              size="sm"
              data-testid={`dict-edit-${r.code}`}
              onClick={() => {
                update.reset()
                setEditing(r.code)
                setDraft({ ...r.names })
              }}
            >
              {t('dictionaries.edit')}
            </Button>
            <Button variant="ghost" size="sm" data-testid={`dict-toggle-${r.code}`} onClick={() => toggle(r)}>
              {t(r.active ? 'dictionaries.hide' : 'dictionaries.show')}
            </Button>
          </div>
        )
      },
    },
  ]

  return (
    <div className="lf-card__body lf-dictvalues" data-testid="dictionary-values">
      <h2 className="lf-h2" data-testid="dictionary-values-title">{t(`dictionaries.name.${dictionary}`)}</h2>
      <QueryStateBoundary state={list.isLoading ? 'loading' : list.isError ? classifyError(list.error) : 'success'} onRetry={() => void list.refetch()}>
        {update.isError && (
          <div data-testid="dict-update-error">
            <Banner tone="danger">{message(updateRef)}</Banner>
          </div>
        )}
        <DataTable
          density="compact"
          columns={columns}
          data={items}
          isLoading={list.isLoading}
          getRowId={(r) => r.code}
          emptyMessage={t('dictionaries.values.empty')}
          emptyText={t('dictionaries.values.emptyText')}
          labels={{ loading: t('dictionaries.loading'), retry: t('dictionaries.retry') }}
        />
      </QueryStateBoundary>

      <DictionaryUsedBy dictionary={dictionary} />

      {!list.isError && (
      <>
      <form
        className="lf-form"
        aria-label={t('dictionaries.add.title')}
        data-testid="dict-add-form"
        onSubmit={(e) => {
          e.preventDefault()
          submitAdd()
        }}
      >
        <FormSection title={t('dictionaries.add.title')}>
          {bannerError && (
            <div data-testid="dict-add-error">
              <Banner tone="danger">{bannerError}</Banner>
            </div>
          )}
          <FormRow>
            <Field label={t('dictionaries.field.code')} hint={t('dictionaries.field.code.hint')} width="s" mono error={codeError}>
              <input data-testid="dict-add-code" maxLength={32} value={code} onChange={(e) => setCode(e.target.value)} />
            </Field>
            <Field label={t('dictionaries.field.nameKk')} width="m" error={namesError}>
              <input data-testid="dict-add-name-kk" maxLength={200} value={names.kk} onChange={(e) => setNames((n) => ({ ...n, kk: e.target.value }))} />
            </Field>
            <Field label={t('dictionaries.field.nameRu')} width="m">
              <input data-testid="dict-add-name-ru" maxLength={200} value={names.ru} onChange={(e) => setNames((n) => ({ ...n, ru: e.target.value }))} />
            </Field>
            <Field label={t('dictionaries.field.nameEn')} width="m">
              <input data-testid="dict-add-name-en" maxLength={200} value={names.en} onChange={(e) => setNames((n) => ({ ...n, en: e.target.value }))} />
            </Field>
          </FormRow>
          <FormActions
            primary={
              <Button type="submit" variant="primary" data-testid="dict-add-submit" loading={create.isPending}>
                {t('dictionaries.add.submit')}
              </Button>
            }
          />
        </FormSection>
      </form>

      <DictionaryPicker
        dictionary={dictionary}
        value={preview}
        onChange={setPreview}
        label={t('dictionaries.preview.label')}
        hint={t('dictionaries.preview.hint')}
        width="m"
        data-testid="dict-preview"
      />
      </>
      )}
    </div>
  )
}
