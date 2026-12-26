/** Texts of the help components (HelpTrigger, HelpPanel, StalenessBadge), per UI language (T-5196, GUI audit F31).
 *  Local on purpose: the components have no IntlProvider (same shape as pages/admin/groupsMessages.ts). The kk texts
 *  are machine drafts until the owner's native check. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface HelpMessages {
  help: string
  closeHelp: string
  outdated: string
  /** {date} is the formatted date of the last review. */
  lastReviewed: string
  notReviewed: string
}

export const helpMessages: Record<UiLocale, HelpMessages> = {
  en: {
    help: 'Help',
    closeHelp: 'Close help',
    outdated: 'This help content may be outdated',
    lastReviewed: 'Last reviewed {date}',
    notReviewed: 'Not yet reviewed',
  },
  ru: {
    help: 'Справка',
    closeHelp: 'Закрыть справку',
    outdated: 'Эта справка может быть устаревшей',
    lastReviewed: 'Проверено: {date}',
    notReviewed: 'Ещё не проверено',
  },
  kk: {
    help: 'Анықтама',
    closeHelp: 'Анықтаманы жабу',
    outdated: 'Бұл анықтама ескірген болуы мүмкін',
    lastReviewed: 'Соңғы тексеру: {date}',
    notReviewed: 'Әлі тексерілмеген',
  },
}
