/** CountResultRow — REQ-822 (K7c). One difference of the count result: the line, the asset, the difference in words
 *  with the book and the counted values, the decision and the reason, and the draft document it made.
 *
 *  The decision is a choice only when the difference kind has more than one decision; otherwise it is plain text.
 *  Choosing "No change in the register" asks for a reason, and the decision is saved only with it: the server asks
 *  for a reason with every "no change" decision, also when it is chosen again after another decision was saved.
 *  A line that is not changed is not sent at all and needs no reason.
 *
 *  A line that keeps the proposal stays quiet: no button, no divider, so a count with forty differences stays
 *  readable. The "Save the decision" appears when the choice or the reason was changed. A decision that is not saved
 *  is never lost: the signing stops, the line is marked and says so (the panel holds the mark and scrolls to it). */
import { useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { formatQuantity } from '@/lib/formatQuantity'
import { useNames } from '../assetsNames'
import { assetCountsApi, type CountResultLine, type CountResultSide } from './assetCounts.api'
import { choicesOf, decisionOf, hasChoice, isDraftDecision, needsReason, resultErrorId } from './countResultModel'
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
const DOCUMENT_STATES = ['draft', 'issued', 'posted', 'reversed', 'cancelled', 'discarded']

export function CountResultRow({
  orderId,
  line,
  editable,
  refused,
  blocked,
  signed,
  onDirty,
  onRefused,
}: {
  orderId: string
  line: CountResultLine
  /** The decisions are open while the sheet is signed, nobody has signed the result yet and the caller may sign it. */
  editable: boolean
  /** The line a refusal at signing named. */
  refused?: boolean
  /** The signing stopped here: the decision of the line is changed and not saved. */
  blocked?: boolean
  /** The result is signed: the decisions are decided and the drafts exist. */
  signed?: boolean
  /** Reports that the decision of the line is changed and not saved. */
  onDirty?: (lineNo: number, dirty: boolean) => void
  /** Called when the server refused the decision of this line. */
  onRefused?: () => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { userId } = useAccess()
  const session = useAuth().session
  const stored = decisionOf(line)
  const storedReason = line.reason_text ?? ''
  const [chosen, setChosen] = useState<string>(stored)
  const [reason, setReason] = useState<string>(storedReason)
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
  const wantsReason = needsReason(line, chosen)
  const reasonMissing = wantsReason && reason.trim() === ''
  // The line is changed when the choice or the reason differs from what the server holds.
  const dirty = chosen !== stored || (wantsReason && reason.trim() !== storedReason.trim())
  const tone = TONE[line.difference] ?? { tone: 'neutral' as StatusTone, glyph: 'ring' as const }
  const title = line.name ?? line.description ?? ''
  const state = line.document_state && DOCUMENT_STATES.includes(line.document_state) ? line.document_state : 'draft'
  // A saved line says who decided; the server gives no name for another person, so the line says "Saved".
  const decided = line.decided_by
    ? line.decided_by === userId && session?.display_name
      ? t('assets.result.decision.decidedBy', { who: session.display_name })
      : t('assets.result.decision.saved')
    : null

  // The panel holds the mark of the lines whose decision is not saved.
  useEffect(() => {
    onDirty?.(line.line_no, dirty)
    return () => onDirty?.(line.line_no, false)
  }, [dirty, line.line_no, onDirty])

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
    <li
      className="lf-countline"
      data-marked={refused ? 'refused' : blocked ? 'unsaved' : undefined}
      data-testid={`result-line-${line.line_no}`}
    >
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
        <div className="lf-error" data-testid={`result-line-error-${line.line_no}`}>
          {t(resultErrorId(write.error, 'assets.result.reason.writeFailed'))}
        </div>
      )}
      {blocked && (
        <div className="lf-error" data-testid={`result-line-unsaved-${line.line_no}`}>
          {t('assets.result.decision.unsaved')}
        </div>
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
          {/* The action of a line that keeps the proposal would be a divider in every line of the count: it is
              shown only when the choice or the reason was changed. */}
          {dirty && (
            <div className="lf-form__actions">
              <Button
                variant="secondary"
                size="sm"
                loading={write.isPending}
                onClick={() => void save()}
                data-testid={`result-save-${line.line_no}`}
              >
                {t('assets.result.decision.save')}
              </Button>
              <span className="lf-hint">
                {t('assets.result.decision.proposed', { decision: t(`assets.result.decision.${line.proposed_decision}`) })}
              </span>
            </div>
          )}
        </div>
      ) : (
        <div data-testid={`result-decision-${line.line_no}`}>
          <div>{t('assets.result.decision.value', { decision: t(`assets.result.decision.${stored}`) })}</div>
          {line.reason_text && <div className="lf-hint">{`${t('assets.result.decision.reason')}: ${line.reason_text}`}</div>}
        </div>
      )}
      {decided && (
        <div className="lf-hint" data-testid={`result-decided-${line.line_no}`}>{decided}</div>
      )}
      {/* A line whose decision makes a document shows its link; the server gives none for a line, the line says so. */}
      {(signed || !!line.document_id) && isDraftDecision(stored) && (
        <div className="lf-hint" data-testid={`result-document-${line.line_no}`}>
          {line.document_id ? (
            <Link to={`/admin/assets/documents/${line.document_id}`}>
              {t('assets.result.document.link', {
                kind: t(`assets.result.decision.${line.document_kind ?? stored}`),
                state: t(`assets.result.document.state.${state}`),
              })}
            </Link>
          ) : (
            t('assets.result.document.none')
          )}
        </div>
      )}
    </li>
  )
}
