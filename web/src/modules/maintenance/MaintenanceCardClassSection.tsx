/** MaintenanceCardClassSection — BP-MAINTENANCE-24 (M-6): the class of one equipment card. A holder of
 *  MaintenancePlanManage links the card to an active class (`PUT /cards/:id/class`), sets an exception for
 *  every work type of the class ("as the class", "not for this item", "own period") and unlinks the card. A
 *  reader sees the class and the exceptions as text.
 *
 *  The server keeps the authority: the section hides what the access of the user does not list, and it never
 *  writes a class of its own. The exceptions of a card have no read route: they are derived from the plan
 *  (`maintenanceModel.deriveExceptions/2`), and the note under the section says so. */
import { Fragment, useEffect, useMemo, useRef, useState } from 'react'
import { useInfiniteQuery, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { useToast } from '@/hooks/useToast'
import { Button } from '@/components/ui/Button'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { maintenanceApi, type CardPlan, type ClassException, type MaintenanceClass, type WorkType } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_PLAN_MANAGE } from './maintenancePermissions'
import { deriveExceptions, errorMessageId } from './maintenanceModel'

/** What the editor holds for one work type of the class. */
type Choice = 'class' | 'excluded' | 'own'

interface WorkDraft {
  choice: Choice
  period_value: number
  period_unit: 'day' | 'month'
}

/** The draft of every work type of a class: the derived exceptions, or the class period for the rest. */
function toDraft(exceptions: Record<string, ClassException>, workTypes: WorkType[]): Record<string, WorkDraft> {
  const out: Record<string, WorkDraft> = {}
  for (const wt of workTypes) {
    const ex = exceptions[wt.key]
    if (ex == null) {
      out[wt.key] = { choice: 'class', period_value: wt.period_value, period_unit: wt.period_unit }
    } else if ('excluded' in ex) {
      out[wt.key] = { choice: 'excluded', period_value: wt.period_value, period_unit: wt.period_unit }
    } else {
      out[wt.key] = { choice: 'own', period_value: ex.period_value, period_unit: ex.period_unit }
    }
  }
  return out
}

/** The exceptions the body of the link carries: only the works of the chosen class that differ from it. The
 *  keys of another class are never sent: the route refuses an exception of a work the class does not have. */
function toExceptions(draft: Record<string, WorkDraft>, workTypes: WorkType[]): Record<string, ClassException> {
  const out: Record<string, ClassException> = {}
  for (const wt of workTypes) {
    const d = draft[wt.key]
    if (d == null) continue
    if (d.choice === 'excluded') out[wt.key] = { excluded: true }
    else if (d.choice === 'own') out[wt.key] = { period_value: d.period_value, period_unit: d.period_unit }
  }
  return out
}

/** The state of the section: the class list and the class of the card. A disabled query is not loading. */
function sectionState(queries: { isError: boolean; error: unknown; isLoading: boolean }[]): RendererState {
  const failed = queries.find((q) => q.isError)
  if (failed != null) return classifyError(failed.error)
  return queries.some((q) => q.isLoading) ? 'loading' : 'success'
}

