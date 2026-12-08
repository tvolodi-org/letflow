/** One-line hints under the fields of the tenant-creation form (process platform.register_tenant,
 *  user task `tenant_data`), en / ru / kk. The form is generic (rendered from the task's
 *  form_schema), so the hints live here, keyed by field name: no definition change. Facts are from
 *  Letflow.Identity.Tenant (tenant_types/0 = test, production; @reserved_slugs). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export const TENANT_DATA_NODE_ID = 'tenant_data'

export const TENANT_DATA_FIELDS = ['slug', 'name', 'hostname', 'realm_id', 'admin_email', 'tenant_type', 'language'] as const

export const TENANT_DATA_HINTS: Record<UiLocale, Record<(typeof TENANT_DATA_FIELDS)[number], string>> = {
  en: {
    slug: 'A short lowercase id; it becomes the sign-in realm. It stays taken for good, even after the tenant is deactivated, and some names (admin, api, www, demo…) are reserved.',
    name: 'The display name of the company.',
    hostname: 'The web address of the company; it must end with one of the allowed suffixes, and its DNS and TLS must exist or the address will not open.',
    realm_id: 'Leave empty when an administrator e-mail is given (the process makes the realm and mails the invitation); fill it only for a realm that already exists.',
    admin_email: 'The first administrator of the company; this address gets the invitation.',
    tenant_type: 'production = a real company; test = a rehearsal.',
    language: 'The default language of the tenant and of the invitation; empty = English.',
  },
  ru: {
    slug: 'Короткий идентификатор из строчных букв; он становится именем realm для входа. Остаётся занятым навсегда, даже после деактивации компании; часть имён (admin, api, www, demo…) зарезервирована.',
    name: 'Отображаемое название компании.',
    hostname: 'Веб-адрес компании; должен заканчиваться одним из разрешённых суффиксов, а DNS и TLS должны быть настроены, иначе адрес не откроется.',
    realm_id: 'Оставьте пустым, если указан e-mail администратора (процесс создаст realm и отправит приглашение); заполняйте только для уже существующего realm.',
    admin_email: 'Первый администратор компании; на этот адрес придёт приглашение.',
    tenant_type: 'production — настоящая компания; test — репетиция.',
    language: 'Язык компании по умолчанию и язык приглашения; пусто — английский.',
  },
  kk: {
    slug: 'Кіші әріптерден тұратын қысқа идентификатор; ол кіру realm атына айналады. Компания өшірілгеннен кейін де мәңгі бос емес болып қалады; кейбір атаулар (admin, api, www, demo…) резервте.',
    name: 'Компанияның көрсетілетін атауы.',
    hostname: 'Компанияның веб-мекенжайы; рұқсат етілген жұрнақтардың біреуімен аяқталуы керек, DNS пен TLS болмаса мекенжай ашылмайды.',
    realm_id: 'Әкімшінің e-mail мекенжайы берілсе, бос қалдырыңыз (процесс realm жасап, шақыру жібереді); тек бұрыннан бар realm үшін толтырыңыз.',
    admin_email: 'Компанияның бірінші әкімшісі; шақыру осы мекенжайға келеді.',
    tenant_type: 'production — нақты компания; test — жаттығу.',
    language: 'Компанияның және шақырудың әдепкі тілі; бос болса — ағылшын тілі.',
  },
}

export function tenantDataHint(nodeId: string | undefined, field: string, locale: UiLocale): string | undefined {
  if (nodeId !== TENANT_DATA_NODE_ID) return undefined
  return (TENANT_DATA_HINTS[locale] ?? TENANT_DATA_HINTS.en)[field as (typeof TENANT_DATA_FIELDS)[number]]
}
