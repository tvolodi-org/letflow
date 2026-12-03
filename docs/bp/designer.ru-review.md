# Designer area: review of the Russian screen strings

Read at product `origin/main` 4c64b8da6. Docs only: no string was edited. Task T-4000.
Files read (whole): `web/src/pages/definitions/definitionsMessages.ts` (called DM below, line = the `ru` block line),
`web/src/i18n/processDiagramMessages.ts` (PD), `web/src/i18n/designerErrorMessages.ts` (DE).
Not covered: the server's own Elixir error texts (the web maps the codes through DE, so the user sees DE, not the server text);
`docs/designer-guide.ru.md`; the kk and en columns (they are only named where a ru change must follow).
Mobile: `apps/mobile/.../app_ru.arb` has one designer-related key (line 20, `renderer.unsupportedDefinitionType`,
"Неподдерживаемый тип определения"): it follows the "определение" choice of the glossary below. The mobile app has no designer screen.

## Sources and how far they are verified

- S1 BPMN 2.0 (OMG formal/2011-01-03, ISO/IEC 19510:2013): the English element names (start event, end event, user task, service task,
  exclusive gateway, parallel gateway, sub-process, sequence flow). VERIFIED as the standard's English names. A Russian edition of the
  standard: UNVERIFIED (not opened); the Russian below is the usual practice of Russian BPMN tools and teaching material, UNVERIFIED.
- S2 Microsoft Russian terminology/style guide (Undo "Отменить", Redo "Вернуть", Cancel "Отмена"): from memory of Office Russian, UNVERIFIED.
- S3 ISO 8601 (date and time formats): the field label keeps "ISO 8601"; the Russian national term for "duration" in the Russian
  edition of the standard: UNVERIFIED.
- S4 Consistency inside the product itself (a term used by another screen of the same area): VERIFIED by the lines cited.

## Glossary proposed (one term, one Russian word)

| Concept | Use | Do not use | Source |
|---|---|---|---|
| process definition (the saved model) | «процесс» in the UI; «определение процесса» only where the version is meant | bare «определение» | S4 (DM 130-133 say "процесс") |
| step (a node) | «шаг» | «узел», «задача» for a non-task node | S4 |
| connection between steps (sequence flow) | «переход» | «связь», «соединение», «стрелка», «маршрут» | S1 (sequence flow), S4 (PD 104 already says «Переход») |
| exclusive / parallel gateway | «исключающий шлюз» / «параллельный шлюз» | «Решение», «Параллельно» | S1; Russian wording UNVERIFIED |
| service task | «автоматический шаг» in the UI (or «сервисная задача» everywhere) | «служебный шаг» next to «сервисная задача» | S1 for the element; the choice is the owner's |
| active / deprecated / archived version | «активная», «устаревшая», «в архиве» | «действующий» for the same state | S4 |
| permission | «право» | «разрешение» | S4 (DM 167, DE 36 say "право") |
| company (the tenant, as the user sees it) | «компания» | «арендатор» | S4 (DE 16, 35 say "компания") |
| function argument | «параметр» in the editor and the errors | «аргумент» next to «параметр» | S4 |
| undo / redo / retry / discard | «Отменить» / «Вернуть» / «Повторить» / «Сбросить изменения» | «Повторить» for redo and retry both | S2 UNVERIFIED |

## Findings (ru text, problem, proposed text)

Problem kinds: WRONG = wrong term, INCONS = inconsistent with another screen, MISSING = missing or incomplete, MACH = machine-sounding, TECH = too technical.