export default function MaintenanceCardClassSection({ cardId, plan }: { cardId: string; plan?: CardPlan }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  const toast = useToast()
  const canManage = can(MAINTENANCE_PLAN_MANAGE)

  const linkedId = plan?.class?.id ?? null

  const classes = useInfiniteQuery({
    queryKey: maintenanceQueryKeys.classes(tenantId, 'true'),
    queryFn: ({ pageParam }) =>
      maintenanceApi.listClasses(true, pageParam === '' ? undefined : (pageParam as string)),
    initialPageParam: '' as string,
    getNextPageParam: (last) => last.next_cursor ?? undefined,
    enabled: canManage,
    retry: false,
  })
  const activeClasses: MaintenanceClass[] = useMemo(
    () => classes.data?.pages.flatMap((p) => p.rows) ?? [],
    [classes.data],
  )

  // The pick list holds every active class: the pages are read until the cursor of the server is gone (one
  // page holds 50 classes). A cursor that comes back the same ends the reading.
  const readCursor = useRef<string | null>(null)
  const { hasNextPage, isFetchingNextPage, fetchNextPage } = classes
  const nextCursor = classes.data?.pages.at(-1)?.next_cursor ?? null
  useEffect(() => {
    if (!hasNextPage || isFetchingNextPage) return
    if (nextCursor != null && nextCursor === readCursor.current) return
    readCursor.current = nextCursor
    void fetchNextPage()
  }, [hasNextPage, isFetchingNextPage, nextCursor, fetchNextPage])

  // The class of the card: the plan carries its code and its name, the work types come from the class itself.
  const linked = useQuery({
    queryKey: maintenanceQueryKeys.class(tenantId, linkedId ?? ''),
    queryFn: () => maintenanceApi.getClass(linkedId as string),
    enabled: linkedId != null,
    retry: false,
  })

  const [picked, setPicked] = useState('')
  const [draft, setDraft] = useState<Record<string, WorkDraft>>({})
  const [confirmUnlink, setConfirmUnlink] = useState(false)

  const linkedWorks = linked.data?.work_types
  const derived = useMemo(
    () => (linkedWorks && plan ? deriveExceptions(linkedWorks, plan.works) : null),
    [linkedWorks, plan],
  )

  // The card is linked: the editor starts from the class and the exceptions the plan shows.
  useEffect(() => {
    if (linkedId == null || derived == null || linkedWorks == null) return
    setPicked(linkedId)
    setDraft(toDraft(derived, linkedWorks))
  }, [linkedId, derived, linkedWorks])

  const chosen = useMemo(() => {
    const fromList = activeClasses.find((c) => c.id === picked)
    if (fromList != null) return fromList
    if (picked !== '' && picked === linkedId && linked.data != null) return linked.data
    return undefined
  }, [activeClasses, picked, linkedId, linked.data])

  const classOptions = useMemo(() => {
    const options = activeClasses.map((c) => ({ value: c.id, label: `${c.code} · ${c.name}` }))
    if (linkedId != null && linked.data != null && !options.some((o) => o.value === linkedId)) {
      options.push({ value: linkedId, label: `${linked.data.code} · ${linked.data.name}` })
    }
    return options
  }, [activeClasses, linkedId, linked.data])

  const invalidate = () => {
    void queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.plan(tenantId, cardId) })
    void queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.all(tenantId) })
  }

  // The section reads two things of its own: the list of the active classes and the class of the card.
  const state = sectionState(canManage ? [classes, linked] : [linked])
  const retry = () => {
    if (canManage) void classes.refetch()
    if (linkedId != null) void linked.refetch()
  }

  const save = useMutation({
    mutationFn: (body: { class_id: string | null; exceptions: Record<string, ClassException> }) =>
      maintenanceApi.linkCard(cardId, body),
    onSuccess: () => {
      toast.success(t('maintenance.plan.classSaved'))
      invalidate()
    },
  })
  const unlink = useMutation({
    mutationFn: () => maintenanceApi.linkCard(cardId, { class_id: null, exceptions: {} }),
    onSuccess: () => {
      toast.success(t('maintenance.plan.classUnlinked'))
      invalidate()
    },
  })

  const choose = (id: string) => {
    setPicked(id)
    // Another class has no exceptions of this card yet; the linked one keeps the ones the plan shows.
    setDraft(id === linkedId && derived != null ? toDraft(derived, linkedWorks ?? []) : {})
  }
  const setChoice = (wt: WorkType, choice: Choice) =>
    setDraft((d) => ({
      ...d,
      [wt.key]: { choice, period_value: d[wt.key]?.period_value ?? wt.period_value, period_unit: d[wt.key]?.period_unit ?? wt.period_unit },
    }))
  const setPeriod = (wt: WorkType, value: number) =>
    setDraft((d) => ({ ...d, [wt.key]: { ...(d[wt.key] ?? { choice: 'own', period_unit: wt.period_unit }), period_value: value } }))
  const setUnit = (wt: WorkType, unit: 'day' | 'month') =>
    setDraft((d) => ({ ...d, [wt.key]: { ...(d[wt.key] ?? { choice: 'own', period_value: wt.period_value }), period_unit: unit } }))

  const error = save.isError || unlink.isError ? t(errorMessageId((save.isError ? save : unlink).error)) : null

  /** How the reader reads one work of the class: the choice the plan shows for it. */
  const readerText = (wt: WorkType): string => {
    const ex = derived?.[wt.key]
    if (ex == null) return t('maintenance.plan.classAsIs')
    return 'excluded' in ex ? t('maintenance.plan.classExcluded') : t('maintenance.plan.classOwnPeriod')
  }

  // A reader: the class of the card and the exceptions of it, as text.
  if (!canManage) {
    return (
      <FormSection title={t('maintenance.plan.classSection')}>
        <QueryStateBoundary state={state} onRetry={retry}>
          <dl className="lf-dl" data-testid="card-class-read">
            <dt>{t('maintenance.plan.class')}</dt>
            <dd className="mono" data-testid="card-class-code">
              {plan?.class == null ? t('maintenance.plan.empty') : `${plan.class.code ?? ''} ${plan.class.name ?? ''}`}
            </dd>
            {linkedWorks?.map((wt) => (
              <Fragment key={wt.key}>
                <dt>{wt.name}</dt>
                <dd data-testid={`card-class-work-${wt.key}`}>{readerText(wt)}</dd>
              </Fragment>
            ))}
          </dl>
        </QueryStateBoundary>
      </FormSection>
    )
  }

  return (
    <FormSection title={t('maintenance.plan.classSection')}>
      <QueryStateBoundary state={state} onRetry={retry}>
        <FormRow>
          <Select
            name="card-class"
            label={t('maintenance.plan.classSelect')}
            width="m"
            value={picked}
            placeholder={t('maintenance.plan.classSelectNone')}
            options={classOptions}
            onChange={choose}
            data-testid="card-class-select"
          />
        </FormRow>
        {activeClasses.length === 0 && !classes.isPending && (
          <p className="lf-hint" data-testid="card-class-none">
            {t('maintenance.plan.classNoClasses')}
          </p>
        )}
        {picked === '' && (
          <p className="lf-hint" id="card-class-pick-hint" data-testid="card-class-pick">
            {t('maintenance.plan.classPick')}
          </p>
        )}
        {chosen?.work_types.map((wt) => {
          const d = draft[wt.key] ?? { choice: 'class' as const, period_value: wt.period_value, period_unit: wt.period_unit }
          return (
            <FormRow key={wt.key}>
              <div>
                <p className="mono">{wt.key}</p>
                <p>{wt.name}</p>
              </div>
              <Select
                name={`card-work-${wt.key}`}
                label={t('maintenance.plan.classChoice', { work: wt.name })}
                hideLabel
                width="m"
                value={d.choice}
                options={[
                  { value: 'class', label: t('maintenance.plan.classAsIs') },
                  { value: 'excluded', label: t('maintenance.plan.classExcluded') },
                  { value: 'own', label: t('maintenance.plan.classOwnPeriod') },
                ]}
                onChange={(v) => setChoice(wt, v as Choice)}
                data-testid={`card-class-work-${wt.key}`}
              />
              {d.choice === 'own' && (
                <>
                  <Field label={t('maintenance.plan.classPeriod')} width="s">
                    <input
                      className="lf-control"
                      type="number"
                      min={1}
                      value={d.period_value}
                      onChange={(e) => setPeriod(wt, Number(e.target.value))}
                      data-testid={`card-class-value-${wt.key}`}
                    />
                  </Field>
                  <Select
                    name={`card-unit-${wt.key}`}
                    label={t('maintenance.plan.classUnit')}
                    width="s"
                    value={d.period_unit}
                    options={[
                      { value: 'day', label: t('maintenance.plan.classUnitDay') },
                      { value: 'month', label: t('maintenance.plan.classUnitMonth') },
                    ]}
                    onChange={(v) => setUnit(wt, v as 'day' | 'month')}
                    data-testid={`card-class-unit-${wt.key}`}
                  />
                </>
              )}
            </FormRow>
          )
        })}
        <p className="lf-hint" data-testid="card-class-note">
          {t('maintenance.plan.classDerivedNote')}
        </p>
        {error != null && (
          <p className="lf-error" data-testid="card-class-error">
            {error}
          </p>
        )}
        <div className="lf-form__actions">
          <Button
            variant="primary"
            onClick={() =>
              save.mutate({
                class_id: picked === '' ? null : picked,
                exceptions: toExceptions(draft, chosen?.work_types ?? []),
              })
            }
            disabled={picked === '' || save.isPending}
            aria-describedby={picked === '' ? 'card-class-pick-hint' : undefined}
            data-testid="card-class-save"
          >
            {t('maintenance.plan.classSave')}
          </Button>
          {linkedId != null && (
            <Button
              variant="secondary"
              onClick={() => setConfirmUnlink(true)}
              data-testid="card-class-unlink"
            >
              {t('maintenance.plan.classUnlink')}
            </Button>
          )}
        </div>
        <Dialog
          open={confirmUnlink}
          title={t('maintenance.plan.classUnlinkTitle')}
          confirmText={t('maintenance.plan.classUnlink')}
          cancelText={t('maintenance.common.cancel')}
          isLoading={unlink.isPending}
          error={unlink.isError ? t(errorMessageId(unlink.error)) : null}
          onCancel={() => setConfirmUnlink(false)}
          onConfirm={() => {
            setConfirmUnlink(false)
            unlink.mutate()
          }}
          testId="card-class-unlink-dialog"
        >
          <p>{t('maintenance.plan.classUnlinkBody')}</p>
        </Dialog>
      </QueryStateBoundary>
    </FormSection>
  )
}
