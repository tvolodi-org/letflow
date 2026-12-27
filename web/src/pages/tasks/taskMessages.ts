/** Messages of the task inbox (T-1380 / GATE B R3): en / ru / kk. The action words (Post, Approve, Reverse) name the node of
 *  a stock flow; any other node keeps its own name. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface TaskMessages {
  title: string
  close: string
  eyebrow: string
  lede: string
  listPane: string
  filterMe: string
  filterGroup: string
  filterAll: string
  searchPlaceholder: string
  emptyTitle: string
  /** SR-13 (T-4481): the title of an empty list names the status the user picked. */
  emptyTitlePending: string
  emptyTitleCompleted: string
  emptyTitleCancelled: string
  emptyText: string
  pickTask: string
  colTask: string
  colDocument: string
  /** SR-13 (T-4481): the columns of the task list that the server can order by. */
  colCreated: string
  colStatus: string
  colIssuer: string
  colAssignee: string
  colInstance: string
  /** SR-13 (T-4481): the status filter and its values. */
  statusFilter: string
  statusAll: string
  statusPending: string
  statusCompleted: string
  statusCancelled: string
  /** SR-13 (T-4481): the direction a sorted column is in, read out by a screen reader. */
  sortAsc: string
  sortDesc: string
    issuedBy: string
  linesOne: string
  linesMany: string
  moreLines: string
  claim: string
  claiming: string
  complete: string
  completing: string
  actions: Record<string, string>
  done: Record<string, string>
  claimed: string
  claimedHint: string
  noPermission: string
  loadingTask: string
  taskNotFound: string
  documentHeading: string
  documentUnavailable: string
  noDocument: string
  openDocument: string
  linesHeading: string
  colItem: string
  colUnit: string
  colLot: string
  colQuantity: string
  definition: string
  correlation: string
  created: string
  number: string
  kind: string
  state: string
  states: Record<string, string>
  orgUnit: string
  location: string
  from: string
  to: string
  /** Totals row under the lines (T-2019). */
  totalQuantity: string
  responsible: string
  totalLines: string
  /** Row of a two-sided document: "From -> to". */
  fromTo: string
  note: string
  plannedPeriod: string
  taskForm: string
  reviewedOne: string
  reviewedMany: string
  /** Separation-of-duties refusal, per action kind. */
  sod: Record<string, string>
  sodHint: Record<string, string>
  errAlreadyTaken: string
  errNotHeld: string
  errNotPending: string
  errInsufficientStock: string
  errLocationFrozen: string
  /** REQ-766 criterion 4: the same refusal, naming the count that holds the locations. */
  errLocationFrozenBy: string
  errGeneric: string
  errModuleUpgrade: string
  errForbidden: string
  errConflict: string
  errDocumentChanged: string
  errMasterRetired: string
  /** T-3303: the Cancel action on the first task of an instance the caller started. */
  cancel: string
  cancelTitle: string
  cancelBody: string
  cancelConfirm: string
  cancelDone: string
  cancelFailed: string
  /** One-line hints under the fields of the tenant-creation form (task node tenant_data), keyed by field name. */
  tenantDataHints: Record<'slug' | 'name' | 'hostname' | 'realm_id' | 'admin_email' | 'tenant_type' | 'language', string>
  /** T-4268: the sentence under the field when the server refuses the tenant-creation form (closed codes of TenantDataPrecheck). */
  tenantDataRefusals: Record<TenantDataRefusalCode, string>
  /** joins the allowed address suffixes in the hostname refusal ('or' in the UI language) */
  tenantDataOr: string
}

export type TenantDataRefusalCode =
  | 'slug_invalid' | 'slug_reserved' | 'slug_taken' | 'slug_purged' | 'name_invalid'
  | 'hostname_invalid' | 'hostname_suffix' | 'hostname_no_suffix' | 'hostname_taken' | 'email_invalid' | 'provisioner_not_configured'

