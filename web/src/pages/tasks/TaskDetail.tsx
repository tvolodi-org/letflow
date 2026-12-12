/** TaskDetail — T-1380. The detail panel of a task: the action named for the task (Claim, then Post / Approve / Reverse),
 *  the separation-of-duties hint (hidden when the step's four eyes are off, T-1987) and refusal as readable text, the document (header and lines, read-only) and the task
 *  form. No id is shown: references go through useReferenceLabels (code - title).
 *  T-3303: the Cancel action on the FIRST task of an instance the caller started -- the existing instance
 *  cancel (`POST /instances/:id/cancel`), offered on a pending starter task the caller may cancel. */
import { formatQuantity } from '@/lib/formatQuantity'
import { Fragment, useEffect, useMemo, useState } from 'react'
import { X } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useTask, useCompleteTask, useClaimTask } from '@/hooks/useTasks'
import { useCancelInstance } from '@/hooks/useInstances'
import { useTaskSubjects } from '@/hooks/useTaskSubjects'
import { useTaskCompletionAttachments } from '@/hooks/useAttachments'
import { isSeparationOfDuties } from '@/api/client'
import { useToast } from '@/hooks/useToast'
import { P, useAccess } from '@/auth/access'
import { Checkbox } from '@/components/ui/Checkbox'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { Field } from '@/components/ui/Field'
import { Button } from '@/components/ui/Button'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { StatusBadge } from '@/components/ui/StatusBadge'
import { DefinitionName } from '@/components/ui/DefinitionName'
import { Banner } from '@/components/ui/Banner'
import { REFERENCE_MESSAGES } from '@/lib/references/referenceMessages'
import { useReferenceLabels, type ReferenceIds } from '@/lib/references/useReferenceLabels'
import { formatDateTimeInZone } from '@/i18n/format'
import { TASKS_TIME_ZONE } from './taskTimeZone'
import { actionKind, classify } from './taskInboxModel'
import { fromSide, hasTwoSides, sumQuantities, toSide } from './taskParties'
import { taskErrorText } from './taskErrors'
import { tenantDataHint, tenantDataRefusal } from './tenantDataHints'
import type { TaskMessages } from './taskMessages'
import { useTaskContexts, type TaskDoc } from './useTaskDocument'
import type { UiLocale } from '@/i18n/uiLocaleStore'

function docIds(doc: TaskDoc | null): ReferenceIds {
  if (!doc) return {}
  const orgUnits = [doc.orgUnitId, doc.toOrgUnitId].filter((x): x is string => !!x)
  const locations = [doc.locationId, doc.fromLocationId, doc.toLocationId, ...doc.locationIds].filter((x): x is string => !!x)
  return {
    org_unit: orgUnits,
    org_employee: [doc.responsibleId, doc.fromResponsibleId, doc.toResponsibleId].filter((x): x is string => !!x),
    location_node: [...locations, ...doc.lines.map((l) => l.locationId).filter((x): x is string => !!x)],
    catalog_item: doc.lines.map((l) => l.catalog_item_id).filter((x) => x !== ''),
    catalog_uom: doc.lines.map((l) => l.catalog_uom_id).filter((x) => x !== ''),
    assets_card: doc.lines.map((l) => l.assetId).filter((x): x is string => !!x),
    catalog_lot: doc.lines.map((l) => l.catalog_lot_id).filter((x): x is string => !!x),
  }
}

const fmt = (v: string, locale: string) => formatDateTimeInZone(v, { timeZone: TASKS_TIME_ZONE, locale })

