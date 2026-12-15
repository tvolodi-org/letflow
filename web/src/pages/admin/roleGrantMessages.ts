/** Texts of the "Roles and permissions" card (T-4555, owner D-276 point 1), per UI language. Local on purpose:
 *  the page has no IntlProvider. The kk texts are machine drafts until the owner's native check
 *  (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface RoleGrantMessages {
  title: string
  lede: string
  role: string
  rolePlaceholder: string
  permission: string
  save: string
  saved: string
  loadError: string
  saveError: string
  retry: string
  empty: string
}

export const roleGrantMessages: Record<UiLocale, RoleGrantMessages> = {
  en: {
    title: 'Roles and permissions',
    lede: 'What each role may do in this company. Every user who holds the role gets the permissions ticked here — for the HR access, for the assets access, and for the rest.',
    role: 'Role',
    rolePlaceholder: 'Choose a role…',
    permission: 'Permission',
    save: 'Save',
    saved: 'Saved.',
    loadError: 'Could not load the role permissions.',
    saveError: 'Could not save. Nothing was changed.',
    retry: 'Retry',
    empty: 'No role carries a permission yet.',
  },
  ru: {
    title: 'Роли и права',
    lede: 'Что может делать каждая роль в этой компании. Права отмечаются для роли — их получает каждый, кто эту роль имеет: и доступ к HR, и доступ к активам, и остальные.',
    role: 'Роль',
    rolePlaceholder: 'Выберите роль…',
    permission: 'Право',
    save: 'Сохранить',
    saved: 'Сохранено.',
    loadError: 'Не удалось загрузить права ролей.',
    saveError: 'Не удалось сохранить. Ничего не изменено.',
    retry: 'Повторить',
    empty: 'Пока ни у одной роли нет прав.',
  },
  kk: {
    title: 'Рөлдер мен құқықтар',
    lede: 'Әрбір рөл осы компанияда не істей алады. Құқықтар рөлге белгіленеді — оны рөлді ұстаған әркім алады: HR қолжетімділігі, активтер қолжетімділігі және басқалары.',
    role: 'Рөл',
    rolePlaceholder: 'Рөл таңдаңыз…',
    permission: 'Құқық',
    save: 'Сақтау',
    saved: 'Сақталды.',
    loadError: 'Рөлдердің құқықтарын жүктеу мүмкін болмады.',
    saveError: 'Сақтау мүмкін болмады. Ештеңе өзгерген жоқ.',
    retry: 'Қайталау',
    empty: 'Әзірше ешбір рөлде құқық жоқ.',
  },
}

/**
 * The plain line under a permission box, per UI language. The HR access carries it (T-4555, owner D-276
 * point 1, and the owner's question of 15 Dec 2026): the grant is per ROLE, and the built-in roles have
 * many holders -- granting the HR access to the role of the task workers gives it to every task worker.
 * The card says so where the administrator ticks the box.
 */
export const roleGrantPermissionNotes: Record<UiLocale, Record<string, string>> = {
  en: {
    HrAccess: 'Every user who holds this role gets it — pick a role with few holders.',
  },
  ru: {
    HrAccess: 'Это право получает каждый, кто имеет эту роль — выбирайте роль, где людей мало.',
  },
  kk: {
    HrAccess: 'Бұл құқықты осы рөлді ұстаған әркім алады — адамдары аз рөлді таңдаңыз.',
  },
}

/**
 * The plain-word name of every permission the tenant may switch on, per UI language. The atoms are
 * the closed set of `Authorization.grantable/0` (lib/letflow/api/authorization.ex); an atom the
 * server adds later shows as itself until it gets its line here.
 */
export const roleGrantPermissionLabels: Record<UiLocale, Record<string, string>> = {
  en: {
    AssetsRead: 'Read the asset register, movements and documents',
    AssetsPost: 'Post asset documents',
    HrAccess: 'Work with HR: employee cards, orders and time sheets',
    HrOrdersSignRead: 'Read the HR orders waiting for signature',
  },
  ru: {
    AssetsRead: 'Читать реестр активов, движения и документы',
    AssetsPost: 'Проводить документы по активам',
    HrAccess: 'Работать с HR: карточки сотрудников, приказы и табели',
    HrOrdersSignRead: 'Читать приказы HR, ожидающие подписи',
  },
  kk: {
    AssetsRead: 'Активтер тізбегін, қозғалыстар мен құжаттарды оқу',
    AssetsPost: 'Активтер бойынша құжаттарды енгізу',
    HrAccess: 'HR бойынша жұмыс: қызметкерлердің карточкалары, бұйрықтар мен табельдер',
    HrOrdersSignRead: 'Қолтаңбасы күтіп жатқан HR бұйрықтарын оқу',
  },
}
