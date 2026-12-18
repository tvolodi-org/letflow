/** Texts of the "Roles and permissions" card (T-4555, owner D-276 point 1), per UI language. Local on purpose:
 *  the page has no IntlProvider. The kk texts are machine drafts until the owner's native check
 *  (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { REGISTERED_MODULES, mergeModuleWords } from '@/modules/registry'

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
 * The plain-word name of every permission of a module that the tenant may switch on, and the plain line under its box
 * where the module has one, per UI language. They are declared in the module's folder
 * (`ModuleDefinition.permissionLabels` / `permissionNotes`), so a new module's permission adds no line here. An atom
 * with no word shows as itself.
 */
export const roleGrantPermissionNotes: Record<UiLocale, Record<string, string>> = mergeModuleWords(
  REGISTERED_MODULES,
  'permissionNotes',
)

export const roleGrantPermissionLabels: Record<UiLocale, Record<string, string>> = mergeModuleWords(
  REGISTERED_MODULES,
  'permissionLabels',
)
