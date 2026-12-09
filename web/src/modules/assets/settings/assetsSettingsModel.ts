/** assetsSettingsModel — T-4249 / BP-ASSETS-19 (A9). Pure functions of the settings screen. A key the company never set
 *  stays absent: nothing here writes a default. */
import type { AssetsSettingsMap } from './assetsSettings.api'

export interface SettingsForm {
  remindOn: boolean
  leadDays: string
  countEnabled: boolean
  signerRole: string
  freeze: string
}

export type SettingsField = 'leadDays' | 'signerRole' | 'freeze'

export function toForm(stored: AssetsSettingsMap): SettingsForm {
  const lead = stored.expiry_reminder_lead_days
  const freeze = stored.count_freeze_limit_minutes
  return {
    remindOn: typeof lead === 'number',
    leadDays: typeof lead === 'number' ? String(lead) : '',
    countEnabled: stored.count_enabled === true,
    signerRole: typeof stored.count_signer_role === 'string' ? stored.count_signer_role : '',
    freeze: typeof freeze === 'number' ? String(freeze) : '',
  }
}

export function isDirty(form: SettingsForm, initial: SettingsForm): boolean {
  return (Object.keys(form) as (keyof SettingsForm)[]).some((k) => form[k] !== initial[k])
}

function wholeIn(text: string, min: number, max: number): boolean {
  return /^\d+$/.test(text.trim()) && Number(text) >= min && Number(text) <= max
}

/** Error message ids per field; empty when the form can be sent. */
export function validate(form: SettingsForm): Partial<Record<SettingsField, string>> {
  const out: Partial<Record<SettingsField, string>> = {}
  if (form.remindOn && !wholeIn(form.leadDays, 1, 3650)) out.leadDays = 'assets.settings.err.leadDays'
  if (form.freeze.trim() !== '' && !wholeIn(form.freeze, 1, 5760)) out.freeze = 'assets.settings.err.freeze'
  if (form.signerRole.trim().length > 128) out.signerRole = 'assets.settings.err.signerRole'
  return out
}

/** The body of the whole-map PUT: the LATEST stored map, with only the keys the user changed overwritten. */
export function buildBody(latest: AssetsSettingsMap, form: SettingsForm, initial: SettingsForm): AssetsSettingsMap {
  const body: AssetsSettingsMap = { ...latest }
  if (form.remindOn !== initial.remindOn || form.leadDays !== initial.leadDays) {
    if (form.remindOn) body.expiry_reminder_lead_days = Number(form.leadDays)
    else delete body.expiry_reminder_lead_days
  }
  if (form.countEnabled !== initial.countEnabled) body.count_enabled = form.countEnabled
  if (form.signerRole !== initial.signerRole) {
    if (form.signerRole.trim() === '') delete body.count_signer_role
    else body.count_signer_role = form.signerRole.trim()
  }
  if (form.freeze !== initial.freeze) {
    if (form.freeze.trim() === '') delete body.count_freeze_limit_minutes
    else body.count_freeze_limit_minutes = Number(form.freeze)
  }
  return body
}

/** Which form fields a 422 text ("<field_path>: <constraint>; ...") names. */
export function failedFields(message: string): SettingsField[] {
  const out: SettingsField[] = []
  if (message.includes('expiry_reminder_lead_days')) out.push('leadDays')
  if (message.includes('count_signer_role')) out.push('signerRole')
  if (message.includes('count_freeze_limit_minutes')) out.push('freeze')
  return out
}
