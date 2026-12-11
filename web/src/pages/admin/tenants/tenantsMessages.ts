/** Strings of the tenants screen, the three shipped languages (D-062). T-4484: the texts of the row
 *  action "Resend invitation / reset first administrator" (the confirm step, the result panel and the
 *  one-time password). The page's older texts (the list itself) stay as they were; this catalog holds
 *  the texts of the new action only, so the change stays inside the size budget of the task. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export type TenantsFirstAdminStrings = {
  action: string
  dialogTitle: string
  intro: string
  tenant: string
  address: string
  addressUnknown: string
  addressLoading: string
  confirm: string
  cancel: string
  working: string
  mailedTitle: string
  mailedBody: string
  refusedTitle: string
  refusedBody: string
  failedTitle: string
  failedBody: string
  passwordLabel: string
  passwordWarning: string
  copy: string
  copied: string
  close: string
  errorNoFirstAdmin: string
  errorNotConfigured: string
  errorProvisionerFailed: string
  errorForbidden: string
  errorNotFound: string
  errorUnknown: string
}

export const tenantsFirstAdminMessages: Record<UiLocale, TenantsFirstAdminStrings> = {
  en: {
    action: 'Resend invitation',
    dialogTitle: 'Resend invitation / reset first administrator',
    intro:
      'A new one-time password is issued for the first administrator of this tenant. The invitation is ' +
      'mailed to the address on record; when the mail cannot be delivered the password is shown here, once.',
    tenant: 'Tenant',
    address: 'Administrator address',
    addressUnknown: 'No administrator address is on record for this tenant.',
    addressLoading: 'Reading the administrator address...',
    confirm: 'Send invitation',
    cancel: 'Cancel',
    working: 'Sending...',
    mailedTitle: 'Invitation sent',
    mailedBody: 'The invitation with the new one-time password was mailed to {address}.',
    refusedTitle: 'Invitation not sent',
    refusedBody:
      'The mail was refused by the outbound allow-list. Give the one-time password below to the first ' +
      'administrator of {tenant}.',
    failedTitle: 'Invitation not sent',
    failedBody:
      'The mail could not be delivered. Give the one-time password below to the first administrator of {tenant}.',
    passwordLabel: 'One-time password',
    passwordWarning:
      'This password is shown once and will not be shown again. Copy it now and pass it to the administrator.',
    copy: 'Copy',
    copied: 'Copied',
    close: 'Close',
    errorNoFirstAdmin: 'This tenant has no first administrator on record.',
    errorNotConfigured: 'The tenant provisioner is not configured on this deployment.',
    errorProvisionerFailed: 'The provisioner could not issue a new one-time password.',
    errorForbidden: 'You are not allowed to manage the first administrator of a tenant.',
    errorNotFound: 'This tenant no longer exists.',
    errorUnknown: 'The action failed. Please try again.',
  },
  ru: {
    action: 'Отправить приглашение',
    dialogTitle: 'Повторная отправка приглашения / сброс первого администратора',
    intro:
      'Для первого администратора этого тенанта выпускается новый одноразовый пароль. Приглашение ' +
      'отправляется на адрес, указанный в записи; если письмо доставить нельзя, пароль показывается ' +
      'здесь, один раз.',
    tenant: 'Тенант',
    address: 'Адрес администратора',
    addressUnknown: 'Адрес администратора для этого тенанта не указан.',
    addressLoading: 'Читаем адрес администратора...',
    confirm: 'Отправить приглашение',
    cancel: 'Отмена',
    working: 'Отправляем...',
    mailedTitle: 'Приглашение отправлено',
    mailedBody: 'Приглашение с новым одноразовым паролем отправлено на {address}.',
    refusedTitle: 'Приглашение не отправлено',
    refusedBody:
      'Письмо отклонено списком разрешённых адресов. Передайте одноразовый пароль ниже первому ' +
      'администратору {tenant}.',
    failedTitle: 'Приглашение не отправлено',
    failedBody:
      'Письмо не удалось доставить. Передайте одноразовый пароль ниже первому администратору {tenant}.',
    passwordLabel: 'Одноразовый пароль',
    passwordWarning:
      'Пароль показывается один раз и больше не будет показан. Скопируйте его сейчас и передайте ' +
      'администратору.',
    copy: 'Скопировать',
    copied: 'Скопировано',
    close: 'Закрыть',
    errorNoFirstAdmin: 'У этого тенанта нет первого администратора.',
    errorNotConfigured: 'Провайдер тенантов не настроен в этом развёртывании.',
    errorProvisionerFailed: 'Провайдер не смог выпустить новый одноразовый пароль.',
    errorForbidden: 'У вас нет прав управлять первым администратором тенанта.',
    errorNotFound: 'Этот тенант больше не существует.',
    errorUnknown: 'Действие не выполнено. Попробуйте ещё раз.',
  },
  kk: {
    action: 'Шақыруды қайта жіберу',
    dialogTitle: 'Шақыруды қайта жіберу / бірінші администраторды қалпына келтіру',
    intro:
      'Осы тұрантының бірінші администраторына жаңа бір рет қолданылатын құпия сөз шығарылады. ' +
      'Шақыру жазуда тұрған мекенжайға жіберіледі; хат жеткізілмесе, құпия сөз осында бір рет ' +
      'көрсетіледі.',
    tenant: 'Тұрант',
    address: 'Администратор мекенжайы',
    addressUnknown: 'Осы тұрант үшін администратор мекенжайы жазылмаған.',
    addressLoading: 'Администратор мекенжайы оқылып жатыр...',
    confirm: 'Шақыруды жіберу',
    cancel: 'Болдырмау',
    working: 'Жіберілуде...',
    mailedTitle: 'Шақыру жіберілді',
    mailedBody: 'Жаңа бір рет қолданылатын құпия сөзі бар шақыру {address} мекенжайына жіберілді.',
    refusedTitle: 'Шақыру жіберілмеді',
    refusedBody:
      'Хат рұқсат етілген мекенжайлар тізімімен қабылданбады. Төмендегі бір рет қолданылатын құпия ' +
      'сөзді {tenant} бірінші администраторына беріңіз.',
    failedTitle: 'Шақыру жіберілмеді',
    failedBody:
      'Хат жеткізілмеді. Төмендегі бір рет қолданылатын құпия сөзді {tenant} бірінші ' +
      'администраторына беріңіз.',
    passwordLabel: 'Бір рет қолданылатын құпия сөз',
    passwordWarning:
      'Бұл құпия сөз бір рет көрсетіледі және екінші рет көрсетілмейді. Қазір көшіріп, ' +
      'администраторға беріңіз.',
    copy: 'Көшіру',
    copied: 'Көшірілді',
    close: 'Жабу',
    errorNoFirstAdmin: 'Бұл тұрантта бірінші администратор жоқ.',
    errorNotConfigured: 'Бұл орталықтанбада тұрант провайдері бапталмаған.',
    errorProvisionerFailed: 'Провайдер жаңа бір рет қолданылатын құпия сөзді шығара алмады.',
    errorForbidden: 'Сізде тұранттың бірінші администраторын басқаруға құқық жоқ.',
    errorNotFound: 'Бұл тұрант енді жоқ.',
    errorUnknown: 'Әрекет орындалмады. Қайта көріңіз.',
  },
}

/** Fills the `{name}` placeholders of a text of the catalog. */
export function fillTenantsText(text: string, values: Record<string, string>): string {
  return Object.entries(values).reduce(
    (acc, [name, value]) => acc.replaceAll(`{${name}}`, value),
    text,
  )
}
