/** T-5430: "My tasks" on the home page — the first five of the list the page /tasks opens with, read by the same
 *  call (`useTaskInbox` with `filter=me`, the server's own order). A row opens the task on /tasks. */
import { Link } from 'react-router-dom'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill } from '@/components/ui/StatusPill'
import { useTaskInbox } from '@/hooks/useTasks'
import { useTaskSubjects } from '@/hooks/useTaskSubjects'
import { formatDateInZone } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { REFERENCE_MESSAGES } from '@/lib/references/referenceMessages'
import { actionKind } from '@/pages/tasks/taskInboxModel'
import { TASK_MESSAGES } from '@/pages/tasks/taskMessages'
import { TASKS_TIME_ZONE } from '@/pages/tasks/taskTimeZone'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { dashboardMessages } from './dashboardMessages'

const SHOWN = 5

export function MyTasksCard(): JSX.Element {
  const locale = useUiLocale()
  const t = dashboardMessages[locale]
  const m = TASK_MESSAGES[locale]
  const unknownSubject = REFERENCE_MESSAGES[locale].unknown
  const { data, isLoading, isError, error, refetch } = useTaskInbox({ filter: 'me' }, { poll: false })
  const tasks = (data?.items ?? []).slice(0, SHOWN)
  const subjectOf = useTaskSubjects(tasks.map((task) => task.instance_id))
  const state = (isLoading ? 'loading' : isError ? classifyError(error) : 'success') as RendererState
  const now = Date.now()

  return (
    <section className="lf-card" data-testid="my-tasks" aria-labelledby="my-tasks-title">
      <div className="lf-card__head">
        <h2 className="lf-card__title" id="my-tasks-title">{t.myTasks}</h2>
      </div>
      <div className="lf-card__body">
        <QueryStateBoundary state={state} onRetry={() => { void refetch() }} columns={[{ widthPercent: 100 }]}>
          {tasks.length === 0 ? (
            <p className="lf-muted" data-testid="my-tasks-empty">{t.noTasks}</p>
          ) : (
            <ul className="lf-mytasks">
              {tasks.map((task) => {
                const kind = actionKind(task)
                const subject = subjectOf(task.instance_id)
                // A process without a document has no document subject: name it by its process (SR-11).
                const about = subject === unknownSubject ? (task.process_code ?? task.definition_name ?? subject) : subject
                const due = task.escalation_time
                const overdue = !!due && task.status === 'PENDING' && new Date(due).getTime() < now
                return (
                  <li key={task.id} data-testid="my-tasks-row">
                    <Link to={`/tasks?task=${encodeURIComponent(task.id)}`} className="lf-mytasks__link">
                      <strong>{kind === 'other' ? task.node_name : m.actions[kind]}</strong>
                      <span className="lf-muted">{about}</span>
                      {due && (
                        <span className="lf-muted">
                          {t.due}: {formatDateInZone(due, { timeZone: TASKS_TIME_ZONE, locale })}
                        </span>
                      )}
                      {overdue && <StatusPill tone="danger" glyph="triangle">{t.overdue}</StatusPill>}
                      {task.status !== 'PENDING' && (
                        <StatusPill tone={task.status === 'COMPLETED' ? 'success' : 'neutral'} glyph={task.status === 'COMPLETED' ? 'dot' : 'dash'}>
                          {task.status === 'COMPLETED' ? m.statusCompleted : m.statusCancelled}
                        </StatusPill>
                      )}
                    </Link>
                  </li>
                )
              })}
            </ul>
          )}
        </QueryStateBoundary>
        <p className="lf-mytasks__all">
          <Link to="/tasks" data-testid="my-tasks-all">{t.allTasks}</Link>
        </p>
      </div>
    </section>
  )
}
