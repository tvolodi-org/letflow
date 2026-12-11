/** hrMessages — the message catalogue of the HR module screens (HR slice H1, build row W1), en/ru/kk.
 *  Every visible text of the Chief HR Officer screen lives here; the browser scenario checks its labels
 *  against this catalogue. */
import { createModuleIntlProvider } from '@/i18n/createModuleIntlProvider'

const en: Record<string, string> = {
  'hr.eyebrow': 'Administration · HR',
  'hr.officers.title': 'HR officers',
  'hr.officers.lede':
    'The users who hold the HR permission in this company. A named officer opens the employee cards; nobody else sees them.',
  'hr.officers.listTitle': 'Chief HR Officers',
  'hr.officers.column.name': 'Name',
  'hr.officers.column.email': 'E-mail',
  'hr.officers.empty.title': 'No HR officer yet',
  'hr.officers.empty.text': 'Nobody holds the HR permission in this company until you name someone here.',
  'hr.officers.add.title': 'Add an officer',
  'hr.officers.field.user': 'User',
  'hr.officers.field.reason': 'Reason',
  'hr.officers.choose': 'Choose a user…',
  'hr.officers.add': 'Add',
  'hr.officers.remove': 'Remove',
  'hr.officers.save': 'Save the list',
  'hr.officers.saved': 'Saved. The change is written to the audit log.',
  'hr.officers.loadError': 'The HR officer list could not be loaded.',
  'hr.officers.retry': 'Try again',
  'hr.officers.usersUnavailable':
    'The users of this company cannot be read, so no new officer can be named here. The list above is unchanged.',
  'hr.officers.usersTruncated': 'Only the first {count} users of this company are loaded here.',
  'hr.officers.notInstalled': 'The HR module is not installed in this company.',
  'hr.officers.unknownUser': 'Unknown user',
  'hr.officers.hint.reason': 'The reason is written to the audit log with the change.',
  'hr.officers.hint.unchanged': 'The list is unchanged. Add or remove an officer to save it.',
  'hr.officers.refusal.invalid_officers': 'The list of officers is not valid.',
  'hr.officers.refusal.invalid_reason': 'Write a reason for the change.',
  'hr.officers.refusal.user_not_found': 'That user is not a user of this company.',
  'hr.officers.refusal.forbidden': 'You may not change the HR officers of this company.',
  'hr.officers.refusal.not_installed': 'The HR module is not installed in this company.',
  'hr.officers.refusal.failed': 'The list could not be saved. Nothing was changed.',
}

const ru: Record<string, string> = {
  'hr.eyebrow': 'Администрирование · HR',
  'hr.officers.title': 'Ответственные за HR',
  'hr.officers.lede':
    'Пользователи, которым в этой компании выдано право HR. Названный сотрудник открывает карточки работников; остальные их не видят.',
  'hr.officers.listTitle': 'Ответственные за HR',
  'hr.officers.column.name': 'Имя',
  'hr.officers.column.email': 'Эл. почта',
  'hr.officers.empty.title': 'Ответственный за HR ещё не назначен',
  'hr.officers.empty.text': 'В этой компании право HR есть только у тех, кого вы назовёте здесь.',
  'hr.officers.add.title': 'Назначить ответственного',
  'hr.officers.field.user': 'Пользователь',
  'hr.officers.field.reason': 'Причина',
  'hr.officers.choose': 'Выберите пользователя…',
  'hr.officers.add': 'Назначить',
  'hr.officers.remove': 'Убрать',
  'hr.officers.save': 'Сохранить список',
  'hr.officers.saved': 'Сохранено. Изменение записано в журнал аудита.',
  'hr.officers.loadError': 'Не удалось загрузить список ответственных за HR.',
  'hr.officers.retry': 'Повторить',
  'hr.officers.usersUnavailable':
    'Список пользователей этой компании прочитать нельзя, поэтому назначить нового ответственного здесь нельзя. Список выше не изменился.',
  'hr.officers.usersTruncated': 'Здесь загружены только первые {count} пользователей этой компании.',
  'hr.officers.notInstalled': 'Модуль HR в этой компании не установлен.',
  'hr.officers.unknownUser': 'Неизвестный пользователь',
  'hr.officers.hint.reason': 'Причина пишется в журнал аудита вместе с изменением.',
  'hr.officers.hint.unchanged': 'Список не изменился. Назначьте или уберите ответственного, чтобы сохранить.',
  'hr.officers.refusal.invalid_officers': 'Список ответственных задан неверно.',
  'hr.officers.refusal.invalid_reason': 'Укажите причину изменения.',
  'hr.officers.refusal.user_not_found': 'Этот пользователь не является пользователем этой компании.',
  'hr.officers.refusal.forbidden': 'Вы не можете менять список ответственных за HR в этой компании.',
  'hr.officers.refusal.not_installed': 'Модуль HR в этой компании не установлен.',
  'hr.officers.refusal.failed': 'Не удалось сохранить список. Ничего не изменено.',
}

