/** HrEmployeeCreatePage — a new employee of the company (HR slice H1, build row W2; BP-HR-03).
 *
 *  The create form of the Chief HR Officer: the personal sheet of the card and the unit and the position of the
 *  employee. The server writes the org employee and the card in one transaction (`Letflow.Modules.Hr.Cards.create/3`),
 *  so a refusal of either writes nothing; the screen shows the refusal of the server under the field that caused it.
 *
 *  The form is the detail pane of the list of the cards (the rule 2a of the design system: one record is written
 *  in the pane of the list, never on a page of its own). The route `hr/employees/new` opens it in that pane.
 *
 *  The warning of the server (another card with the same full name) is a warning, not a refusal (A-31): the screen
 *  says it and lets the officer decide.
 *
 *  Invented people only (D-261). */
import { useEffect, useState } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useToast } from '@/hooks/useToast'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { useHrQueryKeys } from './hrQueryKeys'
import HrEmployeeForm, { type HrEmployeeValues } from './HrEmployeeForm'
import { hrCreateRefusal, hrEmployeesApi } from './hrEmployees.api'
import { HrIntlProvider } from './hrMessages'

/** The body of the create: the fields that carry a value. An empty field is left out, never sent empty. */
function body(values: HrEmployeeValues): Record<string, unknown> {
  const out: Record<string, unknown> = {}
  for (const [key, value] of Object.entries(values)) {
    if (value === '' || value === undefined || value === null) continue
    out[key] = value
  }
  return out
}

/** The fields the server insists on: the personnel number and the unit of the org employee, the four fields of
 *  the personal sheet that the card refuses without (`Letflow.Modules.Hr.Cards.check_card/1`,
 *  `Letflow.Modules.Org.People.prepare_create_employee/3`). */
const REQUIRED = ['code', 'surname', 'name', 'gender', 'status', 'org_unit_id']

