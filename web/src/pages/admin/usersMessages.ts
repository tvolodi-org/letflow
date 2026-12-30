/** Empty-list texts of the Users page, per UI language (T-1553). Local on purpose: the page has no IntlProvider.
 *  The kk texts are machine drafts until the owner's native check (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface UsersMessages {
  empty: string
  emptyHint: string
  /** {term} is the applied search term. */
  emptySearch: string
  /** The button that opens the Excel import screen (T-1633). */
  importButton: string
  title: string
  newUser: string
  searchPlaceholder: string
  /** The name of the cross that empties the search box (T-5432). */
  clearSearch: string
  apply: string
  createUser: string
  cancel: string
  username: string
  displayName: string
  email: string
  password: string
  roles: string
  status: string
  created: string
  active: string
  inactive: string
  /** Success messages of the user detail page (T-1716). */
  saved: string
  deactivated: string
  /** Labels of the user detail page (T-1716). */
  detailTitle: string
  back: string
  noPermission: string
  roleAssignments: string
  groupMemberships: string
  save: string
  saving: string
  deactivate: string
  /** Texts of the deactivate dialog of the user detail page (T-5192, GUI audit F31). */
  deactivateTitle: string
  /** {name} is the name of the user; the dialog renders it in bold. */
  deactivateText: string
  deactivating: string
}

export const usersMessages: Record<UiLocale, UsersMessages> = {
  en: {
    empty: 'No users yet.',
    emptyHint: 'Create the first one with the "New User" button above.',
    emptySearch: 'No users match "{term}".',
    importButton: 'Import from Excel',
    title: 'Users',
    newUser: '+ New User',
    searchPlaceholder: 'Search users',
    clearSearch: 'Clear search',
    apply: 'Apply',
    createUser: 'Create user',
    cancel: 'Cancel',
    username: 'Username',
    displayName: 'Display name',
    email: 'Email',
    password: 'Password',
    roles: 'Roles',
    status: 'Status',
    created: 'Created',
    active: 'ACTIVE',
    inactive: 'INACTIVE',
    saved: 'Saved',
    deactivated: 'User deactivated',
    detailTitle: 'User details',
    back: 'Back',
    noPermission: 'You do not have permission to manage users.',
    roleAssignments: 'Role assignments',
    groupMemberships: 'Group memberships',
    save: 'Save changes',
    saving: 'Saving...',
    deactivate: 'Deactivate',
    deactivateTitle: 'Deactivate user',
    deactivateText:
      'Deactivating {name} will set the account to INACTIVE. Active tasks assigned to this user remain assigned, but the user cannot complete them while INACTIVE.',
    deactivating: 'Deactivating...',
  },
  ru: {
    empty: 'Пользователей пока нет.',
    emptyHint: 'Создайте первого кнопкой «Новый пользователь» выше.',
    emptySearch: 'По запросу «{term}» пользователей не найдено.',
    importButton: 'Импорт из Excel',
    title: 'Пользователи',
    newUser: '+ Новый пользователь',
    searchPlaceholder: 'Поиск пользователей',
    clearSearch: 'Сбросить поиск',
    apply: 'Применить',
    createUser: 'Создать пользователя',
    cancel: 'Отмена',
    username: 'Имя пользователя',
    displayName: 'Отображаемое имя',
    email: 'Эл. почта',
    password: 'Пароль',
    roles: 'Роли',
    status: 'Статус',
    created: 'Создан',
    active: 'АКТИВЕН',
    inactive: 'НЕАКТИВЕН',
    saved: 'Сохранено',
    deactivated: 'Пользователь деактивирован',
    detailTitle: 'Данные пользователя',
    back: 'Назад',
    noPermission: 'У вас нет прав на управление пользователями.',
    roleAssignments: 'Назначенные роли',
    groupMemberships: 'Членство в группах',
    save: 'Сохранить изменения',
    saving: 'Сохранение...',
    deactivate: 'Деактивировать',
    deactivateTitle: 'Деактивировать пользователя',
    deactivateText:
      'Деактивация {name} переведёт учётную запись в статус INACTIVE. Активные задачи этого пользователя останутся за ним, но выполнять их в статусе INACTIVE он не сможет.',
    deactivating: 'Деактивирование...',
  },
  kk: {
    empty: 'Пайдаланушылар әзірге жоқ.',
    emptyHint: 'Біріншісін жоғарыдағы «Жаңа пайдаланушы» түймесімен жасаңыз.',
    emptySearch: '«{term}» сұрауы бойынша пайдаланушы табылмады.',
    importButton: 'Excel-ден импорттау',
    title: 'Пайдаланушылар',
    newUser: '+ Жаңа пайдаланушы',
    searchPlaceholder: 'Пайдаланушыларды іздеу',
    clearSearch: 'Іздеуді тазалау',
    apply: 'Қолдану',
    createUser: 'Пайдаланушы жасау',
    cancel: 'Болдырмау',
    username: 'Пайдаланушы аты',
    displayName: 'Көрсетілетін аты',
    email: 'Эл. пошта',
    password: 'Құпиясөз',
    roles: 'Рөлдер',
    status: 'Күйі',
    created: 'Жасалды',
    active: 'БЕЛСЕНДІ',
    inactive: 'БЕЛСЕНДІ ЕМЕС',
    saved: 'Сақталды',
    deactivated: 'Пайдаланушы өшірілді',
    detailTitle: 'Пайдаланушы деректері',
    back: 'Артқа',
    noPermission: 'Пайдаланушыларды басқаруға рұқсатыңыз жоқ.',
    roleAssignments: 'Тағайындалған рөлдер',
    groupMemberships: 'Топтарға мүшелік',
    save: 'Өзгерістерді сақтау',
    saving: 'Сақталуда...',
    deactivate: 'Өшіру',
    deactivateTitle: 'Пайдаланушыны өшіру',
    deactivateText:
      '{name} пайдаланушысы өшірілгенде есеп жазбасы INACTIVE күйіне ауысады. Осы пайдаланушыға тағайындалған белсенді тапсырмалар тағайындалған күйінде қалады, бірақ INACTIVE күйінде ол оларды аяқтай алмайды.',
    deactivating: 'Өшірілуде...',
  },
}
