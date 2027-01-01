/** stockHelpMessages — T-1560. Static help texts of the stock screens, en/ru/kk, flattened into catalogue ids
 *  `stock.help.<topic>.<part>`. Plain description only: no accounting or legal advice (the accountant confirms the
 *  money terms before pilot use). Stock is not frozen by default during a count (only a count ordered with the option
 *  "freeze locations" blocks postings, D-094); `counts.posting.noFreeze` and the counts help say so. The ru and kk texts are written by the developer and need a native-speaker check. */
import { flattenHelp, type HelpCommonText, type HelpTopicText } from '@/components/help/helpTopicText'
import type { StockHelpTopic } from './stockHelpTopics'

type Topics = Record<StockHelpTopic, HelpTopicText>

const commonEn: HelpCommonText = { link: 'Help', close: 'Close', back: 'Back to the screen', purpose: 'What this screen is for', tasks: 'Three common tasks', refusals: 'What a refusal means' }
const commonRu: HelpCommonText = { link: 'Справка', close: 'Закрыть', back: 'Назад к экрану', purpose: 'Для чего этот экран', tasks: 'Три частые задачи', refusals: 'Что значит отказ' }
const commonKk: HelpCommonText = { link: 'Анықтама', close: 'Жабу', back: 'Экранға оралу', purpose: 'Бұл экран не үшін', tasks: 'Үш жиі міндет', refusals: 'Бас тарту нені білдіреді' }

const en: Topics = {
  documents: {
    title: 'Help: stock documents',
    purpose: 'Stock documents (receipt, issue, write off, transfer, hand over, return, opening balance) are the only way stock changes. A draft changes nothing until it is issued and posted.',
    tasks: [
      'Press "New document", choose the kind, fill the header and the lines, and save the draft.',
      '"Save draft" keeps a draft. "Issue" hands it to a second person to post. "Post" issues and posts in one tap; stock changes.',
      'Press "Reverse" on a posted document to undo it, then make a new document with the right data.',
    ],
    refusals: [
      { title: 'The document is posted', body: 'A posted document is not edited. Reverse it instead and create a new one.' },
      { title: 'Posting is still pending', body: 'The document is waiting for the posting task. Wait a moment; if it stays, press "Retry posting".' },
      { title: 'The event time is in the future, or an item needs a lot', body: 'Set the event time to now or earlier. For items that are tracked by lot, give the lot on the line.' },
    ],
  },
  balances: {
    title: 'Help: stock balances',
    purpose: 'How much of each item lies at each department, storage place, responsible employee and lot now. Information only; nothing is changed here.',
    tasks: [
      'Use the filters to find an item, department, storage place or lot.',
      'Pick "Show the history of this balance" on a row to see the movements behind it.',
      'Choose an earlier date to see the balances as they were then; export the table to Excel if needed.',
    ],
    refusals: [
      { title: 'A balance you expect is missing', body: 'You see only the departments you have access to. Ask the administrator if you need another department.' },
      { title: 'This view is not available to you', body: 'Your access does not include this view. Ask the administrator.' },
      { title: 'The date cannot be in the future', body: 'Balances are shown as of today or an earlier date.' },
    ],
  },
  movements: {
    title: 'Help: stock movements',
    purpose: 'The journal of all posted stock changes, one row per entry. It shows what moved, where, when and with which document.',
    tasks: [
      'Narrow the journal with the filters: item, department, storage place, period.',
      'Pick a row to see its details and the document behind it.',
      'Remove a filter chip, or press "Clear filters", to see the whole journal.',
    ],
    refusals: [
      { title: 'A movement you expect is missing', body: 'You see only the movements of departments you may see. Ask the administrator if you need another department.' },
      { title: 'A reversed document shows two rows', body: 'A reversal is a new entry that cancels the first one. Both stay in the journal.' },
      { title: 'This view is not available to you', body: 'Your access does not include this view. Ask the administrator.' },
    ],
  },
  counts: {
    title: 'Help: stock counts',
    purpose: 'A count compares the stock on the shelves with the books: order a count, enter the counted quantities on the sheet, and post the differences.',
    tasks: [
      'Press "New count", choose what to count, and save; then press "Issue".',
      'Press "Open for counting", enter the counted quantity on each line, and press "Close sheet".',
      'Mark the sheet and the differences sheet as signed, then post the count.',
    ],
    refusals: [
      { title: 'Stock movements during a count: blocked only on request', body: 'By default, stock movements during counting are not blocked. A count ordered with the option "freeze storage places" refuses postings into its storage places until the count is posted or cancelled, or its time limit ends. Each difference is posted as a change: counted minus book quantity at the cut-off.' },
      { title: 'A reversed count cannot be posted again', body: 'Order a new count instead.' },
      { title: 'A closed sheet cannot be edited', body: 'After "Close sheet" the quantities are fixed. A signed count cannot be cancelled: post it and reverse it, or order a new count.' },
    ],
  },
  conclusions: {
    title: 'Help: conclusions',
    purpose: 'The register of import and export conclusions the company received from other organizations. It holds what was issued: number, date, kind, customs code, validity and the items under it. Nothing is printed here and nothing is issued.',
    tasks: [
      'Press "New conclusion", fill the number, the dates, the kind, the customs code and the items, and save the draft.',
      'Press "Register" on a draft to put it into the register. Only the issuer and the note stay editable: cancel it with a reason and enter a new one.',
      'Use the filters to find the conclusions of an item, a kind or a validity. "Ending" shows the ones that end within the warning days of the company.',
    ],
    refusals: [
      { title: 'The conclusion is registered already', body: 'A registered conclusion keeps only its issuer ("Issued by") and its note editable. Cancel it with a reason and enter a new one; "Copy to a new draft" makes a new draft of it.' },
      { title: 'The end date is before the start date', body: 'The validity runs from the start date to the end date. Correct the dates of the draft.' },
      { title: 'The item is unknown or inactive', body: 'Only an active item of the catalog can be put on a conclusion. Pick another item or make the item active again.' },
    ],
  },
}

