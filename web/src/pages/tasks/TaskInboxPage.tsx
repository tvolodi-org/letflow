/** TaskInboxPage — T-1380 / GATE B R3. "My Tasks": the tasks a user has claimed or can claim, in a ListDetail (list on
 *  the left, the task and its document on the right). The default view shows own tasks and the open ones (role, group or
 *  unassigned) — the server decides who may claim. Row data-testids are kept for the e2e suites (f4-task-inbox, a11y-gate).
 *
 *  SR-13 (T-4481): the narrowing (me / group / all, the status) and the order (a column header) live in the URL and go
 *  to the server, which owns the list (T-4480). The screen shows what the server answered — it no longer narrows the
 *  page it has loaded. */
import { Search } from 'lucide-react'
import { useCallback, useMemo, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useTaskInbox } from '@/hooks/useTasks'
import { useTaskSubjects } from '@/hooks/useTaskSubjects'
import { REFERENCE_MESSAGES } from '@/lib/references/referenceMessages'
import { actorLabel } from '@/lib/references/actorLabel'
import { useReferenceLabels } from '@/lib/references/useReferenceLabels'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { P, useAccess } from '@/auth/access'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { FilterBar } from '@/components/ui/FilterBar'
import { usePhoneLayout } from '@/components/ui/layout/usePhoneLayout'
import { Select } from '@/components/ui/Select'
import { EmptyState } from '@/components/ui/EmptyState'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { getRetryAfterSeconds } from '@/utils/getRetryAfterSeconds'
import { TaskDetail } from './TaskDetail'
import { TaskList } from './TaskList'
import {
  actionKind,
  counts,
  parseSort,
  parseStatusFilter,
  sortParams,
  type FilterType,
  type SortKey,
} from './taskInboxModel'
import { TASK_MESSAGES } from './taskMessages'
import { useTaskContexts } from './useTaskDocument'

