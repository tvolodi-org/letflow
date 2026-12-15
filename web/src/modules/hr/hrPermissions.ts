/** hrPermissions — the permission atoms of the HR module screens (HR slice H1, build rows W1 and W2; HR slice
 *  H2, build row W1). The Chief HR Officer list is the tenant administrator's screen: the server guards its two
 *  routes (`GET`/`PUT /api/v1/modules/hr/officers`) with `HrOfficersManage` (`Letflow.Modules.Hr.Router`). The
 *  employee screens and the order screens are the Chief HR Officer's: the server guards their routes with
 *  `HrAccess`, which the per-user officer list grants at the request edge (`Letflow.Api.HrOfficers`). */
export const HR_OFFICERS_MANAGE = 'HrOfficersManage'

/** The permission of the Chief HR Officer: the employee cards (list, create, read, change and the change log)
 *  and the order screens and the order routes of the HR module. */
export const HR_ACCESS = 'HrAccess'
