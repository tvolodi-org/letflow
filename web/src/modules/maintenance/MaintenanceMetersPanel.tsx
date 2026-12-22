/** MaintenanceMetersPanel — BP-MAINTENANCE-28 (M-8), the web part of the meter readings (REQ-923 part 3).
 *
 *  The meters of ONE equipment card (`GET /cards/:id/meters`) with the last reading of each, and the form that
 *  enters ONE reading (`POST /meters/:id/readings`). The server stays the authority: a value below the last one is
 *  refused with its own reason and the screen shows it in words (the module's own catalogue, never a raw code).
 *  A wrong reading is never edited here — the backend corrects it with a NEW reading, which needs a note.
 *
 *  The panel shows to a holder of `MaintenanceMeterReadingEnter` only (the tab that carries it is hidden from the
 *  others), so a reader without the atom never sees a form the server would refuse.
 *
 *  States: loading, load error with a retry, the empty state (the equipment has no meter yet), the meters with
 *  their last reading, the form, the refusal of the entry and the entry itself. */
import { useMemo, useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAuth } from '@/auth/AuthContext'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DateTimeField } from '@/components/ui/DateField'
import { EmptyState } from '@/components/ui/EmptyState'
import { Field } from '@/components/ui/Field'
import { FormActions, FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { useToast } from '@/hooks/useToast'
import { classifyError } from '@/utils/classifyError'
import { maintenanceApi, type MeterRow } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { errorMessageId, formatWhen } from './maintenanceModel'

/** The value text the server accepts: an integer or a decimal with at most three decimals (a JSON float is refused
 *  there, so the value travels as a string). The same rule as the phone sheet of the meter reading. */
const VALUE_PATTERN = /^\d{1,12}(\.\d{1,3})?$/

/** The note the server accepts: at most 500 bytes. */
const MAX_NOTE = 500

function newKey(): string {
  return globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`
}

/** The local date and time of the browser as `YYYY-MM-DDTHH:mm` (the value the date field carries). */
function nowLocal(): string {
  const d = new Date()
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}T${pad(d.getHours())}:${pad(d.getMinutes())}`
}

/** The moment of the reading as the server reads it: the local value as an instant. An empty field means "now"
 *  (the server takes the moment itself when the key is absent). */
function readAtOf(value: string): string | undefined {
  if (value === '') return undefined
  const d = new Date(value)
  if (Number.isNaN(d.getTime())) return undefined
  return d.toISOString()
}

/** The name of a meter as it follows the code: the name of the counter, or nothing. */
function meterName(meter: MeterRow): string {
  return meter.name === null || meter.name === '' ? '' : ` · ${meter.name}`
}

/** The label of a meter as the picker shows it: the code, the name and the unit. */
function meterLabel(meter: MeterRow): string {
  return `${meter.code}${meterName(meter)}`
}

/** The name of a meter as the picker shows it: the code, the name and the unit. */
function meterOption(meter: MeterRow): string {
  return `${meterLabel(meter)} (${meter.unit})`
}

export default function MaintenanceMetersPanel({ cardId }: { cardId: string }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  const toast = useToast()

  const [meterId, setMeterId] = useState('')
  const [value, setValue] = useState('')
  const [readAt, setReadAt] = useState(nowLocal)
  const [note, setNote] = useState('')
  const [formError, setFormError] = useState<string | null>(null)
  const [valueError, setValueError] = useState<string | null>(null)
  // One key per entry: the same body retries with the same key (the server answers the first one), another body
  // gets a new key (the server refuses the same key with another body).
  const entryKey = useRef<{ body: string; key: string } | null>(null)

  const meters = useQuery({
    queryKey: maintenanceQueryKeys.meters(tenantId, cardId),
    queryFn: () => maintenanceApi.cardMeters(cardId),
    enabled: cardId !== '',
    retry: false,
  })

  const rows = useMemo(() => meters.data?.meters ?? [], [meters.data])
  const options = useMemo(() => rows.map((m) => ({ value: m.id, label: meterOption(m) })), [rows])
  const chosen = meterId === '' ? (rows[0]?.id ?? '') : meterId
  const chosenMeter = rows.find((m) => m.id === chosen)

  const enter = useMutation({
    mutationFn: (body: { meterId: string; value: string; readAt?: string; note?: string }) => {
      const payload = { value: body.value, ...(body.readAt ? { read_at: body.readAt } : {}), ...(body.note ? { note: body.note } : {}) }
      const fingerprint = JSON.stringify(payload)
      if (entryKey.current === null || entryKey.current.body !== fingerprint) {
        entryKey.current = { body: fingerprint, key: newKey() }
      }
      return maintenanceApi.enterReading(body.meterId, payload, entryKey.current.key)
    },
    onSuccess: (reading) => {
      toast.success(t('maintenance.meters.entered', { meter: chosenMeter ? meterOption(chosenMeter) : reading.meter_id }))
      setValue('')
      setNote('')
      setReadAt(nowLocal())
      setFormError(null)
      void queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.meters(tenantId, cardId) })
    },
  })

  function submit() {
    if (chosen === '') {
      setFormError(t('maintenance.meters.meterRequired'))
      return
    }
    const text = value.trim()
    if (text === '') {
      setValueError(t('maintenance.meters.valueRequired'))
      return
    }
    if (!VALUE_PATTERN.test(text)) {
      setValueError(t('maintenance.meters.valueInvalid'))
      return
    }
    setValueError(null)
    setFormError(null)
    enter.mutate({ meterId: chosen, value: text, readAt: readAtOf(readAt), note: note.trim() === '' ? undefined : note.trim() })
  }

  return (
    <div className="lf-meters" data-testid="meters-panel">
      <QueryStateBoundary
        state={meters.isError ? classifyError(meters.error) : meters.isLoading ? 'loading' : 'success'}
        onRetry={() => void meters.refetch()}
      >
        {rows.length === 0 ? (
          <EmptyState
            title={t('maintenance.meters.empty')}
            text={t('maintenance.meters.emptyHint')}
            data-testid="meters-empty"
          />
        ) : (
          <>
            <div className="lf-table-wrap">
              <table className="lf-table" data-testid="meters-table">
                <thead>
                  <tr>
                    <th>{t('maintenance.meters.meter')}</th>
                    <th>{t('maintenance.meters.unit')}</th>
                    <th>{t('maintenance.meters.value')}</th>
                    <th>{t('maintenance.meters.readAt')}</th>
                    <th>{t('maintenance.meters.readBy')}</th>
                  </tr>
                </thead>
                <tbody>
                  {rows.map((m) => (
                    <tr key={m.id} data-testid="meters-row">
                      <td>
                        {/* A code is mono and never wraps (rule 4); the name of the counter may wrap. */}
                        <span className="mono">{m.code}</span>
                        {meterName(m)}
                      </td>
                      <td>{m.unit}</td>
                      <td className={m.last === null ? undefined : 'mono'}>
                        {m.last === null ? t('maintenance.meters.noReading') : m.last.value}
                      </td>
                      <td className={m.last === null ? undefined : 'mono'}>
                        {m.last === null ? t('maintenance.common.dash') : formatWhen(m.last.read_at)}
                      </td>
                      <td>{m.last === null || m.last.read_by_name === null ? t('maintenance.common.dash') : m.last.read_by_name}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <FormSection title={t('maintenance.meters.formTitle')}>
              <p className="lf-hint">{t('maintenance.meters.formLede')}</p>
              {formError !== null && <Banner tone="danger">{formError}</Banner>}
              {enter.isError && (
                <div data-testid="meters-error">
                  <Banner tone="danger">{t(errorMessageId(enter.error))}</Banner>
                </div>
              )}
              <FormRow>
                <Select
                  name="meter"
                  label={t('maintenance.meters.meter')}
                  width="m"
                  value={chosen}
                  options={options}
                  onChange={setMeterId}
                />
                <Field label={t('maintenance.meters.valueInput')} width="m" mono error={valueError ?? undefined}>
                  <input
                    name="value"
                    inputMode="decimal"
                    value={value}
                    onChange={(e) => {
                      setValue(e.target.value)
                      setValueError(null)
                    }}
                    data-testid="meters-value"
                  />
                </Field>
              </FormRow>
              <FormRow>
                <DateTimeField
                  label={t('maintenance.meters.readAt')}
                  value={readAt}
                  onChange={setReadAt}
                  optional
                  data-testid="meters-read-at"
                />
              </FormRow>
              <FormRow>
                <Field label={t('maintenance.meters.note')} width="l">
                  <input
                    name="note"
                    value={note}
                    maxLength={MAX_NOTE}
                    onChange={(e) => setNote(e.target.value)}
                    data-testid="meters-note"
                  />
                </Field>
              </FormRow>
              <FormActions
                primary={
                  <Button
                    variant="primary"
                    size="md"
                    onClick={submit}
                    loading={enter.isPending}
                    data-testid="meters-submit"
                  >
                    {t('maintenance.meters.submit')}
                  </Button>
                }
              />
            </FormSection>
          </>
        )}
      </QueryStateBoundary>
    </div>
  )
}
