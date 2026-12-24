/** Texts of the Webhooks screen, per UI language. Local on purpose: the page has no IntlProvider (same shape as
 *  groupsMessages.ts). The words the platform shares (Save, Cancel, Delete, the target and the event-type terms)
 *  are NOT here: the page reads them from the glossary (web/src/i18n/glossary.ts). The kk texts are machine drafts
 *  until the owner's native check (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

/** The event types the product sends. These are wire values: they go to the API unchanged and they are the keys
 *  of the event labels below. */
export const WEBHOOK_EVENT_TYPES = [
  'task.completed',
  'instance.started',
  'instance.completed',
  'instance.errored',
] as const

export type WebhookEventType = (typeof WEBHOOK_EVENT_TYPES)[number]

export interface WebhooksMessages {
  /** The title of the screen. */
  title: string
  /** The accessible name of the list pane. */
  listLabel: string
  /** The button that opens the create form. */
  newSubscription: string
  /** The heading of the create form. */
  createSubscription: string
  /** The placeholder of the target URL field: an example, the same in every language. */
  targetUrlPlaceholder: string
  /** The label of the optional HMAC secret field. */
  secretLabel: string
  /** The placeholder of the optional HMAC secret field. */
  secretPlaceholder: string
  /** The title of the one-time secret block. */
  oneTimeSecretTitle: string
  /** The sentence under the title of the one-time secret block. */
  oneTimeSecretText: string
  copyAndDismiss: string
  dismiss: string
  statusHeader: string
  createdHeader: string
  actionsHeader: string
  viewDetails: string
  /** The row action that starts a paused subscription again. */
  resume: string
  /** The row action that pauses a running subscription. */
  pause: string
  /** The text of an empty list. */
  emptyList: string
  /** The form error when the target URL or the event types are missing. */
  errorRequired: string
  /** The form error when the target URL is not a valid http(s) URL. */
  errorInvalidUrl: string
  /** The label of the event type `task.completed` (the wire value is the key). */
  'task.completed': string
  /** The label of the event type `instance.started` (the wire value is the key). */
  'instance.started': string
  /** The label of the event type `instance.completed` (the wire value is the key). */
  'instance.completed': string
  /** The label of the event type `instance.errored` (the wire value is the key). */
  'instance.errored': string
}

export const webhooksMessages: Record<UiLocale, WebhooksMessages> = {
  en: {
    title: 'Webhook Subscriptions',
    listLabel: 'Webhook subscriptions',
    newSubscription: '+ New Subscription',
    createSubscription: 'Create subscription',
    targetUrlPlaceholder: 'https://example.com/webhooks/bpm',
    secretLabel: 'HMAC secret (optional)',
    secretPlaceholder: 'Leave empty to auto-generate',
    oneTimeSecretTitle: 'One-time HMAC secret',
    oneTimeSecretText: 'Copy this value now. It is shown only once after subscription creation.',
    copyAndDismiss: 'Copy and dismiss',
    dismiss: 'Dismiss',
    statusHeader: 'Status',
    createdHeader: 'Created',
    actionsHeader: 'Actions',
    viewDetails: 'View details',
    resume: 'Resume',
    pause: 'Pause',
    emptyList: 'No webhook subscriptions.',
    errorRequired: 'Target URL and at least one event type are required.',
    errorInvalidUrl: 'Target URL is invalid.',
    'task.completed': 'Task completed',
    'instance.started': 'Instance started',
    'instance.completed': 'Instance completed',
    'instance.errored': 'Instance errored',
  },
  ru: {
    // The wording of the screen: docs/bp/designer.ru-review.m4.md (the Russian review of the area).
    title: 'Подписки на события',
    listLabel: 'Подписки на события',
    newSubscription: '+ Новая подписка',
    createSubscription: 'Новая подписка',
    targetUrlPlaceholder: 'https://example.com/webhooks/bpm',
    secretLabel: 'HMAC-секрет (необязательно)',
    secretPlaceholder: 'Оставьте пустым — сгенерируется автоматически',
    oneTimeSecretTitle: 'Одноразовый HMAC-секрет',
    oneTimeSecretText: 'Скопируйте значение сейчас: оно показывается только один раз — сразу после создания подписки.',
    copyAndDismiss: 'Скопировать и закрыть',
    dismiss: 'Закрыть',
    statusHeader: 'Статус',
    createdHeader: 'Создан',
    actionsHeader: 'Действия',
    viewDetails: 'Подробнее',
    resume: 'Возобновить',
    pause: 'Приостановить',
    emptyList: 'Подписок на события нет.',
    errorRequired: 'Укажите URL назначения и хотя бы один тип события.',
    errorInvalidUrl: 'Некорректный URL назначения.',
    'task.completed': 'Задача выполнена',
    'instance.started': 'Экземпляр запущен',
    'instance.completed': 'Экземпляр завершён',
    'instance.errored': 'Экземпляр завершился ошибкой',
  },
  kk: {
    title: 'Оқиға жазылымдары',
    listLabel: 'Оқиға жазылымдары',
    newSubscription: '+ Жаңа жазылым',
    createSubscription: 'Жаңа жазылым',
    targetUrlPlaceholder: 'https://example.com/webhooks/bpm',
    secretLabel: 'HMAC-құпия (қалаушамалы)',
    secretPlaceholder: 'Бос қалдырыңыз — өзі құрастырылады',
    oneTimeSecretTitle: 'Бір рет қолданылатын HMAC-құпия',
    oneTimeSecretText: 'Мәнді қазір көшіріңіз: ол жазылым жасалғаннан кейін бір рет ғана көрінеді.',
    copyAndDismiss: 'Көшіріп, жабу',
    dismiss: 'Жабу',
    statusHeader: 'Күйі',
    createdHeader: 'Жасалған',
    actionsHeader: 'Әрекеттер',
    viewDetails: 'Мәліметтер',
    resume: 'Жалғастыру',
    pause: 'Тоқтату',
    emptyList: 'Оқиға жазылымдары жоқ.',
    errorRequired: 'Тағу URL мен кемінде бір оқиға түрін көрсетіңіз.',
    errorInvalidUrl: 'Тағу URL дұрыс емес.',
    'task.completed': 'Тапсырма орындалды',
    'instance.started': 'Экземпляр басталды',
    'instance.completed': 'Экземпляр аяқталды',
    'instance.errored': 'Экземпляр қатемен аяқталды',
  },
}
