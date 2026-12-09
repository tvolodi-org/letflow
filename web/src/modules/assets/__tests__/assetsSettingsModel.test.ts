/** M1–M4 — T-4249 / BP-ASSETS-19: the pure functions of the assets settings screen. */
import { describe, expect, it } from 'vitest'
import { buildBody, failedFields, isDirty, toForm, validate } from '../settings/assetsSettingsModel'
import { settingsEn, settingsKk, settingsRu } from '../settings/assetsSettingsMessages'

describe('assetsSettingsModel', () => {
  it('M1 toForm adds no default: an empty map is everything off and empty', () => {
    expect(toForm({})).toEqual({ remindOn: false, leadDays: '', countEnabled: false, signerRole: '', freeze: '' })
    expect(toForm({ expiry_reminder_lead_days: 30 })).toMatchObject({ remindOn: true, leadDays: '30' })
  })

  it('M2 buildBody with nothing changed returns the latest stored map unchanged', () => {
    const latest = { currency: 'KZT', storekeeper_grants: ['AssetsRead'] }
    const f = toForm({})
    expect(buildBody(latest, f, f)).toEqual(latest)
    expect(isDirty(f, f)).toBe(false)
  })

  it('M3 a changed field overwrites only its key; a cleared optional field removes it', () => {
    const latest = { currency: 'KZT', expiry_reminder_lead_days: 30, count_signer_role: 'boss', storekeeper_grants: ['AssetsPost'] }
    const initial = toForm(latest)
    const body = buildBody(latest, { ...initial, freeze: '90', signerRole: '', remindOn: false }, initial)
    expect(body).toEqual({ currency: 'KZT', storekeeper_grants: ['AssetsPost'], count_freeze_limit_minutes: 90 })
    const on = buildBody({}, { ...toForm({}), remindOn: true, leadDays: '14', countEnabled: true }, toForm({}))
    expect(on).toEqual({ expiry_reminder_lead_days: 14, count_enabled: true })
  })

  it('M4 validate bounds and failedFields', () => {
    const base = toForm({ expiry_reminder_lead_days: 5 })
    for (const [d, ok] of [['0', false], ['1', true], ['3650', true], ['3651', false]] as const)
      expect(validate({ ...base, leadDays: d }).leadDays === undefined).toBe(ok)
    for (const [m, ok] of [['0', false], ['5760', true], ['5761', false], ['', true], ['1.5', false]] as const)
      expect(validate({ ...base, freeze: m }).freeze === undefined).toBe(ok)
    expect(validate({ ...base, signerRole: 'x'.repeat(129) }).signerRole).toBeTruthy()
    expect(failedFields('/expiry_reminder_lead_days: minimum; /count_freeze_limit_minutes: maximum')).toEqual(['leadDays', 'freeze'])
  })

  it('has the same message ids in en, ru and kk, none empty, kk differing from ru', () => {
    const ids = Object.keys(settingsEn).sort()
    expect(Object.keys(settingsRu).sort()).toEqual(ids)
    expect(Object.keys(settingsKk).sort()).toEqual(ids)
    for (const id of ids) {
      expect(settingsRu[id].trim(), id).not.toBe('')
      expect(settingsKk[id].trim(), id).not.toBe('')
    }
    expect(settingsKk['assets.settings.title']).not.toBe(settingsRu['assets.settings.title'])
  })
})