const ru: Topics = {
  documents: {
    title: 'Справка: складские документы',
    purpose: 'Складские документы (поступление, выдача, списание, перемещение, передача, возврат, начальный остаток) — единственный способ изменить остатки. Черновик ничего не меняет, пока его не выпустят и не проведут.',
    tasks: [
      'Нажмите «Новый документ», выберите вид, заполните шапку и строки, сохраните черновик.',
      '«Сохранить черновик» — черновик, остатки те же. «Выдать в работу» — передать другому на проведение. «Провести» — выдать и провести сразу, остатки меняются.',
      'Нажмите «Сторнировать» на проведённом документе, чтобы отменить его, и создайте новый с верными данными.',
    ],
    refusals: [
      { title: 'Документ проведён', body: 'Проведённый документ не редактируется. Сторнируйте его и создайте новый.' },
      { title: 'Проведение ещё не завершено', body: 'Документ ждёт задачу проведения. Подождите; если не меняется, нажмите «Повторить проведение».' },
      { title: 'Время события в будущем или нужна партия', body: 'Укажите время события не позже текущего. Для товаров с учётом по партиям укажите партию в строке.' },
    ],
  },
  balances: {
    title: 'Справка: складские остатки',
    purpose: 'Сколько каждого товара лежит сейчас в каждом подразделении, месте хранения, у ответственного и в каждой партии. Только просмотр, здесь ничего не меняется.',
    tasks: [
      'Найдите товар, подразделение, место хранения или партию фильтрами.',
      'Выберите в строке «Показать историю остатка», чтобы увидеть движения за ним.',
      'Выберите более раннюю дату, чтобы увидеть остатки на тот день; при необходимости выгрузите таблицу в Excel.',
    ],
    refusals: [
      { title: 'Нужного остатка нет в списке', body: 'Вы видите только подразделения, к которым у вас есть доступ. Если нужно другое, обратитесь к администратору.' },
      { title: 'Этот просмотр вам недоступен', body: 'Ваши права не включают этот просмотр. Обратитесь к администратору.' },
      { title: 'Дата не может быть в будущем', body: 'Остатки показываются на сегодня или на более раннюю дату.' },
    ],
  },
  movements: {
    title: 'Справка: движения товара',
    purpose: 'Журнал всех проведённых изменений остатков: одна строка на запись. Показывает, что, куда, когда и каким документом двигалось.',
    tasks: [
      'Сузьте журнал фильтрами: товар, подразделение, место хранения, период.',
      'Выберите строку, чтобы увидеть подробности и документ-основание.',
      'Уберите фильтр или нажмите «Сбросить фильтры», чтобы увидеть весь журнал.',
    ],
    refusals: [
      { title: 'Нужного движения нет в журнале', body: 'Вы видите только движения подразделений, которые вам доступны. Если нужно другое, обратитесь к администратору.' },
      { title: 'У сторнированного документа две строки', body: 'Сторно — это новая запись, которая отменяет первую. Обе остаются в журнале.' },
      { title: 'Этот просмотр вам недоступен', body: 'Ваши права не включают этот просмотр. Обратитесь к администратору.' },
    ],
  },
  counts: {
    title: 'Справка: инвентаризации',
    purpose: 'Инвентаризация сверяет товар на полках с учётом: назначьте её, введите фактические количества в ведомости и проведите расхождения.',
    tasks: [
      'Нажмите «Новая инвентаризация», выберите, что считать, сохраните; затем нажмите «Выпустить».',
      'Нажмите «Открыть для подсчёта», введите фактическое количество в каждой строке и нажмите «Закрыть ведомость».',
      'Отметьте ведомость и ведомость расхождений подписанными, затем проведите инвентаризацию.',
    ],
    refusals: [
      { title: 'Движения во время подсчёта: блокируются только по заказу', body: 'По умолчанию движения товара во время подсчёта не блокируются. Подсчёт, заказанный с опцией «заморозить места хранения», отклоняет проводки в его места хранения, пока подсчёт не проведён, не отменён и не истёк срок. Каждое расхождение проводится как изменение: факт минус учёт на момент отсечки.' },
      { title: 'Сторнированную инвентаризацию нельзя провести повторно', body: 'Назначьте новую инвентаризацию.' },
      { title: 'Закрытую ведомость нельзя изменить', body: 'После «Закрыть ведомость» количества зафиксированы. Подписанную инвентаризацию нельзя отменить: проведите и сторнируйте её или назначьте новую.' },
    ],
  },
  conclusions: {
    title: 'Справка: заключения',
    purpose: 'Реестр заключений на ввоз и вывоз, полученных компанией от других организаций. Здесь хранится выданное: номер, дата, вид, код ТН ВЭД, срок действия и ТМЦ под ним. Здесь ничего не печатается и ничего не выдаётся.',
    tasks: [
      'Нажмите «Новое заключение», заполните номер, даты, вид, код ТН ВЭД и ТМЦ и сохраните черновик.',
      'Нажмите «Зарегистрировать» на черновике, чтобы он попал в реестр. Правится только «Кем выдано» и «Примечание»: заключение аннулируют и вводят заново.',
      'С помощью фильтров найдите заключения по ТМЦ, виду или сроку действия. «Заканчивается» показывает те, что кончаются за число дней из настроек компании.',
    ],
    refusals: [
      { title: 'Заключение уже зарегистрировано', body: 'У зарегистрированного заключения редактируются только «Кем выдано» и «Примечание». Аннулируйте его с причиной и введите новое; «Копировать в новый черновик» создаст из него новый черновик.' },
      { title: 'Дата окончания раньше даты начала', body: 'Срок действия идёт от даты начала до даты окончания. Исправьте даты в черновике.' },
      { title: 'ТМЦ не найден или неактивен', body: 'На заключение можно поставить только активный ТМЦ из каталога. Выберите другой ТМЦ или снова сделайте его активным.' },
    ],
  },
}

