/** ExamAssignmentsPanel — E2 (T-3789), process BP-EXAM-02
 *
 *  The assign-exam part of the exam builder: lists the active assignments of one exam, assigns it to
 *  everyone or to one candidate picked from the tenant's users (search by name), and withdraws an
 *  assignment. Routes: GET/POST/DELETE /modules/exam/assignments (T-3788), behind ExamAuthoringWrite;
 *  the server owns validation, the duplicate check (409) and the audit actor. Group and org-unit
 *  assignees are accepted by the route but have no picker here yet.
 */

import { useState } from 'react'
import { useIntl } from 'react-intl'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { usersApi } from '@/api/identity'
import { Button } from '@/components/ui/Button'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { examAssignmentsApi } from './exam.api'
import { builderQueryKeys } from './builderQueryKeys'
import { SelectField, TextField } from './ExamBuilderFields'

type Kind = 'all' | 'user'

export function ExamAssignmentsPanel({ examId }: { examId: string }) {
  const intl = useIntl()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  const key = builderQueryKeys.assignments(tenantId, examId)

  const [kind, setKind] = useState<Kind>('user')
  const [search, setSearch] = useState('')
  const [userId, setUserId] = useState('')
  const [deadline, setDeadline] = useState('')
  const [message, setMessage] = useState<{ id: string; ok: boolean } | null>(null)

  const list = useQuery({
    queryKey: key,
    queryFn: async () => (await examAssignmentsApi.list(examId))?.items ?? [],
  })
  const users = useQuery({
    queryKey: builderQueryKeys.assigneeSearch(tenantId, examId, search),
    enabled: kind === 'user' && search.trim().length >= 2,
    queryFn: async () => (await usersApi.list({ search: search.trim(), status: 'active', page_size: 10 }))?.items ?? [],
  })

  const fail = (err: unknown, fallback: string) => {
    const status = (err as { status?: number } | null)?.status
    setMessage({ id: status === 409 ? 'exam.assign.duplicate' : fallback, ok: false })
  }
  const done = (id: string) => {
    setMessage({ id, ok: true })
    void queryClient.invalidateQueries({ queryKey: key })
  }

  const assign = useMutation({
    mutationFn: () =>
      examAssignmentsApi.create({
        exam_id: examId,
        assignee_type: kind,
        ...(kind === 'user' ? { assignee_id: userId } : {}),
        ...(deadline.trim() ? { deadline: deadline.trim() } : {}),
      }),
    onSuccess: () => done('exam.assign.assigned'),
    onError: (err) => fail(err, 'exam.assign.error'),
  })
  const withdraw = useMutation({
    mutationFn: (recordId: string) => examAssignmentsApi.withdraw(recordId),
    onSuccess: () => done('exam.assign.withdrawn'),
    onError: (err) => fail(err, 'exam.assign.error'),
  })

  const nameOf = (id?: string) => users.data?.find((u) => u.id === id)?.display_name ?? id ?? ''
  const canAssign = kind === 'all' || userId !== ''

  return (
    <section data-testid="exam-assignments" aria-label={intl.formatMessage({ id: 'exam.assign.title' })}>
      <h2>{intl.formatMessage({ id: 'exam.assign.title' })}</h2>
      <p style={{ color: 'var(--text-secondary)' }}>{intl.formatMessage({ id: 'exam.assign.lede' })}</p>

      <QueryStateBoundary
        state={(list.isPending ? 'loading' : list.isError ? classifyError(list.error) : 'success') as RendererState}
        onRetry={() => void list.refetch()}
      >
        {(list.data?.length ?? 0) === 0 && <p data-testid="exam-assignments-empty">{intl.formatMessage({ id: 'exam.assign.empty' })}</p>}
        <ul data-testid="exam-assignments-list">
          {(list.data ?? []).map((row) => (
            <li key={row.record_id} data-testid={`exam-assignment-${row.record_id}`}>
              {row.field_values.assignee_type === 'all'
                ? intl.formatMessage({ id: 'exam.assign.everyone' })
                : nameOf(row.field_values.assignee_id)}
              {row.field_values.deadline ? ` — ${row.field_values.deadline}` : ''}{' '}
              <Button
                variant="danger"
                size="sm"
                data-testid={`exam-assignment-${row.record_id}-withdraw`}
                disabled={withdraw.isPending}
                onClick={() => withdraw.mutate(row.record_id)}
              >
                {intl.formatMessage({ id: 'exam.assign.withdraw' })}
              </Button>
            </li>
          ))}
        </ul>
      </QueryStateBoundary>

      <SelectField
        id="exam-assign-kind"
        testId="exam-assign-kind"
        label={intl.formatMessage({ id: 'exam.assign.kind' })}
        value={kind}
        placeholder=""
        onChange={(v) => {
          setKind(v as Kind)
          setUserId('')
        }}
        options={[
          { value: 'user', label: intl.formatMessage({ id: 'exam.assign.kind.user' }) },
          { value: 'all', label: intl.formatMessage({ id: 'exam.assign.kind.all' }) },
        ]}
      />
      {kind === 'user' && (
        <>
          <TextField
            id="exam-assign-search"
            testId="exam-assign-search"
            label={intl.formatMessage({ id: 'exam.assign.search' })}
            value={search}
            onChange={(v) => {
              setSearch(v)
              setUserId('')
            }}
          />
          {(users.data ?? []).length > 0 && (
            <ul data-testid="exam-assign-candidates">
              {(users.data ?? []).map((u) => (
                <li key={u.id}>
                  <label>
                    <input
                      type="radio"
                      name="exam-assign-user"
                      data-testid={`exam-assign-candidate-${u.id}`}
                      checked={userId === u.id}
                      onChange={() => setUserId(u.id)}
                    />{' '}
                    {u.display_name} ({u.email})
                  </label>
                </li>
              ))}
            </ul>
          )}
        </>
      )}
      <TextField
        id="exam-assign-deadline"
        testId="exam-assign-deadline"
        label={intl.formatMessage({ id: 'exam.assign.deadline' })}
        value={deadline}
        onChange={setDeadline}
      />
      <Button
        variant="primary"
        size="md"
        data-testid="exam-assign-submit"
        loading={assign.isPending}
        disabled={!canAssign || assign.isPending}
        onClick={() => assign.mutate()}
      >
        {intl.formatMessage({ id: 'exam.assign.submit' })}
      </Button>
      {message && (
        <p role={message.ok ? 'status' : 'alert'} data-testid="exam-assign-message">
          {intl.formatMessage({ id: message.id })}
        </p>
      )}
    </section>
  )
}
