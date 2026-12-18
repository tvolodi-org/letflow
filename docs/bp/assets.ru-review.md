# Assets: review of the Russian texts (T-3996)

Status: review only, for the owner and a native Russian-speaking accountant. No string was edited.
Read from `origin/main` of the product on 3 Dec 2026 (`git show origin/main:<path>`); every `file:line` below was read there.
Files read (the Russian block of each): `web/src/modules/assets/assetsMessages.ts` (card screen; Russian block starts at line 129),
`cardActionsMessages.ts` (Russian block at 39), `cardPhotosCatalog.ts` (Russian block at 71),
`counts/assetCountsMessages.ts`, `documents/documentsMessages.ts`. In the same folder the register (`register/registerMessages.ts`)
and help (`help/assetsHelpMessages.ts`) catalogs were located but NOT reviewed in this pass; kk is out of scope.

Scope result:
- Mobile (`apps/mobile/lib/i18n/l10n/app_ru.arb`): no assets key exists. A grep for asset/актив/инвентар/photo found only stock
  keys (`stock.count.*`, `stock.refusal.*`, lines 177-228) that belong to the stock area, not reviewed here. Gap: the mobile app has no asset screens.
- Server messages: the assets backend returns codes (`card_inactive`, `sides_equal` ...); the Russian text a user sees is the web catalog entry
  of that code, so server refusals are covered by the rows below. The Russian print forms (ДА-1..ДА-4) were not read.
- Missing keys: not found; the completeness test (`web/src/__tests__/catalog-completeness.test.ts`, named in `docs/assets/i18n-gaps.md`) enforces ru/kk presence. Not re-run here.

## Glossary (proposed standard terms)

Sources: none could be opened in this run, so EVERY source below is UNVERIFIED (named from memory, no clause numbers given).
Check each against the text before the owner accepts it.

| English (catalog) | Used today in ru | Proposed | Source (all UNVERIFIED) |
|---|---|---|---|
| fixed asset | Основное средство | keep | IAS 16 / НСФО 16 "Основные средства"; the ДА forms |
| depreciation | Износ | Амортизация | IAS 16 and IAS 38 in Russian ("амортизация"); "износ" is physical wear. In the Kazakhstan Tax Code "износ" has a tax sense: owner to decide which book this screen follows |
| depreciation method | Метод износа | Способ начисления амортизации | IAS 16 Russian text; ФСБУ 6/2020 (Russia, for wording only) |
| straight-line | Прямолинейный | Линейный способ | ФСБУ 6/2020; common accounting practice |
| acquisition cost | Стоимость приобретения | Первоначальная стоимость | IAS 16 "cost"; common practice for ОС |
| book value | Балансовая стоимость | Остаточная стоимость (or keep "Балансовая", owner to choose) | IAS 16 "carrying amount"; Kazakh practice says "остаточная" |
| holder / responsible person | держатель / МОЛ | Материально ответственное лицо (МОЛ) | Russian/Kazakh inventory practice (МОЛ); form ДА-1 header |
| register | регистр / реестр | one word, "реестр" | owner to choose; both occur today |
| retire (card) | Вывести / выведена | В архив / в архиве | no standard term; "вывод из эксплуатации" means a different business event |
| issue (document) | Выпустить | Оформить | common practice; counts already use "Назначить" for the same engine action |
| inventory count | Инвентаризация | keep | Russian "Методические указания по инвентаризации" (UNVERIFIED number); consistent in web and mobile |
| tenant | арендатор | организация / компания | "в этой компании" is already used in `web/src/modules/assets/counts/assetCountsMessages.ts` |

## Findings

Problem kinds: W wrong term, I inconsistent, M missing/unclear, S machine-sounding, T too technical.

### A. Wrong or non-standard accounting terms