const kk: Record<string, string> = {
  'hr.eyebrow': 'Басқару · HR',
  'hr.officers.title': 'HR жауаптылары',
  'hr.officers.lede':
    'Осы компанияда HR құқығы бар пайдаланушылар. Аталған қызметкер қызметкерлердің карточкасын ашады, басқалар көрмейді.',
  'hr.officers.listTitle': 'HR жауаптылары',
  'hr.officers.column.name': 'Аты',
  'hr.officers.column.email': 'Эл. пошта',
  'hr.officers.empty.title': 'HR жауаптысы әлі тағайындалмаған',
  'hr.officers.empty.text': 'Осы компанияда HR құқығы сіз атағандарда ғана болады.',
  'hr.officers.add.title': 'Жауапты тағайындау',
  'hr.officers.field.user': 'Пайдаланушы',
  'hr.officers.field.reason': 'Себеп',
  'hr.officers.choose': 'Пайдаланушыны таңдаңыз…',
  'hr.officers.add': 'Тағайындау',
  'hr.officers.remove': 'Алып тастау',
  'hr.officers.save': 'Тізімді сақтау',
  'hr.officers.saved': 'Сақталды. Өзгеріс аудит журналына жазылды.',
  'hr.officers.loadError': 'HR жауаптылары тізімин жүктеу мүмкін болмады.',
  'hr.officers.retry': 'Қайталау',
  'hr.officers.usersUnavailable':
    'Осы компанияның пайдаланушыларын оқу мүмкін емес, сондықтан жаңа жауапты тағайындау мүмкін емес. Жоғарғы тізім өзгерген жоқ.',
  'hr.officers.usersTruncated': 'Осы компанияның тек бірінші {count} пайдаланушысы жүктелген.',
  'hr.officers.notInstalled': 'Бұл компанияда HR модулі орнатылмаған.',
  'hr.officers.unknownUser': 'Белгісіз пайдаланушы',
  'hr.officers.hint.reason': 'Себеп өзгеріспен бірге аудит журналына жазылады.',
  'hr.officers.hint.unchanged': 'Тізім өзгерген жоқ. Сақтау үшін жауапты тағайындаңыз немесе алып тастаңыз.',
  'hr.officers.refusal.invalid_officers': 'Жауаптылар тізімі дұрыс емес.',
  'hr.officers.refusal.invalid_reason': 'Өзгерістің себебін жазыңыз.',
  'hr.officers.refusal.user_not_found': 'Бұл пайдаланушы осы компанияның пайдаланушысы емес.',
  'hr.officers.refusal.forbidden': 'Сіз осы компаниядағы HR жауаптыларын өзгерте алмайсыз.',
  'hr.officers.refusal.not_installed': 'Бұл компанияда HR модулі орнатылмаған.',
  'hr.officers.refusal.failed': 'Тізімді сақтау мүмкін болмады. Ештеңе өзгерген жоқ.',
}

export const hrMessages = { en, ru, kk }
export const HrIntlProvider = createModuleIntlProvider(hrMessages)
