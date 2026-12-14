/** hrPermissions — the permission atoms of the HR module (HR slice H1, build row W1; HR slice H2, build row
 *  W1). The Chief HR Officer list is the tenant administrator's screen: the server guards its two routes
 *  (`GET`/`PUT /api/v1/modules/hr/officers`) with `HrOfficersManage` (`Letflow.Modules.Hr.Router`). The order
 *  screens of the Chief HR Officer are guarded by the server with `HrAccess` (the atom a named officer holds
 *  through the officer list). */
export const HR_OFFICERS_MANAGE = 'HrOfficersManage'

/** The permission of the Chief HR Officer: the order screens and the order routes of the HR module. */
export const HR_ACCESS = 'HrAccess'
