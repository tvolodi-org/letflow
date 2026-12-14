/** hrRoutes — route objects of the HR module (HR slice H1, build row W1); registry.ts wraps them in ModuleGuard.
 *  T-4555 (owner D-276 point 1, 14 Dec 2026): the Chief HR Officer screen is gone (the HR access is a role
 *  permission now, not a list of people), so the module has no route of its own yet. The employee and signer
 *  screens of the later rows W2 and W3 add their own routes, each behind `HR_ACCESS`. */
import type { RouteObject } from 'react-router-dom'

export const hrRouteObjects: RouteObject[] = []
