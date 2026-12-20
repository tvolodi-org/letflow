/** assetsSettingsModel — T-4249 / BP-ASSETS-19 (A9); T-4820: the signer role, the count freeze and the expiry lead moved to
 *  the tenant settings (the company settings screen), so this screen keeps only the module flag `count_enabled`. A key the
 *  company never set stays absent: nothing here writes a default. */
import type { AssetsSettingsMap } from './assetsSettings.api'

export interface SettingsForm {
  countEnabled: boolean
}

export function toForm(stored: AssetsSettingsMap): SettingsForm {
  return { countEnabled: stored.count_enabled === true }
}

export function isDirty(form: SettingsForm, initial: SettingsForm): boolean {
  return form.countEnabled !== initial.countEnabled
}

/** The body of the whole-map PUT: the LATEST stored map, with only the keys the user changed overwritten. */
export function buildBody(latest: AssetsSettingsMap, form: SettingsForm, initial: SettingsForm): AssetsSettingsMap {
  const body: AssetsSettingsMap = { ...latest }
  if (form.countEnabled !== initial.countEnabled) body.count_enabled = form.countEnabled
  return body
}
