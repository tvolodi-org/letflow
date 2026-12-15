/** HrHiringPage — one hiring process (HR slice H3, build row B8; design `docs/bp/hr/h3-hiring.md` 3 and 7,
 *  BP-HR-31). The five steps in order, the state of each and the step that is open.
 *
 *  It is the PANEL of the hirings list, not a page of its own (the rule 2a of the design system: one record
 *  is read and written in the pane of the list; the owner rule of 15 Dec 2026: no separate page for a
 *  hiring). The forms of the steps live inside the panel too (the application form of step 1 here, the
 *  contract form, the tax-deduction ticks and the probation block with the next slice of the screens).
 *
 *  The open step is done with one action: the application form of step 1 (the candidate is created and
 *  the step is completed with its card), or the button that completes the step (the server refuses when
 *  the evidence of the step is missing — the forms of the steps 2 to 5 come with the next slice of the
 *  hiring screens). A step may also be marked not needed with a typed reason (A-3); the hiring order
 *  refuses it, because a hiring without it is not a hiring.
 *
 *  The card of the candidate is never shown here: it belongs to the employee card screen, and this slice
 *  builds only the hiring. No masking, no encryption, no reveal action, no read log (D-277, postponed).
 */
import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useToast } from '@/hooks/useToast'
import { fetchAllRecords } from '@/lib/entities/fetchAllRecords'
import type { EntityQueryFilterClause, EntityRecord } from '@/types/api'
import { hrApi, type HrHiring, type HrHiringStep } from './hr.api'

/** The states of a hiring and the tone of their pill. */
const TONES: Record<string, StatusTone> = {
  open: 'current',
  closed: 'neutral',
  cancelled: 'danger',
  error: 'danger',
}

/** The states of a step and the tone of their pill. */
const STEP_TONES: Record<string, StatusTone> = {
  done: 'success',
  open: 'current',
  not_needed: 'neutral',
  pending: 'neutral',
}

/** The refusal the server names in the problem detail; the code is its own word. */
function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: string; reason?: string } } | null | undefined
  if (e?.status === 403) return 'hr.hiring.refusal.failed'
  const known = [
    'step_not_current',
    'step_evidence_missing',
    'already_hiring',
    'step_required',
    'field_invalid',
    'definition_not_active',
    'hiring_not_open',
    'hiring_order_approved',
  ]
  // The refusals of the module name their code in `detail`; the ones that carry an extension member name
  // it in `reason` (the cancel of a hiring with an approved order names the order there).
  const code = [e?.details?.detail, e?.details?.reason].find(d => d && known.includes(d))
  if (code) return `hr.hiring.refusal.${code}`
  return 'hr.hiring.refusal.failed'
}

/** The text of a field of a record of another module (the org unit and the position). */
function textOf(record: EntityRecord, key: string): string {
  const value = record.field_values[key]
  return typeof value === 'string' ? value : ''
}

const ACTIVE: EntityQueryFilterClause = { field: 'active', op: 'eq', value: true }