function HrEmployeeCreateInner({
  onCancel,
  onDirtyChange,
}: {
  onCancel: () => void
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const navigate = useNavigate()
  const org = useHrOrgOptions(useHrQueryKeys())
  const keys = useHrQueryKeys()
  const queryClient = useQueryClient()

  const [values, setValues] = useState<HrEmployeeValues>({ gender: '', status: 'candidate' })

  const create = useMutation({
    mutationFn: (attrs: Record<string, unknown>) => hrEmployeesApi.create(attrs),
    onSuccess: card => {
      toast.success(t('hr.employees.created'))
      // The warning of the server (another card of the company with the same full name) is a warning, not a
      // refusal (A-31): the officer reads it and decides. The toast of the shell stands above the screen, so
      // the warning is there after the navigation to the card.
      if ((card.warnings ?? []).includes('same_full_name')) {
        toast.warning(t('hr.employees.warning.sameFullName'))
      }
      // The list of the cards shows the new employee at once: the queries of the list are invalidated, every
      // filter of them (the key of the list carries the filter).
      void queryClient.invalidateQueries({ queryKey: keys.employeesAll() })
      navigate(`/admin/hr/employees/${card.record_id}`)
    },
  })

  function change(key: string, value: string | boolean): void {
    setValues(prev => {
      // The position belongs to the unit: the picker offers the positions of the chosen unit only, and the
      // server refuses a position of another unit (`position_not_in_unit`). A change of the unit therefore
      // drops the position of the old one, so the form never holds a position the picker does not offer.
      if (key === 'org_unit_id') return { ...prev, [key]: value, position_id: '' }
      return { ...prev, [key]: value }
    })
  }

  /** The value the officer has written: the form holds a change when a field differs from the empty value it
   *  started with (the status starts at its default, so it is not a change). The pane of the list keeps the
   *  Escape key while it does: a close would drop what the officer wrote. */
  const dirty = Object.entries(values).some(([key, value]) => {
    const typed = value === undefined || value === null ? '' : String(value)
    const before = key === 'status' ? 'candidate' : ''
    return typed !== before
  })
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  function save(): void {
    create.mutate(body(values))
  }

  // The refusal of the server: it names the control it belongs to (the personnel number, the unit or the
  // position); a refusal without a control stands in the banner above the form.
  const refusal = hrCreateRefusal(create.error)
  const errors = refusal.field ? { [refusal.field]: t(refusal.id) } : {}
  const missing = REQUIRED.filter(key => values[key] === '' || values[key] === undefined)
  // A disabled button says why it is disabled (owner checklist 13 and 23): the hint names the fields that are
  // still empty, and the lists that could not be read are named by the form itself (the accessible description
  // of the button names both).
  const blockers: string[] = []
  if (missing.length > 0) {
    blockers.push(
      t('hr.employees.create.hint.missing', {
        fields: missing.map(key => t(`hr.card.field.${key}`)).join(', '),
      }),
    )
  }
  // The button is disabled while the write is in flight: the screen says why (owner checklist 13 and 23).
  if (create.isPending) {
    blockers.push(t('hr.employees.create.hint.pending'))
  }
  const describedBy =
    [
      blockers.length > 0 ? 'hr-employee-create-blockers' : null,
      org.unitsUnavailable ? 'hr-card-units-unavailable' : null,
      org.positionsUnavailable ? 'hr-card-positions-unavailable' : null,
    ]
      .filter(Boolean)
      .join(' ') || undefined
  const canSave =
    missing.length === 0 && !org.loading && !org.unitsUnavailable && !org.positionsUnavailable && !create.isPending

  const state = org.loading ? 'loading' : 'success'

  return (
    <>
      <DetailHeader
        title={t('hr.employees.create.title')}
        actions={
          <Button variant="ghost" size="sm" onClick={onCancel} data-testid="hr-employee-create-cancel">
            {t('hr.employees.create.cancel')}
          </Button>
        }
      />
      <QueryStateBoundary state={state} onRetry={() => undefined}>
        {create.isError && !refusal.field && (
          <Banner tone="danger">{t(refusal.id)}</Banner>
        )}
        <section className="lf-card" aria-labelledby="hr-employee-create-title">
          <div className="lf-card__head">
            <h3 className="lf-card__title" id="hr-employee-create-title">
              {t('hr.employees.create.title')}
            </h3>
          </div>
          <div className="lf-card__body">
            {/* The read of the units and of the positions stopped at its bound: the screen says that the lists
                are a part of the company (owner checklist 15: a limit is shown, not hidden). The notice stands
                ABOVE the form, next to the pickers it is about: under a long form it would lie below the fold
                and the officer would not read it. */}
            {(org.unitsTruncated || org.positionsTruncated) && (
              <p className="lf-hint" data-testid="hr-employee-create-org-limited">
                {t('hr.employees.options.truncated', { units: org.units.length, positions: org.positions.length })}
              </p>
            )}
            <HrEmployeeForm
              values={values}
              onChange={change}
              orgLoading={org.loading}
              units={org.units}
              positions={org.positions}
              unitsUnavailable={org.unitsUnavailable}
              positionsUnavailable={org.positionsUnavailable}
              withOrg
              errors={errors}
              disabled={create.isPending}
            />
            {blockers.length > 0 && (
              <p className="lf-hint" id="hr-employee-create-blockers" data-testid="hr-employee-create-blockers">
                {blockers.join(' ')}
              </p>
            )}
            <div className="lf-btn-row">
              <Button
                variant="primary"
                onClick={save}
                loading={create.isPending}
                disabled={!canSave}
                aria-describedby={describedBy}
                data-testid="hr-employee-create-save"
              >
                {t('hr.employees.create.save')}
              </Button>
            </div>
          </div>
        </section>
      </QueryStateBoundary>
    </>
  )
}

export default function HrEmployeeCreatePage({
  onCancel,
  onDirtyChange,
}: { onCancel?: () => void; onDirtyChange?: (dirty: boolean) => void } = {}) {
  return (
    <HrIntlProvider>
      <HrEmployeeCreateInner onCancel={onCancel ?? (() => undefined)} onDirtyChange={onDirtyChange} />
    </HrIntlProvider>
  )
}
