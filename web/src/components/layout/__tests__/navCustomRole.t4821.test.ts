// @vitest-environment jsdom
/** T-4821 (tenant-defined roles 3/3), item 4: the menu follows the permission set of /me/access, whatever its source.
 *  A user whose only source of HrAccess is a custom role sees the HR entries; one without it does not. No web change
 *  was needed beyond T-4555 — the entries carry `permission: 'HrAccess'` and `visibleNavGroups` filters on `can`. */
import { describe, expect, it } from 'vitest'
import { NAV_GROUPS, NAV_ITEMS } from '../AppShell'
import { visibleNavGroups } from '../navVisibility'
import { ALL_BASELINE_ITEMS } from '@/test-utils/menuBaseline'

function labels(permissions: string[]) {
  const can = (p: string) => permissions.includes(p)
  const groups = visibleNavGroups({
    groups: NAV_GROUPS, items: NAV_ITEMS, moduleItems: ALL_BASELINE_ITEMS, can, isPlatformTenant: false, importTypeCount: 0,
  })
  return groups.flatMap((g) => g.items.map((i) => i.label))
}

describe('HR menu follows HrAccess from any source', () => {
  it('shows the HR entries to a holder of HrAccess only', () => {
    expect(labels(['HrAccess'])).toEqual(expect.arrayContaining(['Employees (HR)', 'Orders']))
    const without = labels(['TasksRead'])
    expect(without).not.toContain('Employees (HR)')
    expect(without).not.toContain('Orders')
  })
})
