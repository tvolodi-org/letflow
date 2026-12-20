/** hrCalendarMessages — the words of the working calendar screen (HR slice H9, build row H9-3;
 *  BP-HR-91), en/ru/kk. The words of this screen live in their own file: the catalogue of the module
 *  (`hrMessages.ts`) imports this one and hands its words to the provider of the module, so the words
 *  of one screen do not land in the middle of the words of the others (the convention of the BA page,
 *  `docs/bp/hr-gap-analysis.md` section 2). */

const en: Record<string, string> = {
  // -- the working calendar (HR slice H9, build row H9-3, BP-HR-91) --
  'hr.calendar.title': 'Working calendar',
  'hr.calendar.lede':
    'The working days of a year: the public holidays, the days off moved and the shortened days of this company.',
  'hr.calendar.listPane': 'The days of the year',
  'hr.calendar.listTitle': 'The days of {year}',
  'hr.calendar.empty.title': 'No special day in this year',
  'hr.calendar.empty.text.own':
    'A plain Monday to Friday is a working day and is not a row of this list.',
  'hr.calendar.empty.text.noDefault':
    'The country has no default for {year}. Open the calendar of this company and enter the days of the year.',
  'hr.calendar.column.date': 'Date',
  'hr.calendar.column.kind': 'Kind',
  'hr.calendar.column.name': 'Name',
  'hr.calendar.column.source': 'Source',
  'hr.calendar.kind.public_holiday': 'Public holiday',
  'hr.calendar.kind.day_off_moved': 'Day off moved',
  'hr.calendar.kind.worked_instead': 'Worked instead',
  'hr.calendar.kind.short_day': 'Shortened day',
  'hr.calendar.source.company': "The company's own",
  'hr.calendar.source.country': 'The country default',
  'hr.calendar.year.label': 'Year',
  'hr.calendar.year.show': 'Show the year',
  'hr.calendar.year.invalid': 'Write the year as a number between 1900 and 2999.',
  'hr.calendar.state.company': "This year is the calendar of this company.",
  'hr.calendar.state.country':
    'This year is still the country default. Take it over to make it the calendar of this company.',
  'hr.calendar.state.noCountryDefault':
    'The country has no default for {year}. Open the calendar of this company for that year.',
  'hr.calendar.schedule': 'Schedule: 5 days a week, {hours} hours a day',
  'hr.calendar.takeOver': 'Take the country default over',
  'hr.calendar.takeOver.title': 'Take the country default of {year} over?',
  'hr.calendar.takeOver.body':
    "The days of the country become the days of this company. The company can change them afterwards.",
  'hr.calendar.takeOver.confirm': 'Take it over',
  'hr.calendar.openYear': "Open the company's calendar for {year}",
  'hr.calendar.openYear.title': "Open the calendar of this company for {year}?",
  'hr.calendar.openYear.body':
    'The year starts empty: the days of the year are the ones you enter. The company can change them afterwards.',
  'hr.calendar.openYear.confirm': 'Open it',
  'hr.calendar.takenOver': 'The year is the calendar of this company now.',
  'hr.calendar.day.pair': 'The other day of the swap',
  'hr.calendar.grid': 'The month grid of the year',
  'hr.calendar.month.prev': 'Previous month',
  'hr.calendar.month.next': 'Next month',
  'hr.calendar.notInstalled': 'The HR module is not installed in this company.',
  'hr.calendar.refusal.calendar_year_taken': 'This year is already the calendar of this company.',
  'hr.calendar.refusal.forbidden': 'You may not keep the working calendar of this company.',
  'hr.calendar.refusal.failed': 'The calendar could not be changed. Nothing was changed.',
  'hr.calendar.column.changed': 'Changed by and when',
  'hr.calendar.day.changedBy': 'Changed by',
  'hr.calendar.day.changedAt': 'Changed at',
  'hr.calendar.changed.none': '—',
  'hr.calendar.refusal.calendar_year_not_taken':
    'This year is not the calendar of this company yet. Take the country default over first.',
  'hr.calendar.refusal.calendar_day_cancelled': 'This day is cancelled and cannot be changed.',
  'hr.calendar.refusal.calendar_day_exists':
    'There is already a day of this company on that date.',
}

