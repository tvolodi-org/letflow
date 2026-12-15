import { describe, expect, it } from 'vitest'
import { dependencyOrder, describeInstallError } from '../installErrors'
import { INSTALLABLE_MODULES } from '../moduleInstallInfo'

const none = new Set<string>()
const err = (status: number, detail?: string) => ({ status, details: detail ? { detail } : {} })

describe('describeInstallError', () => {
  it('422 missing dependency lists all of them in order and marks installed ones', () => {
    const text = describeInstallError(err(422, 'missing dependency: org'), 'hr', new Set(['org']), 'en')
    expect(text).toContain('hr needs: org (already installed)')
    const t2 = describeInstallError(err(422, 'missing dependency: stock'), 'maintenance', none, 'en')
    expect(t2).toContain('assets')
    expect(t2).toContain('stock')
    expect(t2.indexOf('stock')).toBeLessThan(t2.indexOf('assets'))
  })

  it('422 names every missing dependency of the module, not only the one the server named', () => {
    // The server names the first missing dependency; the screen names all of them.
    const text = describeInstallError(err(422, 'missing dependency: org'), 'stock', none, 'en')
    expect(text).toContain('stock needs: org, locations, catalog_items, codes.')
    expect(text).toContain('Install the missing ones, in this order.')
    // The installed ones are marked, the missing ones are not.
    const partly = describeInstallError(err(422, 'missing dependency: codes'), 'stock', new Set(['org', 'locations', 'catalog_items']), 'en')
    expect(partly).toContain('org (already installed)')
    expect(partly).toContain('codes.')
    expect(partly).not.toContain('codes (already installed)')
  })

  it('the base modules are installable, in the install order', () => {
    expect(INSTALLABLE_MODULES.map((m) => m.id)).toEqual([
      'org',
      'locations',
      'catalog_items',
      'codes',
      'stock',
      'assets',
      'maintenance',
      'hr',
      'procurement',
    ])
    // `hr` needs `org`, so a tenant without it cannot install it (the QA case).
    expect(dependencyOrder('hr')).toEqual(['org'])
    expect(describeInstallError(err(422, 'missing dependency: org'), 'hr', none, 'en')).toContain('hr needs: org.')
  })

  it('the hr row names the HR access of the module', () => {
    const hr = INSTALLABLE_MODULES.find((m) => m.id === 'hr')
    // T-4555 (owner D-276 point 1): the HR module has no officers screen any more -- the HR access is a
    // permission of a role, so the row names the one atom the module's menu needs. The administrator grants
    // it to a role on the groups page; the install itself grants nothing.
    expect(hr?.permissions).toEqual(['HrAccess'])
  })

  it('422 other shows the server detail', () => {
    expect(describeInstallError(err(422, 'rationale is required'), 'hr', none, 'en')).toBe('rationale is required')
    expect(describeInstallError(err(422), 'hr', none, 'en')).toContain('not installed')
  })
  it('404, 409, 403, 5xx, network', () => {
    expect(describeInstallError(err(404), 'hr', none, 'en')).toContain('not available on this server')
    expect(describeInstallError(err(409), 'hr', none, 'en')).toContain('already installed')
    expect(describeInstallError(err(403), 'hr', none, 'en')).toContain('Module management')
    expect(describeInstallError(err(500), 'hr', none, 'en')).toContain('nothing was installed')
    expect(describeInstallError(new Error('x'), 'hr', none, 'en')).toContain('did not answer')
  })
  it('ru and kk are not English', () => {
    expect(describeInstallError(err(404), 'hr', none, 'ru')).toContain('недоступен')
    expect(describeInstallError(err(404), 'hr', none, 'kk')).toContain('қолжетімсіз')
    expect(describeInstallError(err(422, 'missing dependency: org'), 'hr', none, 'ru')).toContain('Для hr нужны: org.')
    expect(describeInstallError(err(422, 'missing dependency: org'), 'hr', none, 'kk')).toContain('hr үшін қажет: org.')
  })
  it('dependencyOrder', () => {
    expect(dependencyOrder('codes')).toEqual([])
    expect(dependencyOrder('maintenance').slice(-1)).toEqual(['assets'])
    // The transitive dependencies come in the install order, not in the order of the list of one module.
    expect(dependencyOrder('maintenance')).toEqual(['org', 'locations', 'catalog_items', 'codes', 'stock', 'assets'])
  })
})
