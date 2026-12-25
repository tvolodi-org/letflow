/** publicPagesMessages — the words of the Not-found page, the OIDC callback page and the
 *  public certificate check page (GUI audit F31, wave 1 part 4). Read with `usePublicPageText`,
 *  which follows the UI locale. The kk texts are machine drafts for the native check. */
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { UiLocale } from '@/i18n/uiLocaleStore'

export const publicPagesMessages: Record<UiLocale, Record<string, string>> = {
  en: {
    'notFound.title': 'Page not found',
    'notFound.body': 'The page you requested does not exist or requires a module that is not installed.',
    'oidc.completing': 'Completing sign-in...',
    'verify.checking': 'Checking certificate…',
    'verify.invalid.title': 'Certificate not valid',
    'verify.invalid.body': 'This certificate could not be verified.',
    'verify.valid.title': 'Certificate valid',
    'verify.candidate': 'Candidate',
    'verify.exam': 'Exam',
    'verify.score': 'Score',
    'verify.issuedOn': 'Issued on',
  },
  ru: {
    'notFound.title': 'Страница не найдена',
    'notFound.body': 'Запрошенная страница не существует или требует модуль, который не установлен.',
    'oidc.completing': 'Завершаем вход...',
    'verify.checking': 'Проверяем сертификат…',
    'verify.invalid.title': 'Сертификат недействителен',
    'verify.invalid.body': 'Не удалось подтвердить этот сертификат.',
    'verify.valid.title': 'Сертификат действителен',
    'verify.candidate': 'Кандидат',
    'verify.exam': 'Экзамен',
    'verify.score': 'Результат',
    'verify.issuedOn': 'Дата выдачи',
  },
  kk: {
    'notFound.title': 'Бет табылмады',
    'notFound.body': 'Сұралған бет жоқ немесе орнатылмаған модульді қажет етеді.',
    'oidc.completing': 'Кіру аяқталуда...',
    'verify.checking': 'Сертификат тексерілуде…',
    'verify.invalid.title': 'Сертификат жарамсыз',
    'verify.invalid.body': 'Бұл сертификатты растау мүмкін болмады.',
    'verify.valid.title': 'Сертификат жарамды',
    'verify.candidate': 'Үміткер',
    'verify.exam': 'Емтихан',
    'verify.score': 'Нәтиже',
    'verify.issuedOn': 'Берілген күні',
  },
}

export function usePublicPageText(): (id: string) => string {
  const locale = useUiLocale()
  return (id) => publicPagesMessages[locale][id] ?? publicPagesMessages.en[id] ?? id
}
