/** HrDeductionsForm — the tax-deduction statement of a card (HR slice H3, build row B9; BP-HR-33;
 *  design `docs/bp/hr/h3-hiring.md` sections 3 and 7).
 *
 *  The statement is the nine ticks of the Ministry form and the date of the statement. They are stored on the
 *  card (`Letflow.Modules.Hr.Cards.set_deductions/4`): the body of the write IS the statement, and the change
 *  log of the card names every tick the officer changed.
 *
 *  The form is on the CARD (the data lives there and the officer writes the statement any time) and in the
 *  PANEL of the hiring at its step 4 (the forms of the steps live in the panel of the hiring, the owner rule
 *  of 15 Dec 2026). The panel's form completes the step after the write; the card's form only writes the
 *  statement.
 *
 *  The people of the fixtures are invented (D-261). */
import { useEffect, useState } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DateField } from '@/components/ui/DateField'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useToast } from '@/hooks/useToast'
import { hrApi } from './hr.api'

/** The nine lines of the statement (the form of the Ministry: annex 1 of the order No. 102). */
export const DEDUCTION_LINES = 9

/** The card fields the statement is made of: the nine ticks and the date. */
export const DEDUCTION_FIELDS = [
  'tax_deduction_1',
  'tax_deduction_2',
  'tax_deduction_3',
  'tax_deduction_4',
  'tax_deduction_5',
  'tax_deduction_6',
  'tax_deduction_7',
  'tax_deduction_8',
  'tax_deduction_9',
  'tax_deduction_statement_date',
]

/** The tick of a card field: a card that does not carry the field carries an unticked box. */
export function deductionTick(card: Record<string, unknown> | undefined, index: number): boolean {
  return card?.[`tax_deduction_${index}`] === true
}

/** The date of the statement of a card: an empty string when the card carries none. */
export function deductionDate(card: Record<string, unknown> | undefined): string {
  const value = card?.['tax_deduction_statement_date']
  return typeof value === 'string' ? value : ''
}

function statementOf(card: Record<string, unknown> | undefined): { ticks: boolean[]; date: string } {
  return {
    ticks: Array.from({ length: DEDUCTION_LINES }, (_, index) => deductionTick(card, index + 1)),
    date: deductionDate(card),
  }
}

/** True once a read of the card made by THIS mount has succeeded. The statement is written whole (all nine
 *  ticks), so a form filled from a cached card could erase a stored one: the form is shown only after it. It
 *  stays true afterwards, so a later failed refetch does not drop what the officer is typing. */
export function useFreshCardRead(query: { isFetchedAfterMount: boolean; isSuccess: boolean }): boolean {
  const [fresh, setFresh] = useState(false)
  const now = query.isFetchedAfterMount && query.isSuccess
  if (now && !fresh) setFresh(true)
  return fresh || now
}

export default function HrDeductionsForm({
  cardId,
  hiringId,
  card,
  title,
  onSaved,
  onDirtyChange,
}: {
  /** The card the statement belongs to. */
  cardId: string
  /** The hiring whose step 4 is completed after the write; empty when the form only writes the statement. */
  hiringId?: string
  /** The stored statement of the card: the ticks and the date the form opens with. */
  card?: Record<string, unknown> | undefined
  /** The heading of the form; empty when the screen around it already names the statement (the card). */
  title?: string
  onSaved?: () => void
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const keys = useTenantScopedQueryKeys()
  const toast = useToast()

  /** The statement the form was filled with. A newer card (a refetch) re-fills a form the officer has not
   *  touched; a touched one keeps what was typed. */
  const [seed, setSeed] = useState(() => statementOf(card))
  const [seenCard, setSeenCard] = useState(card)
  const [ticks, setTicks] = useState<boolean[]>(seed.ticks)
  const [date, setDate] = useState(seed.date)
  const [dateError, setDateError] = useState<string | null>(null)
  const [formError, setFormError] = useState<string | null>(null)

  /** What the officer has typed and not sent: the pane of the list keeps the Escape key while it does. */
  const dirty = date !== seed.date || ticks.some((value, index) => value !== seed.ticks[index])
  if (card !== seenCard) {
    setSeenCard(card)
    if (!dirty) {
      const next = statementOf(card)
      setSeed(next)
      setTicks(next.ticks)
      setDate(next.date)
    }
  }
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  const save = useMutation({
    mutationFn: async () => {
      const attrs: Record<string, unknown> = { tax_deduction_statement_date: date }
      ticks.forEach((value, index) => {
        attrs[`tax_deduction_${index + 1}`] = value
      })
      await hrApi.setDeductions(cardId, attrs)
      // The evidence of the step is the date of the statement on the card: the step is completed after it.
      if (hiringId) await hrApi.completeHiringStep(hiringId, 'deductions', {})
    },
    onSuccess: () => {
      // What was sent is what the card carries now.
      setSeed({ ticks, date })
      // The toast of the card says only that the ticks are saved; the toast of the hiring also says that
      // the step is done (the panel completes the step after the write).
      toast.success(t(hiringId ? 'hr.hiring.deductions.saved' : 'hr.hiring.deductions.savedCard'))
      void queryClient.invalidateQueries({ queryKey: keys.hr.all() })
      onSaved?.()
    },
    onError: (err: unknown) => setFormError(t(refusalId(err))),
  })

  const submit = (): void => {
    if (date.trim() === '') {
      setDateError(t('hr.hiring.deductions.dateRequired'))
      return
    }
    setDateError(null)
    setFormError(null)
    save.mutate()
  }

  return (
    <FormSection title={title}>
      <FormRow>
        <DateField
          label={t('hr.hiring.deductions.date')}
          value={date}
          onChange={setDate}
          error={dateError ?? undefined}
        />
      </FormRow>
      {/* What the nine lines are: the kinds of tax deduction of the annex of the order (the wording of
          each kind is the owner's form; the print form of the statement carries the same nine lines). */}
      <p className="lf-hint" data-testid="hr-hiring-deductions-source">
        {t('hr.hiring.deductions.source')}
      </p>
      <FormRow>
        {ticks.map((value, index) => (
          <Checkbox
            key={`hr-hiring-deduction-${index + 1}`}
            name={`hr-hiring-deduction-${index + 1}`}
            label={t(`hr.hiring.deductions.line${index + 1}`)}
            checked={value}
            onChange={checked => setTicks(previous => previous.map((old, i) => (i === index ? checked : old)))}
            data-testid={`hr-hiring-deduction-${index + 1}`}
          />
        ))}
      </FormRow>
      {formError && <Banner tone="danger">{formError}</Banner>}
      <div className="lf-btn-row">
        <Button
          variant="primary"
          onClick={submit}
          loading={save.isPending}
          data-testid="hr-hiring-deductions-submit"
        >
          {t(hiringId ? 'hr.hiring.deductions.submit' : 'hr.hiring.deductions.save')}
        </Button>
      </div>
    </FormSection>
  )
}

/** The refusal the server names in the problem detail; the code is its own word. */
function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: string } } | null | undefined
  if (e?.status === 403) return 'hr.hiring.refusal.failed'
  const detail = e?.details?.detail
  const known = ['field_invalid', 'field_not_allowed', 'card_read_only']
  if (detail && known.includes(detail)) return `hr.hiring.refusal.${detail}`
  return 'hr.hiring.refusal.failed'
}
