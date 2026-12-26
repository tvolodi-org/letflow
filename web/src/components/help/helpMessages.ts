/** Texts of the staleness badge of the help components, per UI language (T-5196, GUI audit F31). The help button and
 *  the close-help label are glossary rows (`common.help`, `help.closeHelp`). The kk texts are machine drafts until the
 *  owner's native check (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface HelpMessages {
  outdated: string
  /** {date} is the formatted date of the last review. */
  lastReviewed: string
  notReviewed: string
}

export const helpMessages: Record<UiLocale, HelpMessages> = {
  en: {
    outdated: 'This help content may be outdated',
    lastReviewed: 'Last reviewed {date}',
    notReviewed: 'Not yet reviewed',
  },
  ru: {
    outdated: 'Эта справка может быть устаревшей',
    lastReviewed: 'Проверено: {date}',
    notReviewed: 'Ещё не проверено',
  },
  kk: {
    outdated: 'Бұл анықтама ескірген болуы мүмкін',
    lastReviewed: 'Соңғы тексеру: {date}',
    notReviewed: 'Әлі тексерілмеген',
  },
}
