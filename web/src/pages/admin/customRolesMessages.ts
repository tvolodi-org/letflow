/** Texts of the "Custom roles" card and of the role binding of a group (T-4821, tenant-defined roles 3/3), per UI
 *  language. Local on purpose: the page has no IntlProvider. The kk texts are machine drafts until the owner's native
 *  check (docs/assets/i18n-gaps.md). `{name}`, `{n}`, `{permissions}` and `{groups}` are filled by `fillCustomRole`. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface CustomRoleMessages {
  title: string
  lede: string
  hrScope: string
  exactly: string
  nameLabel: string
  permissionsLabel: string
  noPermissions: string
  groupsHeader: string
  groupsCount: string
  empty: string
  create: string
  createTitle: string
  edit: string
  editTitle: string
  delete: string
  save: string
  cancel: string
  retry: string
  loadError: string
  saveError: string
  saved: string
  deleted: string
  deleteTitle: string
  deleteConfirm: string
  deleteBound: string
  deleteUnbind: string
  errNameInUse: string
  errNameBuiltIn: string
  errNameInvalid: string
  errPermissionRefused: string
  errPermissionsInvalid: string
  errBound: string
  errNotFound: string
  // binding on the group screen
  bindTitle: string
  bindPick: string
  bindPlaceholder: string
  bindAction: string
  bindDone: string
  bindMoveText: string
  bindMoveAction: string
  bindError: string
  // user page
  userLine: string
  userNone: string
}

export const customRoleMessages: Record<UiLocale, CustomRoleMessages> = {
  en: {
    title: 'Custom roles',
    lede: 'Roles you define for this company: a name and the permissions it carries. Bind a group to the role; every member of the group holds it.',
    hrScope: 'The HR permissions in a role apply to every member of the groups bound to it.',
    exactly: 'A person who holds this role gets exactly these permissions and nothing else.',
    nameLabel: 'Role name',
    permissionsLabel: 'Permissions',
    noPermissions: 'No permissions',
    groupsHeader: 'Groups',
    groupsCount: '{n} group(s)',
    empty: 'No custom roles yet. Create the first one.',
    create: 'New role',
    createTitle: 'New custom role',
    edit: 'Edit permissions',
    editTitle: 'Permissions of {name}',
    delete: 'Delete',
    save: 'Save',
    cancel: 'Cancel',
    retry: 'Retry',
    loadError: 'Could not load the custom roles.',
    saveError: 'Could not save. Nothing was changed.',
    saved: 'Saved.',
    deleted: 'The role was deleted.',
    deleteTitle: 'Delete the role?',
    deleteConfirm: 'Delete the role {name}? Nobody will hold it any more.',
    deleteBound: 'The role {name} is bound to {n} group(s). Delete it and unbind them, or keep it.',
    deleteUnbind: 'Unbind and delete',
    errNameInUse: 'A custom role with this name already exists.',
    errNameBuiltIn: 'This name belongs to a built-in role. Choose another name.',
    errNameInvalid: 'The name is not valid. Use letters, digits, spaces, dashes or underscores.',
    errPermissionRefused: 'A permission cannot be given to a custom role: {permissions}.',
    errPermissionsInvalid: 'The list of permissions is not valid.',
    errBound: 'The role is bound to a group. Unbind it first.',
    errNotFound: 'The role no longer exists.',
    bindTitle: 'Role of this group',
    bindPick: 'Role to bind',
    bindPlaceholder: 'Choose a role…',
    bindAction: 'Bind role',
    bindDone: 'The group now gives this role.',
    bindMoveText: 'This role is bound to another group. Move it to this group?',
    bindMoveAction: 'Move here',
    bindError: 'Could not bind the role. Nothing was changed.',
    userLine: 'Custom roles from groups: {roles}',
    userNone: 'No custom roles from groups.',
  },
  ru: {
    title: 'Собственные роли',
    lede: 'Роли, которые вы задаёте для компании: название и права. Привяжите к роли группу — каждый участник группы получает роль.',
    hrScope: 'Права HR в роли действуют на каждого участника групп, привязанных к роли.',
    exactly: 'Человек с этой ролью получает ровно эти права и ничего больше.',
    nameLabel: 'Название роли',
    permissionsLabel: 'Права',
    noPermissions: 'Прав нет',
    groupsHeader: 'Группы',
    groupsCount: 'Групп: {n}',
    empty: 'Собственных ролей пока нет. Создайте первую.',
    create: 'Новая роль',
    createTitle: 'Новая роль',
    edit: 'Изменить права',
    editTitle: 'Права роли {name}',
    delete: 'Удалить',
    save: 'Сохранить',
    cancel: 'Отмена',
    retry: 'Повторить',
    loadError: 'Не удалось загрузить собственные роли.',
    saveError: 'Не удалось сохранить. Ничего не изменено.',
    saved: 'Сохранено.',
    deleted: 'Роль удалена.',
    deleteTitle: 'Удалить роль?',
    deleteConfirm: 'Удалить роль {name}? Её больше ни у кого не будет.',
    deleteBound: 'Роль {name} привязана к группам: {n}. Удалить её и отвязать группы или оставить.',
    deleteUnbind: 'Отвязать и удалить',
    errNameInUse: 'Роль с таким названием уже есть.',
    errNameBuiltIn: 'Это название встроенной роли. Выберите другое.',
    errNameInvalid: 'Название не подходит. Используйте буквы, цифры, пробелы, дефисы или подчёркивания.',
    errPermissionRefused: 'Это право нельзя дать собственной роли: {permissions}.',
    errPermissionsInvalid: 'Список прав не подходит.',
    errBound: 'Роль привязана к группе. Сначала отвяжите её.',
    errNotFound: 'Такой роли больше нет.',
    bindTitle: 'Роль группы',
    bindPick: 'Роль для привязки',
    bindPlaceholder: 'Выберите роль…',
    bindAction: 'Привязать роль',
    bindDone: 'Теперь группа даёт эту роль.',
    bindMoveText: 'Эта роль привязана к другой группе. Перенести её в эту группу?',
    bindMoveAction: 'Перенести сюда',
    bindError: 'Не удалось привязать роль. Ничего не изменено.',
    userLine: 'Собственные роли из групп: {roles}',
    userNone: 'Собственных ролей из групп нет.',
  },
  kk: {
    title: 'Жеке рөлдер',
    lede: 'Компания үшін өзіңіз анықтайтын рөлдер: атауы және құқықтары. Рөлге топты байлаңыз — топтың әр мүшесі рөлді алады.',
    hrScope: 'Рөлдегі HR құқықтары рөлге байланған топтардың әр мүшесіне әсер етеді.',
    exactly: 'Бұл рөлі бар адам дәл осы құқықтарды алады, басқа ештеңе емес.',
    nameLabel: 'Рөл атауы',
    permissionsLabel: 'Құқықтар',
    noPermissions: 'Құқық жоқ',
    groupsHeader: 'Топтар',
    groupsCount: 'Топ саны: {n}',
    empty: 'Жеке рөлдер әзірше жоқ. Біріншісін жасаңыз.',
    create: 'Жаңа рөл',
    createTitle: 'Жаңа рөл',
    edit: 'Құқықтарды өзгерту',
    editTitle: '{name} рөлінің құқықтары',
    delete: 'Жою',
    save: 'Сақтау',
    cancel: 'Бас тарту',
    retry: 'Қайталау',
    loadError: 'Жеке рөлдерді жүктеу мүмкін болмады.',
    saveError: 'Сақтау мүмкін болмады. Ештеңе өзгерген жоқ.',
    saved: 'Сақталды.',
    deleted: 'Рөл жойылды.',
    deleteTitle: 'Рөлді жою керек пе?',
    deleteConfirm: '{name} рөлін жою керек пе? Оны енді ешкім ұстамайды.',
    deleteBound: '{name} рөлі топтарға байланған: {n}. Жойып, топтарды ажыратыңыз немесе қалдырыңыз.',
    deleteUnbind: 'Ажыратып жою',
    errNameInUse: 'Мұндай атаулы рөл бар.',
    errNameBuiltIn: 'Бұл кіріктірілген рөлдің атауы. Басқасын таңдаңыз.',
    errNameInvalid: 'Атау жарамайды. Әріптер, сандар, бос орындар, сызықшалар немесе асты сызуды қолданыңыз.',
    errPermissionRefused: 'Бұл құқықты жеке рөлге беруге болмайды: {permissions}.',
    errPermissionsInvalid: 'Құқықтар тізімі жарамайды.',
    errBound: 'Рөл топқа байланған. Алдымен ажыратыңыз.',
    errNotFound: 'Мұндай рөл енді жоқ.',
    bindTitle: 'Топтың рөлі',
    bindPick: 'Байланатын рөл',
    bindPlaceholder: 'Рөл таңдаңыз…',
    bindAction: 'Рөлді байлау',
    bindDone: 'Енді топ осы рөлді береді.',
    bindMoveText: 'Бұл рөл басқа топқа байланған. Осы топқа көшіру керек пе?',
    bindMoveAction: 'Осында көшіру',
    bindError: 'Рөлді байлау мүмкін болмады. Ештеңе өзгерген жоқ.',
    userLine: 'Топтардан келген жеке рөлдер: {roles}',
    userNone: 'Топтардан келген жеке рөлдер жоқ.',
  },
}

/** Fills `{key}` placeholders. */
export function fillCustomRole(text: string, values: Record<string, string | number>): string {
  return text.replace(/\{(\w+)\}/g, (_, key: string) => String(values[key] ?? ''))
}

/** The readable text of a refusal of `/tenant/custom-roles` (the problem body `detail` is the code). */
export function customRoleErrorText(
  m: CustomRoleMessages,
  error: unknown,
  permissionLabels: Record<string, string> = {},
): string {
  const e = error as { status?: number; details?: Record<string, unknown> } | null
  const details = e?.details ?? {}
  const code = typeof details['detail'] === 'string' ? (details['detail'] as string) : ''
  if (code === 'name_in_use') return m.errNameInUse
  if (code === 'name_is_a_built_in_role') return m.errNameBuiltIn
  if (code === 'invalid_role_name') return m.errNameInvalid
  if (code === 'invalid_permissions') return m.errPermissionsInvalid
  if (code === 'custom_role_in_use') return m.errBound
  if (code === 'permission_not_grantable') {
    const list = Array.isArray(details['permissions']) ? (details['permissions'] as string[]) : []
    return fillCustomRole(m.errPermissionRefused, {
      permissions: list.map((p) => permissionLabels[p] ?? p).join(', '),
    })
  }
  if (e?.status === 404) return m.errNotFound
  return m.saveError
}
