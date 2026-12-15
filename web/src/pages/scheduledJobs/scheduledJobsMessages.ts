/** scheduledJobsMessages — BP-DESIGNER-20. Catalog of the Scheduled jobs admin screen, en/ru/kk.
 *  The ru/kk wording is a machine draft: a native speaker checks it (same note as navMessages.ts). */
type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'scheduledJobs.eyebrow': ['Company administration', 'Администрирование организации', 'Ұйымды әкімшілендіру'],
  'scheduledJobs.title': ['Scheduled jobs', 'Задания по расписанию', 'Кесте бойынша тапсырмалар'],
  'scheduledJobs.lede': [
    'Start a process automatically at a fixed interval, for example the weekly maintenance plan.',
    'Запускайте процесс автоматически через равные промежутки времени, например еженедельный план обслуживания.',
    'Процесті тұрақты аралықпен автоматты түрде іске қосыңыз, мысалы апталық қызмет көрсету жоспары.',
  ],
  'scheduledJobs.new': ['New job', 'Новое задание', 'Жаңа тапсырма'],
  'scheduledJobs.list.label': ['Jobs', 'Задания', 'Тапсырмалар'],
  'scheduledJobs.col.title': ['Job', 'Задание', 'Тапсырма'],
  'scheduledJobs.col.interval': ['Every', 'Период', 'Аралық'],
  'scheduledJobs.col.next': ['Next run', 'Следующий запуск', 'Келесі іске қосу'],
  'scheduledJobs.col.state': ['State', 'Состояние', 'Күйі'],
  'scheduledJobs.state.on': ['On', 'Включено', 'Қосулы'],
  'scheduledJobs.state.off': ['Off', 'Выключено', 'Өшірулі'],
  'scheduledJobs.minutes': ['{n} min', '{n} мин', '{n} минут'],
  'scheduledJobs.loading': ['Loading scheduled jobs', 'Загрузка заданий', 'Тапсырмалар жүктелуде'],
  'scheduledJobs.retry': ['Try again', 'Повторить', 'Қайталау'],
  'scheduledJobs.empty': ['No scheduled jobs yet', 'Заданий по расписанию пока нет', 'Кесте бойынша тапсырма әлі жоқ'],
  'scheduledJobs.emptyText': [
    'Create a job to start a process on a timer.',
    'Создайте задание, чтобы запускать процесс по таймеру.',
    'Процесті таймер бойынша іске қосу үшін тапсырма жасаңыз.',
  ],
  'scheduledJobs.pick': ['Pick a job, or create a new one.', 'Выберите задание или создайте новое.', 'Тапсырманы таңдаңыз немесе жаңасын жасаңыз.'],
  'scheduledJobs.flagOff.title': ['Scheduled jobs are switched off', 'Задания по расписанию отключены', 'Кесте бойынша тапсырмалар өшірулі'],
  'scheduledJobs.flagOff.text': [
    'The platform operator has not enabled scheduled jobs for this installation. Nothing here runs yet.',
    'Оператор платформы не включил задания по расписанию для этой установки. Пока ничего не запускается.',
    'Платформа операторы бұл орнату үшін кесте бойынша тапсырмаларды қоспаған. Әзірге ештеңе іске қосылмайды.',
  ],
  'scheduledJobs.close': ['Close', 'Закрыть', 'Жабу'],
  'scheduledJobs.form.newTitle': ['New scheduled job', 'Новое задание по расписанию', 'Жаңа кестелік тапсырма'],
  'scheduledJobs.field.key': ['Key', 'Ключ', 'Кілт'],
  'scheduledJobs.field.keyHint': ['Fixed after creation.', 'Нельзя изменить после создания.', 'Жасалғаннан кейін өзгертілмейді.'],
  'scheduledJobs.field.title': ['Title', 'Название', 'Атауы'],
  'scheduledJobs.field.definition': ['Process', 'Процесс', 'Үдеріс'],
  'scheduledJobs.field.interval': ['Interval, minutes', 'Период, минуты', 'Аралық, минут'],
  'scheduledJobs.field.anchor': ['First run', 'Первый запуск', 'Алғашқы іске қосу'],
  'scheduledJobs.field.variables': ['Start variables (JSON object)', 'Начальные переменные (JSON-объект)', 'Бастапқы айнымалылар (JSON нысаны)'],
  'scheduledJobs.err.required': ['Fill in this field.', 'Заполните это поле.', 'Бұл өрісті толтырыңыз.'],
  'scheduledJobs.err.interval': ['Enter a whole number of minutes from 5 to 10080.', 'Введите целое число минут от 5 до 10080.', 'Минуттың бүтін санын енгізіңіз: 5-тен 10080-ге дейін.'],
  'scheduledJobs.err.variables': ['Enter a JSON object, for example \'{\'"site": "A"\'}\'.', 'Введите JSON-объект, например \'{\'"site": "A"\'}\'.', 'JSON нысанын енгізіңіз, мысалы \'{\'"site": "A"\'}\'.'],
  'scheduledJobs.save': ['Save', 'Сохранить', 'Сақтау'],
  'scheduledJobs.enable': ['Switch on', 'Включить', 'Қосу'],
  'scheduledJobs.disable': ['Switch off', 'Выключить', 'Өшіру'],
  'scheduledJobs.toast.saved': ['Job saved', 'Задание сохранено', 'Тапсырма сақталды'],
  'scheduledJobs.toast.on': ['Job switched on', 'Задание включено', 'Тапсырма қосылды'],
  'scheduledJobs.toast.off': ['Job switched off', 'Задание выключено', 'Тапсырма өшірілді'],
  'scheduledJobs.detail.lastRun': ['Last run', 'Последний запуск', 'Соңғы іске қосу'],
  'scheduledJobs.detail.never': ['Never', 'Не запускалось', 'Іске қосылмаған'],
  'scheduledJobs.detail.failures': ['Failures in a row', 'Сбоев подряд', 'Қатарынан сәтсіздік'],
  'scheduledJobs.error.invalid_scope_node': ['The scope node is not allowed.', 'Узел области недоступен.', 'Аймақ торабына рұқсат жоқ.'],
  'scheduledJobs.error.forbidden': [
    'You may not start this process, so you cannot schedule it.',
    'Вы не можете запускать этот процесс, поэтому не можете назначить его по расписанию.',
    'Сіз бұл процесті іске қоса алмайсыз, сондықтан оны кестеге қоя алмайсыз.',
  ],
  'scheduledJobs.error.api_token_not_allowed': [
    'Sign in as a person to create or switch on a job; an API token cannot.',
    'Войдите как человек, чтобы создать или включить задание; токен API не подходит.',
    'Тапсырманы жасау немесе қосу үшін адам ретінде кіріңіз; API токені жарамайды.',
  ],
  'scheduledJobs.error.generic': ['The job could not be saved. Check the fields and try again.', 'Не удалось сохранить задание. Проверьте поля и повторите.', 'Тапсырманы сақтау мүмкін болмады. Өрістерді тексеріп, қайталаңыз.'],
}

function build(i: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[i]]))
}

export const scheduledJobsMessages: Record<'en' | 'ru' | 'kk', Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}
