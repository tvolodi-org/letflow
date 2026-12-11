/** timeCodesMessages — the message catalogue of the Time codes settings screen (HR slice 5, build row B3;
 *  design docs/bp/hr/codes-table.md sections 4-6; BP-PLATFORM-51/52), en/ru/kk. Every visible text of the
 *  screen lives here; the browser scenario takes its labels from this catalogue. The kk wording is a machine
 *  draft: a native speaker checks it (the same note as navMessages.ts and the other admin catalogues). */
import { createModuleIntlProvider } from '@/i18n/createModuleIntlProvider'
import type { UiLocale } from '@/i18n/uiLocaleStore'

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'timeCodes.eyebrow': ['Settings · Time codes', 'Настройки · Коды времени', 'Баптау · Уақыт кодтары'],
  'timeCodes.title': ['Time codes', 'Коды времени', 'Уақыт кодтары'],
  'timeCodes.lede': [
    'Give every kind of time the code your company writes it with. The system keeps the kind; the code is how it is written on the timesheet.',
    'Задайте каждому виду времени код, которым ваша компания его записывает. Система хранит вид; код — это как он записан в табеле.',
    'Әр уақыт түріне компанияңыз жазатын кодты тағайындаңыз. Жүйе түрді сақтайды; код — ол табеде қалай жазылғаны.',
  ],
  'timeCodes.col.kind': ['Kind', 'Вид', 'Түр'],
  'timeCodes.col.code': ['Code', 'Код', 'Код'],
  'timeCodes.col.legend': ['Legend', 'Расшифровка', 'Түсіндірме'],
  'timeCodes.col.worked': ['Worked time', 'Отработанное время', 'Жұмыс уақыты'],
  'timeCodes.col.totals': ['In the totals', 'В итогах', 'Қорытындыда'],
  'timeCodes.col.source': ['Source', 'Источник', 'Дереккөз'],
  'timeCodes.noCode': ['No code', 'Без кода', 'Код жоқ'],
  'timeCodes.yes': ['Yes', 'Да', 'Иә'],
  'timeCodes.no': ['No', 'Нет', 'Жоқ'],
  'timeCodes.source.default': ['Country default', 'По умолчанию страны', 'Елдің әдепкі'],
  'timeCodes.source.tenant': ['Set by the company', 'Задано компанией', 'Компания орнатты'],
  'timeCodes.field.code': ['Code', 'Код', 'Код'],
  'timeCodes.field.legend': ['Legend', 'Расшифровка', 'Түсіндірме'],
  'timeCodes.field.worked': ['Counts as worked time', 'Считается отработанным', 'Жұмыс саналған'],
  'timeCodes.field.totals': ['Counted in the totals', 'Включается в итоги', 'Қорытындыға кіреді'],
  // The hint of the code field is SHORT on purpose: the design system gives the hint of a narrow field the
  // width of its own text (`.lf-field--s .lf-hint { width: max-content }`), so a long hint runs out of the code
  // column instead of wrapping. The full rule (the word "hours" only for a kind that counts as worked time) is
  // in the refusal of the server, under the field it names.
  'timeCodes.hint.code': ['1–4 letters, or "hours"', '1–4 буквы или «часы»', '1–4 әріп немесе «сағат»'],
  'timeCodes.edit': ['Edit', 'Изменить', 'Өзгерту'],
  'timeCodes.save': ['Save', 'Сохранить', 'Сақтау'],
  'timeCodes.cancel': ['Cancel', 'Отмена', 'Болдырмау'],
  'timeCodes.reset': ['Reset to default', 'Сбросить к умолчанию', 'Әдепкіге қайтару'],
  'timeCodes.resetTitle': ['Reset to the country default', 'Сбросить к умолчанию страны', 'Елдің әдепкісіне қайтару'],
  'timeCodes.resetBody': ['The code and the legend of this kind go back to the country default.', 'Код и расшифровка этого вида вернутся к умолчанию страны.', 'Осы түрдің коды мен түсіндірмесі елдің әдепкісіне қайтарады.'],
  'timeCodes.resetConfirm': ['Reset', 'Сбросить', 'Қайтару'],
  'timeCodes.toast.saved': ['The time code is saved.', 'Код времени сохранён.', 'Уақыт коды сақталды.'],
  'timeCodes.toast.reset': ['The kind is back to the country default.', 'Вид времени возвращён к умолчанию страны.', 'Уақыт түрі елдің әдепкісіне қайтарылды.'],
  'timeCodes.empty': ['No kinds of time', 'Виды времени не найдены', 'Уақыт түрлері табылмады'],
  'timeCodes.emptyText': ['The table of the kinds of time is empty.', 'Таблица видов времени пуста.', 'Уақыт түрлерінің кестесі бос.'],
  'timeCodes.loading': ['Loading the kinds of time…', 'Загрузка видов времени…', 'Уақыт түрлері жүктелуде…'],
  'timeCodes.retry': ['Try again', 'Повторить', 'Қайталау'],
  'timeCodes.loadError': ['The kinds of time could not be read.', 'Виды времени не удалось прочитать.', 'Уақыт түрлерін оқу мүмкін болмады.'],
  'timeCodes.error.kindUnknown': ['This kind of time is not known.', 'Такой вид времени не известен.', 'Мұндай уақыт түрі белгісіз.'],
  'timeCodes.error.codeInvalid': ['The code must be one to four letters, or the word "hours" for a kind that counts as worked time.', 'Код — от одной до четырёх букв либо слово «часы» для вида, который считается отработанным.', 'Код — бірден төртке дейін әріп немесе жұмыс саналған түр үшін «сағат» сөзі.'],
  'timeCodes.error.codeTaken': ['The code is already used by {kind}.', 'Этот код уже занят видом {kind}.', 'Бұл код {kind} түрімен алынған.'],
  'timeCodes.error.legendTooLong': ['The legend is longer than 200 characters.', 'Расшифровка длиннее 200 символов.', 'Түсіндірме 200 таңбадан ұзын.'],
  'timeCodes.error.codeRequiredForTotals': ['A kind that is counted in the totals needs a code.', 'Виду времени, который входит в итоги, нужен код.', 'Қорытындыға кіретін уақыт түріне код керек.'],
  'timeCodes.error.forbidden': ['You are not allowed to change the time codes.', 'У вас нет права менять коды времени.', 'Уақыт кодтарын өзгертуге рұқсатыңыз жоқ.'],
  'timeCodes.error.generic': ['The time code could not be saved. Nothing was changed.', 'Код времени не удалось сохранить. Ничего не изменено.', 'Уақыт кодын сақтау мүмкін болмады. Ештеңе өзгертілмеді.'],
  'timeCodes.kind.worked_day': ['Worked day', 'Отработанный день', 'Жұмыс күні'],
  'timeCodes.kind.shortened_day': ['Shortened day', 'Сокращённый день', 'Қысқартылған күн'],
  'timeCodes.kind.night_work': ['Night work', 'Ночная работа', 'Түндегі жұмыс'],
  'timeCodes.kind.overtime': ['Overtime', 'Сверхурочная работа', 'Қосымша уақыттағы жұмыс'],
  'timeCodes.kind.holiday_work': ['Work on a day off', 'Работа в выходной', 'Демалыс күніндегі жұмыс'],
  'timeCodes.kind.day_off': ['Day off', 'Выходной день', 'Демалыс күні'],
  'timeCodes.kind.public_holiday': ['Public holiday', 'Праздничный день', 'Мереке күні'],
  'timeCodes.kind.annual_leave': ['Annual paid leave', 'Ежегодный оплачиваемый отпуск', 'Жылдық ақы төленген демалыс'],
  'timeCodes.kind.additional_leave': ['Additional leave', 'Дополнительный отпуск', 'Қосымша демалыс'],
  'timeCodes.kind.unpaid_leave': ['Leave without pay', 'Отпуск без сохранения заработной платы', 'Еңбек ақысын сақтамайтын демалыс'],
  'timeCodes.kind.study_leave': ['Study leave', 'Учебный отпуск', 'Оқу демалысы'],
  'timeCodes.kind.maternity_childcare_leave': ['Maternity or child-care leave', 'Отпуск по уходу за ребёнком', 'Баланы күзетуге арық демалыс'],
  'timeCodes.kind.sick_leave': ['Sick leave', 'Больничный', 'Сырқаутан'],
  'timeCodes.kind.business_trip': ['Business trip', 'Командировка', 'Командировка'],
  'timeCodes.kind.downtime': ['Downtime', 'Простой', 'Тұрақтау'],
  'timeCodes.kind.absence': ['Absence without good reason', 'Неявка без уважительной причины', 'Себебсіз шықпау'],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const timeCodesMessages: Record<UiLocale, Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}

export const TimeCodesIntlProvider = createModuleIntlProvider(timeCodesMessages)