function DocumentSummary({ doc, m, refMsg, label, locale, issuer }: {
  locale: string
  issuer: string
  doc: TaskDoc
  m: TaskMessages
  refMsg: (typeof REFERENCE_MESSAGES)['en']
  label: ReturnType<typeof useReferenceLabels>
}) {
  const rows: [string, string][] = []
  // Asset documents name cards, not catalog items: no unit and lot columns.
  const isAsset = doc.typeKey?.startsWith('assets_') === true
  const kindWord = refMsg.docType[doc.type === 'count' ? 'count' : (doc.typeKey ?? `stock_${doc.kind}`)] ?? doc.kind
  rows.push([m.number, doc.number], [m.kind, kindWord], [m.state, m.states[doc.state] ?? doc.state])
  if (hasTwoSides(doc)) {
    // transfer / handover: whole parties, from whom to whom (org unit, location, person)
    rows.push([m.from, fromSide(doc, label)], [m.to, toSide(doc, label)])
  } else {
    if (doc.orgUnitId) rows.push([m.orgUnit, label('org_unit', doc.orgUnitId)])
    if (doc.locationId) rows.push([m.location, label('location_node', doc.locationId)])
    if (doc.responsibleId) rows.push([m.responsible, label('org_employee', doc.responsibleId)])
  }
  if (doc.locationIds.length > 0) rows.push([m.location, doc.locationIds.map((id) => label('location_node', id)).join(', ')])
  if (doc.eventTime) rows.push([m.created, fmt(doc.eventTime, locale)])
  if (doc.plannedStart && doc.plannedEnd) rows.push([m.plannedPeriod, `${fmt(doc.plannedStart, locale)} – ${fmt(doc.plannedEnd, locale)}`])
  if (issuer !== '') rows.push([m.issuedBy, issuer])
  if (doc.note) rows.push([m.note, doc.note])
  return (
    <>
      {doc.path !== '' && (
        <p>
          <Link to={doc.path} data-testid="task-document-open">{m.openDocument}</Link>
        </p>
      )}
      <dl className="lf-dl" data-testid="task-document-header">
        {rows
          .filter(([, v]) => v !== '')
          .map(([k, v]) => (
            <Fragment key={k}>
              <dt>{k}</dt>
              <dd>{v}</dd>
            </Fragment>
          ))}
      </dl>
      {doc.lines.length > 0 && (
        <div className="lf-table-wrap">
          <table className="lf-table lf-table--compact" data-testid="task-document-lines">
            <caption>{m.linesHeading}</caption>
            <thead>
              <tr>
                <th scope="col">{m.colItem}</th>
                {isAsset && <th scope="col">{m.location}</th>}
                {!isAsset && <th scope="col">{m.colUnit}</th>}
                {!isAsset && <th scope="col">{m.colLot}</th>}
                <th scope="col" className="is-end">{m.colQuantity}</th>
              </tr>
            </thead>
            <tbody>
              {doc.lines.map((l) => (
                <tr key={l.line_no}>
                  <td>{l.assetId !== undefined ? label('assets_card', l.assetId) : label('catalog_item', l.catalog_item_id)}</td>
                  {isAsset && <td>{l.locationId ? label('location_node', l.locationId) : ''}</td>}
                  {!isAsset && <td>{label('catalog_uom', l.catalog_uom_id)}</td>}
                  {!isAsset && <td>{l.catalog_lot_id ? label('catalog_lot', l.catalog_lot_id) : ''}</td>}
                  <td className="is-num">{formatQuantity(l.quantity, locale)}</td>
                </tr>
              ))}
            </tbody>
            <tfoot>
              <tr data-testid="task-document-totals">
                <th scope="row" colSpan={isAsset ? 2 : 3}>{m.totalLines}: {doc.lines.length}. {m.totalQuantity}</th>
                <td className="is-num">{formatQuantity(sumQuantities(doc.lines.map((l) => l.quantity)), locale)}</td>
              </tr>
            </tfoot>
          </table>
        </div>
      )}
    </>
  )
}