const ru: Record<string, string> = {
  // -- рабочий календарь (HR slice H9, build row H9-3, BP-HR-91) --
  'hr.calendar.title': 'Рабочий календарь',
  'hr.calendar.lede':
    'Рабочие дни года: праздничные дни, перенесённые выходные и сокращённые дни этой компании.',
  'hr.calendar.listPane': 'Дни года',
  'hr.calendar.listTitle': 'Дни {year} года',
  'hr.calendar.empty.title': 'В этом году нет особых дней',
  'hr.calendar.empty.text.own':
    'Обычный понедельник — пятница рабочий, и в списке он не значится.',
  'hr.calendar.empty.text.noDefault':
    'В {year} году нет правил страны. Откройте календарь этой компании и внесите дни года.',
  'hr.calendar.column.date': 'Дата',
  'hr.calendar.column.kind': 'Вид',
  'hr.calendar.column.name': 'Название',
  'hr.calendar.column.source': 'Источник',
  'hr.calendar.kind.public_holiday': 'Праздничный день',
  'hr.calendar.kind.day_off_moved': 'Перенесённый выходной',
  'hr.calendar.kind.worked_instead': 'Рабочий вместо выходного',
  'hr.calendar.kind.short_day': 'Сокращённый день',
  'hr.calendar.source.company': 'Собственный компании',
  'hr.calendar.source.country': 'Правила страны',
  'hr.calendar.year.label': 'Год',
  'hr.calendar.year.show': 'Показать год',
  'hr.calendar.year.invalid': 'Напишите год числом от 1900 до 2999.',
  'hr.calendar.state.company': 'Этот год — календарь этой компании.',
  'hr.calendar.state.country':
    'Этот год пока по правилам страны. Возьмите их на себя, и он станет календарём компании.',
  'hr.calendar.state.noCountryDefault':
    'В {year} году нет правил страны. Откройте календарь этой компании на этот год.',
  'hr.calendar.schedule': 'График: 5 дней в неделю, {hours} часов в день',
  'hr.calendar.takeOver': 'Взять правила страны',
  'hr.calendar.takeOver.title': 'Взять правила страны за {year} год?',
  'hr.calendar.takeOver.body':
    'Дни страны становятся днями этой компании. После этого компания может их менять.',
  'hr.calendar.takeOver.confirm': 'Взять на себя',
  'hr.calendar.openYear': 'Открыть календарь компании за {year} год',
  'hr.calendar.openYear.title': 'Открыть календарь этой компании за {year} год?',
  'hr.calendar.openYear.body':
    'Год начинается пустым: дни года вносите вы сами. После этого компания может их менять.',
  'hr.calendar.openYear.confirm': 'Открыть',
  'hr.calendar.takenOver': 'Теперь этот год — календарь компании.',
  'hr.calendar.day.pair': 'Второй день переноса',
  'hr.calendar.grid': 'Месячная сетка года',
  'hr.calendar.month.prev': 'Предыдущий месяц',
  'hr.calendar.month.next': 'Следующий месяц',
  'hr.calendar.notInstalled': 'Модуль HR не установлен в этой компании.',
  'hr.calendar.refusal.calendar_year_taken': 'Этот год уже является календарём компании.',
  'hr.calendar.refusal.forbidden': 'Вы не можете вести рабочий календарь этой компании.',
  'hr.calendar.refusal.failed': 'Не удалось изменить календарь. Ничего не изменено.',
  'hr.calendar.column.changed': 'Кем и когда изменено',
  'hr.calendar.day.changedBy': 'Кем изменено',
  'hr.calendar.day.changedAt': 'Когда изменено',
  'hr.calendar.changed.none': '—',
  'hr.calendar.refusal.calendar_year_not_taken':
    'Этот год ещё не является календарём компании. Сначала возьмите правила страны.',
  'hr.calendar.refusal.calendar_day_cancelled': 'Этот день отменён, его нельзя изменить.',
  'hr.calendar.refusal.calendar_day_exists': 'На эту дату уже есть день этой компании.',
}

