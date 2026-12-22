/** REQ-906: real task completion refused with the two posting refusals (plain entity write refusals, 409 with an `error` field). */
import { ToastContainer } from '@/components/ui/Toast'
import { taskInboxAssetsScreens } from './taskInboxAssets'
import { CompleteOnce } from './taskUpgrade'
import type { HarnessScreen } from '../types'

const base = taskInboxAssetsScreens.find((s) => s.name === 'tasks-assets-approve')!
const ME = '11111111-2222-4333-8444-555555555555'

function completeWith(name: string, status: number, body: object): HarnessScreen {
  return {
    ...base,
    name,
    routes: [
      { match: (path, method) => path.endsWith('/complete') && method === 'POST', reply: () => ({ status, body }) },
      ...base.routes.map((route) => ({
        ...route,
        reply: (...args: Parameters<typeof route.reply>) => {
          const response = route.reply(...args)
          if (!args[1].startsWith('/api/v1/tasks/')) return response
          const own = (task: object) => ({ ...task, assignee_type: 'USER', assignee_ref: ME })
          if (args[1].endsWith('/inbox')) {
            const body = response.body as { items: object[] }
            return { ...response, body: { ...body, items: body.items.map(own) } }
          }
          return { ...response, body: own(response.body as object) }
        },
      })),
    ],
    render: (ctx) => <>{base.render(ctx)}<CompleteOnce /><ToastContainer /></>,
  }
}

const refused = (name: string, error: string) => completeWith(name, 409, { error })

export const taskRefusalScreens: HarnessScreen[] = [
  refused('tasks-refused-changed', 'record_version_conflict'),
  refused('tasks-refused-retired', 'master_inactive'),
  // REQ-766 criterion 4: the frozen refusal names the count that holds the locations (details.held_by).
  completeWith('tasks-refused-frozen', 409, { error: 'location_frozen', details: { held_by: 'CNT-0007' } }),
  // T-4523: the complete answers 200, the success toast is raised after the panel's own call (toast survives the unmount).
  completeWith('tasks-complete-done', 200, {}),
]
