/** Texts of the Print templates screen, per UI language. Local on purpose: the page has no IntlProvider (same shape as
 *  groupsMessages.ts / webhooksMessages.ts). The words the platform shares (Save, Cancel, the type key, the locale,
 *  the version and the layout terms) are NOT here: the screen reads them from the glossary (web/src/i18n/glossary.ts).
 *  The kk texts are machine drafts until the owner's native check (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface PrintTemplatesMessages {
  /** The title of the screen. */
  title: string
  /** The note under the title: what an override changes and what it does not. */
  scope: string
  /** The option of the locale filter that drops the filter. */
  filterAll: string
  statusHeader: string
  layoutHashHeader: string
  createdByHeader: string
  activatedByHeader: string
  activatedAtHeader: string
  retiredAtHeader: string
  /** The button that makes the draft the active override. */
  activate: string
  /** The button that takes the active override out of use. */
  retire: string
  /** The label of the reason code field of a transition. */
  reasonCodeLabel: string
  confirmActivate: string
  confirmRetire: string
  /** The error of the reason code field: the format the server accepts. */
  reasonCodeInvalid: string
  /** The text of a failure the server did not describe. */
  errorGeneric: string
  /** The text of a record the server does not know. */
  errorNotFound: string
  /** The error of the type key field of the editor. */
  typeKeyRequired: string
  /** The error of the layout field of the editor: the text is not JSON. */
  layoutNotJson: string
  /** The error of the layout field of the editor: the JSON is not an object. */
  layoutNotObject: string
  /** The button of the editor. {save} is the glossary word of Save — the position of the word differs by
   *  language. The kk cell is written in full: the word stands mid-sentence there, and Kazakh writes
   *  such a word in lower case. */
  saveAsNewDraft: string
  /** The line above the preview. {size} is the size of the page. */
  previewPage: string
  /** The notice of a block the preview cannot draw. {index} is the number of the block. */
  previewUnsupportedBlock: string
  /** The marker of a field that is shown only when it is not empty. */
  previewHiddenWhenEmpty: string
  /** The notice of a layout the preview cannot draw. */
  previewCannotPreview: string
  /** The toggle of the advanced part when it is open (the closed label is the glossary word Advanced). */
  advancedHide: string
  /** The sentence that sends an office user to Official forms. {name} is the name of that screen (the menu label). */
  useOfficialForms: string
  /** The caution above the layout editor. */
  advancedCaution: string
}

