/** Texts of the Groups page, per UI language. Local on purpose: the page has no IntlProvider (same shape as
 *  usersMessages.ts). The words the platform shares (Save, Cancel, Close, Delete, the group terms) are NOT here:
 *  the page reads them from the glossary (web/src/i18n/glossary.ts). The kk texts are machine drafts until the
 *  owner's native check (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface GroupsMessages {
  rolesHeader: string
  noRoles: string
  /** {roles} is a comma-separated list of role names. */
  givesRole: string
  searchLabel: string
  searchPlaceholder: string
  selectAllShown: string
  addSelected: string
  inactiveTag: string
  noMatch: string
  allAlreadyMembers: string
  moreMatch: string
  /** {ok} and {failed} are counts. */
  addSummary: string
  /** {names} is a comma-separated list of user names. */
  addFailedNames: string
  lastAdminTitle: string
  lastAdminText: string
  removeAnyway: string
  removeRefused: string
  deleteRefused: string
  builtIn: string
  builtInHint: string
  // T-5107: the texts the page still carried in English (GUI audit F31).
  nameHeader: string
  displayNameHeader: string
  descriptionHeader: string
  actionsHeader: string
  newGroup: string
  createGroup: string
  fieldName: string
  fieldDisplayName: string
  fieldDescription: string
  manageMembers: string
  /** The row button that opens the members dialog. Its own text: at 390 px the button of a row must fit
   *  the card, and the title of the dialog is too long for it (GUI audit F31, T-5107). */
  manageMembersButton: string
  /** The accessible name of the members dialog. */
  manageMembersLabel: string
  currentMembers: string
  noMembers: string
  /** The member list is cut at the page size of 50. */
  membersTruncated: string
  removeMember: string
  deleteGroup: string
  deleteGroupTitle: string
  /** {name} is the name of the group. */
  deleteGroupText: string
  unnamedGroup: string
  noGroups: string
}

