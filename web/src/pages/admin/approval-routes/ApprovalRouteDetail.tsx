/** ApprovalRouteDetail — BP-PLATFORM-39 part C. The detail panel of one module's approval route: facts and the form
 *  (route switch, who, how many, one-action switch, required reason, Save / Cancel). No modal (design-system rule 2a).
 *  The page keys this component by module + stored value, so a refetch resets the draft. */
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
  buildBody,
  draftFromRoute,
  isDirty,
  missingKey,
  moduleName,
  routeSummary,
  stageRole,
  type RouteDraft,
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
  initialDraft?: Partial<RouteDraft>
  /** Harness only: submit the initial draft once, one frame after mount. */
  submitOnMount?: boolean
}

export function ApprovalRouteDetail({ route, locale, saving, error, onSave, onClose, onDirtyChange, initialDraft, submitOnMount }: Props) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const [draft, setDraft] = useState<RouteDraft>({ ...draftFromRoute(route), ...initialDraft })
  const patch = (p: Partial<RouteDraft>) => setDraft((d) => ({ ...d, ...p }))

  const multi = route.stages.length > 1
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
    onSave(buildBody(draft, route))
  }

  useEffect(() => {
    if (!submitOnMount) return
    const frame = requestAnimationFrame(() => {
      const d = { ...draftFromRoute(route), ...initialDraft }
      if (missingKey(d) === null) onSave(buildBody(d, route))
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
  // A route of several stages is edited elsewhere: here only the switch (to clear it) is live.
  const lockedFields = frozen || multi || !draft.enabled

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

        {multi && (
          <>
            <Banner tone="warning">
              <span data-testid="approval-route-multi">{t('approvalRoutes.multi', { n: route.stages.length })}</span>
            </Banner>
            <ul className="caption" data-testid="approval-route-stages">
              {route.stages.map((s, i) => (
                <li key={i}>
                  {t('approvalRoutes.stage', {
                    k: i + 1,
                    who: stageRole(s) !== null ? t('approvalRoutes.summary.role', { role: stageRole(s) as string, n: s.how_many }) : t('approvalRoutes.summary.user'),
                  })}
                </li>
              ))}
            </ul>
          </>
        )}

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
            onChange={(v) => patch({ enabled: v })}
          />
          {!draft.enabled && route.stages.length === 0 && (
            <Banner tone="info">
              <span data-testid="approval-route-none">{t('approvalRoutes.none')}</span>
            </Banner>
          )}
          {draft.enabled && (
            <>
              <Select
                label={t('approvalRoutes.kind.label')}
                width="m"
                value={draft.kind}
                disabled={lockedFields}
                onChange={(v) => patch({ kind: v === 'user' ? 'user' : 'role', howMany: v === 'user' ? '1' : draft.howMany })}
                options={[
                  { value: 'role', label: t('approvalRoutes.kind.role') },
                  { value: 'user', label: t('approvalRoutes.kind.user') },
                ]}
              />
              {draft.kind === 'role' ? (
                <RolePicker value={draft.role} disabled={lockedFields} error={fieldErr('role')} onChange={(v) => patch({ role: v })} />
              ) : (
                <PersonPicker userId={draft.userId} disabled={lockedFields} error={fieldErr('user')} onChange={(v) => patch({ userId: v })} />
              )}
              <Field
                label={t('approvalRoutes.howMany.label')}
                hint={draft.kind === 'user' ? t('approvalRoutes.howMany.hintUser') : t('approvalRoutes.howMany.hintRole')}
                error={fieldErr('howMany')}
                width="s"
                mono
                disabled={lockedFields || draft.kind === 'user'}
              >
                <input
                  type="number"
                  min={1}
                  max={20}
                  data-testid="approval-route-how-many"
                  value={draft.kind === 'user' ? '1' : draft.howMany}
                  onChange={(e) => patch({ howMany: e.target.value })}
                />
              </Field>
              <Switch
                data-testid="approval-route-one-action"
                label={t('approvalRoutes.oneAction.label')}
                checked={draft.oneAction}
                disabled={lockedFields}
                onChange={(v) => patch({ oneAction: v })}
              />
              <p className="caption lf-faint">{t('approvalRoutes.oneAction.hint')}</p>
            </>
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
