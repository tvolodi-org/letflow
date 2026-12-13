/** hrPermissions — the permission atoms of the HR module screens (HR slice H1, build row W1; HR slice H6,
 *  row H6-4). The Chief HR Officer list is the tenant administrator's screen: the server guards its two
 *  routes (`GET`/`PUT /api/v1/modules/hr/officers`) with the module atom `HrOfficersManage`.
 *
 *  The month timesheet is the officer's screen: the server guards its six routes with the CORE atom
 *  `HrAccess` (`Letflow.Api.Authorization`), which no built-in role holds — the tenant administrator may
 *  grant it to the officers of this company (D-276). The screen of the officer therefore asks for
 *  `HrAccess`, and the tenant administrator without it never sees the entry in the menu. */
export const HR_OFFICERS_MANAGE = 'HrOfficersManage'

/** The Chief HR Officer permission of the platform (`HrAccess`): the employee screens and the month
 *  timesheet of the officer. */
export const HR_TIMESHEET_ACCESS = 'HrAccess'
