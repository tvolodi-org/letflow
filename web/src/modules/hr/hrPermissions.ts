/** hrPermissions — the permission atoms of the HR module.
 *
 *  T-4555 (owner D-276 point 1, 14 Dec 2026): the HR module follows the NORMAL model. There is no
 *  special list of people any more: the tenant administrator grants `:HrAccess` to a ROLE on the
 *  groups page (`web/src/pages/admin/RolePermissionsCard.tsx`, `Letflow.Api.TenantGrants`), and every
 *  user who holds that role gets the HR menu, the HR processes and the HR data. The employee and
 *  signer screens of the later rows W2 and W3 read this atom. */
export const HR_ACCESS = 'HrAccess'