export function TaskDetail({ taskId, onClose, m, locale, userId }: {
  taskId: string
  onClose: () => void
  m: TaskMessages
  locale: UiLocale
  userId: string | null
}) {
  const { data: task, isLoading } = useTask(taskId)
  const complete = useCompleteTask()
  const claim = useClaimTask()
  const cancelInstance = useCancelInstance()
  const toast = useToast()
  const { can } = useAccess()
  const canCompleteTask = can(P.TasksComplete)
  const canCancelInstance = can(P.InstancesCancel)
  const refMsg = REFERENCE_MESSAGES[locale]
  const completionAttachments = useTaskCompletionAttachments(task?.instance_id ?? '', taskId, task?.status === 'COMPLETED')
  const [formValues, setFormValues] = useState<Record<string, unknown>>({})
  const [showCancel, setShowCancel] = useState(false)
  const subjectOf = useTaskSubjects(task ? [task.instance_id] : [])
  const contextOf = useTaskContexts(task ? [task.instance_id] : [])
  const ctx = task ? contextOf(task.instance_id) : undefined
  const doc = ctx?.doc ?? null
  // SR-11: the process name comes from the instance's definition when the task does not carry it.
  const definitionName = task?.definition_name || ctx?.definitionName || undefined
  const ids = useMemo(() => [docIds(doc)], [doc])
  const label = useReferenceLabels(ids)

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') onClose()
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [onClose])

  if (isLoading) {
    return (
      <div data-testid="task-detail-panel" className="lf-card__body">
        <p className="lf-muted">{m.loadingTask}</p>
      </div>
    )
  }
  if (!task) {
    return (
      <div data-testid="task-detail-panel" className="lf-card__body">
        <DetailHeader title={m.taskNotFound} />
      </div>
    )
  }

  const kind = actionKind(task)
  const cls = classify(task, userId)
  const pending = task.status === 'PENDING'
  const actionWord = kind === 'other' ? m.complete : m.actions[kind]
  const failure = claim.error ?? complete.error
  const refusal = tenantDataRefusal(failure, m)
  const issuedByMe = !!ctx?.issuerId && ctx.issuerId === userId
  // SR-11: an instance without a document (a platform process) is named by its process and reference, not "Unknown record".
  const noDocument = ctx != null && !ctx.hasDocument
  const instanceText = noDocument
    ? [definitionName, task.correlation_key].filter((x): x is string => !!x).join(' - ') || subjectOf(task.instance_id)
    : subjectOf(task.instance_id)
  const completed = task.status === 'COMPLETED'
  const submitted = ctx?.variables ?? {}
  const title = kind === 'other' ? task.node_name : m.actions[kind]

  const doClaim = () =>
    claim.mutate(taskId, {
      onSuccess: () => toast.success(m.claimed, { description: m.claimedHint }),
      onError: (e) => toast.error(taskErrorText(e, kind, m)),
    })
  const doComplete = () =>
    // T-4523: mutateAsync, not mutate(..., {onSuccess}): the per-call callbacks of mutate() are dropped when this panel
    // unmounts before the answer is handled (a completed task leaves the list), and the success toast was lost.
    // The toast store is module-level, so a toast raised after the unmount is still shown.
    complete
      .mutateAsync({ id: taskId, body: { output_variables: formValues } })
      .then(
        () => toast.success(m.done[kind] ?? m.done['other']),
        (e: unknown) => { if (!tenantDataRefusal(e, m)) toast.error(taskErrorText(e, kind, m)) },
      )

  // T-3303: the Cancel action on the first task of an instance the caller started. The instance
  // itself is cancelled (the existing `POST /instances/:id/cancel`), so the task ends with it; the
  // hook re-reads the task and the inbox afterwards.
  const doCancel = () =>
    cancelInstance.mutate(
      { id: task.instance_id, taskId },
      {
        onSuccess: () => {
          setShowCancel(false)
          toast.success(m.cancelDone)
        },
        onError: () => toast.error(m.cancelFailed),
      },
    )

  const mayCancel = pending && task.is_starter === true && canCancelInstance

  const properties = (task.form_schema && typeof task.form_schema === 'object'
    ? ((task.form_schema as Record<string, unknown>).properties as Record<string, Record<string, unknown>> | undefined)
    : undefined) ?? {}
  const required = Array.isArray((task.form_schema as Record<string, unknown> | undefined)?.required)
    ? ((task.form_schema as Record<string, unknown>).required as string[])
    : []

  return (
    <div data-testid="task-detail-panel">
      <DetailHeader
        title={title}
        path={instanceText}
        status={<StatusBadge status={task.status} domain="task" />}
        actions={<Button variant="ghost" size="sm" iconOnly icon={<X className="lf-icon" aria-hidden="true" />} label={m.close} onClick={onClose} data-testid="task-detail-close" />}
      />
      <div className="lf-card__body lf-form">
      <span data-testid="task-detail-title" className="sr-only">{task.node_name}</span>

      {failure != null && !refusal && (
        <Banner tone="danger">
          <span data-testid={isSeparationOfDuties(failure) ? 'task-sod-error' : 'task-error'} role="alert">{taskErrorText(failure, kind, m)}</span>
        </Banner>
      )}
      {failure == null && pending && issuedByMe && kind === 'approve' && cls !== 'other' && task.self_approval_allowed !== true && (
        <Banner tone="info">
          <span data-testid="task-sod-hint">{m.sodHint[kind]}</span>
        </Banner>
      )}

      {pending && !canCompleteTask && <p className="lf-muted">{m.noPermission}</p>}
      {pending && (canCompleteTask || mayCancel) && (
        <div className="lf-btn-row">
          {canCompleteTask && cls === 'available' && (
            <Button variant="primary" size="md" data-testid="task-claim-button" onClick={doClaim} loading={claim.isPending}>
              {claim.isPending ? m.claiming : m.claim}
            </Button>
          )}
          {canCompleteTask && cls === 'mine' && (
            <Button variant="primary" size="md" data-testid="task-complete-button" onClick={doComplete} loading={complete.isPending}>
              {complete.isPending ? m.completing : actionWord}
            </Button>
          )}
          {mayCancel && (
            <Button variant="danger" size="md" data-testid="task-cancel-button" onClick={() => setShowCancel(true)} disabled={cancelInstance.isPending}>
              {m.cancel}
            </Button>
          )}
        </div>
      )}

      {task.status === 'COMPLETED' && completionAttachments.data && completionAttachments.data.length > 0 && (
        <p className="lf-muted" data-testid="task-decision-attachments">
          {completionAttachments.data.length === 1 ? m.reviewedOne : m.reviewedMany}
          {completionAttachments.data.map((a) => a.file_name).join(', ')}
        </p>
      )}

      <div data-testid="instance-variables" className="lf-form__section">
        <h3 className="lf-form__title">{m.documentHeading}</h3>
        {doc ? (
          <DocumentSummary doc={doc} m={m} refMsg={refMsg} label={label} locale={locale}
            issuer={ctx?.issuerId ? (ctx.issuerLabel ?? (ctx.issuerId === userId ? refMsg.you : refMsg.anotherUser)) : ''} />
        ) : (
          ctx !== undefined && <p className="lf-muted">{noDocument ? m.noDocument : m.documentUnavailable}</p>
        )}
      </div>

      <dl className="lf-dl">
        <dt>{m.definition}</dt>
        <dd data-testid="instance-definition-name">{definitionName ? <DefinitionName name={definitionName} version={task.definition_name ? undefined : ctx?.definitionVersion || undefined} /> : '—'}</dd>
        <dt>{refMsg.instanceLabel}</dt>
        <dd data-testid="instance-id" data-instance-id={task.instance_id}>{instanceText}</dd>
        {task.correlation_key && (
          <>
            <dt>{m.correlation}</dt>
            <dd data-testid="instance-correlation-key">{task.correlation_key}</dd>
          </>
        )}
        <dt>{m.created}</dt>
        <dd>{fmt(task.created_at, locale)}</dd>
      </dl>

      {Object.keys(properties).length > 0 && (
        <div className="lf-form__section">
          <h3 className="lf-form__title">{m.taskForm}</h3>
          {completed ? (
            <dl className="lf-dl" data-testid="task-form-submitted">
              {Object.entries(properties).map(([name, def]) => {
                const v = submitted[name]
                const text = v === undefined || v === null ? '—' : typeof v === 'object' ? JSON.stringify(v) : String(v)
                return (
                  <Fragment key={name}>
                    <dt>{(def?.title as string) || name}</dt>
                    <dd data-testid={`form-value-${name}`}>{text}</dd>
                  </Fragment>
                )
              })}
            </dl>
          ) : (
          <div className="lf-form">
            {Object.entries(properties).map(([name, def]) => {
              const type = (def?.type as string) || 'string'
              const fieldTitle = (def?.title as string) || name
              return (
                type === 'boolean' ? (
                  <Checkbox
                    key={name}
                    label={fieldTitle}
                    data-testid={`form-field-${name}`}
                    checked={Boolean(formValues[name])}
                    onChange={(checked) => setFormValues((prev) => ({ ...prev, [name]: checked }))}
                  />
                ) : (
                  <Field
                    key={name}
                    label={required.includes(name) ? `${fieldTitle} *` : fieldTitle}
                    hint={tenantDataHint(task.node_id, name, m)}
                    error={refusal?.field === name ? refusal.text : undefined}
                  >
                    <input
                      data-testid={`form-field-${name}`}
                      type={type === 'number' ? 'number' : 'text'}
                      placeholder={fieldTitle}
                      value={(formValues[name] as string | number | undefined) ?? ''}
                      onChange={(e) =>
                        setFormValues((prev) => ({
                          ...prev,
                          [name]: type === 'number' ? (e.target.value === '' ? undefined : Number(e.target.value)) : e.target.value,
                        }))
                      }
                    />
                  </Field>
                )
              )
            })}
          </div>
          )}
        </div>
      )}
      </div>
      <ConfirmDialog
        open={showCancel}
        title={m.cancelTitle}
        body={m.cancelBody}
        confirmText={m.cancelConfirm}
        cancelText={m.close}
        confirmVariant="danger"
        onConfirm={doCancel}
        onCancel={() => setShowCancel(false)}
        isLoading={cancelInstance.isPending}
      />
    </div>
  )
}
