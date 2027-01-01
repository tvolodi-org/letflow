/** MaintenanceMetersPanel — BP-MAINTENANCE-28 (M-8), the web part of the meter readings (REQ-923 part 3).
 *
 *  The meters of ONE equipment card (`GET /cards/:id/meters`) with the last reading of each, and the form that
 *  enters ONE reading (`POST /meters/:id/readings`). The server stays the authority: a value below the last one is
 *  refused with its own reason and the screen shows it in words (the module's own catalogue, never a raw code).
 *  A wrong reading is never edited here — it is corrected by a NEW reading, which the form marks as a correction
 *  (the flag needs a note, and the server accepts a lower value only as a correction).
 *  The moment of the reading belongs to the tenant: the field is left empty (the server then stamps the moment of
 *  the entry), and a moment the technician sets is the wall clock of the TENANT zone, turned into an instant; the
 *  stored instant is shown in that zone.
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
import { Checkbox } from '@/components/ui/Checkbox'
import { DateTimeField } from '@/components/ui/DateField'
import { EmptyState } from '@/components/ui/EmptyState'
import { Field } from '@/components/ui/Field'
import { FormActions, FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { RefPicker } from '@/components/ui/RefPicker'
import { useTenantSettings } from '@/hooks/useTenantSettings'
import { useToast } from '@/hooks/useToast'
import { localToIsoInZone } from '@/i18n/format'
import { classifyError } from '@/utils/classifyError'
import { maintenanceApi, type MeterRow } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { formatWhenInZone, meterErrorId } from './maintenanceModel'
import { meterOption } from './maintenancePickers'

/** The value text the server accepts: an integer or a decimal with at most three decimals (a JSON float is refused
 *  there, so the value travels as a string). The same rule as the phone sheet of the meter reading. */
const VALUE_PATTERN = /^\d{1,12}(\.\d{1,3})?$/

/** The note the server accepts: at most 500 bytes (`Letflow.Modules.Maintenance.Meters`'s `@max_note`). The server
 *  counts the BYTES of the note, so the screen counts the same bytes and not the characters: a Cyrillic letter
 *  is two bytes, so 250 letters of a Russian note are already over the cap. */
const MAX_NOTE = 500

/** The zone of the tenant while its settings have not answered: the zone the date field names in every language
 *  (Asia/Almaty). It shows the last reading until the settings arrive; the ENTRY never falls back to it (a moment
 *  the technician set is read in the zone of the tenant, and an unset field is stamped by the server). */
const FALLBACK_TIME_ZONE = 'Asia/Almaty'

/** The length of the note as the server measures it: its UTF-8 bytes. */
function noteBytes(text: string): number {
  return new TextEncoder().encode(text).length
}

function newKey(): string {
  return globalThis.crypto?.randomUUID?.() ?? `k-${Date.now()}-${Math.random().toString(36).slice(2)}`
}

/** The value as the server reads it: a keypad in ru and kk writes a decimal COMMA and the route takes a point.
 *  The same normalisation as the phone sheet of the meter reading. */
function normaliseValue(text: string): string {
  return text.trim().replaceAll(',', '.')
}

/** The name of a meter as it follows the code: the name of the counter, or nothing. */
function meterName(meter: MeterRow): string {
  return meter.name === null || meter.name === '' ? '' : ` · ${meter.name}`
}

/** The label of a meter as the picker shows it: the code, the name and the unit. */
function meterLabel(meter: MeterRow): string {
  return `${meter.code}${meterName(meter)}`
}

