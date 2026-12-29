/** HrSignerField — the Signer of one HR document (T-5366, design T-5361 part a, screen 2): the contract,
 *  the order and the dismissal notice.
 *
 *  While the document is not approved the field follows the company's Signers list: the server answers
 *  the signers of the employee's company for the date and the default of them (the creator of the
 *  document when they are on the list, else the main signer). An EMPTY value means "follow the list"
 *  and is sent as empty; the field shows the default then. An approved document shows the values the
 *  approval stored on it (`stored`), never the list of today. A draft whose saved values a save keeps
 *  (`stored`, the contract register row) shows those. A posted row or an approved document that stores
 *  no signer prints the main signer of the date, and the hint names that person (`byDate`).
 *
 *  A CHOSEN signer is never exchanged: a period that does not cover the date of the document keeps the
 *  person, and the warning says so. It does not block.
 *
 *  An expired power of attorney stays selectable: the warning stands under the field and never blocks.
 *  A company without a signer says so and links to the screen of the company; saving stays possible. */
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { formatDate } from '@/i18n/format'
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { hrApi, type HrSignerSnapshot } from './hr.api'
import { useHrQueryKeys } from './hrQueryKeys'

/** The screen of the legal companies: its record carries the tab Signers. */
const COMPANIES_PATH = '/admin/org/legal-entities'

/** The day a power of attorney ran out, when it ran out before the date of the document; else null. */
export function expiredSince(
  signer: { basis?: string; valid_to?: string | null } | null | undefined,
  date: string,
): string | null {
  const to = signer?.basis === 'power_of_attorney' ? signer.valid_to : null
  return to && date && to < date ? to : null
}

/** True when the signer's period does not cover the date of the document (ended, or not begun). */
export function outOfPeriod(
  signer: { valid_from?: string; valid_to?: string | null } | null | undefined,
  date: string,
): boolean {
  if (!signer || !date) return false
  return Boolean((signer.valid_from && signer.valid_from > date) || (signer.valid_to && signer.valid_to < date))
}

/** The sentence a print of the contract or the notice shows for the server's warning header
 *  (`period;expired=2026-02-01`). */
export function signerPrintNotice(
  header: string,
  t: (id: string, values?: Record<string, string>) => string,
  locale: string,
): string | null {
  const parts = header.split(';')
  const lines: string[] = []
  if (parts.includes('period')) lines.push(t('hr.signer.periodPrint'))
  const expired = parts.find((p) => p.startsWith('expired='))?.slice('expired='.length)
  // the second sentence does not say "check the printed document" again
  const key = lines.length > 0 ? 'hr.signer.expired' : 'hr.signer.expiredPrint'
  if (expired) lines.push(t(key, { date: formatDate(expired, undefined, locale as UiLocale) }))
  return lines.length > 0 ? lines.join(' ') : null
}

/** The signers a document of this card and date may name; the field and the page share the answer. */
export function useSignerChoices(cardId: string, date: string, author: string | undefined, enabled: boolean) {
  const keys = useHrQueryKeys()
  return useQuery({
    queryKey: keys.signerChoices(cardId, date, author ?? '-'),
    queryFn: () => hrApi.signerChoices(cardId, date, author),
    enabled: enabled && cardId !== '' && date !== '',
    retry: false,
  })
}

/** True when the list has answered and `signerId` is no period of it: a signer of another company,
 *  left over after the employees changed. It is not sent; the server refuses it. */
export function isForeignSigner(
  signerId: string,
  choices: { items: { record_id: string }[]; others?: { record_id: string }[] } | undefined,
): boolean {
  if (!signerId || !choices) return false
  return ![...choices.items, ...(choices.others ?? [])].some((s) => s.record_id === signerId)
}

export interface HrSignerFieldProps {
  /** The employee card of the document: its company names the signers. Empty while none is chosen. */
  cardId: string
  /** The date of the document. */
  date: string
  /** The creator an existing document holds, `''` when it holds none; left out for a new document. */
  author?: string
  /** The chosen signer period; empty follows the list. */
  value: string
  onChange: (signerId: string) => void
  /** The list is shown but the choice cannot be changed. */
  disabled?: boolean
  /** The document is approved: the field shows `stored` as it is, never the list of today. */
  approved?: boolean
  /** The values stored on the document; for a draft only those a save keeps. */
  stored?: HrSignerSnapshot | null
  /** A posted row stores no signer: it prints the main signer of the date until one is chosen. */
  byDate?: boolean
  /** The name of the stored signer, shown when the list cannot be read. */
  storedName?: string
}