const kk: Record<string, string> = {
  // -- жұмыс күндерінің күнтізбесі (HR slice H9, build row H9-3, BP-HR-91) --
  'hr.calendar.title': 'Жұмыс күндерінің күнтізбесі',
  'hr.calendar.lede':
    'Жылдың жұмыс күндері: мереке күндері, көшірілген демалыс күндері және қысқартылған күндер.',
  'hr.calendar.listPane': 'Жылдың күндері',
  'hr.calendar.listTitle': '{year} жылдың күндері',
  'hr.calendar.empty.title': 'Бұл жылда ерекше күндер жоқ',
  'hr.calendar.empty.text.own':
    'Қарапайым дүйсенбі — жұма күні жұмыс күні, ол тізімде жоқ.',
  'hr.calendar.empty.text.noDefault':
    '{year} жылға ел ережесі жоқ. Осы компанияның күнтізбесін ашып, жылдың күндерін енгізіңіз.',
  'hr.calendar.column.date': 'Күні',
  'hr.calendar.column.kind': 'Түрі',
  'hr.calendar.column.name': 'Атауы',
  'hr.calendar.column.source': 'Қайсынан',
  'hr.calendar.kind.public_holiday': 'Мереке күні',
  'hr.calendar.kind.day_off_moved': 'Көшірілген демалыс күні',
  'hr.calendar.kind.worked_instead': 'Демалыс орнына жұмыс күні',
  'hr.calendar.kind.short_day': 'Қысқартылған күн',
  'hr.calendar.source.company': 'Компанияның өзі',
  'hr.calendar.source.country': 'Ел ережесі',
  'hr.calendar.year.label': 'Жыл',
  'hr.calendar.year.show': 'Жылды көрсету',
  'hr.calendar.year.invalid': 'Жылды жазыңыз: 1900-ден 2999-ға дейінгі сан.',
  'hr.calendar.state.company': 'Бұл жыл — компанияның күнтізбесі.',
  'hr.calendar.state.country': 'Бұл жыл әлі ел ережесінде. Оны алыңыз — сонда ол компанияның күнтізбесі болар.',
  'hr.calendar.state.noCountryDefault':
    '{year} жылға ел ережесі жоқ. Осы компанияның күнтізбесін сол жылға ашыңыз.',
  'hr.calendar.schedule': 'Кесте: аптасына 5 күн, күніне {hours} сағат',
  'hr.calendar.takeOver': 'Ел ережесін алу',
  'hr.calendar.takeOver.title': '{year} жылға ел ережесін аласыз ба?',
  'hr.calendar.takeOver.body':
    'Ел күндері осы компанияның күндері болар. Одан кейін компания оларды өзгерте алады.',
  'hr.calendar.takeOver.confirm': 'Алу',
  'hr.calendar.openYear': '{year} жылға компанияның күнтізбесін ашу',
  'hr.calendar.openYear.title': '{year} жылға осы компанияның күнтізбесін ашасыз ба?',
  'hr.calendar.openYear.body':
    'Жыл бос басталады: жылдың күндерін өзіңіз енгізесіз. Одан кейін компания оларды өзгерте алады.',
  'hr.calendar.openYear.confirm': 'Ашу',
  'hr.calendar.takenOver': 'Енді бұл жыл — компанияның күнтізбесі.',
  'hr.calendar.day.pair': 'Ауыстырудың екінші күні',
  'hr.calendar.grid': 'Жылдың айлық торы',
  'hr.calendar.month.prev': 'Алдыңғы ай',
  'hr.calendar.month.next': 'Келесі ай',
  'hr.calendar.notInstalled': 'HR модулі бұл компанияда орнатылмаған.',
  'hr.calendar.refusal.calendar_year_taken': 'Бұл жыл компанияның күнтізбесі болып табылды.',
  'hr.calendar.refusal.forbidden': 'Сіз осы компанияның жұмыс күнтізбесін жүргізе алмайсыз.',
  'hr.calendar.refusal.failed': 'Күнтізбені өзгерту мүмкін болмады. Ештеңе өзгерген жоқ.',
  'hr.calendar.column.changed': 'Кім және қашан өзгерділді',
  'hr.calendar.day.changedBy': 'Кім өзгертті',
  'hr.calendar.day.changedAt': 'Қашан өзгерді',
  'hr.calendar.changed.none': '—',
  'hr.calendar.refusal.calendar_year_not_taken':
    'Бұл жыл әлі компанияның күнтізбесі емес. Алдымен ел ережесін алыңыз.',
  'hr.calendar.refusal.calendar_day_cancelled': 'Бұл күн жойылған, оны өзгертуге болмайды.',
  'hr.calendar.refusal.calendar_day_exists': 'Бұл күнге компанияның күні бар.',
}

/** The words of the working calendar in the three languages of the screen. */
export const hrCalendarMessages = { en, ru, kk }
