/** CountResultRow — REQ-822 (K7c). One difference of the count result: the line, the asset, the difference in words
 *  with the book and the counted values, the decision and the reason, and the draft document it made.
 *
 *  The decision is a choice only when the difference kind has more than one decision; otherwise it is plain text.
 *  Choosing "No change in the register" instead of the proposed decision asks for a reason, and the decision is saved
 *  only with it. A line whose proposal is already "no change" needs no reason. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { formatQuantity } from '@/lib/formatQuantity'
import { useNames } from '../assetsNames'
import { assetCountsApi, type CountResultLine, type CountResultSide } from './assetCounts.api'
import { choicesOf, decisionOf, hasChoice, needsReason, resultErrorId } from './countResultModel'
import { useAssetCountsWrite } from './useAssetCountsWrite'

/** The tone of the difference: a shortage is a loss, a surplus a gain, a mismatch a move. */
const TONE: Record<string, { tone: StatusTone; glyph: 'dot' | 'triangle' | 'ring' }> = {
  shortage: { tone: 'danger', glyph: 'triangle' },
  location_mismatch: { tone: 'warning', glyph: 'ring' },
  responsible_mismatch: { tone: 'warning', glyph: 'ring' },
  surplus_registered_elsewhere: { tone: 'success', glyph: 'dot' },
  surplus_unregistered: { tone: 'success', glyph: 'dot' },
  surplus_no_card: { tone: 'neutral', glyph: 'ring' },
  condition: { tone: 'warning', glyph: 'ring' },
}

/** The states of a draft document the server names; anything else is shown as a draft. */
const DOCUMENT_STATES = ['draft', 'issued', 'posted', 'cancelled', 'discarded']

export function CountResultRow({
  orderId,
  line,
  editable,
  refused,
  onRefused,
}: {
  orderId: string
  line: CountResultLine
  /** The decisions are open while the sheet is signed and nobody has signed the result yet. */
  editable: boolean
  /** The line a refusal at signing named. */
  refused?: boolean
  /** Called when the server refused the decision of this line. */
  onRefused?: () => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const stored = decisionOf(line)
  const [chosen, setChosen] = useState<string>(stored)
  const [reason, setReason] = useState<string>(line.reason_text ?? '')
  const [tried, setTried] = useState(false)
  const write = useAssetCountsWrite((body: { decision: string; reason_text?: string }) =>
    assetCountsApi.decide(orderId, line.line_no, body),
  )
  const ids = (values: (string | null | undefined)[]) => values.filter((v): v is string => !!v)
  const name = useNames([
    {
      location_node: ids([line.from?.location_id, line.to?.location_id]),
      org_employee: ids([
        line.from?.material_responsible_id,
        line.to?.material_responsible_id,
        line.from?.actual_user_id,
        line.to?.actual_user_id,
      ]),
    },
  ])
  const choices = choicesOf(line)
  const dirty = chosen !== stored
  const wantsReason = needsReason(line, chosen)
  const reasonMissing = wantsReason && reason.trim() === ''
  const tone = TONE[line.difference] ?? { tone: 'neutral' as StatusTone, glyph: 'ring' as const }
  const title = line.name ?? line.description ?? ''
  const state = line.document_state && DOCUMENT_STATES.includes(line.document_state) ? line.document_state : 'draft'

  async function save() {
    if (wantsReason && reason.trim() === '') {
      setTried(true)
      return
    }
    const body = wantsReason ? { decision: chosen, reason_text: reason } : { decision: chosen }
    const res = await write.submit(body)
    if (!res.ok) onRefused?.()
  }

  const side = (label: string, value: CountResultSide | null) => {
    if (!value) return ''
    const parts = [
      value.location_id ? name('location_node', value.location_id) : '',
      value.material_responsible_id ? name('org_employee', value.material_responsible_id) : '',
      value.actual_user_id ? name('org_employee', value.actual_user_id) : '',
    ].filter(Boolean)
    return parts.length === 0 ? '' : t(label, { value: parts.join(' · ') })
  }

  return (
    <li className="lf-countline" data-marked={refused ? 'refused' : undefined} data-testid={`result-line-${line.line_no}`}>
      <div className="lf-countline__head">
        <span className="lf-hint mono">{t('assets.result.line.no', { line: line.line_no })}</span>
        <strong>{title}</strong>
        {line.inventory_number && <span className="mono">{line.inventory_number}</span>}
        <StatusPill tone={tone.tone} glyph={tone.glyph}>{t(`assets.result.difference.${line.difference}`)}</StatusPill>
      </div>
      <div className="lf-hint">
        {[
          line.book_quantity !== null ? t('assets.result.line.book', { quantity: formatQuantity(line.book_quantity) }) : '',
          line.counted_quantity !== null ? t('assets.result.line.found', { quantity: formatQuantity(line.counted_quantity) }) : '',
          side('assets.result.line.from', line.from),
          side('assets.result.line.to', line.to),
        ]
          .filter(Boolean)
          .join(' · ')}
      </div>
      {write.error !== null && (
        <div className="lf-error" data-testid={`result-line-error-${line.line_no}`}>{t(resultErrorId(write.error))}</div>
      )}
      {editable && hasChoice(line) ? (
        <div className="lf-form" data-testid={`result-decision-${line.line_no}`}>
          <Select
            label={t('assets.result.decision.label')}
            value={chosen}
            onChange={(v) => {
              setChosen(v)
              setTried(false)
            }}
            disabled={write.isPending}
            options={choices.map((c) => ({ value: c, label: t(`assets.result.decision.${c}`) }))}
            data-testid={`result-choice-${line.line_no}`}
            selectTestId={`result-choice-select-${line.line_no}`}
          />
          {wantsReason && (
            <Field
              label={t('assets.result.decision.reason')}
              hint={t('assets.result.decision.reasonHint')}
              error={tried && reasonMissing ? t('assets.result.decision.needReason') : undefined}
            >
              <input
                value={reason}
                maxLength={500}
                disabled={write.isPending}
                onChange={(e) => setReason(e.target.value)}
                data-testid={`result-reason-${line.line_no}`}
              />
            </Field>
          )}
          <div className="lf-form__actions">
            <Button
              variant="secondary"
              size="sm"
              disabled={!dirty || write.isPending}
              loading={write.isPending}
              onClick={() => void save()}
              data-testid={`result-save-${line.line_no}`}
            >
              {t('assets.result.decision.save')}
            </Button>
            {!dirty && <span className="lf-hint">{t('assets.result.decision.keep')}</span>}
          </div>
        </div>
      ) : (
        <div data-testid={`result-decision-${line.line_no}`}>
          <div>
            {line.decision !== line.proposed_decision
              ? t('assets.result.decision.chosen', { decision: t(`assets.result.decision.${stored}`) })
              : t('assets.result.decision.proposed', { decision: t(`assets.result.decision.${stored}`) })}
          </div>
          {line.decision !== line.proposed_decision && (
            <div className="lf-hint">{t('assets.result.decision.proposed', { decision: t(`assets.result.decision.${line.proposed_decision}`) })}</div>
          )}
          {line.reason_text && <div className="lf-hint">{`${t('assets.result.decision.reason')}: ${line.reason_text}`}</div>}
        </div>
      )}
      {line.document_id && (
        <div className="lf-hint" data-testid={`result-document-${line.line_no}`}>
          <Link to={`/admin/assets/documents/${line.document_id}`}>{t('assets.result.document.title')}</Link>
          {' · '}
          {t('assets.result.document.state', { state: t(`assets.result.document.state.${state}`) })}
        </div>
      )}
    </li>
  )
}
