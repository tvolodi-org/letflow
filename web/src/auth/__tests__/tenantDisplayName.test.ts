import { describe, it, expect, vi, beforeEach } from 'vitest'

const listWithToken = vi.fn()
vi.mock('@/api/memberships', () => ({ membershipsApi: { listWithToken: (t: string) => listWithToken(t) } }))

import { resolveOwnTenantDisplayName } from '../tenantDisplayName'

const entry = (slug: string, name: string | null) => ({
  tenant_id: 'id-' + slug,
  tenant_slug: slug,
  tenant_display_name: name,
  display_label: null,
})

describe('resolveOwnTenantDisplayName (T-4386, TD-UI-01)', () => {
  beforeEach(() => listWithToken.mockReset())

  it('returns the name of the entry whose slug matches', async () => {
    listWithToken.mockResolvedValue({ memberships: [entry('home', 'Home Co'), entry('other', 'Other Co')] })
    expect(await resolveOwnTenantDisplayName('tok', 'other')).toBe('Other Co')
  })

  it('falls back to the home (first) entry when the realm code is not the slug', async () => {
    listWithToken.mockResolvedValue({ memberships: [entry('uat-reg', 'UAT registration uat-reg')] })
    expect(await resolveOwnTenantDisplayName('tok', 't-a6f1ccf21eea47b2bbbe')).toBe('UAT registration uat-reg')
  })

  it('returns null when no name exists, so the caller shows the code', async () => {
    listWithToken.mockResolvedValue({ memberships: [entry('x', '  ')] })
    expect(await resolveOwnTenantDisplayName('tok', 'x')).toBeNull()
  })
})
