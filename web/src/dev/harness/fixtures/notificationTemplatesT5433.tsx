/** Harness screens of T-5433: the Notification templates page on the shared header and fields.
 *  `t5433-templates` (the editor with the text of the company in every language) and `-notext` (a template
 *  without the text of the company in the language of the person: the page says so and offers the languages
 *  that have one). Invented data only. */
import { useEffect, type ReactElement } from 'react'
import { AuthContext } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import NotificationTemplatesPage from '@/pages/admin/NotificationTemplatesPage'
import { AUTH } from '../importFixtures'
import { holdHarnessReady } from '../fixtureFetch'
import type { FixtureRoute, HarnessScreen } from '../types'

const ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['NotificationTemplatesManage', 'MyAccessRead'] },
}

const BASE = '/api/v1/notification-templates'

const CATALOGUE = {
  items: [
    { template_key: 'task_assigned', placeholders: ['task_name', 'tenant_name'] },
    { template_key: 'exam_result', placeholders: ['exam_title'] },
  ],
}

/** The text of the company in every language of the first template. */
const OWN_TEXT = [
  { template_key: 'task_assigned', locale: 'en', subject: 'New task: {task_name}', body: 'Hello, {task_name} is waiting for you.', updated_at: '2026-12-01T00:00:00Z' },
  { template_key: 'task_assigned', locale: 'ru', subject: 'Новая задача: {task_name}', body: 'Здравствуйте, {task_name} ждёт вас.', updated_at: '2026-12-01T00:00:00Z' },
  { template_key: 'task_assigned', locale: 'kk', subject: 'Жаңа тапсырма: {task_name}', body: 'Сәлем, {task_name} сізді күтіп отыр.', updated_at: '2026-12-01T00:00:00Z' },
]

/** The second template has the text of the company in English only: in another language the page says so
 *  and offers the language that has one. */
const ONE_LANGUAGE = [
  { template_key: 'exam_result', locale: 'en', subject: 'Exam result: {exam_title}', body: 'The result of {exam_title} is ready.', updated_at: '2026-12-01T00:00:00Z' },
]

function routes(templates: unknown[]): FixtureRoute[] {
  return [
    {
      match: (p, m) => p === `${BASE}/catalogue` && m === 'GET',
      reply: () => ({ status: 200, body: CATALOGUE }),
    },
    {
      match: (p, m) => p === BASE && m === 'GET',
      reply: () => ({ status: 200, body: { templates } }),
    },
    {
      match: (p, m) => m === 'PUT' && p.startsWith(`${BASE}/`),
      reply: (_state, _path, request) => ({ status: 200, body: request }),
    },
    {
      match: (p, m) => m === 'DELETE' && p.startsWith(`${BASE}/`),
      reply: () => ({ status: 204, body: null }),
    },
    {
      match: (p, m) => m === 'POST' && p.endsWith('/preview'),
      reply: () => ({ status: 200, body: { template_key: 'task_assigned', locale: 'en', subject: 'New task: Pack', body: 'Hello, Pack is waiting for you.', source: 'tenant' } }),
    },
  ]
}

/** Runs the steps in order, each once its target exists, and holds the harness until `until` shows. */
function Driver({ steps, until, children }: { steps: Array<() => boolean>; until: string; children: ReactElement }) {
  useEffect(() => {
    const release = holdHarnessReady()
    let next = 0
    let tries = 0
    const timer = window.setInterval(() => {
      if (next < steps.length && steps[next]()) next += 1
      if ((next === steps.length && document.querySelector(until)) || ++tries > 200) {
        window.clearInterval(timer)
        release()
      }
    }, 30)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [steps, until])
  return children
}

const click = (find: () => HTMLElement | null) => () => {
  const el = find()
  el?.click()
  return el != null
}

/** The second key of the list: the template without the text of the company in this language. */
const SECOND_KEY = [click(() => document.querySelector<HTMLElement>('[data-testid="template-key-exam_result"]'))]

function screen(name: string, page: ReactElement, templates: unknown[]): HarnessScreen {
  return {
    name,
    routes: routes(templates),
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={ACCESS}>
          {page}
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  }
}

export const notificationTemplatesT5433Screens: HarnessScreen[] = [
  screen('t5433-templates', <NotificationTemplatesPage />, OWN_TEXT),
  screen('t5433-templates-notext', <Driver steps={SECOND_KEY} until='[data-testid="template-editor"]'><NotificationTemplatesPage /></Driver>, ONE_LANGUAGE),
]
