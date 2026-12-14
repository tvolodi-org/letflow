// @vitest-environment jsdom
/** SR-11: a COMPLETED task shows the submitted values read-only (no Complete button); an instance without a document
 *  shows its process and reference, not "Document not available" / "Unknown record"; an open task keeps its inputs. */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { render, screen, cleanup } from '@testing-library/react'
import { TASK_MESSAGES } from '../taskMessages'
expect.extend(jestDomMatchers)

let status = 'COMPLETED'
let ctx: unknown

vi.mock('@/hooks/useTasks', () => ({
  useTask: () => ({
    data: {
      id: 't1', instance_id: 'inst-1', token_id: 'tok', node_id: 'tenant_data', node_name: 'Tenant data', status,
      assignee_ref: 'u1', assignee_type: 'USER', created_at: '2026-09-24T08:00:00Z', correlation_key: 'REF-7',
      form_schema: { properties: { hostname: { type: 'string', title: 'Hostname' }, admin_email: { type: 'string', title: 'Administrator e-mail' } } },
    },
    isLoading: false,
  }),
  useCompleteTask: () => ({ mutate: vi.fn(), isPending: false }),
  useClaimTask: () => ({ mutate: vi.fn(), isPending: false }),
}))
vi.mock('@/hooks/useTaskSubjects', () => ({ useTaskSubjects: () => () => 'Unknown record' }))
vi.mock('@/hooks/useAttachments', () => ({ useTaskCompletionAttachments: () => ({ data: [] }) }))
vi.mock('@/hooks/useInstances', () => ({ useCancelInstance: () => ({ mutate: vi.fn(), isPending: false }) }))
vi.mock('@/hooks/useToast', () => ({ useToast: () => ({ show: vi.fn(), success: vi.fn(), error: vi.fn() }) }))
vi.mock('@/auth/access', () => ({
  P: new Proxy({}, { get: (_t, k) => String(k) }),
  useAccess: () => ({ can: () => true }),
}))
vi.mock('@/lib/references/useReferenceLabels', () => ({ useReferenceLabels: () => () => '' }))
vi.mock('../useTaskDocument', () => ({ useTaskContexts: () => () => ctx }))

import { TaskDetail } from '../TaskDetail'

const platformCtx = {
  doc: null, issuerId: 'u1', issuerLabel: null, hasDocument: false,
  variables: { hostname: 'known-co.example.test', admin_email: 'a@example.test' },
  definitionName: 'platform.register_tenant', definitionVersion: '5',
}

function show() {
  render(<TaskDetail taskId="t1" onClose={vi.fn()} m={TASK_MESSAGES.en} locale="en" userId="u1" />)
}

afterEach(() => { cleanup(); status = 'COMPLETED' })

describe('TaskDetail SR-11', () => {
  it('a completed task shows the submitted values read-only', () => {
    ctx = platformCtx
    show()
    expect(screen.getByTestId('form-value-hostname')).toHaveTextContent('known-co.example.test')
    expect(screen.getByTestId('form-value-admin_email')).toHaveTextContent('a@example.test')
    expect(screen.queryByTestId('form-field-hostname')).toBeNull()
    expect(screen.queryByTestId('task-complete-button')).toBeNull()
  })

  it('T-4524: the submitted values sit in the section that stacks them (the value column of the design list is max-content)', () => {
    ctx = platformCtx
    show()
    const values = screen.getByTestId('task-form-submitted')
    expect(values.closest('.lf-taskvalues')).not.toBeNull()
  })

  it('an instance without a document shows its process and reference', () => {
    ctx = platformCtx
    show()
    expect(screen.queryByText('Document not available')).toBeNull()
    expect(screen.getByText('This task has no document')).toBeInTheDocument()
    expect(screen.getByTestId('instance-id')).toHaveTextContent('platform.register_tenant - REF-7')
    expect(screen.queryByText('Unknown record')).toBeNull()
  })

  it('an open task keeps its editable inputs', () => {
    status = 'PENDING'
    ctx = platformCtx
    show()
    expect(screen.getByTestId('form-field-hostname')).toBeInTheDocument()
    expect(screen.queryByTestId('task-form-submitted')).toBeNull()
  })

  it('a document that cannot be read still says so', () => {
    ctx = { ...platformCtx, hasDocument: true }
    show()
    expect(screen.getByText('Document not available')).toBeInTheDocument()
  })
})