export const groupsMessages: Record<UiLocale, GroupsMessages> = {
  en: {
    rolesHeader: 'Roles',
    noRoles: '—',
    givesRole: 'Gives role: {roles}',
    searchLabel: 'Find a user by name, login or e-mail',
    searchPlaceholder: 'Start typing a name',
    selectAllShown: 'Select all shown',
    addSelected: 'Add selected ({n})',
    inactiveTag: 'inactive',
    noMatch: 'No users match this search.',
    allAlreadyMembers: 'Everyone found is already a member.',
    moreMatch: 'More users match. Narrow the search to see them.',
    addSummary: 'Added {ok}, failed {failed}.',
    addFailedNames: 'Not added: {names}. They stay selected; click Add selected to try again.',
    lastAdminTitle: 'Remove the last administrator?',
    lastAdminText:
      'This is the last administrator. Removing them leaves the company without one; the system may refuse.',
    removeAnyway: 'Remove anyway',
    removeRefused: 'The system refused: the company must keep at least one administrator.',
    deleteRefused: 'The system refused to delete this group: it is bound to a role or holds the last administrator.',
    builtIn: 'Built-in',
    builtInHint: 'Built-in group: it cannot be deleted',
    nameHeader: 'Name',
    displayNameHeader: 'Display name',
    descriptionHeader: 'Description',
    actionsHeader: 'Actions',
    newGroup: '+ New Group',
    createGroup: 'Create group',
    fieldName: 'Name',
    fieldDisplayName: 'Display name',
    fieldDescription: 'Description',
    manageMembers: 'Manage members',
    manageMembersButton: 'Manage members',
    manageMembersLabel: 'Manage group members',
    currentMembers: 'Current members',
    noMembers: 'No members in this group.',
    membersTruncated:
      'This group has more than 50 members. The list below shows only the first 50 — some members may not appear.',
    removeMember: 'Remove',
    deleteGroup: 'Delete group',
    deleteGroupTitle: 'Delete group?',
    deleteGroupText: 'Delete {name} only if it is empty. This action cannot be undone.',
    unnamedGroup: 'Unnamed group',
    noGroups: 'No groups found.',
  },
  ru: {
    rolesHeader: 'Роли',
    noRoles: '—',
    givesRole: 'Даёт роль: {roles}',
    searchLabel: 'Найти пользователя по имени, логину или e-mail',
    searchPlaceholder: 'Начните вводить имя',
    selectAllShown: 'Выбрать всех показанных',
    addSelected: 'Добавить выбранных ({n})',
    inactiveTag: 'неактивен',
    noMatch: 'По этому запросу пользователей нет.',
    allAlreadyMembers: 'Все найденные уже состоят в группе.',
    moreMatch: 'Подходит больше пользователей. Уточните запрос, чтобы увидеть их.',
    addSummary: 'Добавлено {ok}, не удалось {failed}.',
    addFailedNames: 'Не добавлены: {names}. Они остаются выбранными; нажмите «Добавить выбранных», чтобы повторить.',
    lastAdminTitle: 'Убрать последнего администратора?',
    lastAdminText:
      'Это последний администратор. Без него в компании не останется администратора; система может отказать.',
    removeAnyway: 'Всё равно убрать',
    removeRefused: 'Система отказала: в компании должен остаться хотя бы один администратор.',
    deleteRefused: 'Система отказалась удалить группу: она связана с ролью или содержит последнего администратора.',
    builtIn: 'Встроенная',
    builtInHint: 'Встроенная группа: её нельзя удалить',
    nameHeader: 'Название',
    displayNameHeader: 'Отображаемое имя',
    descriptionHeader: 'Описание',
    actionsHeader: 'Действия',
    newGroup: '+ Новая группа',
    createGroup: 'Создать группу',
    fieldName: 'Название',
    fieldDisplayName: 'Отображаемое имя',
    fieldDescription: 'Описание',
    manageMembers: 'Управление участниками',
    manageMembersButton: 'Состав группы',
    manageMembersLabel: 'Управление участниками группы',
    currentMembers: 'Текущие участники',
    noMembers: 'В этой группе нет участников.',
    membersTruncated:
      'В этой группе больше 50 участников. Ниже показаны только первые 50 — некоторые участники могут не отображаться.',
    removeMember: 'Убрать',
    deleteGroup: 'Удалить группу',
    deleteGroupTitle: 'Удалить группу?',
    deleteGroupText: 'Группу {name} можно удалить, только если она пуста. Это действие нельзя отменить.',
    unnamedGroup: 'Безымянная группа',
    noGroups: 'Группы не найдены.',
  },
  kk: {
    rolesHeader: 'Рөлдер',
    noRoles: '—',
    givesRole: 'Беретін рөл: {roles}',
    searchLabel: 'Пайдаланушыны аты, логині немесе e-mail бойынша табу',
    searchPlaceholder: 'Атын теруді бастаңыз',
    selectAllShown: 'Көрсетілгендердің бәрін таңдау',
    addSelected: 'Таңдалғандарды қосу ({n})',
    inactiveTag: 'белсенді емес',
    noMatch: 'Бұл сұрау бойынша пайдаланушы жоқ.',
    allAlreadyMembers: 'Табылғандардың бәрі топта бар.',
    moreMatch: 'Көбірек пайдаланушы сәйкес келеді. Көру үшін сұранысты нақтылаңыз.',
    addSummary: 'Қосылды {ok}, қосылмады {failed}.',
    addFailedNames: 'Қосылмады: {names}. Олар таңдалған күйде қалады; қайталау үшін «Таңдалғандарды қосу» түймесін басыңыз.',
    lastAdminTitle: 'Соңғы әкімшіні топтан шығару керек пе?',
    lastAdminText:
      'Бұл соңғы әкімші. Оны топтан шығарсаңыз, компанияда әкімші қалмайды; жүйе бас тартуы мүмкін.',
    removeAnyway: 'Бәрібір топтан шығару',
    removeRefused: 'Жүйе бас тартты: компанияда кемінде бір әкімші қалуы керек.',
    deleteRefused: 'Жүйе топты жоюдан бас тартты: ол рөлмен байланысты немесе соңғы әкімшіні қамтиды.',
    builtIn: 'Кірістірілген',
    builtInHint: 'Кірістірілген топ: оны жою мүмкін емес',
    nameHeader: 'Атауы',
    displayNameHeader: 'Көрсетілетін аты',
    descriptionHeader: 'Сипаттама',
    actionsHeader: 'Әрекеттер',
    newGroup: '+ Жаңа топ',
    createGroup: 'Топ жасау',
    fieldName: 'Атауы',
    fieldDisplayName: 'Көрсетілетін аты',
    fieldDescription: 'Сипаттама',
    manageMembers: 'Мүшелерді басқару',
    manageMembersButton: 'Топ құрамы',
    manageMembersLabel: 'Топ мүшелерін басқару',
    currentMembers: 'Ағымдағы мүшелер',
    noMembers: 'Бұл топта мүше жоқ.',
    membersTruncated:
      'Бұл топта 50-ден астам мүше бар. Төменде тек бірінші 50 көрсетілген — кейбір мүшелер көрінбеуі мүмкін.',
    removeMember: 'Топтан шығару',
    deleteGroup: 'Топты жою',
    deleteGroupTitle: 'Топты жою?',
    deleteGroupText: '{name} топын тек бос болғанда ғана жоюға болады. Бұл әрекетті кері қайтару мүмкін емес.',
    unnamedGroup: 'Атаусыз топ',
    noGroups: 'Топ табылмады.',
  },
}

export function fillGroups(template: string, vars: Record<string, string | number>): string {
  return template.replace(/\{(\w+)\}/g, (_, k: string) => String(vars[k] ?? ''))
}
