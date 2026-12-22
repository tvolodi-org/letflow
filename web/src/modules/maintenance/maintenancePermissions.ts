/** The permission atoms of the maintenance module screens (REQ-894 / REQ-896; screens REQ-898). The server stays
 *  the authority: the SPA only hides what the user's access does not list. */
/** The task inbox permission: the only one My maintenance orders needs. */
export const TASKS_READ = 'TasksRead'
export const MAINTENANCE_READ = 'MaintenanceRead'
/** Report a problem (create a work request). */
export const MAINTENANCE_REQUEST_CREATE = 'MaintenanceRequestCreate'
/** Plan the work: reject a request, make a work order. */
export const MAINTENANCE_ORDER_MANAGE = 'MaintenanceOrderManage'
/** Move a next due date of a plan (M-9, BP-MAINTENANCE-29); the route also needs MaintenanceOrderManage. */
export const MAINTENANCE_PLAN_MANAGE = 'MaintenancePlanManage'
/** Enter a meter reading (M-8, BP-MAINTENANCE-28, REQ-923 part 3): the narrow atom of the technician. The tab
 *  that carries the readings shows to a holder of it only. */
export const MAINTENANCE_METER_READING_ENTER = 'MaintenanceMeterReadingEnter'