export default function TaskInboxPage() {
  const [searchParams, setSearchParams] = useSearchParams()
  const [selectedTaskId, setSelectedTaskId] = useState<string | null>(searchParams.get('task'))
  const locale = useUiLocale()
  const m = TASK_MESSAGES[locale]
  const refMsg = REFERENCE_MESSAGES[locale]
  const access = useAccess()
  const phone = usePhoneLayout()
  const canAssign = access.can(P.TasksAssign)

  // SR-13 (T-4481): the state of the list is in the URL; the server narrows and orders (T-4480).
  const requested = searchParams.get('filter')
  const filter: FilterType =
    requested === 'all' && !canAssign ? 'me' : requested === 'group' || requested === 'all' ? requested : 'me'
  const status = parseStatusFilter(searchParams.get('status'))
  const sort = parseSort(searchParams.get('sort'), searchParams.get('dir'))
  const search = searchParams.get('search') ?? ''

  const { data: inboxData, isLoading, isError, error, refetch } = useTaskInbox({
    filter,
    status: status || undefined,
    ...sortParams(sort),
  })
  // The counts of the filter buttons are counted over the whole list, not over the view the screen shows: they
  // are read with `filter=all`, so they keep the meaning they had before the server took the narrowing over. The
  // status filter narrows them too - the counts are the counts inside the status the user picked.
  const { data: countsData } = useTaskInbox({ filter: 'all', status: status || undefined }, { poll: false })
  const userId = access.userId
  const items = inboxData?.items

  const filterCounts = useMemo(() => counts(countsData?.items ?? [], userId), [countsData, userId])

  const subjectOf = useTaskSubjects(items?.map((t) => t.instance_id) ?? [])
  const contextOf = useTaskContexts(items?.map((t) => t.instance_id) ?? [])
  const labelPages = (() => {
    const org: string[] = []
    const loc: string[] = []
    const item: string[] = []
    const uom: string[] = []
    const card: string[] = []
    const emp: string[] = []
    for (const t of items ?? []) {
      const d = contextOf(t.instance_id)?.doc
      if (!d) continue
      for (const o of [d.orgUnitId, d.toOrgUnitId]) if (o) org.push(o)
      for (const l of [d.locationId, d.fromLocationId, d.toLocationId, ...d.locationIds]) if (l) loc.push(l)
      for (const e of [d.responsibleId, d.fromResponsibleId, d.toResponsibleId]) if (e) emp.push(e)
      const first = d.lines[0]
      if (first?.assetId) card.push(first.assetId)
      if (first && first.assetId === undefined) {
        item.push(first.catalog_item_id)
        uom.push(first.catalog_uom_id)
      }
    }
    return [{ org_unit: org, location_node: loc, catalog_item: item, catalog_uom: uom, assets_card: card, org_employee: emp }]
  })()
  const label = useReferenceLabels(labelPages)

  // SR-13 (T-4481): the list is what the server answered (it narrowed and ordered it); only the free-text search
  // stays on the client, over the page it has loaded.
  const tasks = useMemo(() => {
    if (!search) return items ?? []
    const q = search.toLowerCase()
    return (items ?? []).filter((t) => {
      const kind = actionKind(t)
      const word = kind === 'other' ? '' : m.actions[kind]
      return `${t.node_name} ${word} ${subjectOf(t.instance_id)}`.toLowerCase().includes(q)
    })
  }, [items, search, m, subjectOf])

  const setParam = (key: string, value: string, replace = false) => {
    const params = new URLSearchParams(searchParams)
    if (value) params.set(key, value)
    else params.delete(key)
    setSearchParams(params, { replace })
  }
  const onSort = useCallback(
    (key: SortKey, direction: 'asc' | 'desc') => {
      // The direction is the one the click applies (the shared table owns that rule); the page writes it
      // into the URL, where the server reads it from.
      const params = new URLSearchParams(searchParams)
      params.set('sort', key)
      params.set('dir', direction)
      setSearchParams(params, { replace: true })
    },
    [searchParams, setSearchParams],
  )
  const close = useCallback(() => setSelectedTaskId(null), [])
  const now = useMemo(() => Date.now(), [items]) // eslint-disable-line react-hooks/exhaustive-deps

  const filters: FilterType[] = canAssign ? ['me', 'group', 'all'] : ['me', 'group']
  const filterLabel = { me: m.filterMe, group: m.filterGroup, all: m.filterAll }

  // SR-13 (T-4481): an empty list names the status the user picked: an empty list of completed tasks is
  // not "no pending tasks".
  const emptyTitle =
    status === 'PENDING'
      ? m.emptyTitlePending
      : status === 'COMPLETED'
        ? m.emptyTitleCompleted
        : status === 'CANCELLED'
          ? m.emptyTitleCancelled
          : m.emptyTitle

  const searchField = (
    <Field label={m.searchPlaceholder} hideLabel leadingIcon={<Search className="lf-icon" aria-hidden="true" />}>
      <input
        type="search"
        data-testid="task-search-input"
        aria-label={m.searchPlaceholder}
        placeholder={m.searchPlaceholder}
        value={search}
        onChange={(e) => setParam('search', e.target.value)}
      />
    </Field>
  )
  const statusFilter = (
    <Select
      data-testid="task-status-filter"
      label={m.statusFilter}
      hideLabel
      value={status}
      onChange={(value) => setParam('status', value, true)}
      options={[
        { value: '', label: m.statusAll },
        { value: 'PENDING', label: m.statusPending },
        { value: 'COMPLETED', label: m.statusCompleted },
        { value: 'CANCELLED', label: m.statusCancelled },
      ]}
    />
  )

  const tools = (
    <>
      <div className="lf-btn-row" role="group" aria-label={m.title}>
        {filters.map((f) => (
          <Button
            key={f}
            variant={filter === f ? 'primary' : 'secondary'}
            size="sm"
            data-testid={f === 'all' ? 'task-filter-all-tasks' : `task-filter-${f}`}
            onClick={() => setParam('filter', f)}
          >
            {filterLabel[f]} <span className="lf-count" data-testid={`task-filter-count-${f}`}>{filterCounts[f]}</span>
          </Button>
        ))}
      </div>
      {/* On a phone the search stays and the status stands behind "Filters" (platform rule 29c). */}
      {phone ? (
        <FilterBar search={searchField} activeCount={status ? 1 : 0} onClear={() => setParam('status', '', true)}>
          {statusFilter}
        </FilterBar>
      ) : (
        <div className="lf-btn-row">
          {searchField}
          {statusFilter}
        </div>
      )}
    </>
  )

  const state = (isLoading ? 'loading' : isError ? classifyError(error) : 'success') as RendererState
  return (
    <>
      <PageHeader eyebrow={m.eyebrow} title={m.title} lede={m.lede} primary={null} />
      <ListDetail
        screen="tasks.inbox"
        listLabel={m.listPane}
        // SR-13 (T-4481): the column view needs the room for its eight columns; the divider is still the user's.
        listDefault={70}
        tools={tools}
        list={
          <QueryStateBoundary
            state={state}
            onRetry={() => { void refetch() }}
            rateLimitRetryAfter={isError && classifyError(error) === 'rate-limit' ? getRetryAfterSeconds(error) : undefined}
            columns={[
              { widthPercent: 14 },
              { widthPercent: 26 },
              { widthPercent: 12 },
              { widthPercent: 8 },
              { widthPercent: 12 },
              { widthPercent: 12 },
              { widthPercent: 8 },
              { widthPercent: 8 },
            ]}
          >
            {tasks.length === 0 ? (
              <EmptyState title={emptyTitle} text={m.emptyText} data-testid="task-inbox-empty" />
            ) : (
              <TaskList
                tasks={tasks}
                selectedId={selectedTaskId}
                onSelect={setSelectedTaskId}
                m={m}
                refMsg={refMsg}
                locale={locale}
                now={now}
                userId={userId}
                subjectOf={subjectOf}
                contextOf={contextOf}
                label={label}
                assigneeText={(t) => (t.is_starter ? refMsg.you : t.assignee_name || actorLabel(t.assignee_ref, userId, refMsg))}
                sort={sort}
                onSort={onSort}
              />
            )}
          </QueryStateBoundary>
        }
        empty={
          <div className="lf-card__body">
            <EmptyState title={m.pickTask} data-testid="task-detail-empty" />
          </div>
        }
        detailOpen={selectedTaskId !== null}
        onClose={close}
        detail={
          <TaskDetail key={selectedTaskId!} taskId={selectedTaskId!} onClose={close} m={m} locale={locale} userId={userId} />
        }
      />
    </>
  )
}