/** The application form of step 1: the candidate (the card) and the completion of the step. */
function ApplicationForm({
  hiring,
  onCreated,
  onDirtyChange,
}: {
  hiring: HrHiring
  onCreated: () => void
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const keys = useTenantScopedQueryKeys()
  const toast = useToast()

  const [surname, setSurname] = useState('')
  const [name, setName] = useState('')
  const [patronymic, setPatronymic] = useState('')
  const [gender, setGender] = useState('')
  const [personnelNumber, setPersonnelNumber] = useState('')
  const [unitId, setUnitId] = useState('')
  const [positionId, setPositionId] = useState('')
  const [personnelError, setPersonnelError] = useState<string | null>(null)
  const [sameName, setSameName] = useState(false)

  /** The org units and the positions of the company: the card of the candidate belongs to a unit. */
  const refs = useQuery({
    queryKey: keys.hr.orgRefs(),
    queryFn: async () => {
      const [units, positions] = await Promise.all([
        fetchAllRecords('org_unit', [ACTIVE]),
        fetchAllRecords('org_position', [ACTIVE]),
      ])
      return { units, positions }
    },
    retry: false,
  })

  const units = refs.data?.units ?? []
  const positions = (refs.data?.positions ?? []).filter((p) => textOf(p, 'org_unit_id') === unitId)

  /** What the officer has typed and not sent: the pane of the list keeps the Escape key while it does (a
   *  close would drop the application). */
  const dirty = [surname, name, patronymic, gender, personnelNumber, unitId, positionId].some(
    value => value.trim() !== '',
  )
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  const create = useMutation({
    mutationFn: async () => {
      const candidate = await hrApi.createCandidate({
        surname,
        name,
        patronymic,
        gender,
        status: 'candidate',
        code: personnelNumber,
        org_unit_id: unitId,
        ...(positionId ? { position_id: positionId } : {}),
      })
      const finished = await hrApi.completeHiringStep(hiring.id, 'application', {
        employee_id: candidate.record_id,
      })
      return { hiring: finished, warnings: candidate.warnings ?? [] }
    },
    onSuccess: (result) => {
      // The warning of the same names (A-31) is not a refusal: the card is created and the screen
      // says that another card of the company carries the same names.
      setSameName(result.warnings.includes('same_full_name'))
      toast.success(t('hr.hiring.application.created'))
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
      onCreated()
    },
  })

  const submit = (): void => {
    if (personnelNumber.trim() === '') {
      setPersonnelError(t('hr.hiring.application.personnelRequired'))
      return
    }
    setPersonnelError(null)
    create.mutate()
  }

  const warning = create.isSuccess && sameName ? t('hr.hiring.application.sameName') : null

  return (
    <FormSection title={t('hr.hiring.application.title')}>
      <FormRow>
        <Field label={t('hr.hiring.application.surname')} width="m">
          <input
            id="hr-hiring-surname"
            value={surname}
            onChange={(e) => setSurname(e.target.value)}
            data-testid="hr-hiring-surname"
          />
        </Field>
        <Field label={t('hr.hiring.application.name')} width="m">
          <input
            id="hr-hiring-name"
            value={name}
            onChange={(e) => setName(e.target.value)}
            data-testid="hr-hiring-name"
          />
        </Field>
        <Field label={t('hr.hiring.application.patronymic')} width="m">
          <input
            id="hr-hiring-patronymic"
            value={patronymic}
            onChange={(e) => setPatronymic(e.target.value)}
            data-testid="hr-hiring-patronymic"
          />
        </Field>
      </FormRow>
      <FormRow>
        <Select
          name="hr-hiring-gender"
          label={t('hr.hiring.application.gender')}
          value={gender}
          onChange={setGender}
          width="s"
          options={[
            { value: '', label: t('hr.hiring.application.gender.choose') },
            { value: 'female', label: t('hr.hiring.application.gender.female') },
            { value: 'male', label: t('hr.hiring.application.gender.male') },
          ]}
        />
        <Field label={t('hr.hiring.application.personnelNumber')} error={personnelError ?? undefined} width="s">
          <input
            id="hr-hiring-personnel-number"
            value={personnelNumber}
            onChange={(e) => setPersonnelNumber(e.target.value)}
            data-testid="hr-hiring-personnel-number"
          />
        </Field>
      </FormRow>
      <FormRow>
        <Select
          name="hr-hiring-unit"
          label={t('hr.hiring.application.unit')}
          value={unitId}
          onChange={setUnitId}
          width="m"
          options={[
            { value: '', label: t('hr.hiring.application.chooseUnit') },
            ...units.map((u) => ({
              value: u.record_id,
              label: textOf(u, 'name') || textOf(u, 'code'),
            })),
          ]}
        />
        <Select
          name="hr-hiring-position"
          label={t('hr.hiring.application.position')}
          value={positionId}
          onChange={setPositionId}
          width="m"
          options={[
            { value: '', label: t('hr.hiring.application.choosePosition') },
            ...positions.map((p) => ({
              value: p.record_id,
              label: textOf(p, 'name') || textOf(p, 'code'),
            })),
          ]}
        />
      </FormRow>
      {refs.isError && <Banner tone="danger">{t('hr.hiring.application.unitsUnavailable')}</Banner>}
      {create.isError && <Banner tone="danger">{t(refusalId(create.error))}</Banner>}
      {warning && (
        <p className="lf-hint" data-testid="hr-hiring-same-name">
          {warning}
        </p>
      )}
      <div className="lf-btn-row">
        <Button
          variant="primary"
          onClick={submit}
          loading={create.isPending}
          data-testid="hr-hiring-application-submit"
        >
          {t('hr.hiring.application.submit')}
        </Button>
      </div>
    </FormSection>
  )
}

/** One step of the hiring: its name, its state and the reason of a step that is not needed. */
function StepRow({ step, t }: { step: HrHiringStep; t: (id: string) => string }) {
  return (
    <div className="lf-form__row" data-testid={`hr-hiring-step-${step.step}`}>
      <span>{t(`hr.hiring.step.${step.step}`)}</span>
      <StatusPill tone={STEP_TONES[step.state] ?? 'neutral'}>{t(`hr.hiring.stepState.${step.state}`)}</StatusPill>
      {step.reason ? <span className="lf-hint">{step.reason}</span> : null}
    </div>
  )
}

export default function HrHiringPage({
  hiringId,
  onDirtyChange,
}: {
  hiringId: string
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const keys = useTenantScopedQueryKeys()
  const toast = useToast()
  const [reason, setReason] = useState('')
  const [showReason, setShowReason] = useState(false)
  /** The refusal of the server under the field of the reason (the rule 3 of the design system: a write
   *  error stands next to the field the officer wrote in). */
  const [reasonError, setReasonError] = useState<string | null>(null)
  /** The cancel of a hiring that will not happen (T-4587): the reason is required and the section opens
   *  only when the officer asks for it. */
  const [showCancel, setShowCancel] = useState(false)
  const [cancelReason, setCancelReason] = useState('')
  const [cancelError, setCancelError] = useState<string | null>(null)
  /** What the application form of the open step holds and has not sent. */
  const [formDirty, setFormDirty] = useState(false)

  /** The pane of the list keeps the Escape key while the panel holds something unsent (a close would drop
   *  it): the typed application of the step, the typed reason of a step marked not needed or the typed
   *  reason of the cancel. */
  const dirty = formDirty || reason.trim() !== '' || cancelReason.trim() !== ''
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  const hiring = useQuery({
    queryKey: keys.hr.hiring(hiringId),
    queryFn: () => hrApi.hiring(hiringId),
    retry: false,
  })

  const loaded = hiring.data
  const openStep = loaded?.next_step ?? null

  const complete = useMutation({
    mutationFn: () => hrApi.completeHiringStep(hiringId, openStep as string, {}),
    onSuccess: () => {
      toast.success(t('hr.hiring.completed'))
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
      void hiring.refetch()
    },
  })

  const notNeeded = useMutation({
    mutationFn: () => hrApi.notNeededHiringStep(hiringId, openStep as string, reason),
    onSuccess: () => {
      toast.success(t('hr.hiring.notNeededSaved'))
      setShowReason(false)
      setReason('')
      setReasonError(null)
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
      void hiring.refetch()
    },
    onError: (err: unknown) => setReasonError(t(refusalId(err))),
  })

  /** The cancel of a hiring that will not happen (T-4587). The reason is required: the section refuses
   *  an empty reason before the request, and the server refuses it too (`field_invalid`). A hiring whose
   *  order is already approved is refused by the server (`hiring_order_approved`): the cancelling order
   *  of H2 is the way then. */
  const cancel = useMutation({
    mutationFn: () => hrApi.cancelHiring(hiringId, cancelReason.trim()),
    onSuccess: () => {
      toast.success(t('hr.hiring.cancelled'))
      setShowCancel(false)
      setCancelReason('')
      setCancelError(null)
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
      void hiring.refetch()
    },
    onError: (err: unknown) => setCancelError(t(refusalId(err))),
  })

  const submitCancel = (): void => {
    if (cancelReason.trim() === '') {
      setCancelError(t('hr.hiring.cancelRequired'))
      return
    }
    setCancelError(null)
    cancel.mutate()
  }

  const status = (hiring.error as { status?: number } | null | undefined)?.status
  const forbidden = hiring.isError && (status === 401 || status === 403)
  const rendererState: 'loading' | 'success' | 'permission-denied' = hiring.isLoading
    ? 'loading'
    : forbidden
      ? 'permission-denied'
      : 'success'

  return (
    <>
      <DetailHeader
        title={t('hr.hiring.title')}
        // The caption of the header names the step that is open. A hiring with no open step (it is closed)
        // carries no caption: the list shows the dash for it in the column of the step.
        path={loaded?.next_step ? t(`hr.hiring.step.${loaded.next_step}`) : undefined}
        status={
          loaded ? (
            <StatusPill tone={TONES[loaded.state] ?? 'neutral'} data-testid="hr-hiring-state">
              {t(`hr.hirings.state.${loaded.state}`)}
            </StatusPill>
          ) : undefined
        }
      />
      <QueryStateBoundary state={rendererState} onRetry={() => void hiring.refetch()}>
        {hiring.isError && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void hiring.refetch()}>
                {t('hr.hirings.retry')}
              </Button>
            }
          >
            {t('hr.hirings.loadError')}
          </Banner>
        )}
        {complete.isError && <Banner tone="danger">{t(refusalId(complete.error))}</Banner>}

        {loaded && (
          <>
            <section className="lf-card">
              <div className="lf-card__body lf-form">
                <p className="lf-hint">
                  {t('hr.hiring.started')}: <span className="mono">{loaded.started_at.slice(0, 10)}</span>
                </p>
                <FormSection title={t('hr.hiring.steps')}>
                  {loaded.steps.map((step) => (
                    <StepRow key={step.step} step={step} t={t} />
                  ))}
                </FormSection>
              </div>
            </section>

            {openStep === 'application' && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <ApplicationForm
                    hiring={loaded}
                    onCreated={() => void hiring.refetch()}
                    onDirtyChange={setFormDirty}
                  />
                </div>
              </section>
            )}

            {openStep && openStep !== 'application' && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <div className="lf-btn-row">
                    <Button
                      variant="primary"
                      onClick={() => complete.mutate()}
                      loading={complete.isPending}
                      data-testid="hr-hiring-complete"
                    >
                      {t('hr.hiring.complete')}
                    </Button>
                  </div>
                </div>
              </section>
            )}

            {openStep && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <div className="lf-btn-row">
                    <Button
                      variant="secondary"
                      onClick={() => setShowReason(!showReason)}
                      aria-expanded={showReason}
                      aria-controls={showReason ? 'hr-hiring-not-needed-section' : undefined}
                      data-testid="hr-hiring-not-needed"
                    >
                      {t('hr.hiring.notNeeded')}
                    </Button>
                  </div>
                  {showReason && (
                    <div id="hr-hiring-not-needed-section">
                      <FormSection title={t('hr.hiring.notNeededSection')}>
                        <Field label={t('hr.hiring.notNeededReason')} error={reasonError ?? undefined} width="m">
                          <input
                            id="hr-hiring-not-needed-reason"
                            value={reason}
                            onChange={(e) => setReason(e.target.value)}
                            data-testid="hr-hiring-not-needed-reason"
                          />
                        </Field>
                        <div className="lf-btn-row">
                          <Button
                            variant="primary"
                            onClick={() => notNeeded.mutate()}
                            loading={notNeeded.isPending}
                            data-testid="hr-hiring-not-needed-confirm"
                          >
                            {t('hr.hiring.notNeededConfirm')}
                          </Button>
                        </div>
                      </FormSection>
                    </div>
                  )}
                </div>
              </section>
            )}

            {/* The cancel of a hiring that will not happen (T-4587). Only an OPEN hiring carries the
                action: a closed or a cancelled one is refused by the server (`hiring_not_open`), and a
                button that can only fail is a dead button (the owner checklist 13). */}
            {loaded.state === 'open' && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <div className="lf-btn-row">
                    <Button
                      variant="secondary"
                      onClick={() => setShowCancel(!showCancel)}
                      aria-expanded={showCancel}
                      aria-controls={showCancel ? 'hr-hiring-cancel-section' : undefined}
                      data-testid="hr-hiring-cancel"
                    >
                      {t('hr.hiring.cancel')}
                    </Button>
                  </div>
                  {showCancel && (
                    <div id="hr-hiring-cancel-section">
                      <FormSection title={t('hr.hiring.cancelSection')}>
                        <Field
                          label={t('hr.hiring.cancelReason')}
                          error={cancelError ?? undefined}
                          width="m"
                        >
                          <input
                            id="hr-hiring-cancel-reason"
                            value={cancelReason}
                            onChange={(e) => setCancelReason(e.target.value)}
                            data-testid="hr-hiring-cancel-reason"
                          />
                        </Field>
                        <div className="lf-btn-row">
                          <Button
                            variant="danger"
                            onClick={submitCancel}
                            loading={cancel.isPending}
                            data-testid="hr-hiring-cancel-confirm"
                          >
                            {t('hr.hiring.cancelConfirm')}
                          </Button>
                        </div>
                      </FormSection>
                    </div>
                  )}
                </div>
              </section>
            )}

            {/* A cancelled hiring says who cancelled it, when and why (the audit entry of the cancel).
                The officer is named by the display name the server resolved: a raw id is never shown. */}
            {loaded.cancellation && (
              <section className="lf-card">
                <div className="lf-card__body lf-form" data-testid="hr-hiring-cancellation">
                  <p className="lf-hint">
                    {t('hr.hiring.cancelledAt')}
                    {': '}
                    <span className="mono">
                      {loaded.cancellation.at ? loaded.cancellation.at.slice(0, 10) : '—'}
                    </span>
                    {loaded.cancellation.by_name
                      ? ` · ${t('hr.hiring.cancelledBy')}: ${loaded.cancellation.by_name}`
                      : ''}
                  </p>
                  {loaded.cancellation.reason ? (
                    <p className="lf-hint" data-testid="hr-hiring-cancellation-reason">
                      {t('hr.hiring.cancelledReason')}
                      {': '}
                      {loaded.cancellation.reason}
                    </p>
                  ) : null}
                </div>
              </section>
            )}
          </>
        )}
      </QueryStateBoundary>
    </>
  )
}