export const TASK_MESSAGES: Record<UiLocale, TaskMessages> = {
  en: {
    title: 'My Tasks', close: 'Close', eyebrow: 'Work', lede: 'Documents waiting for you to post, approve or reverse them.', listPane: 'Tasks',
    filterMe: 'My Tasks', filterGroup: 'Group Tasks', filterAll: 'All Tasks',
    searchPlaceholder: 'Search tasks…',
    emptyTitle: 'No tasks',
    emptyTitlePending: 'No pending tasks',
    emptyTitleCompleted: 'No completed tasks',
    emptyTitleCancelled: 'No cancelled tasks',
    emptyText: 'Nothing is waiting for you in this view.', pickTask: 'Select a task to see its document.',
    colTask: 'Task', colDocument: 'Document', issuedBy: 'Issued by',
    colCreated: 'Created', colStatus: 'Status', colIssuer: 'Issuer', colAssignee: 'Assignee',
    colInstance: 'Instance ID',
    statusFilter: 'Status', statusAll: 'All statuses', statusPending: 'Pending',
    statusCompleted: 'Completed', statusCancelled: 'Cancelled',
    sortAsc: 'ascending', sortDesc: 'descending',
    linesOne: '1 line', linesMany: '{n} lines', moreLines: '+{n} more',
    claim: 'Claim', claiming: 'Claiming…', complete: 'Complete', completing: 'Working…',
    actions: { post: 'Post', approve: 'Approve', reverse: 'Reverse' },
    done: { post: 'Posted', approve: 'Approved', reverse: 'Reversed', other: 'Task completed' },
    claimed: 'Task claimed', claimedHint: 'The task is yours now.',
    noPermission: 'You can view this task but not act on it.',
    loadingTask: 'Loading task…', taskNotFound: 'Task not found',
    documentHeading: 'Document', documentUnavailable: 'Document not available', noDocument: 'This task has no document', openDocument: 'Open in the documents list', linesHeading: 'Lines',
    colItem: 'Item', colUnit: 'Unit', colLot: 'Lot', colQuantity: 'Quantity',
    definition: 'Process', correlation: 'Correlation key', created: 'Created', number: 'Number', kind: 'Kind', state: 'State', states: { draft: 'Draft', issued: 'Issued', posted: 'Posted', reversed: 'Reversed', cancelled: 'Cancelled' },
    orgUnit: 'Department', location: 'Location', from: 'From', to: 'To', totalQuantity: 'Total quantity', responsible: 'Material responsible', totalLines: 'Lines', fromTo: 'From {from} to {to}', note: 'Note', plannedPeriod: 'Planned period',
    taskForm: 'Task form', reviewedOne: 'Reviewed document: ', reviewedMany: 'Reviewed documents: ',
    sod: {
      approve: 'A different person must approve this document.',
      post: 'A different person must post this document.',
      reverse: 'A different person must reverse this document.',
      other: 'A different person must do this step.',
    },
    sodHint: {
      approve: 'You issued this document; a different person must approve it.',
      post: 'You issued this document; a different person must post it.',
      reverse: 'You issued this document; a different person must reverse it.',
      other: 'You issued this document; a different person must do this step.',
    },
    errAlreadyTaken: 'Someone else has already taken this task.',
    errNotHeld: 'You do not hold the role this task is for.',
    errNotPending: 'This task is no longer pending.',
    errInsufficientStock: 'Not enough stock to post this document.',
    errLocationFrozen: 'A stock count has frozen these locations. Complete this task after the count ends or is cancelled.',
    errLocationFrozenBy: 'A stock count has frozen these locations. Complete this task after the count ends or is cancelled. The count is {held_by}.',
    errGeneric: 'The action failed. Try again.',
    errModuleUpgrade: 'This company needs an upgrade of the module before this action works. A tenant administrator must run the module upgrade (Administration > Modules) or ask the platform operator. Trying again will not help.',
    errForbidden: 'You do not have permission to do this. Ask your tenant administrator.',
    errConflict: 'This item was changed by someone else. Reload the page and check its current state.',
    errDocumentChanged: 'This document was changed or cancelled after it was issued. Reopen the document and check its current state.',
    errMasterRetired: 'An item, unit, lot, place, department or person on this document has been retired since it was issued. Ask an administrator to restore it, or cancel the document.',
    cancel: 'Cancel start', cancelTitle: 'Cancel this start?', cancelConfirm: 'Cancel the instance',
    cancelBody: 'This cancels the instance you started from this task. The task and everything the process started will end. This cannot be undone.',
    cancelDone: 'The instance is cancelled.', cancelFailed: 'The instance could not be cancelled.',
    tenantDataHints: {
      slug: 'A short lowercase id; it becomes the sign-in realm. It stays taken for good, even after the tenant is deactivated, and some names (admin, api, www, demo…) are reserved.',
      name: 'The display name of the company.',
      hostname: 'The web address of the company. Leave it empty and the address becomes the short name, a dot and the first allowed ending. If no ending is allowed on this installation, it stays empty. If you type it, it must end with an allowed ending, and its DNS and TLS must exist or the address will not open.',
      realm_id: 'Leave empty when an administrator e-mail is given (the process makes the realm and mails the invitation); fill it only for a realm that already exists.',
      admin_email: 'The first administrator of the company; this address gets the invitation.',
      tenant_type: 'production = a real company; test = a rehearsal.',
      language: 'The default language of the tenant and of the invitation; empty = English.',
    },
    tenantDataRefusals: {
      slug_invalid: 'This id cannot be used. Use 1 to 63 lowercase letters, digits or hyphens.',
      slug_reserved: 'This id is reserved. Choose another one.',
      slug_taken: 'This id is already taken by another company. Choose another one.',
      slug_purged: 'This id belonged to a company that was deleted and cannot be used again. Choose another one.',
      name_invalid: 'This name cannot be used. Check its length.',
      hostname_invalid: 'This address is not allowed. It must be one label in front of an allowed suffix, and the label must not be reserved.',
      hostname_suffix: 'The address must end with {suffixes}, with one label in front that is not reserved.',
      hostname_no_suffix: 'No company address is allowed on this server yet.',
      hostname_taken: 'This address already belongs to another company. Choose another one.',
      email_invalid: 'This is not a valid e-mail address.',
      provisioner_not_configured: 'A realm cannot be made automatically here yet. Fill in the existing realm id, or leave the e-mail empty.',
    },
    tenantDataOr: ' or ',
  },
  ru: {
    title: 'Мои задачи', close: 'Закрыть', eyebrow: 'Работа', lede: 'Документы, которые ждут проведения, утверждения или сторнирования.', listPane: 'Задачи',
    filterMe: 'Мои задачи', filterGroup: 'Задачи группы', filterAll: 'Все задачи',
    searchPlaceholder: 'Поиск задач…',
    emptyTitle: 'Нет задач',
    emptyTitlePending: 'Нет задач в ожидании',
    emptyTitleCompleted: 'Нет выполненных задач',
    emptyTitleCancelled: 'Нет отменённых задач',
    emptyText: 'В этом списке для вас ничего нет.', pickTask: 'Выберите задачу, чтобы увидеть документ.',
    colTask: 'Задача', colDocument: 'Документ', issuedBy: 'Оформил',
    colCreated: 'Создана', colStatus: 'Статус', colIssuer: 'Оформил', colAssignee: 'Исполнитель',
    colInstance: 'ID экземпляра',
    statusFilter: 'Статус', statusAll: 'Все статусы', statusPending: 'В ожидании',
    statusCompleted: 'Выполнена', statusCancelled: 'Отменена',
    sortAsc: 'по возрастанию', sortDesc: 'по убыванию',
    linesOne: '1 строка', linesMany: 'Строк: {n}', moreLines: 'ещё {n}',
    claim: 'Взять в работу', claiming: 'Беру…', complete: 'Выполнить', completing: 'Выполняется…',
    actions: { post: 'Провести', approve: 'Утвердить', reverse: 'Сторнировать' },
    done: { post: 'Проведено', approve: 'Утверждено', reverse: 'Сторнировано', other: 'Задача выполнена' },
    claimed: 'Задача взята', claimedHint: 'Теперь задача за вами.',
    noPermission: 'Вы можете смотреть задачу, но не выполнять её.',
    loadingTask: 'Загрузка задачи…', taskNotFound: 'Задача не найдена',
    documentHeading: 'Документ', documentUnavailable: 'Документ недоступен', noDocument: 'У этой задачи нет документа', openDocument: 'Открыть в списке документов', linesHeading: 'Строки',
    colItem: 'Номенклатура', colUnit: 'Ед. изм.', colLot: 'Партия', colQuantity: 'Количество',
    definition: 'Процесс', correlation: 'Ключ корреляции', created: 'Создана', number: 'Номер', kind: 'Вид', state: 'Состояние', states: { draft: 'Черновик', issued: 'Оформлен', posted: 'Проведён', reversed: 'Сторнирован', cancelled: 'Отменён' },
    orgUnit: 'Подразделение', location: 'Место', from: 'Откуда', to: 'Куда', totalQuantity: 'Общее количество', responsible: 'Материально ответственный', totalLines: 'Строк', fromTo: 'От {from} к {to}', note: 'Примечание', plannedPeriod: 'Плановый период',
    taskForm: 'Форма задачи', reviewedOne: 'Проверенный документ: ', reviewedMany: 'Проверенные документы: ',
    sod: {
      approve: 'Этот документ должен утвердить другой человек.',
      post: 'Этот документ должен провести другой человек.',
      reverse: 'Этот документ должен сторнировать другой человек.',
      other: 'Этот шаг должен выполнить другой человек.',
    },
    sodHint: {
      approve: 'Вы оформили этот документ; утвердить его должен другой человек.',
      post: 'Вы оформили этот документ; провести его должен другой человек.',
      reverse: 'Вы оформили этот документ; сторнировать его должен другой человек.',
      other: 'Вы оформили этот документ; этот шаг должен выполнить другой человек.',
    },
    errAlreadyTaken: 'Эту задачу уже взял кто-то другой.',
    errNotHeld: 'У вас нет роли, на которую назначена эта задача.',
    errNotPending: 'Задача уже не ожидает выполнения.',
    errInsufficientStock: 'Недостаточно остатка для проведения документа.',
    errLocationFrozen: 'Эти места хранения заморожены инвентаризацией. Завершите задачу после окончания или отмены инвентаризации.',
    errLocationFrozenBy: 'Эти места хранения заморожены инвентаризацией. Завершите задачу после окончания или отмены инвентаризации. Инвентаризация: {held_by}.',
    errGeneric: 'Не удалось выполнить действие. Повторите попытку.',
    errModuleUpgrade: 'Этой компании нужно обновить модуль, прежде чем это действие заработает. Администратор организации должен запустить обновление модуля (Администрирование > Модули) или обратиться к оператору платформы. Повтор не поможет.',
    errForbidden: 'У вас нет прав на это действие. Обратитесь к администратору организации.',
    errConflict: 'Запись изменил кто-то другой. Обновите страницу и проверьте её текущее состояние.',
    errDocumentChanged: 'Документ изменён или отменён после выпуска. Откройте документ заново и проверьте его текущее состояние.',
    errMasterRetired: 'Номенклатура, единица, партия, место, подразделение или сотрудник из этого документа выведены из использования после выпуска. Попросите администратора восстановить запись или отмените документ.',
    cancel: 'Отменить запуск', cancelTitle: 'Отменить этот запуск?', cancelConfirm: 'Отменить экземпляр',
    cancelBody: 'Это отменит экземпляр, который вы запустили из этой задачи. Задача и всё, что запустил процесс, будут завершены. Отменить это нельзя.',
    cancelDone: 'Экземпляр отменён.', cancelFailed: 'Не удалось отменить экземпляр.',
    tenantDataHints: {
      slug: 'Короткий идентификатор из строчных букв; он становится именем realm для входа. Остаётся занятым навсегда, даже после деактивации компании; часть имён (admin, api, www, demo…) зарезервирована.',
      name: 'Отображаемое название компании.',
      hostname: 'Веб-адрес компании. Если оставить пустым, адрес станет коротким именем, точкой и первым разрешённым окончанием. Если на этой установке нет разрешённых окончаний, адрес останется пустым. Если вы вводите его сами, он должен заканчиваться разрешённым окончанием, а DNS и TLS должны быть настроены, иначе адрес не откроется.',
      realm_id: 'Оставьте пустым, если указан e-mail администратора (процесс создаст realm и отправит приглашение); заполняйте только для уже существующего realm.',
      admin_email: 'Первый администратор компании; на этот адрес придёт приглашение.',
      tenant_type: 'production — настоящая компания; test — репетиция.',
      language: 'Язык компании по умолчанию и язык приглашения; пусто — английский.',
    },
    tenantDataRefusals: {
      slug_invalid: 'Этот идентификатор использовать нельзя. Нужно от 1 до 63 строчных букв, цифр или дефисов.',
      slug_reserved: 'Этот идентификатор зарезервирован. Выберите другой.',
      slug_taken: 'Этот идентификатор уже занят другой компанией. Выберите другой.',
      slug_purged: 'Этот идентификатор принадлежал удалённой компании и не может использоваться снова. Выберите другой.',
      name_invalid: 'Это название использовать нельзя. Проверьте длину.',
      hostname_invalid: 'Этот адрес не разрешён. Это должна быть одна метка перед разрешённым суффиксом, и метка не должна быть зарезервирована.',
      hostname_suffix: 'Адрес должен заканчиваться на {suffixes}, перед ним одна метка, не зарезервированная.',
      hostname_no_suffix: 'На этом сервере пока не разрешён ни один адрес компании.',
      hostname_taken: 'Этот адрес уже принадлежит другой компании. Выберите другой.',
      email_invalid: 'Это не похоже на адрес e-mail.',
      provisioner_not_configured: 'Автоматически создать realm здесь пока нельзя. Укажите идентификатор существующего realm или оставьте e-mail пустым.',
    },
    tenantDataOr: ' или ',
  },
  kk: {
    title: 'Менің тапсырмаларым', close: 'Жабу', eyebrow: 'Жұмыс', lede: 'Өткізуді, бекітуді немесе сторнолауды күтетін құжаттар.', listPane: 'Тапсырмалар',
    filterMe: 'Менің тапсырмаларым', filterGroup: 'Топ тапсырмалары', filterAll: 'Барлық тапсырмалар',
    searchPlaceholder: 'Тапсырмаларды іздеу…',
    emptyTitle: 'Тапсырма жоқ',
    emptyTitlePending: 'Күтіп тұрған тапсырма жоқ',
    emptyTitleCompleted: 'Орындалған тапсырма жоқ',
    emptyTitleCancelled: 'Бас тартылған тапсырма жоқ',
    emptyText: 'Бұл тізімде сізді ешнәрсе күтіп тұрған жоқ.', pickTask: 'Құжатты көру үшін тапсырманы таңдаңыз.',
    colTask: 'Тапсырма', colDocument: 'Құжат', issuedBy: 'Рәсімдеген',
    colCreated: 'Құрылған', colStatus: 'Күй', colIssuer: 'Рәсімдеген', colAssignee: 'Орындаушы',
    colInstance: 'Дана ID',
    statusFilter: 'Күй', statusAll: 'Барлық күйлер', statusPending: 'Күтіп тұр',
    statusCompleted: 'Орындалды', statusCancelled: 'Бас тартылды',
    sortAsc: 'өсу бойынша', sortDesc: 'азаю бойынша',
    linesOne: '1 жол', linesMany: 'Жол саны: {n}', moreLines: 'тағы {n}',
    claim: 'Жұмысқа алу', claiming: 'Алынуда…', complete: 'Орындау', completing: 'Орындалуда…',
    actions: { post: 'Өткізу', approve: 'Бекіту', reverse: 'Сторнолау' },
    done: { post: 'Өткізілді', approve: 'Бекітілді', reverse: 'Сторнолады', other: 'Тапсырма орындалды' },
    claimed: 'Тапсырма алынды', claimedHint: 'Енді тапсырма сізде.',
    noPermission: 'Тапсырманы көруге болады, бірақ орындауға болмайды.',
    loadingTask: 'Тапсырма жүктелуде…', taskNotFound: 'Тапсырма табылмады',
    documentHeading: 'Құжат', documentUnavailable: 'Құжат қолжетімсіз', noDocument: 'Бұл тапсырмада құжат жоқ', openDocument: 'Құжаттар тізімінде ашу', linesHeading: 'Жолдар',
    colItem: 'Номенклатура', colUnit: 'Өлшем бірлігі', colLot: 'Партия', colQuantity: 'Саны',
    definition: 'Процесс', correlation: 'Корреляция кілті', created: 'Құрылған', number: 'Нөмірі', kind: 'Түрі', state: 'Күйі', states: { draft: 'Жоба', issued: 'Рәсімделген', posted: 'Өткізілген', reversed: 'Сторнолған', cancelled: 'Бас тартылған' },
    orgUnit: 'Бөлімше', location: 'Орын', from: 'Қайдан', to: 'Қайда', totalQuantity: 'Жалпы саны', responsible: 'Материалдық жауапты', totalLines: 'Жолдар', fromTo: 'Қайдан {from} қайда {to}', note: 'Ескертпе', plannedPeriod: 'Жоспарлы кезең',
    taskForm: 'Тапсырма формасы', reviewedOne: 'Тексерілген құжат: ', reviewedMany: 'Тексерілген құжаттар: ',
    sod: {
      approve: 'Бұл құжатты басқа адам бекітуі керек.',
      post: 'Бұл құжатты басқа адам өткізуі керек.',
      reverse: 'Бұл құжатты басқа адам сторнолауы керек.',
      other: 'Бұл қадамды басқа адам орындауы керек.',
    },
    sodHint: {
      approve: 'Бұл құжатты сіз рәсімдедіңіз; оны басқа адам бекітуі керек.',
      post: 'Бұл құжатты сіз рәсімдедіңіз; оны басқа адам өткізуі керек.',
      reverse: 'Бұл құжатты сіз рәсімдедіңіз; оны басқа адам сторнолауы керек.',
      other: 'Бұл құжатты сіз рәсімдедіңіз; бұл қадамды басқа адам орындауы керек.',
    },
    errAlreadyTaken: 'Бұл тапсырманы басқа адам алып қойған.',
    errNotHeld: 'Сізде бұл тапсырма тағайындалған рөл жоқ.',
    errNotPending: 'Тапсырма енді күтуде емес.',
    errInsufficientStock: 'Құжатты өткізуге қалдық жеткіліксіз.',
    errLocationFrozen: 'Бұл сақтау орындарын түгендеу тоңазытты. Тапсырманы түгендеу аяқталғаннан немесе бас тартылғаннан кейін орындаңыз.',
    errLocationFrozenBy: 'Бұл сақтау орындарын түгендеу тоңазытты. Тапсырманы түгендеу аяқталғаннан немесе бас тартылғаннан кейін орындаңыз. Түгендеу: {held_by}.',
    errGeneric: 'Әрекет орындалмады. Қайталап көріңіз.',
    errModuleUpgrade: 'Бұл әрекет жұмыс істеуі үшін компанияға модульді жаңарту керек. Ұйым әкімшісі модульді жаңартуы (Әкімшілік > Модульдер) немесе платформа операторына хабарласуы тиіс. Қайталау көмектеспейді.',
    errForbidden: 'Бұл әрекетке рұқсатыңыз жоқ. Ұйым әкімшісіне хабарласыңыз.',
    errConflict: 'Жазбаны басқа адам өзгертті. Бетті жаңартып, ағымдағы күйін тексеріңіз.',
    errDocumentChanged: 'Құжат шығарылғаннан кейін өзгертілді немесе бас тартылды. Құжатты қайта ашып, ағымдағы күйін тексеріңіз.',
    errMasterRetired: 'Бұл құжаттағы тауар, өлшем бірлігі, партия, орын, бөлімше немесе қызметкер шығарылғаннан кейін қолданыстан шығарылды. Әкімшіден жазбаны қалпына келтіруін сұраңыз немесе құжаттан бас тартыңыз.',
    cancel: 'Бастауды бас тарту', cancelTitle: 'Осы бастауды бас тартасыз ба?', cancelConfirm: 'Экземплярды бас тарту',
    cancelBody: 'Бұл осы тапсырмадан бастаған экземплярды бас тартады. Тапсырма және процестің бастаған барлығы тоқтайды. Оны кері қайтару мүмкін емес.',
    cancelDone: 'Экземпляр бас тартылды.', cancelFailed: 'Экземплярды бас тарту мүмкін болмады.',
    tenantDataHints: {
      slug: 'Кіші әріптерден тұратын қысқа идентификатор; ол кіру realm атына айналады. Компания өшірілгеннен кейін де мәңгі бос емес болып қалады; кейбір атаулар (admin, api, www, demo…) резервте.',
      name: 'Компанияның көрсетілетін атауы.',
      hostname: 'Компанияның веб-мекенжайы. Бос қалдырсаңыз, мекенжай қысқа атау, нүкте және бірінші рұқсат етілген жалғау болады. Бұл орнатуда рұқсат етілген жалғау болмаса, мекенжай бос қалады. Өзіңіз енгізсеңіз, ол рұқсат етілген жалғаумен аяқталуы керек, ал DNS пен TLS болмаса мекенжай ашылмайды.',
      realm_id: 'Әкімшінің e-mail мекенжайы берілсе, бос қалдырыңыз (процесс realm жасап, шақыру жібереді); тек бұрыннан бар realm үшін толтырыңыз.',
      admin_email: 'Компанияның бірінші әкімшісі; шақыру осы мекенжайға келеді.',
      tenant_type: 'production — нақты компания; test — жаттығу.',
      language: 'Компанияның және шақырудың әдепкі тілі; бос болса — ағылшын тілі.',
    },
    tenantDataRefusals: {
      slug_invalid: 'Бұл идентификаторды пайдалану мүмкін емес. 1-ден 63-ке дейін кіші әріп, сан немесе дефис қажет.',
      slug_reserved: 'Бұл идентификатор резервте. Басқасын таңдаңыз.',
      slug_taken: 'Бұл идентификаторды басқа компания алып қойған. Басқасын таңдаңыз.',
      slug_purged: 'Бұл идентификатор жойылған компанияға тиесілі болған, оны қайта пайдалану мүмкін емес. Басқасын таңдаңыз.',
      name_invalid: 'Бұл атауды пайдалану мүмкін емес. Ұзындығын тексеріңіз.',
      hostname_invalid: 'Бұл мекенжайға рұқсат жоқ. Рұқсат етілген жұрнақтың алдында бір белгі болуы керек, белгі резервте болмауы керек.',
      hostname_suffix: 'Мекенжай {suffixes} болып аяқталуы керек, алдында бір резервтелмеген белгі болуы тиіс.',
      hostname_no_suffix: 'Бұл серверде компания мекенжайына әзірге рұқсат жоқ.',
      hostname_taken: 'Бұл мекенжай басқа компанияға тиесілі. Басқасын таңдаңыз.',
      email_invalid: 'Бұл жарамды e-mail мекенжайы емес.',
      provisioner_not_configured: 'Мұнда realm-ді автоматты түрде жасау әзірге мүмкін емес. Бар realm идентификаторын көрсетіңіз немесе e-mail өрісін бос қалдырыңыз.',
    },
    tenantDataOr: ' немесе ',
  },
}