| Place | Current | Problem | Proposed |
|---|---|---|---|
| web/src/modules/assets/assetsMessages.ts `section.depreciation` | Износ (справочно) | W: depreciation is "амортизация" | Амортизация (справочно) |
| :194 `field.accumulated` | Накопленный износ | W | Накопленная амортизация |
| :196 `field.asOf` | Износ на дату | W | Амортизация на дату |
| :197 `field.depMethod` | Метод износа | W | Способ начисления амортизации |
| :204 `field.depRate` | Ставка износа, % | W | Норма амортизации, % |
| :205 `depreciation.infoOnly` | Только справочная информация, не рассчитывается | W (same word) and S | Справочно, не рассчитывается системой |
| :198 `depMethod.straight_line` | Прямолинейный | W | Линейный |
| :199 `depMethod.reducing_balance` | Уменьшаемого остатка | S: a genitive without a head word | Способ уменьшаемого остатка |
| :193 `field.cost` | Стоимость приобретения | W: for a fixed asset the book term is the initial cost | Первоначальная стоимость |
| :195 `field.bookValue` | Балансовая стоимость | M: in Kazakh practice the net value is "остаточная"; two readers will read it differently | Остаточная стоимость (owner to confirm) |
| :207-209 `kind.low_value` | Малоценный актив | I: `web/src/modules/assets/counts/assetCountsMessages.ts` says "активов малой стоимости" | Малоценные активы, in both places |
| :206 `field.externalRef` | Внешняя ссылка | M: reads as a web link | Внешний идентификатор (код во внешней системе) |
| web/src/modules/assets/counts/assetCountsMessages.ts `status.sheet_signed` | Ведомость подписана | M: which sheet? the Russian inventory result is the "сличительная ведомость" (UNVERIFIED form number) | Сличительная ведомость подписана |

### B. Same concept, different words (inconsistent)

| Place | Current | Problem | Proposed |
|---|---|---|---|
| web/src/modules/assets/assetsMessages.ts `holder.title` | Текущий держатель (из реестра) | I/S: "держатель" is not a Russian accounting term | Текущее МОЛ (из реестра) |
| web/src/modules/assets/cardActionsMessages.ts `action.change` | Сменить МОЛ | I: abbreviation, while :184 spells it out and `documentsMessages.ts` says "Смена держателя" | Сменить МОЛ, and `doc.kind.change` -> Смена МОЛ |
| web/src/modules/assets/assetsMessages.ts `form.holderHint` | материально ответственный | I: spelled out, others abbreviate | материально ответственное лицо (МОЛ) |
| web/src/modules/assets/cardActionsMessages.ts vs web/src/modules/assets/assetsMessages.ts, documentsMessages.ts | в регистре / из реестра / в реестре | I: two words for one thing | реестр everywhere |
| web/src/modules/assets/assetsMessages.ts `common.retire/retired` | Вывести / Выведена | W/I: "вывести" suggests a write-off, which has its own action "Списать" (web/src/modules/assets/cardActionsMessages.ts) | В архив / В архиве |
| web/src/modules/assets/cardActionsMessages.ts | Карточка выведена из учёта. | I: "из учёта" is a write-off wording | Карточка в архиве. |
| web/src/modules/assets/assetsMessages.ts, documentsMessages.ts | выведено / выведена из работы | I: the same state in three wordings | "не действует" for org units, employees, cards |
| web/src/modules/assets/counts/assetCountsMessages.ts vs documentsMessages.ts | не действует / не активен | I | не действует |
| web/src/modules/assets/assetsMessages.ts `section.identity` | Основное | M: also the tab name `tabs.main` (web/src/modules/assets/cardActionsMessages.ts); "Основное" alone is vague | Общие сведения |
| documentsMessages.ts `action.issue`, `state.issued` | Выпустить / Выпущен | S: same engine action as counts "Назначить" (web/src/modules/assets/counts/assetCountsMessages.ts) | Оформить / Оформлен (counts keep Назначить: an order is assigned) |
| web/src/modules/assets/counts/assetCountsMessages.ts vs :98 | Приказы об инвентаризации активов / Инвентаризация активов | I | one wording, e.g. "Инвентаризации активов" |
| web/src/modules/assets/counts/assetCountsMessages.ts | Отменить (discard form) / Отменить инвентаризацию | I: one verb for two actions | :135 -> Не сохранять |

### C. Machine-sounding or too technical

