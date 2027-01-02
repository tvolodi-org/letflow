/** releaseCheckMessages — the words of the release check of the definition editor (T-5459).
 *
 *  The panel that tells the author what the release-time check found wrote its sentences in the code,
 *  so a Russian or a Kazakh screen of the designer showed English. They come from here now, as the rest
 *  of the designer does (`i18n/processDiagramMessages.ts`).
 *
 *  The count of the problems follows the plural rules of its language (`{count, plural, ...}`). The kk
 *  texts are machine drafts until the owner's native check (docs/assets/i18n-gaps.md).
 */
import { useMemo } from 'react'
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { catalogMessage, type CatalogText } from '@/i18n/catalogMessage'

export const RELEASE_CHECK_LOCALES = ['en', 'ru', 'kk'] as const
export type ReleaseCheckLocale = (typeof RELEASE_CHECK_LOCALES)[number]

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'releaseCheck.checking': [
    'Re-checking every rule…',
    'Повторная проверка всех правил…',
    'Барлық ережелер қайта тексерілуде…',
  ],
  'releaseCheck.clean': [
    'All rules passed a fresh check at {time}.',
    'Все правила прошли повторную проверку {time}.',
    'Барлық ережелер {time} қайта тексеруден өтті.',
  ],
  'releaseCheck.blocked': [
    'Release blocked — {count, plural, one {# problem} other {# problems}} found on submission (checked at {time})',
    'Выпуск заблокирован — при отправке найдено {count, plural, one {# проблема} few {# проблемы} many {# проблем} other {# проблемы}} (проверено {time})',
    'Жариялау тоқталды — жіберу кезінде {count, plural, one {# мәселе} other {# мәселе}} табылды (тексерілген уақыты {time})',
  ],
  'releaseCheck.failed': [
    'Release check failed: {message}',
    'Проверка перед выпуском не удалась: {message}',
    'Жариялауды тексеру сәтсіз болды: {message}',
  ],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const releaseCheckMessages: Record<ReleaseCheckLocale, Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}

/** The words of the release check in the language of the screen. */
export function useReleaseCheckText(): CatalogText {
  const locale: UiLocale = useUiLocale()
  return useMemo(() => catalogMessage(locale, releaseCheckMessages[locale]), [locale])
}
