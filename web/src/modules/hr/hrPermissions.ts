/** hrPermissions — the permission atoms of the HR module (HR slice H1, build rows W1 and W3; HR slice H2,
 *  build row W1). The Chief HR Officer list is the tenant administrator's screen: the server guards its two
 *  routes (`GET`/`PUT /api/v1/modules/hr/officers`) with `HrOfficersManage` (`Letflow.Modules.Hr.Router`).
 *
 *  `HrAccess` is the Chief HR Officer's own permission (row B2): the server guards the employee, the signer
 *  and the order routes with it, and a user holds it through the per-user officer list of the `hr` module's
 *  tenant row. The SPA reads it from `GET /me/access`, which carries the per-user grants of the caller
 *  (row W3). */
export const HR_OFFICERS_MANAGE = 'HrOfficersManage'

/** The permission of the Chief HR Officer: the signer screen and the order screens and routes of the HR module. */
export const HR_ACCESS = 'HrAccess'
