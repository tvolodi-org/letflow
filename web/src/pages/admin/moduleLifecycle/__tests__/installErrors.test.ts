import { describe, expect, it } from 'vitest'
import { dependencyOrder, describeInstallError } from '../installErrors'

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
  })
  it('dependencyOrder', () => {
    expect(dependencyOrder('codes')).toEqual([])
    expect(dependencyOrder('maintenance').slice(-1)).toEqual(['assets'])
  })
})
