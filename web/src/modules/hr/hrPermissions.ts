/** hrPermissions — the permission atoms of the HR module.
 *
 *  T-4555 (owner D-276 point 1, 14 Dec 2026): the HR module follows the NORMAL model. There is no
 *  special list of people any more: the tenant administrator grants `:HrAccess` to a ROLE on the
 *  groups page (`web/src/pages/admin/RolePermissionsCard.tsx`, `Letflow.Api.TenantGrants`), and every
 *  user who holds that role gets the HR menu, the HR processes and the HR data. The order screens of
 *  the Chief HR Officer read this atom. */
export const HR_ACCESS = 'HrAccess'

/** The director's read of the orders waiting for signature (T-4443, H7-2): granted to a role like
 *  every other permission, since the per-user signers list is gone with the officer list (T-4555). */
export const HR_ORDERS_SIGN_READ = 'HrOrdersSignRead'
