/** web/src/modules/exam/index.ts — REQ-412 / ISS-0844
 *
 *  Exports the exam module's ModuleDefinition for registration in
 *  web/src/modules/registry.ts. The definition provides:
 *
 *  - Route objects (actual React Router RouteObjects, no guard wrapper —
 *    registry.ts wraps them in ModuleGuard when building the router's list)
 *  - The four menu entries are the `:menu` of the manifest (T-4711; the web declares none), answered by GET /me/menu (the fourth: /admin/bilimbaga/exam-builder for ExamAuthoringWrite, REQ-602): /exam for whoever may start an exam session, /exam/grading for
 *    whoever holds ExamGradingRead (REQ-589), /admin/questions (REQ-612, was /admin/bilimbaga) for
 *    whoever may write entity records (the question bank is an entity CRUD page; REQ-343 AC5)
 *
 *  SPA paths (unchanged per ISS-0844 / REQ-412):
 *    exam
 *    exam/:examId/session
 *    exam/sessions/:sessionId/result
 *    exam/grading (REQ-589)
 *    exam/grading/:sessionId/:questionId (REQ-589)
 *    admin/bilimbaga
 *    admin/bilimbaga/:entityType
 *    admin/bilimbaga/exam-builder (REQ-602)
 *    admin/bilimbaga/exam-builder/:examId (REQ-602)
 *    admin/questions, admin/questions/new, admin/questions/:recordId/edit (REQ-612)
 */
import type { ModuleDefinition } from '@/modules/types'
import { examRouteObjects } from './examRoutes'
import { examNavLabels } from './examNavLabels'

export const examModuleDefinition: ModuleDefinition = {
  id: 'exam',
  depends_on: [],
  routeObjects: examRouteObjects,
  navLabels: examNavLabels,
  // T-5755: the bell row of an exam assignment opens the candidate's own exam list. The core bell
  // names no module, so the module declares the route of its own kind here.
  // T-5756: the bell row of a result opens the candidate's own result of that session; the token
  // `{ref}` is the reference of the row (the session id).
  notificationLinks: { exam_assigned: '/exam', exam_result: '/exam/sessions/{ref}/result' },
}