| Place | Current | Problem | Proposed |
|---|---|---|---|
| web/src/modules/assets/assetsMessages.ts `common.truncated` | Справочный список показан не полностью: только первые {count} записей, поэтому некоторые названия могут отсутствовать. | S: "справочный" here means "lookup", but the screen also uses "справочно" for "information only" | Список показан не полностью: только первые {count} записей, некоторых названий в нём может не быть. |
| web/src/modules/assets/assetsMessages.ts `pickers.truncated` | Выпадающие списки ... каждого вида, список длиннее. | S/I: comma splice, "вида" unclear | Выпадающие списки показывают только первые {count} записей; остальные здесь выбрать нельзя. |
| web/src/modules/assets/assetsMessages.ts `retire.body` | ... останется видна под «Показать выведенные» | S | ... останется в списке при включённом фильтре «Показать выведенные»; изменить её будет нельзя. |
| web/src/modules/assets/assetsMessages.ts `currencyHint`, :190 `currencyTenant` and :228,229 | Пусто = валюта арендатора. | S/T: "арендатор" is platform jargon (see glossary) | Если не указана, берётся валюта организации. |
| web/src/modules/assets/assetsMessages.ts `record_payload_invalid` | ... Поля: {fields} | T: field ids are shown to the user (UNVERIFIED that the screen maps them to labels) | Карточка отклонена: проверьте поля {fields} (например, номер уже занят). |
| web/src/modules/assets/assetsMessages.ts `decimalFormat` | Введите обычное число, например 1500.50 (цифры и одна точка). | T/M: a Russian user types a comma; "обычное число" | Введите число, например 1500.50: целая часть и копейки через точку. (If the comma is accepted, say so; not checked.) |
| web/src/modules/assets/assetsMessages.ts `idempotency_key_reuse` | Этот запрос уже отправлялся с другими данными. Отправьте его снова. | T and misleading: the instruction contradicts the problem | Этот запрос уже был отправлен с другими данными. Обновите страницу и повторите действие. |
| web/src/modules/assets/assetsMessages.ts `page.countUnit` | карточек | W: a fixed genitive plural is wrong after 1, 2 ("1 карточек"); UNVERIFIED whether the unit is used with a count | use a plural form (карточка/карточки/карточек) |
| web/src/modules/assets/cardActionsMessages.ts `reason.held` | Уже в регистре (проведённый ввод в эксплуатацию удерживает её). | S | Уже числится в реестре: ввод в эксплуатацию проведён. |
| web/src/modules/assets/cardActionsMessages.ts `kindChange` | Смена вида (со склада) | M: unclear | Смена вида актива (перевод со склада) |
| web/src/modules/assets/cardActionsMessages.ts `prefill.manyHolders` | Карточка числится в нескольких местах: заполните шапку. | M: the card has a holder, not "places"; "шапку" is jargon | У карточки несколько МОЛ или мест: заполните реквизиты документа вручную. |
| web/src/modules/assets/cardActionsMessages.ts `select.cap` and :61 `select.column` | Не более {max} карточек ... / Выбор | plural edge ("1 карточек"); column header "Выбор" | Не более {max} карточек (plural form) / Выбрать |
| documentsMessages.ts `emptyText` | Документы появятся здесь после создания. Либо ни один документ не подходит под фильтры, либо их нет. | S: contradictory | Документов нет или ни один не подходит под фильтры. |
| documentsMessages.ts `error.definition_not_active` | Тип документа не активен для этого арендатора. | T | Этот вид документа в вашей организации не включён. Обратитесь к администратору. |
| documentsMessages.ts `error.event_time_too_old` / :331 | Время события слишком давнее. / ...в будущем. | T | Дата и время операции слишком ранние. / ...ещё не наступили. |
| documentsMessages.ts `error.sides_equal` | Обе стороны одинаковы. | T | «От кого» и «Кому» совпадают: укажите разных лиц или места. |
| documentsMessages.ts `error.not_linked` | Место документа не связано с его подразделением. Откройте место и свяжите ... | S: long, two ideas | Место не относится к подразделению документа. Выберите другое место или свяжите это место с подразделением в справочнике мест. |
| documentsMessages.ts `error.location_not_allowed` | Место здесь не допускается. | M: why? | Для этого вида документа место не указывается. |
| web/src/modules/assets/counts/assetCountsMessages.ts `lede` | Закажите инвентаризацию ... и ведите её до подписанного результата. | S: "закажите", "ведите" | Назначьте инвентаризацию основных средств, малоценных и нематериальных активов подразделения и доведите её до подписанного результата. |
| web/src/modules/assets/counts/assetCountsMessages.ts `endOrder` (also :186 `count_too_long`) | Окончание должно быть позже начала не более чем на 96 часов. | wrong logic reading: reads as "later, but not by more than..." with a missing "но" | Окончание должно быть позже начала, но не более чем на 96 часов. |
| web/src/modules/assets/counts/assetCountsMessages.ts `locations`, `detail.locations` | Корневые места | T | Места верхнего уровня |
| web/src/modules/assets/counts/assetCountsMessages.ts `reason.field_not_allowed` | Это поле нельзя передавать. | T: "передавать" is API language | Это поле здесь недоступно. |
| web/src/modules/assets/counts/assetCountsMessages.ts `count_scope_overlaps` | Другая открытая инвентаризация ... или одно выбранное место лежит внутри другого. | S: long | Места пересекаются с другой открытой инвентаризацией подразделения или друг с другом. Уберите лишние. |
| web/src/modules/assets/counts/assetCountsMessages.ts `emptyText` | Ни одна инвентаризация не подходит под фильтр или ещё не назначена. ... | S | Инвентаризаций нет или ни одна не подходит под фильтр. Новая инвентаризация создаётся как черновик. |

