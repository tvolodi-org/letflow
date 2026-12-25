/** Shared helpers of the org tests (GH 3609 / REQ-669): access state, a fake server over a mocked client, render. */
import { ToastContainer } from '@/components/ui/Toast'
import { act, fireEvent, render, screen } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { useEffect, type ReactNode } from 'react'
import { MemoryRouter, useNavigate, useRoutes } from 'react-router-dom'
import { vi } from 'vitest'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import type { AccessState } from '@/auth/access/types'
import type { EntityRecord } from '@/types/api'
import { orgRouteObjects } from '../orgRoutes'

export const withAtom: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['OrgStructureWrite'] },
}
export const withEmployeesAtom: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['OrgEmployeesWrite'] },
}
export const withBothAtoms: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['OrgStructureWrite', 'OrgEmployeesWrite'] },
}
/** The atoms of the three write permissions of the module and of the users (REQ-959). */
export const withAllAtoms: AccessState = {
  status: 'ready',
  info: {
    roles: [],
    platform_tenant: false,
    permissions: ['OrgStructureWrite', 'OrgEmployeesWrite', 'UsersGroupsRolesManage'],
  },
}
export const withoutAtom: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: [] },
}

export type ClientMock = { post: ReturnType<typeof vi.fn>; patch: ReturnType<typeof vi.fn>; get: ReturnType<typeof vi.fn> }

export function rec(id: string, type: string, fields: Record<string, unknown>): EntityRecord {
  return {
    record_id: id,
    entity_type: type,
    field_values: { active: true, ...fields },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 1,
  }
}

type Clause = { field: string; op: string; value?: unknown }

/** A fake server: /entities/query answers from `data` honouring the active and deleted filters; every other
 *  post/patch goes to `onWrite` (default: answers an empty object). */
export function fakeServer(
  client: ClientMock,
  data: Record<string, EntityRecord[]>,
  onWrite: (method: 'post' | 'patch', path: string, body: Record<string, unknown>) => unknown = () => ({}),
) {
  client.post.mockImplementation(async (path: string, body: Record<string, unknown>) => {
    if (path === '/api/v1/entities/query') {
      const filters = (body['filters'] ?? []) as Clause[]
      const onlyActive = filters.some((f) => f.field === 'active' && f.value === true)
      const eqs = filters.filter((f) => f.op === 'eq' && f.field !== 'active' && f.field !== 'deleted')
      const items = (data[body['entity_type'] as string] ?? []).filter(
        (r) =>
          !r.deleted &&
          (!onlyActive || r.field_values['active'] === true) &&
          eqs.every((f) => r.field_values[f.field] === f.value),
      )
      return { items, next_cursor: null }
    }
    return onWrite('post', path, body)
  })
  client.patch.mockImplementation(async (path: string, body: Record<string, unknown>) => onWrite('patch', path, body))
}

export function queryBodies(client: ClientMock, type: string): Record<string, unknown>[] {
  return client.post.mock.calls
    .filter(([p, b]) => p === '/api/v1/entities/query' && (b as { entity_type: string }).entity_type === type)
    .map(([, b]) => b as Record<string, unknown>)
}

export function writeCalls(client: ClientMock) {
  const calls: { order: number; method: string; path: string; body: Record<string, unknown> }[] = []
  client.post.mock.calls.forEach(([p, b], i) => {
    if (p !== '/api/v1/entities/query') calls.push({ order: client.post.mock.invocationCallOrder[i], method: 'POST', path: p as string, body: b as Record<string, unknown> })
  })
  client.patch.mock.calls.forEach(([p, b], i) => {
    calls.push({ order: client.patch.mock.invocationCallOrder[i], method: 'PATCH', path: p as string, body: b as Record<string, unknown> })
  })
  return calls.sort((a, b) => a.order - b.order)
}

function Routes() {
  return useRoutes(orgRouteObjects)
}

/** Hands the navigate function of the router to the test (the tests walk from one screen to another). */
function NavHook(props: { onReady: (navigate: (to: string) => void) => void }) {
  const navigate = useNavigate()
  useEffect(() => {
    props.onReady((to: string) => navigate(to))
  }, [navigate, props])
  return null
}

export function renderOrg(path: string, access: AccessState = withAtom, queryClient?: QueryClient) {
  const qc = queryClient ?? new QueryClient({ defaultOptions: { queries: { retry: false } } })
  let nav: ((to: string) => void) | null = null
  const result = render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={access}>
        <MemoryRouter initialEntries={[path]}>
          <Routes />
          <NavHook onReady={(navigate) => { nav = navigate }} />
        </MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
  return {
    ...result,
    queryClient: qc,
    /** Walks to another screen of the org module (the search text of a screen does not survive it). */
    navigate: (to: string) => {
      act(() => nav?.(to))
    },
  }
}

export function problem(status: number, body: Record<string, unknown>) {
  return { status, message: 'x', code: String(status), details: body }
}

/** Renders a page of the org module itself, without the guard of its route: the guard of the route of
 *  the sites needs the very atom that gates the link of its picker, so the case of that link reads the
 *  screen itself (the dev harness renders the screens of the module the same way). */
export function renderOrgPage(page: ReactNode, access: AccessState = withAtom) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  return render(
    <QueryClientProvider client={qc}>
      <AccessStateProvider state={access}>
        <MemoryRouter>{page}</MemoryRouter>
        <ToastContainer />
      </AccessStateProvider>
    </QueryClientProvider>,
  )
}

/** Types into the search field of the list (the field of the tools row). */
export function typeSearch(text: string): void {
  fireEvent.change(screen.getByTestId('org-search'), { target: { value: text } })
}

/** The text of the search field of the list. */
export function searchText(): string {
  return (screen.getByTestId('org-search') as HTMLInputElement).value
}
