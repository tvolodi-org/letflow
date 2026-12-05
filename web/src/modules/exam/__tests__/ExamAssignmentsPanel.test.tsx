// @vitest-environment jsdom
/** E2 (T-3789, BP-EXAM-02): the assign section of the exam builder. The HTTP client is mocked. */
import { clearAllToasts, getToastSnapshot } from '@/hooks/useToast'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'

expect.extend(jestDomMatchers)

vi.mock('@/auth/AuthContext', () => ({
  useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-assign' }, isAuthenticated: true }),
}))

const clientMock = vi.hoisted(() => ({ get: vi.fn(), post: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))

import { ExamIntlProvider } from '../ExamIntlProvider'
import { ExamAssignmentsPanel } from '../ExamAssignmentsPanel'

const EXAM = '11111111-1111-4111-8111-111111111111'
const USER = '55555555-5555-4555-8555-555555555555'
const ROW = '66666666-6666-4666-8666-666666666666'
const BASE = '/api/v1/modules/exam/assignments'

let rows: unknown[] = []

function renderPanel() {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <ExamIntlProvider>
        <ExamAssignmentsPanel examId={EXAM} />
      </ExamIntlProvider>
    </QueryClientProvider>,
  )
}

beforeEach(() => {
  rows = []
  clientMock.get.mockImplementation(async (path: string) =>
    path === BASE
      ? { items: rows, truncated: false }
      : { items: [{ id: USER, display_name: 'Aigerim S.', email: 'a@example.test', status: 'active' }] },
  )
  clientMock.post.mockResolvedValue({})
  clientMock.delete.mockResolvedValue({})
})
afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  clearAllToasts()
})

describe('ExamAssignmentsPanel', () => {
  it('shows the empty state and lists with exam_id', async () => {
    renderPanel()
    expect(await screen.findByTestId('exam-assignments-empty')).toBeInTheDocument()
    expect(clientMock.get).toHaveBeenCalledWith(BASE, { exam_id: EXAM })
  })

  it('picks a candidate and posts the assignment', async () => {
    renderPanel()
    await screen.findByTestId('exam-assignments-empty')
    expect(screen.getByTestId('exam-assign-submit')).toBeDisabled()
    expect(screen.getByTestId('exam-assign-hint')).toBeInTheDocument()
    fireEvent.change(screen.getByTestId('exam-assign-search'), { target: { value: 'Aig' } })
    fireEvent.click(await screen.findByTestId(`exam-assign-candidate-${USER}`))
    fireEvent.click(screen.getByTestId('exam-assign-submit'))
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith(BASE, { exam_id: EXAM, assignee_type: 'user', assignee_id: USER }),
    )
    expect(getToastSnapshot().some((t) => t.variant === 'success')).toBe(true)
    expect(screen.queryByTestId('exam-assign-message')).toBeNull()
  })

  it('assigns to everyone without an assignee_id', async () => {
    renderPanel()
    await screen.findByTestId('exam-assignments-empty')
    fireEvent.change(screen.getByTestId('exam-assign-kind'), { target: { value: 'all' } })
    fireEvent.click(screen.getByTestId('exam-assign-submit'))
    await waitFor(() => expect(clientMock.post).toHaveBeenCalledWith(BASE, { exam_id: EXAM, assignee_type: 'all' }))
  })

  it('says so on a 409 duplicate', async () => {
    clientMock.post.mockRejectedValue({ status: 409 })
    renderPanel()
    await screen.findByTestId('exam-assignments-empty')
    fireEvent.change(screen.getByTestId('exam-assign-kind'), { target: { value: 'all' } })
    fireEvent.click(screen.getByTestId('exam-assign-submit'))
    expect(await screen.findByText(/already assigned/)).toHaveAttribute('role', 'alert')
    expect(getToastSnapshot()).toHaveLength(0)
  })

  it('withdraws an assignment with DELETE', async () => {
    rows = [{ record_id: ROW, field_values: { assignee_type: 'all', active: true } }]
    renderPanel()
    fireEvent.click(await screen.findByTestId(`exam-assignment-${ROW}-withdraw`))
    await waitFor(() => expect(clientMock.delete).toHaveBeenCalledWith(`${BASE}/${ROW}`))
  })
})