### D. Photos (cardPhotosCatalog.ts, Russian block lines 71-138)

| Place | Current | Problem | Proposed |
|---|---|---|---|
| :77 `photos.drop` | Перетащите фото сюда или щёлкните здесь и нажмите Ctrl+V, чтобы вставить. | S: clumsy | Перетащите фото сюда либо щёлкните эту область и вставьте фото клавишами Ctrl+V. |
| :81 `capRefused` | Не добавлено фото: {count}. В карточке не больше {max}. | M: ends without a noun | Не добавлено фото: {count}. В карточке может быть не больше {max} фото. |
| :108 `locked`, `error.photo_locked` | Это фото заблокировано и не может быть изменено. | I/S: "заблокировано" suggests a fault | Фото закреплено и не подлежит изменению. |
| :123 `error.photo_infected` | Файл отклонён проверкой безопасности. | M: user cannot tell why | Файл не принят: проверка безопасности обнаружила в нём угрозу. |
| :125 `error.caption_invalid` | ... уберите спецсимволы. | S | Подпись содержит недопустимые символы или слишком длинная. Сократите её. |
| :114 `pendingBody` | В этой карточке есть неотправленные фото: {count}. Уйти и отказаться от них? | S | Не отправлено фото: {count}. Если вы уйдёте, они будут потеряны. Уйти? |
| :117 `formNote` | Фото сохраняются сразу. Кнопка «Сохранить» карточки сохраняет только её поля. | OK in meaning, long | Фото сохраняются сразу; кнопка «Сохранить» сохраняет только поля карточки. |

## Counts of findings

Findings tables hold about 60 rows in total (the glossary excluded). Not found wrong after reading: «Сторнировать» and
«Проведён» (standard posting terms), «Ввод в эксплуатацию», «Инвентаризация», the ДА-1..ДА-4 labels, the write-off reasons
(Утилизирован, Утерян, Сломан, Срок истёк, Другое: acceptable, "Сломан" is colloquial, "Неисправен" is more formal).

## Rules for applying (for the follow-up task)

1. Change a term in ALL catalogs in one pass (a glossary term occurs in assetsMessages, cardActionsMessages, counts, documents, register and help).
2. The kk catalog must follow the same terms; this review did not check it.
3. Tests that read these strings (`assetsMessages.test.ts`, `AssetFormMenu.test.tsx`, screens' tests) will move; grep the old text first.
4. Owner decisions needed before any edit: амортизация vs износ (book vs tax wording), «остаточная» vs «балансовая», and the archive wording for "retire".
5. This is design input under D-251/D-252: the core wording follows the books; a tenant that needs its own wording uses a tenant label override, which this review did not find in code (UNVERIFIED that one exists).