export const printTemplatesMessages: Record<UiLocale, PrintTemplatesMessages> = {
  en: {
    title: 'Print templates',
    scope:
      'These overrides change only the print layout of documents of your own document types. Module prints (official forms, acts and similar) ignore them and always use their fixed layout.',
    filterAll: 'All',
    statusHeader: 'Status',
    layoutHashHeader: 'Layout hash',
    createdByHeader: 'Created by',
    activatedByHeader: 'Activated by',
    activatedAtHeader: 'Activated at',
    retiredAtHeader: 'Retired at',
    activate: 'Activate',
    retire: 'Retire',
    reasonCodeLabel: 'Reason code',
    confirmActivate: 'Confirm activate',
    confirmRetire: 'Confirm retire',
    reasonCodeInvalid:
      'reason_code must start with a lower-case letter and use lower-case letters, digits or underscore, at most 64 characters',
    errorGeneric: 'Something went wrong. Try again.',
    errorNotFound: 'Not found',
    typeKeyRequired: 'Type key is required',
    layoutNotJson: 'Layout is not valid JSON',
    layoutNotObject: 'Layout must be a JSON object',
    saveAsNewDraft: '{save} as new draft',
    previewPage: 'Page: {size}',
    previewUnsupportedBlock: 'Unsupported block (index {index})',
    previewHiddenWhenEmpty: ' (hidden when empty)',
    previewCannotPreview: 'Layout cannot be previewed: expected an object with a blocks list',
    advancedHide: 'Hide advanced',
    useOfficialForms: 'To change how a printed form looks, use {name}.',
    advancedCaution:
      'For technical staff. A wrong layout can break printing; it is saved as a new draft and is not used until activated.',
  },
  ru: {
    title: 'Шаблоны печати',
    scope:
      'Эти переопределения меняют только печатный макет документов ваших собственных типов. Печать модулей (официальные формы, акты и т. п.) их не учитывает и всегда использует свой фиксированный макет.',
    filterAll: 'Все',
    statusHeader: 'Статус',
    layoutHashHeader: 'Хеш макета',
    createdByHeader: 'Кем создан',
    activatedByHeader: 'Кем включён',
    activatedAtHeader: 'Когда включён',
    retiredAtHeader: 'Когда выведен',
    activate: 'Включить',
    retire: 'Вывести',
    reasonCodeLabel: 'Код причины',
    confirmActivate: 'Подтвердить включение',
    confirmRetire: 'Подтвердить вывод',
    reasonCodeInvalid:
      'reason_code должен начинаться со строчной буквы и состоять из строчных букв, цифр или подчёркивания, не более 64 символов',
    errorGeneric: 'Что-то пошло не так. Попробуйте ещё раз.',
    errorNotFound: 'Не найдено',
    typeKeyRequired: 'Ключ типа обязателен',
    layoutNotJson: 'Макет — некорректный JSON',
    layoutNotObject: 'Макет должен быть объектом JSON',
    saveAsNewDraft: '{save} как новый черновик',
    previewPage: 'Страница: {size}',
    previewUnsupportedBlock: 'Неподдерживаемый блок (индекс {index})',
    previewHiddenWhenEmpty: ' (скрыто, если пусто)',
    previewCannotPreview: 'Макет нельзя показать: ожидался объект со списком blocks',
    advancedHide: 'Скрыть дополнительное',
    useOfficialForms: 'Чтобы изменить вид печатной формы, используйте «{name}».',
    advancedCaution:
      'Для технических специалистов. Неверная раскладка может нарушить печать; она сохраняется как новый черновик и не используется, пока не активирована.',
  },
  kk: {
    title: 'Басып шығару үлгілері',
    scope:
      'Бұл баптаулар тек өз құжат түрлеріңіздің баспа макетін өзгертеді. Модульдердің баспасы (ресми нысандар, актілер және т.б.) оларды ескермейді және әрқашан өзінің бекітілген макетін қолданады.',
    filterAll: 'Барлығы',
    statusHeader: 'Күйі',
    layoutHashHeader: 'Макет хэші',
    createdByHeader: 'Кім жасады',
    activatedByHeader: 'Кім белсендірді',
    activatedAtHeader: 'Қашан белсендірілді',
    retiredAtHeader: 'Қашан шығарылды',
    activate: 'Қосу',
    retire: 'Шығару',
    reasonCodeLabel: 'Себеп коды',
    confirmActivate: 'Қосуды растау',
    confirmRetire: 'Шығаруды растау',
    reasonCodeInvalid:
      'reason_code кіші әріптен басталуы керек және кіші әріптерден, цифрлардан немесе астын сызудан тұруы керек, ең көбі 64 таңба',
    errorGeneric: 'Бір нәрсе дұрыс болмады. Қайталап көріңіз.',
    errorNotFound: 'Табылмады',
    typeKeyRequired: 'Тип түіні міндетті',
    layoutNotJson: 'Беттесу жарамды JSON емес',
    layoutNotObject: 'Беттесу JSON объекті болуы керек',
    saveAsNewDraft: 'Жаңа жоба ретінде сақтау',
    previewPage: 'Бет: {size}',
    previewUnsupportedBlock: 'Қолдаулы емес блок (индекс {index})',
    previewHiddenWhenEmpty: ' (бос болса жасырын)',
    previewCannotPreview: 'Беттесуді көрсету мүмкін емес: blocks тізімі бар объект күтілді',
    advancedHide: 'Қосымшаны жасыру',
    useOfficialForms: 'Баспа нысанының түрін өзгерту үшін «{name}» бөлімін пайдаланыңыз.',
    advancedCaution:
      'Техникалық мамандарға арналған. Қате макет баспаны бұзуы мүмкін; ол жаңа жоба ретінде сақталады және іске қосылмайынша қолданылмайды.',
  },
}

/** Fills the placeholders of a message: {name} becomes the value. */
export function fillPrintTemplates(template: string, vars: Record<string, string | number>): string {
  return template.replace(/\{(\w+)\}/g, (_, k: string) => String(vars[k] ?? ''))
}