/** The text of a meter as a message shows it: the code, the name and the unit. */
function meterText(meter: MeterRow): string {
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
  // The moment of the reading: '' until the technician sets one. An empty field means "the moment of the entry"
  // (the server stamps it), so the screen never sends a moment nobody chose.
  const [readAt, setReadAt] = useState('')
  // The problem of the field of the moment (a date that does not exist, a half-filled pair): while it is there,
  // the entry is not sent and the field says why.
  const [readAtProblem, setReadAtProblem] = useState<string | null>(null)
  const [note, setNote] = useState('')
  // The flag that marks the entry as the correction of a wrong reading (the server accepts a lower value only
  // as a correction, and a correction needs a note).
  const [correction, setCorrection] = useState(false)
  const [formError, setFormError] = useState<string | null>(null)
  const [valueError, setValueError] = useState<string | null>(null)
  const [noteError, setNoteError] = useState<string | null>(null)
  // A submit was tried: the field of the moment shows its own refusal from now on (a half-filled pair is a
  // message of the field, and the field shows it once the user has left it or sent the form).
  const [attempted, setAttempted] = useState(false)
  // One key per entry: the same body retries with the same key (the server answers the first one), another body
  // gets a new key (the server refuses the same key with another body).
  const entryKey = useRef<{ body: string; key: string } | null>(null)

  // The zone of the tenant: the wall clock of the moment the technician sets belongs to it, and the stored
  // instant is shown in it. It is null while the settings have not answered (or could not be read).
  const { data: tenantSettings } = useTenantSettings()
  const timeZone = tenantSettings?.timezone ?? null

  const meters = useQuery({
    queryKey: maintenanceQueryKeys.meters(tenantId, cardId),
    queryFn: () => maintenanceApi.cardMeters(cardId),
    enabled: cardId !== '',
    retry: false,
  })

  const rows = useMemo(() => meters.data?.meters ?? [], [meters.data])
  // The meter of the reading (REQ-970): the shared search-and-choose picker. The screen reads every meter of
  // the card, so the picker filters the list it has and asks the server for nothing.
  const options = useMemo(() => rows.map((m) => meterOption(m)), [rows])
  const chosen = meterId === '' ? (rows[0]?.id ?? '') : meterId
  const chosenMeter = rows.find((m) => m.id === chosen)

  const enter = useMutation({
    mutationFn: (body: { meterId: string; value: string; readAt?: string; note?: string; correction: boolean }) => {
      const payload = {
        value: body.value,
        ...(body.readAt ? { read_at: body.readAt } : {}),
        ...(body.note ? { note: body.note } : {}),
        ...(body.correction ? { correction: true } : {}),
      }
      // The meter is part of the entry: the server scopes an idempotency key to the tenant, not to the meter, so
      // the key of one meter would be refused on another one.
      const fingerprint = JSON.stringify({ meter: body.meterId, ...payload })
      if (entryKey.current === null || entryKey.current.body !== fingerprint) {
        entryKey.current = { body: fingerprint, key: newKey() }
      }
      return maintenanceApi.enterReading(body.meterId, payload, entryKey.current.key)
    },
    onSuccess: (reading) => {
      toast.success(t('maintenance.meters.entered', { meter: chosenMeter ? meterText(chosenMeter) : reading.meter_id }))
      setValue('')
      setNote('')
      setCorrection(false)
      // The next entry is stamped by the server: the field starts empty again.
      setReadAt('')
      setFormError(null)
      setNoteError(null)
      // The entry is done: the next one starts with a new key.
      entryKey.current = null
      void queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.meters(tenantId, cardId) })
    },
  })

  // The refusal of the last entry belongs to the values that were sent: a control that changes drops it (the
  // moment of the reading included). While a request is in flight the reset is skipped, so the button keeps
  // its loading state and a second submit is not possible.
  const resetEnter = () => {
    if (!enter.isPending) enter.reset()
  }

  // The server counts bytes, which a person cannot: no count is shown; the note field says it is too long and
  // the button waits.
  const noteTooLong = noteBytes(note) > MAX_NOTE

  function submit() {
    // The form was sent: from now on the field of the moment shows its own refusal too.
    setAttempted(true)
    if (chosen === '') {
      setFormError(t('maintenance.meters.meterRequired'))
      return
    }
    const text = normaliseValue(value)
    if (text === '') {
      setValueError(t('maintenance.meters.valueRequired'))
      return
    }
    if (!VALUE_PATTERN.test(text)) {
      setValueError(t('maintenance.meters.valueInvalid'))
      return
    }
    // A note the server would refuse is not sent at all: the button waits and the field says why.
    if (noteTooLong) return
    // A correction needs a note: the server refuses a correction without one.
    if (correction && note.trim() === '') {
      setNoteError(t('maintenance.error.note_required'))
      return
    }
    // The field of the moment holds no moment (a date that does not exist, a half-filled pair): the entry is not
    // sent, so a reading is never stamped with "now" behind the technician's back. The field says why.
    if (readAtProblem !== null) return
    // A moment the technician set is a wall clock of the TENANT zone: the zone must be known before it becomes
    // an instant, and an unknown zone is not a guess.
    let readAtIso: string | undefined
    if (readAt !== '') {
      readAtIso = timeZone === null ? undefined : (localToIsoInZone(readAt, timeZone) ?? undefined)
      if (readAtIso === undefined) {
        setFormError(t('maintenance.meters.zoneUnknown'))
        return
      }
    }
    setValueError(null)
    setNoteError(null)
    setFormError(null)
    enter.mutate({
      meterId: chosen,
      value: text,
      readAt: readAtIso,
      note: note.trim() === '' ? undefined : note.trim(),
      correction,
    })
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
                        {m.last === null ? t('maintenance.common.dash') : formatWhenInZone(m.last.read_at, timeZone ?? FALLBACK_TIME_ZONE)}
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
                  {/* The refusal of the server in the words of the catalogue (the reason never reaches the screen). */}
                  <Banner tone="danger">{t(meterErrorId(enter.error))}</Banner>
                </div>
              )}
              <FormRow>
                <RefPicker
                  name="meter"
                  data-testid="meters-picker"
                  label={t('maintenance.meters.meter')}
                  width="m"
                  value={chosen}
                  options={options}
                  // A reading always needs a meter: the field is a required one, so it has no cross and
                  // another meter replaces the old one (a cross would put the FIRST meter back, and the
                  // reading would go to a meter the technician did not choose).
                  required
                  onChange={(next) => {
                    setMeterId(next ?? '')
                    // The refusal of the last entry is about the meter and the value that were sent: it does not
                    // belong to the next one.
                    resetEnter()
                  }}
                />
                <Field label={t('maintenance.meters.valueInput')} width="m" mono error={valueError ?? undefined}>
                  <input
                    name="value"
                    inputMode="decimal"
                    value={value}
                    onChange={(e) => {
                      setValue(e.target.value)
                      setValueError(null)
                      resetEnter()
                    }}
                    data-testid="meters-value"
                  />
                </Field>
              </FormRow>
              <FormRow>
                <DateTimeField
                  label={t('maintenance.meters.readAt')}
                  value={readAt}
                  onChange={(next) => {
                    setReadAt(next)
                    // The refusal of the last entry is about the values that were sent: the moment included.
                    resetEnter()
                  }}
                  onProblem={setReadAtProblem}
                  showErrors={attempted}
                  optional
                  data-testid="meters-read-at"
                />
              </FormRow>
              {/* The empty field means the moment of the entry (the server stamps it); a moment the technician
                  sets is the wall clock of the zone of the tenant. */}
              <p className="lf-hint" data-testid="meters-read-at-hint">
                {t('maintenance.meters.readAtHint')}
              </p>
              <FormRow>
                <Field
                  label={t('maintenance.meters.note')}
                  width="l"
                  optional={!correction}
                  error={noteTooLong ? t('maintenance.error.note_too_long') : (noteError ?? undefined)}
                >
                  <input
                    name="note"
                    value={note}
                    onChange={(e) => {
                      setNote(e.target.value)
                      setNoteError(null)
                      resetEnter()
                    }}
                    data-testid="meters-note"
                  />
                </Field>
              </FormRow>
              <FormRow>
                <Checkbox
                  label={t('maintenance.meters.correction')}
                  checked={correction}
                  onChange={(next) => {
                    setCorrection(next)
                    resetEnter()
                  }}
                  data-testid="meters-correction"
                />
              </FormRow>
              {correction && note.trim() === '' && (
                <p className="lf-hint" data-testid="meters-correction-hint">
                  {t('maintenance.meters.correctionNeedsNote')}
                </p>
              )}
              <FormActions
                primary={
                  <Button
                    variant="primary"
                    size="md"
                    onClick={submit}
                    loading={enter.isPending}
                    disabled={noteTooLong}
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
