/** hrPermissions — the permission atoms of the HR module screens (HR slice H1, build rows W1 and W2).
 *  The Chief HR Officer list is the tenant administrator's screen: the server guards its two routes
 *  (`GET`/`PUT /api/v1/modules/hr/officers`) with this atom (`Letflow.Modules.Hr.Router`). The employee
 *  screens are the Chief HR Officer's: the server guards its routes with `HrAccess`, which the per-user
 *  officer list grants at the request edge (`Letflow.Api.HrOfficers`). */
export const HR_OFFICERS_MANAGE = 'HrOfficersManage'
/** The employee cards: list, create, read, change and the change log. */
export const HR_ACCESS = 'HrAccess'
