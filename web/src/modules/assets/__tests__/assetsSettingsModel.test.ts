/** M1–M4 — T-4249 / BP-ASSETS-19: the pure functions of the assets settings screen. */
import { describe, expect, it } from 'vitest'
import { buildBody, isDirty, toForm } from '../settings/assetsSettingsModel'
import { settingsEn, settingsKk, settingsRu } from '../settings/assetsSettingsMessages'

describe('assetsSettingsModel', () => {
  it('M1 toForm adds no default: an empty map is off', () => {
    expect(toForm({})).toEqual({ countEnabled: false })
    expect(toForm({ count_enabled: true })).toEqual({ countEnabled: true })
  })

  it('M2 buildBody with nothing changed returns the latest stored map unchanged', () => {
    const latest = { currency: 'KZT', storekeeper_grants: ['AssetsRead'] }
    const f = toForm({})
    expect(buildBody(latest, f, f)).toEqual(latest)
    expect(isDirty(f, f)).toBe(false)
  })

  it('M3 a changed flag overwrites only its key and keeps the other keys', () => {
    const latest = { currency: 'KZT', storekeeper_grants: ['AssetsPost'] }
    const initial = toForm(latest)
    const body = buildBody(latest, { countEnabled: true }, initial)
    expect(body).toEqual({ currency: 'KZT', storekeeper_grants: ['AssetsPost'], count_enabled: true })
    expect(isDirty({ countEnabled: true }, initial)).toBe(true)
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
