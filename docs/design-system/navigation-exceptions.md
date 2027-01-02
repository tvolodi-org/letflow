# Pages outside the main menu

Owner checklist item 22: every built page needs a plain menu name or an explicit
exception below. `navGuardParity.test.tsx` checks the live router, including module
routes, against this table. Dynamic detail and action pages belong to their list
entry; they do not each need their own menu item.

| Route | Entry point or reason |
| --- | --- |
| `/` | Sign-in landing page and company home. |
| `/*` | Unknown URL error page. |
| `/__harness/:screen/*` | Development-only screen fixtures; excluded from production builds. |
| `/admin/appearance` | Appearance link in the shell settings menu. |
| `/admin/assets/counts/:id` | Selected count from Asset counts. |
| `/admin/assets/documents/:id` | Selected asset document. |
| `/admin/assets/documents/new` | New action on Asset documents or a card. |
| `/admin/assets/help/:topic` | Help links on asset screens. |
| `/admin/bilimbaga` | Legacy exam administration landing route. |
| `/admin/bilimbaga/:entityType` | Exam entity browser from exam administration. |
| `/admin/bilimbaga/exam-builder/:examId` | Builder action on an exam. |
| `/admin/hr/calendar/day/:id` | Selected day of the working calendar, from the list of the days. |
| `/admin/hr/employees/new` | New employee action on Employees (HR). |
| `/admin/hr/employees/:id` | Selected employee card from Employees (HR). |
| `/admin/hr/hirings/:id` | Selected hiring from the HR hirings list. |
| `/admin/hr/orders/new` | New order action on the HR order register. |
| `/admin/hr/orders/:id` | Selected order from the HR order register. |
| `/admin/hr/registers/assignments` | Assignments tab of the Registers (HR) screen, which opens on the contract register. |
| `/admin/maintenance/classes` | Equipment classes list; the menu entry lands with the classes screen (MAINTENANCE-24, slice g1-6). |
| `/admin/maintenance/classes/:id` | Selected class from Equipment classes. |
| `/admin/maintenance/classes/new` | New class action on Equipment classes. |
| `/admin/maintenance/orders/:id` | Selected work order from Maintenance orders. |
| `/admin/maintenance/orders/new` | New work order action on Maintenance orders, and Make work order on a request. |
| `/admin/maintenance/plan/:cardId` | Plan link on a work order: the equipment page of the maintenance module, the tab `Plan` (the next due dates of the equipment and the move of a date) and the tab `Meters` (the meters of the equipment and the reading a technician enters). |
| `/admin/maintenance/plans` | Plans screen of the maintenance module (the class plans with pause, resume and end). The menu of the module is drawn from the server module manifest (`GET /me/menu`), and the manifest carries the entry of this screen (added with the menu slice of the plans screen, BP-MAINTENANCE-26). |
| `/admin/maintenance/requests/:id` | Selected request from Maintenance requests. |
| `/admin/maintenance/settings` | Combine-mode setting of the maintenance module (MAINTENANCE-25); the menu entry lands with the settings slice of the module, like the equipment classes (MAINTENANCE-24). |
| `/admin/procurement/requests/:id` | Selected request from Purchase requests. |
| `/admin/procurement/requests/new` | New purchase request action on Purchase requests. |
| `/admin/maintenance/requests/new` | Report a problem action on Maintenance requests and on an asset card. |
| `/admin/onboarding` | Alias of Register Tenant. |
| `/admin/onboarding/:onboardingId/progress` | Registration progress after submission. |
| `/admin/onboarding/:onboardingId/result` | Registration result after completion. |
| `/admin/print-templates` | Old address of the removed Print templates screen; redirects to Official forms (T-5732). |
| `/admin/questions/:recordId/edit` | Edit action on a question. |
| `/admin/questions/new` | New action on Questions. |
| `/admin/stock/conclusions/:id` | Selected import or export conclusion. |
| `/admin/stock/counts/:id` | Selected stock count. |
| `/admin/stock/documents/:id` | Selected stock document. |
| `/admin/stock/documents/new` | New action on Stock documents. |
| `/admin/stock/help/:topic` | Help links on stock screens. |
| `/admin/stock/workbook-import` | Opened from the Load balances from Excel button on the Balances screen (REQ-887). |
| `/admin/tenants/:slug/edit` | Edit action on Tenants. |
| `/admin/users/:userId` | Selected user. |
| `/admin/users/import` | Import action on Users. |
| `/auth/callback` | Identity-provider callback, never a user destination. |
| `/dashboard` | Company home reached from the shell logo. |
| `/definitions/:id` | Open process action on Business processes. |
| `/definitions/:id/promotions/:reviewId` | Selected promotion review. |
| `/definitions/:id/rollback` | Rollback action on an active process. |
| `/definitions/new` | New process action on Business processes. |
| `/entities/:entityType` | Entity lists reached from their module. |
| `/entities/:entityType/reports` | Report builder reached from Reports. |
| `/exam/:examId/session` | Start or resume an exam. |
| `/exam/grading/:sessionId/:questionId` | Selected grading question. |
| `/exam/results` | Results link from the exam screen. |
| `/exam/sessions/:sessionId/result` | Result of one exam session. |
| `/help/:topic` | Contextual Help links. |
| `/instances/:id` | Selected instance. |
| `/instances/:id/attachments/:attachmentId` | Attachment link within an instance. |
| `/login` | Public sign-in entry. |
| `/signup` | Public self-service sign-up form (linked from the sign-in page and the marketing site). |
| `/signup/verify` | Page the mailed sign-up link opens; shows the new tenant URL. |
| `/me/problem-reports` | My reports item of the menu of the person (the trigger of the top bar) and the receipt of Report a problem. |
| `/me/settings` | My settings item of the menu of the person (the trigger of the top bar). |
| `/platform-dashboard` | Platform home selected for platform users. |
| `/start/:name` | Side menu entry of a process the user may start (one per process, from the server's startable list). |
| `/solution-packs/:packId/overrides` | Overrides action within a solution pack. |
| `/solution-packs/:packId/update-review` | Review opened by the pack update launcher. |
| `/verify/:handle` | Public certificate link provided to its holder. |

Legacy routes above are exceptions to main-menu placement, not evidence that an
action exists on every deployment. New top-level features must have a menu entry;
do not silently add an exception just to make this guard pass.
