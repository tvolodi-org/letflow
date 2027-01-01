/** MaintenanceCardClassSection — BP-MAINTENANCE-24 (M-6): the class of one equipment card. A holder of
 *  MaintenancePlanManage links the card to an active class (`PUT /cards/:id/class`), sets an exception for
 *  every work type of the class ("as the class", "not for this item", "own period") and unlinks the card. A
 *  reader sees the class and the exceptions as text.
 *
 *  The server keeps the authority: the section hides what the access of the user does not list, and it never
 *  writes a class of its own. The exceptions of a card are STORED: the section reads them from the route
 *  `GET /cards/:id/class` (the stored link of the card), never from the plan of the card. The plan carries
 *  the works AFTER the exceptions are applied, so a plan cannot say which exception somebody chose. */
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
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { maintenanceApi, type ClassException, type MaintenanceClass, type WorkType } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_PLAN_MANAGE } from './maintenancePermissions'
import { errorMessageId } from './maintenanceModel'
import { classOption } from './maintenancePickers'

/** What the editor holds for one work type of the class. */
type Choice = 'class' | 'excluded' | 'own'

interface WorkDraft {
  choice: Choice
  period_value: number
  period_unit: 'day' | 'month'
}

/** The draft of every work type of a class: the stored exceptions of the card, or the class period for the
 *  rest. An own period that equals the period of the class is an own period all the same: somebody chose it. */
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

/** The state of the section: the stored link of the card, the list of the active classes and the class of the
 *  card. A disabled query is not loading. */
function sectionState(queries: { isError: boolean; error: unknown; isLoading: boolean }[]): RendererState {
  const failed = queries.find((q) => q.isError)
  if (failed != null) return classifyError(failed.error)
  return queries.some((q) => q.isLoading) ? 'loading' : 'success'
}

export default function MaintenanceCardClassSection({ cardId }: { cardId: string }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  const toast = useToast()
  const canManage = can(MAINTENANCE_PLAN_MANAGE)

  // The stored link of the card: the class it is linked to and the exceptions of the card. This is the answer
  // the section works from; the plan of the card says what the exceptions make of the plan, not which
  // exception somebody chose.
  const classLink = useQuery({
    queryKey: maintenanceQueryKeys.cardClass(tenantId, cardId),
    queryFn: () => maintenanceApi.cardClass(cardId),
    retry: false,
  })

  const linkedId = classLink.data?.class_id ?? null
  const storedExceptions = useMemo(() => classLink.data?.exceptions ?? {}, [classLink.data])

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

  // The class of the card: the work types of the class come from the class itself.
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

  // The card is linked: the editor starts from the stored choices of the card. A card that is not linked has
  // no choices yet, so the pick list is empty and the Save waits for a class.
  useEffect(() => {
    if (classLink.data === undefined) return
    if (linkedId == null) {
      setPicked('')
      setDraft({})
      return
    }
    if (linkedWorks == null) return
    setPicked(linkedId)
    setDraft(toDraft(storedExceptions, linkedWorks))
  }, [classLink.data, linkedId, storedExceptions, linkedWorks])

  const chosen = useMemo(() => {
    const fromList = activeClasses.find((c) => c.id === picked)
    if (fromList != null) return fromList
    if (picked !== '' && picked === linkedId && linked.data != null) return linked.data
    return undefined
  }, [activeClasses, picked, linkedId, linked.data])

  // The class of the card (REQ-970): the shared search-and-choose picker. The screen reads EVERY active class
  // (the pages are read until the cursor of the server is gone), so the picker filters the list it has and asks
  // the server for nothing. The empty choice is the word of the screen ('Not linked').
  const classOptions = useMemo(() => {
    const options = [
      { value: '', name: intl.formatMessage({ id: 'maintenance.plan.classSelectNone' }) },
      ...activeClasses.map((c) => classOption(c)),
    ]
    if (linkedId != null && linked.data != null && !options.some((o) => o.value === linkedId)) {
      options.push(classOption(linked.data))
    }
    return options
  }, [activeClasses, intl, linked.data, linkedId])

  const invalidate = () => {
    void queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.plan(tenantId, cardId) })
    void queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.all(tenantId) })
  }

  // The section reads three things of its own: the stored link of the card, the list of the active classes
  // (the editor) and the class of the card (the work types).
  const state = sectionState(canManage ? [classLink, classes, linked] : [classLink, linked])
  const retry = () => {
    void classLink.refetch()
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
    // Another class has no exceptions of this card yet; the linked one keeps the stored ones.
    setDraft(id === linkedId ? toDraft(storedExceptions, linkedWorks ?? []) : {})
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

  /** How the reader reads one work of the class: the choice that is STORED for it. */
  const readerText = (wt: WorkType): string => {
    const ex = storedExceptions[wt.key]
    if (ex == null) return t('maintenance.plan.classAsIs')
    if ('excluded' in ex) return t('maintenance.plan.classExcluded')
    return t(
      ex.period_unit === 'day' ? 'maintenance.plan.classOwnPeriodDays' : 'maintenance.plan.classOwnPeriodMonths',
      { value: ex.period_value },
    )
  }

  // A reader: the class of the card and the exceptions of it, as text.
  if (!canManage) {
    return (
      <div className="lf-cardclass">
        <FormSection title={t('maintenance.plan.classSection')}>
          <QueryStateBoundary state={state} onRetry={retry}>
            <dl className="lf-dl" data-testid="card-class-read">
              <dt>{t('maintenance.plan.class')}</dt>
              <dd className="mono" data-testid="card-class-code">
                {linked.data == null ? t('maintenance.plan.empty') : `${linked.data.code ?? ''} ${linked.data.name ?? ''}`}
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
      </div>
    )
  }

  return (
    <div className="lf-cardclass">
      <FormSection title={t('maintenance.plan.classSection')}>
        <QueryStateBoundary state={state} onRetry={retry}>
        <FormRow>
          <RefPicker
            name="card-class"
            label={t('maintenance.plan.classSelect')}
            width="m"
            value={picked}
            options={classOptions}
            onChange={(v) => choose(v ?? '')}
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
              <div className="lf-cardclass__work">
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
                // The period and its unit are ONE group: the row may put the group under the choice, but it
                // never separates the period from the unit that names it.
                <div className="lf-cardclass__period" data-testid={`card-class-period-${wt.key}`}>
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
                </div>
              )}
            </FormRow>
          )
        })}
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
    </div>
  )
}
