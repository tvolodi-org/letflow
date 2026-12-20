// @vitest-environment jsdom
/**
 * T-4555 (owner D-276 point 1, 14 Dec 2026): the HR menu entry follows the NORMAL model. The entry of the
 * HR module (`/admin/hr/orders`) shows for a caller whose effective permissions carry the HR permission and
 * is absent for a caller without it -- there is no parallel list of people any more. The nav model is the
 * pure function `visibleNavGroups` with the module's own nav item.
 */
import { describe, expect, it } from 'vitest'
import { NAV_GROUPS } from '@/components/layout/AppShell'
import { visibleNavGroups } from '@/components/layout/navVisibility'
import { MENU_BASELINE } from '@/test-utils/menuBaseline'
import { HR_ACCESS } from '@/modules/hr/hrPermissions'

const HR_ORDERS = '/admin/hr/orders'
const HR_EMPLOYEES = '/admin/hr/employees'

/** The targets of the menu a caller with these permissions sees (the module entries of the installed modules). */
function navTargets(permissions: string[]): string[] {
  const can = (permission: string) => permissions.includes(permission)
  const groups = visibleNavGroups({
    groups: NAV_GROUPS,
    items: [],
    moduleItems: MENU_BASELINE.hr,
    can,
    isPlatformTenant: false,
    importTypeCount: 0,
  })
  return groups.flatMap((g) => g.items.map((i) => i.to))
}

describe('the HR menu entry follows the HR permission', () => {
  it('shows the orders entry for a caller who holds the HR permission', () => {
    expect(navTargets([HR_ACCESS])).toContain(HR_ORDERS)
  })

  it('hides the orders entry for a caller without the HR permission', () => {
    expect(navTargets(['TasksRead', 'MembershipsRead'])).not.toContain(HR_ORDERS)
  })

  // The owner's question of 15 Dec 2026: the permission follows the ROLE, so a caller whose role carries
  // the HR access sees BOTH entries of the HR module (the employees and the orders) -- the list the SPA
  // reads is `GET /me/access`, and the server answers it from the tenant's grant overlay
  // (`Letflow.Api.TenantGrants`), so the grant of the role reaches the menu.
  it('shows both entries of the HR module for a caller whose role carries the HR permission', () => {
    const entries = MENU_BASELINE.hr.map((i) => i.to)

    expect(entries).toEqual(expect.arrayContaining([HR_EMPLOYEES, HR_ORDERS]))

    const targets = navTargets([HR_ACCESS])
    expect(targets).toContain(HR_EMPLOYEES)
    expect(targets).toContain(HR_ORDERS)
  })

  it('shows neither entry of the HR module for a caller whose role carries no HR permission', () => {
    const targets = navTargets(['TasksRead', 'MembershipsRead'])

    expect(targets).not.toContain(HR_EMPLOYEES)
    expect(targets).not.toContain(HR_ORDERS)
  })
})

describe('the director entry of the order register (T-4699)', () => {
  const SIGN = '/admin/hr/orders?filter=signature'

  it('shows the waiting-for-signature entry to the director and not the HR entries', () => {
    const targets = navTargets(['HrOrdersSignRead'])
    expect(targets).toContain(SIGN)
    expect(targets).not.toContain(HR_ORDERS)
    expect(targets).not.toContain(HR_EMPLOYEES)
  })

  it('shows a holder of both permissions the one Orders entry', () => {
    const targets = navTargets([HR_ACCESS, 'HrOrdersSignRead'])
    expect(targets).toContain(HR_ORDERS)
    expect(targets).not.toContain(SIGN)
  })
})
