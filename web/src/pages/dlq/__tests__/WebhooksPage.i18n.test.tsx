// @vitest-environment jsdom
/**
 * T-5108 (GUI audit F31, BP-DESIGNER-18): the Webhooks screen speaks the UI language.
 *
 * The screen had no message file at all: the title, the table headers, the event labels, the one-time secret
 * block, the create form and the empty and error texts were English literals in the component, so a Russian or a
 * Kazakh administrator read English (the audit saw it at 2133 ru).
 *
 * The test renders the screen in ru and in kk with a subscription, opens the create form and creates a
 * subscription (so the one-time secret block shows), and holds that none of the old English texts is left on the
 * screen and that the glossary words are there. The English screen keeps its texts — that case is green before the
 * change too.
 *
 * The mocked-useQuery pattern is the one of WebhooksPage.listDetail.test.tsx (a real QueryClientProvider hangs
 * jsdom).
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, render, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { MemoryRouter } from 'react-router-dom'
import { useUiLocaleStore, type UiLocale } from '@/i18n/uiLocaleStore'
import { GLOSSARY } from '@/i18n/glossary'
import { webhooksMessages } from '../webhooksMessages'
expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(() => ({
    session: {
      token: 'tok',
      display_name: 'Operator',
      loginSource: null,
      tenant_slug: 'known-co',
      tenant_display_name: 'Test Tenant',
      tenant_id: 'tid-test',
      tenant_type: 'production',
    },
  })),
}))

vi.mock('@/api/dlq', () => ({
  webhooksApi: {
    list: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
  },
}))

const mockUseQuery = vi.fn()
const mockUseMutation = vi.fn()
vi.mock('@tanstack/react-query', () => ({
  useQuery: (opts: unknown) => mockUseQuery(opts),
  useMutation: (opts: unknown) => mockUseMutation(opts),
  useQueryClient: () => ({ invalidateQueries: vi.fn() }),
}))

import { webhooksApi } from '@/api/dlq'
import WebhooksPage from '@/pages/dlq/WebhooksPage'

const SUBSCRIPTION = {
  id: 'wh-1',
  subscription_id: 'wh-1',
  target_url: 'https://example.com/h',
  event_types: ['task.completed'],
  status: 'ACTIVE',
  created_at: '2026-01-01T00:00:00Z',
}

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

/** The mutation of the screen runs its function and then its success handler, so the one-time secret block
 *  shows after a create — the way react-query does it. */
function installMutations() {
  mockUseMutation.mockImplementation((opts: { mutationFn: (v: unknown) => unknown; onSuccess?: (r: unknown) => void }) => ({
    mutate: (vars: unknown) => Promise.resolve(opts.mutationFn(vars)).then((r) => opts.onSuccess?.(r)),
    isPending: false,
    isError: false,
    error: null,
  }))
}

/** Renders the screen in the language, with the given subscriptions. */
function mountPage(locale: UiLocale, items: unknown[] = [SUBSCRIPTION]) {
  useUiLocaleStore.getState().setLocaleTransient(locale)
  mockUseQuery.mockImplementation(() => ({
    data: { items },
    isLoading: false,
    isError: false,
    error: null,
    refetch: vi.fn(),
  }))
  installMutations()
  vi.mocked(webhooksApi.create).mockResolvedValue({
    id: 'wh-2',
    hmac_secret_once: 'secret-once',
  } as never)
  return {
    user: userEvent.setup(),
    ...renderPage(),
  }
}

function renderPage() {
  return render(
    <MemoryRouter initialEntries={['/webhooks']}>
      <WebhooksPage />
    </MemoryRouter>,
  )
}

/** The English texts the screen carried before T-5108 (GUI audit F31). */
const OLD_ENGLISH = [
  'Webhook Subscriptions',
  'Webhook subscriptions',
  '+ New Subscription',
  'Create subscription',
  'Target URL',
  'Event types',
  'HMAC secret (optional)',
  'Leave empty to auto-generate',
  'One-time HMAC secret',
  'Copy this value now. It is shown only once after subscription creation.',
  'Copy and dismiss',
  'Dismiss',
  'Status',
  'Created',
  'Actions',
  'View details',
  'Resume',
  'Pause',
  'Delete',
  'Save',
  'Cancel',
  'No webhook subscriptions.',
  'Target URL and at least one event type are required.',
  'Target URL is invalid.',
  'Task completed',
  'Instance started',
  'Instance completed',
  'Instance errored',
]

/** Nothing of the old English texts is left on the screen, in any of its parts. */
function expectNoEnglish() {
  const text = document.body.textContent ?? ''
  for (const literal of OLD_ENGLISH) {
    expect(text, `the screen still shows the English text '${literal}'`).not.toContain(literal)
  }
}

/** Opens the create form of the screen. */
async function openCreateForm(user: ReturnType<typeof userEvent.setup>, button: string, title: string) {
  await user.click(screen.getByRole('button', { name: button }))
  await screen.findByText(title)
}

/** Creates a subscription: fills the target URL, ticks the first event type and saves. */
async function createSubscription(
  user: ReturnType<typeof userEvent.setup>,
  saveLabel: string,
  eventLabel: string,
) {
  await user.type(screen.getByPlaceholderText('https://example.com/webhooks/bpm'), 'https://example.com/hook')
  // the table header carries a "select all" checkbox too, so the event type is picked by its own label
  await user.click(screen.getByRole('checkbox', { name: eventLabel }))
  await user.click(screen.getByRole('button', { name: saveLabel }))
  await waitFor(() => expect(vi.mocked(webhooksApi.create).mock.calls.length).toBeGreaterThan(0))
}

