/** ApprovalRouteDetail — BP-PLATFORM-39 part C, BP-PLATFORM-40 part 2D. The detail panel of one module's approval
 *  route: facts and the form (route switch, the stages in order, the required reason, Save / Cancel).
 *  No modal (design-system rule 2a). The page keys this component by module + stored value, so a refetch resets
 *  the draft. */
import { Fragment, useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { X } from 'lucide-react'
import type { ApprovalRoute, ApprovalRouteBody } from '@/api/approvalRoutes'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Switch } from '@/components/ui/Checkbox'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { formatDateTime } from '@/i18n/format'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import {
  MAX_STAGES,
  addStage,
  applyDraft,
  buildBody,
  draftFromRoute,
  emptyStage,
  isDirty,
  missingKey,
  moduleName,
  moveStage,
  removeStage,
  routeSummary,
  updateStage,
  type RouteDraft,
  type RouteDraftPatch,
  type SaveError,
} from './approvalRoutesModel'
import { PersonPicker, RolePicker } from './WhoPicker'
import { RoutePill } from './RoutePill'

interface Props {
  route: ApprovalRoute
  locale: UiLocale
  saving: boolean
  error: SaveError | null
  onSave: (body: ApprovalRouteBody) => void
  onClose: () => void
  onDirtyChange: (dirty: boolean) => void
  /** Harness only: start with this draft (the screenshot tool cannot click). */
  initialDraft?: RouteDraftPatch
  /** Harness only: submit the initial draft once, one frame after mount. */
  submitOnMount?: boolean
}