export function HrSignerField({ cardId, date, author, value, onChange, disabled, approved, stored, byDate, storedName }: HrSignerFieldProps) {
  const intl = useIntl()
  const locale = useUiLocale()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)

  // An approved document without stored values prints by date: the list names who that is.
  const byDateApproved = Boolean(approved && !stored)
  const enabled = (!approved || byDateApproved) && cardId !== '' && date !== ''
  const choices = useSignerChoices(cardId, date, author, enabled)

  const kept = !approved && stored?.signer_id ? stored : null

  const basisWords = (basis?: string): string =>
    basis ? t(`hr.signers.basis.${basis}`) : t('hr.signers.basis.none')
  const positionOf = (s: { title?: string; title_kk?: string }): string =>
    (locale === 'kk' ? s.title_kk : '') || s.title || ''

  const warnings = (signer: { basis?: string; valid_from?: string; valid_to?: string | null } | null | undefined) => {
    const since = expiredSince(signer, date)
    if (!outOfPeriod(signer, date) && !since) return null
    return (
      <Banner tone="warning">
        {outOfPeriod(signer, date) && <span data-testid="hr-signer-period">{t('hr.signer.period')} </span>}
        {since && (
          <span data-testid="hr-signer-expired">
            {t('hr.signer.expired', { date: formatDate(since, undefined, locale) })}
          </span>
        )}
      </Banner>
    )
  }

  const items = choices.data?.items ?? []
  const others = choices.data?.others ?? []
  const listed = [...items, ...others]

  const noSigner = (
    <p className="lf-hint" data-testid="hr-signer-none">
      {t('hr.signer.none')} <Link to={COMPANIES_PATH}>{t('hr.signer.noneLink')}</Link>
    </p>
  )

  /** Who a document without a stored signer prints: the main signer of its date. */
  const byDateHint = () => {
    const main = listed.find((s) => s.record_id === choices.data?.main_id)
    // nothing is said before the list answers; a list that cannot be read names nobody
    if (enabled && !choices.data && !choices.isError) return null
    if (choices.data && !main) return noSigner
    return (
      <p className="lf-hint" data-testid="hr-signer-by-date">
        {main ? t('hr.signer.byDateName', { name: main.name }) : t('hr.signer.byDate')}
      </p>
    )
  }

  // An approved document: what the approval stored, or the line that names who signs by date.
  if (approved) {
    if (!stored) return <div data-testid="hr-signer-stored">{byDateHint()}</div>
    const line = stored.none
      ? t('hr.signer.storedNone')
      : t('hr.signer.stored', {
          name: stored.name ?? '',
          title: positionOf(stored),
          basis: basisWords(stored.basis),
        })
    return (
      <div data-testid="hr-signer-stored">
        <p className="lf-hint">
          {t('hr.signer.field')}: {line}
        </p>
        {warnings(stored)}
      </div>
    )
  }

  if (byDate && disabled) return <div data-testid="hr-signer-stored">{byDateHint()}</div>

  if (!enabled) return <p className="lf-hint">{t('hr.signer.needEmployee')}</p>

  if (choices.isError) {
    // A stored signer is shown by name: a list that cannot be read is no error of the document.
    const name = kept?.name ?? storedName
    if (name) {
      return (
        <p className="lf-hint" data-testid="hr-signer-stored">
          {t('hr.signer.field')}: {name}
        </p>
      )
    }
    return (
      <Banner
        tone="danger"
        action={
          <Button variant="secondary" size="sm" onClick={() => void choices.refetch()}>
            {t('hr.signer.retry')}
          </Button>
        }
      >
        {t('hr.signer.loadError')}
      </Banner>
    )
  }

  // A chosen value that is no period of this company any more shows the default, as the server does.
  const picked = listed.find((s) => s.record_id === value)
  const current = kept?.signer_id ?? (choices.data && !picked ? '' : value)
  const shown = current || (byDate ? '' : (choices.data?.default_id ?? ''))
  const chosen = listed.find((s) => s.record_id === shown)
  // The kept signer is shown with the stored words, which are the words the print gives.
  const options = [
    ...items.filter((s) => s.record_id !== kept?.signer_id),
    ...others.filter((s) => s.record_id === shown && s.record_id !== kept?.signer_id),
    ...(kept ? [{ ...kept, record_id: kept.signer_id as string }] : []),
  ]
  const none = choices.data !== undefined && items.length === 0 && shown === ''

  return (
    <QueryStateBoundary state={choices.isLoading ? 'loading' : 'success'} onRetry={() => void choices.refetch()}>
      <div className="lf-form" data-testid="hr-signer-field">
        <Select
          label={t('hr.signer.field')}
          name="hr-signer"
          width="l"
          value={shown}
          placeholder={shown === '' && !none ? t('hr.signer.choose') : undefined}
          options={options.map((s) => ({
            value: s.record_id,
            label: [s.name, positionOf(s), basisWords(s.basis)].filter(Boolean).join(', '),
          }))}
          onChange={onChange}
          disabled={disabled}
        />
        {byDate && shown === '' && byDateHint()}
        {!byDate && none && noSigner}
        {warnings(kept ?? chosen)}
      </div>
    </QueryStateBoundary>
  )
}
