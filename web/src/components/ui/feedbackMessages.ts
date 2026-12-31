/** Texts of the shared refusal and failed-save surfaces (PermissionDenied, StaleVersionError,
 *  RateLimitBackpressure, the ConflictResolver, the fallback surface of the query boundary,
 *  saveErrorText), en/ru/kk. The kk texts are machine drafts until the owner's
 *  native check (docs/assets/i18n-gaps.md). Server wording and codes never reach these texts. */
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { useUiLocale } from '@/i18n/uiLocaleStore'

export interface FeedbackMessages {
  permissionDenied: string
  /** The title of the no-access surface (the shared EmptyState). */
  permissionDeniedTitle: string
  goToExams: string
  myTasks: string
  staleTitle: string
  staleHint: string
  rateLimit: string
  /** {surface} is the name of the area being loaded. */
  rateLimitSurface: string
  /** {n} is the number of seconds. */
  retryIn: string
  retrying: string
  retryNow: string
  saveInvalid: string
  saveForbidden: string
  saveNotFound: string
  saveConflict: string
  /** {n} is the number of seconds. */
  saveRateLimit: string
  saveRateLimitNoWait: string
  saveFailed: string
  // T-5194: the shared conflict resolver (the modal of a 409 write conflict).
  conflictTitle: string
  conflictVersionStale: string
  conflictHint: string
  conflictRefetch: string
  conflictMerge: string
  conflictMergeUnavailable: string
  conflictAbandon: string
  conflictPickSide: string
  conflictSide: string
  conflictRemote: string
  conflictLocal: string
  conflictSaveMerged: string
  conflictAbandonTitle: string
  conflictAbandonBody: string
  conflictAbandonConfirm: string
  conflictKeepDraft: string
  /** The fallback surface of the query boundary: no conflict callbacks are wired. */
  staleUpdateHint: string
}

