import { describe, expect, it, vi, afterEach } from 'vitest'
import { assertLocalTarget } from '../e2e/helpers'

/**
 * T-5373: the cases of this file used to depend on the machine they ran on. The guard
 * took its web base URL from a default parameter (`process.env.E2E_BASE_URL`) and its
 * extra local hosts from `process.env` — even when the caller passed an env object. On
 * the nightly host (E2E_BASE_URL=https://qa.bizdala.com) the two "accepts" cases threw;
 * push CI has no E2E_BASE_URL and stayed green.
 *
 * The guard now reads the environment it is given (the process environment only when
 * the caller passes none), and every case here names the environment it means. The guard
 * is not weakened: a remote target is still refused without E2E_ALLOW_REMOTE=1, in the
 * process environment too (the cases at the bottom).
 */
describe('assertLocalTarget (T-2947)', () => {
  afterEach(() => {
    vi.unstubAllEnvs()
  })

  it('accepts local hosts', () => {
    for (const u of ['http://localhost:4000', 'http://127.0.0.1:4000', 'http://[::1]:4000']) {
      expect(() => assertLocalTarget(u, undefined, {})).not.toThrow()
    }
  })

  it('refuses a remote backend or web base URL with the message', () => {
    expect(() => assertLocalTarget('https://qa.example.org', undefined, {})).toThrow(/QA is not a target; set E2E_ALLOW_REMOTE=1/)
    expect(() => assertLocalTarget('http://127.0.0.1:4000', 'https://qa.example.org', {})).toThrow(/QA is not a target/)
  })

  it('E2E_ALLOW_REMOTE=1 lifts it; E2E_LOCAL_HOSTS names a CI service host', () => {
    expect(() => assertLocalTarget('https://qa.example.org', undefined, { E2E_ALLOW_REMOTE: '1' })).not.toThrow()
    expect(() => assertLocalTarget('http://backend:4000', undefined, { E2E_LOCAL_HOSTS: 'backend' })).not.toThrow()
  })

  it('refuses a remote base URL of the environment it is given', () => {
    expect(() => assertLocalTarget('http://localhost:4000', undefined, { E2E_BASE_URL: 'https://qa.example.org' })).toThrow(/QA is not a target/)
  })

  // The e2e specs call the guard without an env argument: it must still read the process
  // environment, and a remote base URL there must still be refused.
  it('reads the process environment when the caller passes none: a remote base URL is refused', () => {
    vi.stubEnv('E2E_BASE_URL', 'https://qa.example.org')
    vi.stubEnv('E2E_ALLOW_REMOTE', '')
    expect(() => assertLocalTarget('http://localhost:4000')).toThrow(/QA is not a target/)
    expect(() => assertLocalTarget('http://localhost:4000', undefined, process.env)).toThrow(/QA is not a target/)
  })

  it('reads the process environment when the caller passes none: E2E_LOCAL_HOSTS names a CI service host', () => {
    vi.stubEnv('E2E_BASE_URL', 'http://localhost:4173')
    vi.stubEnv('E2E_ALLOW_REMOTE', '')
    vi.stubEnv('E2E_LOCAL_HOSTS', 'backend')
    expect(() => assertLocalTarget('http://backend:4000')).not.toThrow()
  })
})
