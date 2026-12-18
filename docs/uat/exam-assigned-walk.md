# Exam: the assigned part of BP-EXAM-03..06 — manual walk (design only, T-3698)

Status: WAITING FOR a developer task that adds an assignment route (and a withdraw route for cleanup). Checked on
main 2 Dec 2026: `lib/letflow/modules/exam/router.ex` has no assignment route; `Letflow.Modules.Exam.Authoring.create_assignment/2`
(`lib/letflow/modules/exam/authoring.ex`) is called only by the mix seed task (`docs/bp/orphans-exam.md`).
The runner files `test/uat/processes/BP-EXAM-03..06-*.json` play only the paths that need no assignment (refusals, empty lists).
Nothing here was run; the runner or a person plays it later. Tenant: bilimbaga (the tenant with the exam module).
Actors: admin = actor-bilimbaga-admin (TENANT_ADMIN), candidate = actor-bilimbaga-candidate (CANDIDATE; credential alias actor-candidate-user) from `test/fixtures/uat/actors.yaml`.

## Why a person (or a seed) is needed

A candidate can start an exam only with an `exam_assignment` record (`Session.check_assigned`, `lib/letflow/modules/exam/session.ex`; fails closed).
Until a route writes it, the assignment must be created by an operator with the seed task, outside the runner (a real person
with access to the QA host). A short-text answer also needs a real examiner decision, and a passed session and an issued
certificate have no undo, so the walk below needs a disposable exam and ideally a disposable candidate.

## Walk (READY = playable once the seed has been run; steps 1-2 are the operator's)

1. Operator: as admin, build an active exam with one single-choice question and one short-text question, a certificate
   enabled, pass mark 50 % (BP-EXAM-01/02 scenarios give the authoring calls). READY (routes merged).
2. Operator: assign the exam to the candidate with the seed task. WAITING FOR the assignment route task.
3. BP-EXAM-03. Candidate: open the exam list; expect the exam. Start it; expect 201 with questions and no answer key.
   Start again; expect 409 naming the open session. Refusal: a second candidate who is not assigned gets 403.
4. BP-EXAM-04. Candidate: answer the single-choice question and write a text for the short-text question (answers saved at
   once); switch the browser tab once; expect the warning or the action of the exam's tab policy. Submit; expect "grading
   pending" (the short text waits). Submit again; expect the same outcome.
5. BP-EXAM-05. Admin (examiner): open the grading queue; expect the one waiting answer, only this tenant's. Open it, give a score
   within the maximum; expect the session final with score and pass/fail. Mark again; expect 409. Refusals: the candidate gets 403 on the queue.
6. BP-EXAM-06. Candidate: open my results; expect the finished session; ask for the certificate (first issue, one-time handle),
   ask again (same certificate, no handle), download the PDF. Refusal: another candidate's session id gets the uniform 404.
7. Cleanup: graded answers, the session and the issued certificate have no undo route; remove the exam and the assignment only
   if the later withdraw route exists; otherwise name the leftover to the owner (disposable tenant recommended).

Not for the runner at all: reading the PDF and checking the public verification address with a real phone camera (hardware, a real person).