export function ApprovalRouteDetail({ route, locale, saving, error, onSave, onClose, onDirtyChange, initialDraft, submitOnMount }: Props) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const [draft, setDraft] = useState<RouteDraft>(() => applyDraft(draftFromRoute(route), initialDraft))
  const patch = (p: Partial<RouteDraft>) => setDraft((d) => ({ ...d, ...p }))

  const readOnly = !route.installed
  const dirty = isDirty(draft, route)
  const missing = missingKey(draft)
  const err = error && error.field !== 'banner' ? t(error.key) : undefined
  const fieldErr = (f: SaveError['field']) => (error?.field === f ? err : undefined)
  const banner = error?.field === 'banner' ? t(error.key) : null

  useEffect(() => {
    onDirtyChange(dirty)
  }, [dirty, onDirtyChange])
  useEffect(() => () => onDirtyChange(false), [onDirtyChange])

  const submit = () => {
    if (!dirty || missing !== null || saving || readOnly) return
    onSave(buildBody(draft))
  }

  useEffect(() => {
    if (!submitOnMount) return
    const frame = requestAnimationFrame(() => {
      const d = applyDraft(draftFromRoute(route), initialDraft)
      if (missingKey(d) === null) onSave(buildBody(d))
    })
    return () => cancelAnimationFrame(frame)
    // Once on mount: the harness draft is fixed.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  const t2 = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const lastChange =
    route.changed_at == null
      ? t('approvalRoutes.change.never')
      : t('approvalRoutes.change.by', {
          name: route.changed_by_name ?? t('approvalRoutes.change.unknownUser'),
          when: formatDateTime(route.changed_at),
        })
  const frozen = readOnly || saving
  // Only the switch stays live while the route is off: it is what clears a stored route.
  const lockedFields = frozen || !draft.enabled

  const stageCount = draft.stages.length

  return (
    <>
      <DetailHeader
        title={moduleName(route.module_id, locale)}
        path={route.module_id}
        status={<RoutePill on={route.stages.length > 0} />}
        actions={
          <Button variant="ghost" size="sm" iconOnly label={t('approvalRoutes.close')} icon={<X className="lf-icon" aria-hidden="true" />} onClick={onClose} />
        }
      />
      <div className="lf-card__body lf-form">
        {readOnly && (
          <Banner tone="info">
            <span data-testid="approval-route-orphan">{t('approvalRoutes.orphan')}</span>
          </Banner>
        )}
        <dl className="lf-dl" data-testid="approval-route-facts">
          <dt>{t('approvalRoutes.detail.module')}</dt>
          <dd>
            {moduleName(route.module_id, locale)} <span className="mono">{route.module_id}</span>
          </dd>
          <dt>{t('approvalRoutes.detail.route')}</dt>
          <dd>{routeSummary(route, t2)}</dd>
          <dt>{t('approvalRoutes.detail.lastChange')}</dt>
          <dd data-testid="approval-route-last-change">{lastChange}</dd>
          {route.reason != null && route.reason !== '' && (
            <Fragment>
              <dt>{t('approvalRoutes.reason.label')}</dt>
              <dd data-testid="approval-route-last-reason">{route.reason}</dd>
            </Fragment>
          )}
        </dl>

        <form
          className="lf-form"
          onSubmit={(e) => {
            e.preventDefault()
            submit()
          }}
          data-testid="approval-route-form"
        >
          <Switch
            data-testid="approval-route-enabled"
            label={t('approvalRoutes.enabled.label')}
            checked={draft.enabled}
            disabled={frozen}
            onChange={(v) =>
              setDraft((d) => ({
                ...d,
                enabled: v,
                // Turning the route on always leaves at least one stage to fill in.
                stages: v && d.stages.length === 0 ? [emptyStage()] : d.stages,
              }))
            }
          />
          {!draft.enabled && route.stages.length === 0 && (
            <Banner tone="info">
              <span data-testid="approval-route-none">{t('approvalRoutes.none')}</span>
            </Banner>
          )}
          {draft.enabled && (
            <div className="lf-form" data-testid="approval-route-stages">
              {draft.stages.map((s, i) => (
                <section key={i} className="lf-form__section" data-testid={`approval-route-stage-${i}`}>
                  <div className="lf-form__row">
                    <span className="lf-form__title">{t('approvalRoutes.stage', { k: i + 1 })}</span>
                    <div className="lf-btn-row">
                      <Button
                        variant="ghost"
                        size="sm"
                        type="button"
                        data-testid={`approval-route-move-up-${i}`}
                        disabled={lockedFields || i === 0}
                        onClick={() => setDraft((d) => moveStage(d, i, -1))}
                      >
                        {t('approvalRoutes.moveUp')}
                      </Button>
                      <Button
                        variant="ghost"
                        size="sm"
                        type="button"
                        data-testid={`approval-route-move-down-${i}`}
                        disabled={lockedFields || i === stageCount - 1}
                        onClick={() => setDraft((d) => moveStage(d, i, 1))}
                      >
                        {t('approvalRoutes.moveDown')}
                      </Button>
                      <Button
                        variant="ghost"
                        size="sm"
                        type="button"
                        data-testid={`approval-route-remove-stage-${i}`}
                        disabled={lockedFields || stageCount === 1}
                        onClick={() => setDraft((d) => removeStage(d, i))}
                      >
                        {t('approvalRoutes.removeStage')}
                      </Button>
                    </div>
                  </div>
                  <Select
                    label={t('approvalRoutes.kind.label')}
                    width="m"
                    data-testid="approval-route-kind"
                    value={s.kind}
                    disabled={lockedFields}
                    onChange={(v) =>
                      setDraft((d) =>
                        updateStage(d, i, { kind: v === 'user' ? 'user' : 'role', howMany: v === 'user' ? '1' : s.howMany }),
                      )
                    }
                    options={[
                      { value: 'role', label: t('approvalRoutes.kind.role') },
                      { value: 'user', label: t('approvalRoutes.kind.user') },
                    ]}
                  />
                  {s.kind === 'role' ? (
                    <RolePicker value={s.role} disabled={lockedFields} error={fieldErr('role')} onChange={(v) => setDraft((d) => updateStage(d, i, { role: v }))} />
                  ) : (
                    <PersonPicker userId={s.userId} disabled={lockedFields} error={fieldErr('user')} onChange={(v) => setDraft((d) => updateStage(d, i, { userId: v }))} />
                  )}
                  <Field
                    label={t('approvalRoutes.howMany.label')}
                    hint={s.kind === 'user' ? t('approvalRoutes.howMany.hintUser') : t('approvalRoutes.howMany.hintRole')}
                    error={fieldErr('howMany')}
                    width="s"
                    mono
                    disabled={lockedFields || s.kind === 'user'}
                  >
                    <input
                      type="number"
                      min={1}
                      max={20}
                      data-testid="approval-route-how-many"
                      value={s.kind === 'user' ? '1' : s.howMany}
                      onChange={(e) => setDraft((d) => updateStage(d, i, { howMany: e.target.value }))}
                    />
                  </Field>
                  <Switch
                    data-testid="approval-route-one-action"
                    label={t('approvalRoutes.oneAction.label')}
                    checked={s.oneAction}
                    disabled={lockedFields}
                    onChange={(v) => setDraft((d) => updateStage(d, i, { oneAction: v }))}
                  />
                  <p className="caption lf-faint">{t('approvalRoutes.oneAction.hint')}</p>
                  <Switch
                    data-testid="approval-route-distinct"
                    label={t('approvalRoutes.distinct.label')}
                    checked={s.distinctFromEarlier}
                    disabled={lockedFields}
                    onChange={(v) => setDraft((d) => updateStage(d, i, { distinctFromEarlier: v }))}
                  />
                  <p className="caption lf-faint">{t('approvalRoutes.distinct.hint')}</p>
                </section>
              ))}
            </div>
          )}
          {draft.enabled && (
            <div className="lf-btn-row">
              <Button
                variant="secondary"
                size="sm"
                type="button"
                data-testid="approval-route-add-stage"
                disabled={lockedFields || stageCount >= MAX_STAGES}
                onClick={() => setDraft((d) => addStage(d))}
              >
                {t('approvalRoutes.addStage')}
              </Button>
            </div>
          )}
          {dirty && (
            <Field label={t('approvalRoutes.reason.label')} hint={t('approvalRoutes.reason.hint')} error={fieldErr('reason')}>
              <textarea
                data-testid="approval-route-reason"
                rows={3}
                maxLength={500}
                value={draft.reason}
                onChange={(e) => patch({ reason: e.target.value })}
              />
            </Field>
          )}
          {banner !== null && (
            <div data-testid="approval-route-save-error">
              <Banner tone="danger">{banner}</Banner>
            </div>
          )}
          {dirty && !readOnly && (
            <>
              <div className="lf-btn-row">
                <Button variant="primary" type="submit" disabled={missing !== null} loading={saving} data-testid="approval-route-save">
                  {t('approvalRoutes.save')}
                </Button>
                <Button variant="secondary" type="button" data-testid="approval-route-cancel" onClick={() => setDraft(draftFromRoute(route))}>
                  {t('approvalRoutes.cancel')}
                </Button>
              </div>
              {missing !== null && <p className="caption lf-faint" data-testid="approval-route-missing">{t(missing)}</p>}
            </>
          )}
        </form>
      </div>
    </>
  )
}
