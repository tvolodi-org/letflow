/** ExamAssignmentsPanel — E2 (T-3789), process BP-EXAM-02
 *
 *  The assign-exam part of the exam builder: lists the assignments of one exam (withdrawn ones are marked, not hidden), assigns it to
 *  everyone or to one candidate picked from the tenant's users (search by name), and withdraws an
 *  assignment. Routes: GET/POST/DELETE /modules/exam/assignments (T-3788), behind ExamAuthoringWrite;
 *  the server owns validation, the duplicate check (409) and the audit actor. Group and org-unit
 *  assignees are accepted by the route but have no picker here yet.
 */

import { useState } from 'react'
import { useIntl } from 'react-intl'
import { useMutation, useQueries, useQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useToast } from '@/hooks/useToast'
import { usersApi } from '@/api/identity'
import { Button } from '@/components/ui/Button'
import { Radio } from '@/components/ui/Checkbox'
import { DateTimeField } from '@/components/ui/DateField'
import { formatDateTimeInZone } from '@/i18n/format'
import { StatusPill } from '@/components/ui/StatusPill'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { examAssignmentsApi } from './exam.api'
import { builderQueryKeys } from './builderQueryKeys'
import { SelectField, TextField } from './ExamBuilderFields'

type Kind = 'all' | 'user'

// The deadline is typed in the tenant zone (Asia/Almaty, UTC+05:00 all year, no DST) and sent with its offset.
const TENANT_ZONE = 'Asia/Almaty'
const TENANT_UTC_OFFSET = '+05:00'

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
  const toast = useToast()
  const [error, setError] = useState<string | null>(null)

  const list = useQuery({
    queryKey: key,
    queryFn: async () => {
      const res = await examAssignmentsApi.list(examId)
      return { items: res?.items ?? [], truncated: res?.truncated === true }
    },
  })
  const users = useQuery({
    queryKey: builderQueryKeys.assigneeSearch(tenantId, examId, search),
    enabled: kind === 'user' && search.trim().length >= 2,
    queryFn: async () => (await usersApi.list({ search: search.trim(), status: 'active', page_size: 10 }))?.items ?? [],
  })

  // Readable names for the assigned users (never a raw id): one lookup per distinct assignee.
  const assigneeIds = [...new Set((list.data?.items ?? []).map((r) => r.field_values.assignee_id).filter((v): v is string => !!v))]
  const assignees = useQueries({
    queries: assigneeIds.map((id) => ({
      queryKey: builderQueryKeys.assignee(tenantId, id),
      queryFn: () => usersApi.get(id),
    })),
  })

  const fail = (err: unknown, fallback: string) => {
    const status = (err as { status?: number } | null)?.status
    setError(status === 409 ? 'exam.assign.duplicate' : fallback)
  }
  const done = (id: string) => {
    setError(null)
    setUserId('')
    toast.success(intl.formatMessage({ id }))
    void queryClient.invalidateQueries({ queryKey: key })
  }

  const assign = useMutation({
    mutationFn: () =>
      examAssignmentsApi.create({
        exam_id: examId,
        assignee_type: kind,
        ...(kind === 'user' ? { assignee_id: userId } : {}),
        ...(deadline ? { deadline: `${deadline}:00${TENANT_UTC_OFFSET}` } : {}),
      }),
    onSuccess: () => done('exam.assign.assigned'),
    onError: (err) => fail(err, 'exam.assign.error'),
  })
  const withdraw = useMutation({
    mutationFn: (recordId: string) => examAssignmentsApi.withdraw(recordId),
    onSuccess: () => done('exam.assign.withdrawn'),
    onError: (err) => fail(err, 'exam.assign.error'),
  })

  const nameOf = (id?: string) =>
    assignees.find((q) => q.data?.id === id)?.data?.display_name ?? users.data?.find((u) => u.id === id)?.display_name ?? intl.formatMessage({ id: 'exam.assign.unknownUser' })
  const canAssign = kind === 'all' || userId !== ''

  return (
    <section data-testid="exam-assignments" aria-label={intl.formatMessage({ id: 'exam.assign.title' })}>
      <h2>{intl.formatMessage({ id: 'exam.assign.title' })}</h2>
      <p className="exam-assign-lede">{intl.formatMessage({ id: 'exam.assign.lede' })}</p>

      <QueryStateBoundary
        state={(list.isPending ? 'loading' : list.isError ? classifyError(list.error) : 'success') as RendererState}
        onRetry={() => void list.refetch()}
      >
        {(list.data?.items.length ?? 0) === 0 && <p data-testid="exam-assignments-empty">{intl.formatMessage({ id: 'exam.assign.empty' })}</p>}
        <ul data-testid="exam-assignments-list">
          {(list.data?.items ?? []).map((row) => (
            <li key={row.record_id} data-testid={`exam-assignment-${row.record_id}`}>
              {row.field_values.assignee_type === 'all'
                ? intl.formatMessage({ id: 'exam.assign.everyone' })
                : nameOf(row.field_values.assignee_id)}
              {row.field_values.deadline
                ? ` — ${formatDateTimeInZone(row.field_values.deadline, { timeZone: TENANT_ZONE, locale: intl.locale })}`
                : ''}{' '}
              {row.field_values.active === false && (
                <StatusPill tone="neutral" glyph="dash" data-testid={`exam-assignment-${row.record_id}-state`}>
                  {intl.formatMessage({ id: 'exam.assign.state.withdrawn' })}
                </StatusPill>
              )}{' '}
              <Button
                variant="danger"
                size="sm"
                data-testid={`exam-assignment-${row.record_id}-withdraw`}
                disabled={withdraw.isPending || row.field_values.active === false}
                onClick={() => withdraw.mutate(row.record_id)}
              >
                {intl.formatMessage({ id: 'exam.assign.withdraw' })}
              </Button>
            </li>
          ))}
        </ul>
        {list.data?.truncated && <p data-testid="exam-assignments-truncated">{intl.formatMessage({ id: 'exam.assign.truncated' })}</p>}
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
          setError(null)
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
          {users.isError && (
            <p role="alert" data-testid="exam-assign-candidates-error">
              {intl.formatMessage({ id: 'exam.assign.users.error' })}{' '}
              <Button variant="secondary" size="sm" data-testid="exam-assign-candidates-retry" onClick={() => void users.refetch()}>
                {intl.formatMessage({ id: 'exam.assign.users.retry' })}
              </Button>
            </p>
          )}
          {(users.data ?? []).length > 0 && (
            <ul data-testid="exam-assign-candidates">
              {(users.data ?? []).map((u) => (
                <li key={u.id}>
                  <Radio
                    name="exam-assign-user"
                    label={`${u.display_name} (${u.email})`}
                    data-testid={`exam-assign-candidate-${u.id}`}
                    checked={userId === u.id}
                    onChange={() => setUserId(u.id)}
                  />
                </li>
              ))}
            </ul>
          )}
        </>
      )}
      {error && (
        <p role="alert" data-testid="exam-assign-message">
          {intl.formatMessage({ id: error })}
        </p>
      )}
      <DateTimeField
        id="exam-assign-deadline"
        data-testid="exam-assign-deadline"
        label={intl.formatMessage({ id: 'exam.assign.deadline' })}
        optional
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
      {!canAssign && (
        <p className="exam-assign-lede" data-testid="exam-assign-hint">
          {intl.formatMessage({ id: 'exam.assign.pickFirst' })}
        </p>
      )}
    </section>
  )
}