export const feedbackMessages: Record<UiLocale, FeedbackMessages> = {
  en: {
    permissionDenied: 'You do not have access to this area. Contact your company administrator.',
    permissionDeniedTitle: 'No access',
    goToExams: 'Go to Exams',
    myTasks: 'My Tasks',
    staleTitle: 'This record has been updated by another user since you started editing.',
    staleHint: 'Choose how to resolve the conflict.',
    rateLimit: 'Rate limit reached.',
    rateLimitSurface: 'Rate limit reached while loading {surface}.',
    retryIn: 'Retry in {n}s',
    retrying: 'Retrying…',
    retryNow: 'Retry now',
    saveInvalid: 'Could not save: please check the fields and try again.',
    saveForbidden: 'You are not allowed to do this. Contact your administrator.',
    saveNotFound: 'This record no longer exists. Reload the page.',
    saveConflict: 'Someone changed this record in the meantime. Reload the page and try again.',
    saveRateLimit: 'Too many requests. Wait {n} s and try again.',
    saveRateLimitNoWait: 'Too many requests. Try again in a minute.',
    saveFailed: 'Could not save. Try again; if it keeps failing, contact your administrator.',
    conflictTitle: 'This record was updated by another user',
    conflictVersionStale: 'Server version is older than local — Discard mine recommended.',
    conflictHint: 'Choose how to resolve the conflict:',
    conflictRefetch: 'Refetch latest',
    conflictMerge: 'Merge manually',
    conflictMergeUnavailable:
      'The server did not include a version stamp (X-Resource-Version header missing). Merge manually is unavailable.',
    conflictAbandon: 'Discard mine',
    conflictPickSide: 'Pick which side wins for each field. Saved version will be',
    conflictSide: 'Source',
    conflictRemote: 'Server',
    conflictLocal: 'Local (draft)',
    conflictSaveMerged: 'Save merged',
    conflictAbandonTitle: 'Discard your local changes?',
    conflictAbandonBody:
      "Your local draft will be removed and the server's version will be loaded. This cannot be undone.",
    conflictAbandonConfirm: 'Discard',
    conflictKeepDraft: 'Keep draft',
    staleUpdateHint:
      'This record has been updated by another user. Refresh to see the latest version.',
  },
  ru: {
    permissionDenied: 'У вас нет доступа к этому разделу. Обратитесь к администратору организации.',
    permissionDeniedTitle: 'Нет доступа',
    goToExams: 'Перейти к экзаменам',
    myTasks: 'Мои задачи',
    staleTitle: 'Эту запись изменил другой пользователь, пока вы её редактировали.',
    staleHint: 'Выберите, как разрешить конфликт.',
    rateLimit: 'Слишком много запросов.',
    rateLimitSurface: 'Слишком много запросов при загрузке: {surface}.',
    retryIn: 'Повтор через {n} с',
    retrying: 'Повторяем…',
    retryNow: 'Повторить сейчас',
    saveInvalid: 'Не удалось сохранить: проверьте поля и повторите.',
    saveForbidden: 'У вас нет прав на это действие. Обратитесь к администратору.',
    saveNotFound: 'Этой записи больше нет. Обновите страницу.',
    saveConflict: 'Запись тем временем изменили. Обновите страницу и повторите.',
    saveRateLimit: 'Слишком много запросов. Подождите {n} с и повторите.',
    saveRateLimitNoWait: 'Слишком много запросов. Повторите через минуту.',
    saveFailed: 'Не удалось сохранить. Повторите; если не получается, обратитесь к администратору.',
    conflictTitle: 'Эту запись изменил другой пользователь',
    conflictVersionStale: 'Версия на сервере старее вашей — рекомендуется отбросить ваши изменения.',
    conflictHint: 'Выберите, как разрешить конфликт:',
    conflictRefetch: 'Загрузить актуальную версию',
    conflictMerge: 'Объединить вручную',
    conflictMergeUnavailable:
      'Сервер не передал метку версии (заголовок X-Resource-Version отсутствует). Ручное объединение недоступно.',
    conflictAbandon: 'Отбросить мои изменения',
    conflictPickSide: 'Выберите, какая сторона выигрывает по каждому полю. Сохранённая версия будет',
    conflictSide: 'Источник',
    conflictRemote: 'Сервер',
    conflictLocal: 'Локальный (черновик)',
    conflictSaveMerged: 'Сохранить объединённое',
    conflictAbandonTitle: 'Отбросить ваши локальные изменения?',
    conflictAbandonBody:
      'Ваш локальный черновик будет удалён, а версия с сервера загружена. Отменить это нельзя.',
    conflictAbandonConfirm: 'Отбросить',
    conflictKeepDraft: 'Оставить черновик',
    staleUpdateHint:
      'Эту запись изменил другой пользователь. Обновите, чтобы увидеть последнюю версию.',
  },
  kk: {
    permissionDenied: 'Сізде бұл бөлімге қолжетімділік жоқ. Ұйым әкімшісіне хабарласыңыз.',
    permissionDeniedTitle: 'Қолжетімділік жоқ',
    goToExams: 'Емтихандарға өту',
    myTasks: 'Менің тапсырмаларым',
    staleTitle: 'Сіз өңдеп жатқанда бұл жазбаны басқа пайдаланушы өзгертті.',
    staleHint: 'Қайшылықты қалай шешуді таңдаңыз.',
    rateLimit: 'Сұраныстар тым көп.',
    rateLimitSurface: 'Жүктеу кезінде сұраныстар тым көп: {surface}.',
    retryIn: '{n} с кейін қайталау',
    retrying: 'Қайталануда…',
    retryNow: 'Қазір қайталау',
    saveInvalid: 'Сақтау мүмкін болмады: өрістерді тексеріп, қайталаңыз.',
    saveForbidden: 'Бұл әрекетке рұқсатыңыз жоқ. Әкімшіге хабарласыңыз.',
    saveNotFound: 'Бұл жазба енді жоқ. Бетті жаңартыңыз.',
    saveConflict: 'Жазбаны осы арада өзгертті. Бетті жаңартып, қайталаңыз.',
    saveRateLimit: 'Сұраныстар тым көп. {n} с күтіп, қайталаңыз.',
    saveRateLimitNoWait: 'Сұраныстар тым көп. Бір минуттан кейін қайталаңыз.',
    saveFailed: 'Сақтау мүмкін болмады. Қайталаңыз; егер болмаса, әкімшіге хабарласыңыз.',
    conflictTitle: 'Бұл жазбаны басқа пайдаланушы өзгертті',
    conflictVersionStale: 'Сервердегі нұсқа ескіреу — өзгерістеріңізді тастау ұсынылады.',
    conflictHint: 'Қайшылықты қалай шешуді таңдаңыз:',
    conflictRefetch: 'Соңғы нұсқаны жүктеу',
    conflictMerge: 'Қолмен біріктіру',
    conflictMergeUnavailable:
      'Сервер нұсқа белгісін жібермеді (X-Resource-Version табақшасы жоқ). Қолмен біріктіру мүмкін емес.',
    conflictAbandon: 'Менің өзгерістерімді тастау',
    conflictPickSide: 'Әр жол бойынша қай жақ жеңетін таңдаңыз. Сақталатын нұсқа',
    conflictSide: 'Дерек',
    conflictRemote: 'Сервердегі',
    conflictLocal: 'Жергідегі (жоба)',
    conflictSaveMerged: 'Біріктірілгенді сақтау',
    conflictAbandonTitle: 'Жергідегі өзгерістеріңіз тасталсын ба?',
    conflictAbandonBody:
      'Жергідегі жоба жойылып, сервердегі нұсқа жүктеледі. Бұл әрекетті кері қайтару мүмкін емес.',
    conflictAbandonConfirm: 'Тастау',
    conflictKeepDraft: 'Жобаны қалдыру',
    staleUpdateHint:
      'Бұл жазбаны басқа пайдаланушы өзгертті. Соңғы нұсқаны көру үшін жаңартыңыз.',
  },
}

export function useFeedbackMessages(locale?: UiLocale): FeedbackMessages {
  const current = useUiLocale()
  return feedbackMessages[locale ?? current]
}

/** Replaces `{name}` placeholders; values are inserted as text. */
export function fillFeedback(template: string, values: Record<string, string | number>): string {
  return template.replace(/\{(\w+)\}/g, (whole, key: string) =>
    key in values ? String(values[key]) : whole,
  )
}