| # | Place file:line | Current text | Kind | Proposed Russian text |
|---|---|---|---|---|
| 1 | PD:58 `type.EXCLUSIVE_GATEWAY` | Решение | WRONG | Исключающий шлюз (PD:219 and PD:201 already say «шлюз») |
| 2 | PD:59 `type.PARALLEL_GATEWAY` | Параллельно | WRONG | Параллельный шлюз |
| 3 | PD:54-55 `type.START/END` | Начало / Конец | MISSING | Начало процесса / Конец процесса (a bare «Конец» is read as a button) |
| 4 | PD:57 vs DE:34 | «Сервисная задача» / «служебном шаге» | INCONS | one word for the same type: «Автоматический шаг» in both (owner may keep «сервисная задача»; then fix DE:34) |
| 5 | PD:142 `edit.edgeAria` | Связь от «{from}» к «{to}» | INCONS | Переход от «{from}» к «{to}» |
| 6 | PD:180 `panel.edge` | Свойства связи | INCONS | Свойства перехода |
| 7 | PD:172 `announce.connectionDeleted` | Связь удалена | INCONS | Переход удалён |
| 8 | PD:161-162 `refusal.into_start/out_of_end` | В начало нельзя провести связь. / Из конца нельзя провести связь. | INCONS | В начало нельзя провести переход. / Из конца нельзя провести переход. |
| 9 | PD:170 `announce.connected` | Соединено: «{from}» → «{to}» | INCONS | Шаги соединены переходом: «{from}» → «{to}» |
| 10 | PD:215 `field.isDefault` | Маршрут по умолчанию | INCONS | Переход по умолчанию (PD:69, 141 say «по умолчанию») |
| 11 | DE:42 `start_form_not_after_start` | Форма запуска должна быть шагом сразу после начала, и из начала должна вести стрелка только к нему. Перенесите отметку или измените стрелки. | MACH | Шаг с формой запуска должен идти сразу после начала, и из начала должен выходить только один переход — к нему. Перенесите отметку или измените переходы. |
| 12 | PD:186 `starterHint` | Шаг получает тот, кто запустил процесс. | MACH | Шаг назначается тому, кто запустил процесс. Выполнить его могут и пользователи с указанной выше ролью. |
| 13 | PD:133 / PD:134 | Отменить / Повторить | INCONS | Отменить / Вернуть («Повторить» is also retry, PD:53, PD:229) |
| 14 | PD:140 `edit.discard` | Отменить изменения | INCONS | Сбросить изменения (the same word as undo, PD:133, is two actions) |
| 15 | PD:176-177 `announce.undo/redo` | Отменено / Повторено | MISSING | Действие отменено / Действие возвращено (a screen reader says the object) |
| 16 | DM:186, DE:44, PD:119, PD:95, PD:213 | «Определение» next to «процесс» (DM:130-133) (DM:186, DE:44, PD:119, PD:95, PD:213) next to «процесс» | INCONS | DE:44 «Процесс был изменён или больше не является черновиком. Перезагрузите его и повторите.» DM:186 «Процесс с таким названием и версией уже существует.» PD:119 «Процесс изменился с момента открытия. Всё равно сохранить?» PD:95 «Вызываемый процесс» PD:213 «Вызываемый процесс (подпроцесс)» |
| 17 | DE:46 vs DM:186 | «с таким именем и версией» / «с таким названием и версией» | INCONS | «названием» in both (DM:161 labels the field «Название») |
| 18 | PD:182 / PD:266 | Название (step) / Имя (variable) | INCONS | keep: a step has a title, a variable a name; but DE:46 must say «названием» (row 17) |
| 19 | DM:140 `published` | Версия активна. Новые экземпляры будут использовать её. | MACH | Версия активна. Новые запуски процесса пойдут по ней. |
| 20 | DM:165 vs DM:136 | «Активировать» next to «Опубликовать сохранённую версию» | INCONS | one action name for one lifecycle step; the owner decides (publish or activate); then DM:165 / DM:136 follow |
| 21 | PD:198, 203; DM:158-160 | «действующий процесс», «Активно» | INCONS | «активный процесс» everywhere (DM:158 «Активна» for a version: feminine, agrees with «версия») |
| 22 | DM:158-160 | Активно / Устарело / В архиве | INCONS | Активна / Устарела / В архиве (they label a version) |
| 23 | DM:145 `noEditPermission` | Нет разрешения на изменение | INCONS | Нет права на изменение |
| 24 | DM:169 `showTestRuns` | Показать версии тестовых прогонов | TECH | Показать тестовые версии |
| 25 | DM:172 `rollback` | Откатить… | TECH | Вернуться к версии… |
| 26 | DM:170 `copyAsDraft` | Копировать как черновик | MACH | Создать черновик на основе версии |
| 27 | PD:227, 230 | в этом арендаторе | WRONG | в вашей компании (DE:16, 35 say «компания») |
| 28 | PD:224-233 vs DE:25-28 | Аргументы (label) / параметр (errors) | INCONS | label «Параметры», no change in DE |
| 29 | PD:86 / PD:174 / PD:251 / DE:23 | Функция платформы / Платформенная функция / вызов платформы | INCONS | «функция платформы» in all four (PD:174 «Функция платформы удалена: …», PD:251 «Использовать функцию платформы», PD:253 «Шаг теперь вызывает функцию платформы {name}», DE:23 «Шаг вызова функции платформы …») |
| 30 | PD:198 vs PD:26, DM:174 | Загружаем действующие процессы… / Загрузка схемы / Загрузка версий... | INCONS | «Загрузка активных процессов…», «Загрузка переменных выбранного процесса…» (PD:207); also «…» not «...» in DM:153, 174, 184 |
| 31 | PD:158 `tooBig` | Слишком велика для правки на рисунке (больше {max} шагов); правьте в списке или в редакторе. | MACH | Схема слишком большая для правки на экране (больше {max} шагов). Правьте шаги списком или в редакторе. |
| 32 | PD:80 `details.form` | Форма: полей {count} | MACH | Полей в форме: {count} |
| 33 | PD:93 `details.timeout` | Тайм-аут, мс | TECH | Время ожидания, мс |
| 34 | PD:68 `state.unclear` | Неясно | MACH | Не определено |
| 35 | PD:67 `state.pending` | Не достигнуто | MACH | Ещё не начат (the step has not been reached) |
| 36 | PD:155 `pageEyebrow` | Определения | INCONS | Процессы (the list is «Бизнес-процессы», DM:133) |
| 37 | PD:125-126 vs DM:141, PD:116 | «проблемы» (PD:124, 126, 139, DM:139) next to «ошибки» (DM:141, PD:138 «Без ошибок») | INCONS | «проблемы» everywhere: DM:141 «Исправьте проблемы ниже и повторите попытку.» PD:138 «Проблем нет» |
| 38 | PD:130 / PD:154 | Правка схемы / Редактор схемы | INCONS | Редактирование схемы / Редактор схемы |
| 39 | DE:27 `platform_call_arg_sys_reference` | …ссылается на внутреннее системное значение, которое здесь недоступно. | TECH | Параметр ссылается на служебное значение, которое здесь недоступно. Используйте переменную процесса. |
| 40 | DE:41 `multiple_start_form_nodes` | У процесса одна форма запуска, а отмечено несколько шагов. | MACH | У процесса одна форма запуска, а отмечено несколько шагов. Оставьте отметку на одном. |
| 41 | DE:48 `fallback` | Что-то пошло не так. … | MACH | Не удалось выполнить действие. Проверьте процесс и повторите; если не помогает, обратитесь к администратору. |
| 42 | PD:197 `sub.option` | {name} (версия {version}) | ok | no change (listed because the kk form differs: «{version}-нұсқа») |
| 43 | PD:94 `details.duration`, PD:194 | Длительность (ISO 8601) | UNVERIFIED | keep; the standard's Russian term (S3) was not opened |

## Notes for the owner

1. Rows 4, 16, 20, 21 and 29 are naming decisions (one word for one thing), not typos: the owner or the process owner picks
   the word, then the rows follow. Nothing here is a production rule.
2. A rename of «связь» to «переход» touches also `docs/designer-guide.ru.md` (not read here) and the Russian help texts: a guide
   check belongs with the string change.
3. A fixed string change moves the kk column of the same key only when the meaning changes (rows 1, 2, 16, 27); the kk texts of
   DM are "machine drafts until the owner's native check" (DM header comment, `docs/assets/i18n-gaps.md`).
4. Tests that read these strings by value: `web/src/i18n/__tests__/designerErrorMessages.test.ts` and the catalog completeness check.
   Whoever edits the strings runs them; this review did not.
5. Not checked: that every key shown here is reachable on a screen (a dead key is an orphan question, not a language one).