// kk: machine draft (D-234), to be checked by a speaker.
const kk: Topics = {
  documents: {
    title: 'Анықтама: қойма құжаттары',
    purpose: 'Қойма құжаттары (түсім, шығыс, есептен шығару, ауыстыру, тапсыру, қайтару, бастапқы қалдық) қалдықты өзгертудің жалғыз жолы. Жоба шығарылып, өткізілгенше ештеңені өзгертпейді.',
    tasks: [
      '«Жаңа құжат» батырмасын басып, түрін таңдап, тақырыбы мен жолдарын толтырып, жобаны сақтаңыз.',
      '«Жобаны сақтау» — жоба, қалдық өзгермейді. «Шығару» — өткізуге басқа адамға беру. «Жүргізу» — бірден шығарып өткізу, қалдық өзгереді.',
      'Өткізілген құжатты болдырмау үшін «Қайта жазу» батырмасын басып, дұрыс деректермен жаңасын жасаңыз.',
    ],
    refusals: [
      { title: 'Құжат өткізілген', body: 'Өткізілген құжат өңделмейді. Оны сторнолап, жаңасын жасаңыз.' },
      { title: 'Өткізу әлі аяқталмаған', body: 'Құжат өткізу тапсырмасын күтіп тұр. Күте тұрыңыз; өзгермесе, «Өткізуді қайталау» батырмасын басыңыз.' },
      { title: 'Оқиға уақыты болашақта немесе партия керек', body: 'Оқиға уақытын қазіргіден кешірек етпеңіз. Партия бойынша есептелетін тауарларға жолда партияны көрсетіңіз.' },
    ],
  },
  balances: {
    title: 'Анықтама: қойма қалдықтары',
    purpose: 'Әр тауардың әр бөлімшеде, сақтау орнында, жауапты адамда және партияда қазір қанша екені. Тек қарау үшін, мұнда ештеңе өзгермейді.',
    tasks: [
      'Тауарды, бөлімшені, сақтау орынын немесе партияны сүзгілермен табыңыз.',
      'Қалдықтың артындағы қозғалыстарды көру үшін жолда «Қалдық тарихын көрсету» таңдаңыз.',
      'Сол күнгі қалдықты көру үшін ертерек күнді таңдаңыз; қажет болса, кестені Excel-ге жүктеңіз.',
    ],
    refusals: [
      { title: 'Күткен қалдық жоқ', body: 'Сіз тек қолжетімді бөлімшелерді көресіз. Басқасы керек болса, әкімшіге хабарласыңыз.' },
      { title: 'Бұл көрініс сізге қолжетімсіз', body: 'Сіздің құқықтарыңыз бұл көріністі қамтымайды. Әкімшіге хабарласыңыз.' },
      { title: 'Күн болашақта болмауы керек', body: 'Қалдықтар бүгінге немесе ертерек күнге көрсетіледі.' },
    ],
  },
  movements: {
    title: 'Анықтама: тауар қозғалыстары',
    purpose: 'Қалдықтардың барлық өткізілген өзгерістері журналы: әр жазбаға бір жол. Не, қайда, қашан және қай құжатпен қозғалғанын көрсетеді.',
    tasks: [
      'Журналды сүзгілермен тарылтыңыз: тауар, бөлімше, сақтау орыны, кезең.',
      'Егжей-тегжейін және негіздеме құжатын көру үшін жолды таңдаңыз.',
      'Бүкіл журналды көру үшін сүзгіні алыңыз немесе «Сүзгілерді тазалау» батырмасын басыңыз.',
    ],
    refusals: [
      { title: 'Күткен қозғалыс жоқ', body: 'Сіз тек өзіңізге қолжетімді бөлімшелердің қозғалыстарын көресіз. Басқасы керек болса, әкімшіге хабарласыңыз.' },
      { title: 'Сторнолған құжатта екі жол бар', body: 'Сторно — біріншісін болдырмайтын жаңа жазба. Екеуі де журналда қалады.' },
      { title: 'Бұл көрініс сізге қолжетімсіз', body: 'Сіздің құқықтарыңыз бұл көріністі қамтымайды. Әкімшіге хабарласыңыз.' },
    ],
  },
  counts: {
    title: 'Анықтама: түгендеулер',
    purpose: 'Түгендеу сөредегі тауарды есеппен салыстырады: оны тағайындаңыз, тізімдемеге нақты мөлшерді енгізіңіз және айырмашылықтарды өткізіңіз.',
    tasks: [
      '«Жаңа түгендеу» батырмасын басып, нені санайтынын таңдап, сақтаңыз; содан кейін «Шығару» басыңыз.',
      '«Санауға ашу» батырмасын басып, әр жолға нақты мөлшерді енгізіп, «Тізімдемені жабу» басыңыз.',
      'Тізімдемені және айырмашылықтар тізімдемесін қол қойылған деп белгілеп, түгендеуді өткізіңіз.',
    ],
    refusals: [
      { title: 'Санау кезіндегі қозғалыс: тек сұраныс бойынша бұғатталады', body: 'Әдепкіде санау кезіндегі тауар қозғалыстары бұғатталмайды. «сақтау орындарын мұздату» опциясымен тапсырылған санау өз сақтау орындарына проводкаларды қабылдамайды, санау өткізілгенше, бас тартылғанша немесе мерзім біткенше. Әр айырмашылық өзгеріс ретінде өткізіледі: үзу сәтіндегі нақты мөлшер минус есеп.' },
      { title: 'Сторнолған түгендеуді қайта өткізуге болмайды', body: 'Жаңа түгендеу тағайындаңыз.' },
      { title: 'Жабылған тізімдемені өзгертуге болмайды', body: '«Тізімдемені жабу» басылғаннан кейін мөлшерлер бекітіледі. Қол қойылған түгендеуден бас тартуға болмайды: оны өткізіп, сторнолаңыз немесе жаңасын тағайындаңыз.' },
    ],
  },
  conclusions: {
    title: 'Анықтама: қорытындылар',
    purpose: 'Басқа ұйымдардан компания алған әкелу және әкету қорытындыларының тізімі. Мұнда берілгені сақталады: нөмір, күні, түрі, СЭҚ ТН коды, қолданылу мерзімі және оның ТМҚ-сы. Мұнда ештеңе басылып шығарылмайды және ештеңе берілмейді.',
    tasks: [
      '«Жаңа қорытынды» батырмасын басып, нөмір, күндерді, түрді, СЭҚ ТН кодын және ТМҚ-ны толтырып, жобаны сақтаңыз.',
      'Жобада «Тіркеу» батырмасын басыңыз: тіркелген қорытындыда өңгертілетін тек «Кім берген» және «Ескертпе», оны себебімен күші жойып, қайта енгізеді.',
      'Сүзгілермен ТМҚ, түр немесе қолданылу мерзімі бойынша қорытындыларды табыңыз: «Мерзімі аяқталуда» — компания параметріндегі күн саны ішінде аяқталатындары.',
    ],
    refusals: [
      { title: 'Қорытынды тіркелген', body: 'Тіркелген қорытындыда өңгертілетін тек «Кім берген» және «Ескертпе». Себебімен күші жойып, жаңасын енгізіңіз; «Жаңа жобаға көшіру» одан жаңа жоба жасайды.' },
      { title: 'Аяқталу күні басталу күнінен ерте', body: 'Қолданылу мерзімі басталу күнінен аяқталу күніне дейін болуы керек. Жобадағы күндерді түзетіңіз.' },
      { title: 'ТМҚ табылмады немесе белсенді емес', body: 'Қорытындыға каталогтағы тек белсенді ТМҚ қоюға болады. Басқа ТМҚ таңдаңыз немесе оны қайта белсенді етіңіз.' },
    ],
  },
}

export const helpEn = flattenHelp('stock', commonEn, en)
export const helpRu = flattenHelp('stock', commonRu, ru)
export const helpKk = flattenHelp('stock', commonKk, kk)
