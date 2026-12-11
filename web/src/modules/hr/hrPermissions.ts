/** hrPermissions — the permission atoms of the HR module (HR slice H1, build row W1). The Chief HR Officer list
 *  is the tenant administrator's screen: the server guards its two routes (`GET`/`PUT
 *  /api/v1/modules/hr/officers`) with this atom (`Letflow.Modules.Hr.Router`). The HR permission of an officer
 *  (`HrAccess`) belongs to the employee screens of the later rows, not to this one. */
export const HR_OFFICERS_MANAGE = 'HrOfficersManage'