describe('T-5108 the Webhooks screen speaks the UI language', () => {
  it('ru: no English literal on the Webhooks screen', async () => {
    const m = webhooksMessages.ru
    const { user } = mountPage('ru')

    // the defect of the audit: the screen was English on a ru screen.
    expectNoEnglish()

    // the screen itself
    expect(screen.getByText(m.title)).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: GLOSSARY['admin.targetUrl'].ru })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: GLOSSARY['admin.eventTypes'].ru })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.statusHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.createdHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.actionsHeader })).toBeInTheDocument()
    // the row actions
    expect(screen.getByRole('button', { name: m.viewDetails })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.pause })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: GLOSSARY['action.delete'].ru })).toBeInTheDocument()

    // the create form
    await openCreateForm(user, m.newSubscription, m.createSubscription)
    expect(screen.getAllByText(GLOSSARY['admin.targetUrl'].ru).length).toBeGreaterThan(0)
    expect(screen.getAllByText(GLOSSARY['admin.eventTypes'].ru).length).toBeGreaterThan(0)
    expect(screen.getByText(m.secretLabel)).toBeInTheDocument()
    expect(screen.getByPlaceholderText(m.secretPlaceholder)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: GLOSSARY['action.save'].ru })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: GLOSSARY['action.cancel'].ru })).toBeInTheDocument()
    expectNoEnglish()

    // the one-time secret block
    await createSubscription(user, GLOSSARY['action.save'].ru, m['task.completed'])
    expect(screen.getByTestId('webhook-secret-once-panel')).toHaveTextContent(m.oneTimeSecretTitle)
    expect(screen.getByTestId('webhook-secret-once-panel')).toHaveTextContent(m.oneTimeSecretText)
    expect(screen.getByRole('button', { name: m.copyAndDismiss })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.dismiss })).toBeInTheDocument()
    expectNoEnglish()

    // the empty list
    cleanup()
    mountPage('ru', [])
    expect(screen.getByText(webhooksMessages.ru.emptyList)).toBeInTheDocument()
    expectNoEnglish()
  })

  it('kk: same', async () => {
    const m = webhooksMessages.kk
    const { user } = mountPage('kk')

    expectNoEnglish()

    expect(screen.getByText(m.title)).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: GLOSSARY['admin.targetUrl'].kk })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: GLOSSARY['admin.eventTypes'].kk })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.statusHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.createdHeader })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: m.actionsHeader })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.viewDetails })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.pause })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: GLOSSARY['action.delete'].kk })).toBeInTheDocument()

    await openCreateForm(user, m.newSubscription, m.createSubscription)
    expect(screen.getAllByText(GLOSSARY['admin.targetUrl'].kk).length).toBeGreaterThan(0)
    expect(screen.getAllByText(GLOSSARY['admin.eventTypes'].kk).length).toBeGreaterThan(0)
    expect(screen.getByText(m.secretLabel)).toBeInTheDocument()
    expect(screen.getByPlaceholderText(m.secretPlaceholder)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: GLOSSARY['action.save'].kk })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: GLOSSARY['action.cancel'].kk })).toBeInTheDocument()
    expectNoEnglish()

    await createSubscription(user, GLOSSARY['action.save'].kk, m['task.completed'])
    expect(screen.getByTestId('webhook-secret-once-panel')).toHaveTextContent(m.oneTimeSecretTitle)
    expect(screen.getByTestId('webhook-secret-once-panel')).toHaveTextContent(m.oneTimeSecretText)
    expect(screen.getByRole('button', { name: m.copyAndDismiss })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: m.dismiss })).toBeInTheDocument()
    expectNoEnglish()

    cleanup()
    mountPage('kk', [])
    expect(screen.getByText(webhooksMessages.kk.emptyList)).toBeInTheDocument()
    expectNoEnglish()
  })

  it('en: unchanged text', async () => {
    const { user } = mountPage('en')

    expect(screen.getByText('Webhook Subscriptions')).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Target URL' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Event types' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Status' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Created' })).toBeInTheDocument()
    expect(screen.getByRole('columnheader', { name: 'Actions' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'View details' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Pause' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Delete' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: '+ New Subscription' })).toBeInTheDocument()

    await openCreateForm(user, '+ New Subscription', 'Create subscription')
    expect(screen.getAllByText('Target URL').length).toBeGreaterThan(0)
    expect(screen.getAllByText('Event types').length).toBeGreaterThan(0)
    expect(screen.getByText('HMAC secret (optional)')).toBeInTheDocument()
    expect(screen.getByPlaceholderText('Leave empty to auto-generate')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Save' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Cancel' })).toBeInTheDocument()

    await createSubscription(user, 'Save', 'Task completed')
    expect(screen.getByTestId('webhook-secret-once-panel')).toHaveTextContent('One-time HMAC secret')
    expect(screen.getByRole('button', { name: 'Copy and dismiss' })).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Dismiss' })).toBeInTheDocument()
  })

  it('the event labels follow the locale and the wire value is unchanged', async () => {
    const ru = webhooksMessages.ru
    const { user } = mountPage('ru')

    // the labels of the checkboxes are the words of the locale
    await openCreateForm(user, ru.newSubscription, ru.createSubscription)
    expect(screen.getByText(ru['task.completed'])).toBeInTheDocument()
    expect(screen.getByText(ru['instance.started'])).toBeInTheDocument()
    expect(screen.getByText(ru['instance.completed'])).toBeInTheDocument()
    expect(screen.getByText(ru['instance.errored'])).toBeInTheDocument()
    expect(screen.queryByText('Task completed')).not.toBeInTheDocument()

    // the values the form sends are the wire values of the product, unchanged
    await createSubscription(user, GLOSSARY['action.save'].ru, ru['task.completed'])
    expect(vi.mocked(webhooksApi.create).mock.calls[0][0]).toMatchObject({
      event_types: ['task.completed'],
    })
  })
})
