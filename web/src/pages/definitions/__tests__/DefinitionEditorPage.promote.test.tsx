// @vitest-environment jsdom
/**
 * Unit tests — ENV-04: DefinitionEditorPage — Promote to Production button visibility
 *
 * TC-ENV04-06: button visible when tenantType='test' AND def.status='ACTIVE' AND designer role
 * TC-ENV04-07: button hidden when tenantType='production'
 *
 * Heavy child components (canvas, palette, etc.) are mocked to null so tests
 * only exercise the toolbar condition logic.
 */

import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, fireEvent, act } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import React from 'react'
expect.extend(jestDomMatchers)

// ── Mock heavy dependencies before importing the component ────────────────────

// T-1520: the read-only diagram is lazy-loaded and needs the real React Flow; this suite checks the toolbar only.
vi.mock('@/components/diagram/ProcessDiagramLazy', () => ({ ProcessDiagramLazy: () => null }))

vi.mock('@xyflow/react', () => ({
  ReactFlowProvider: ({ children }: { children: React.ReactNode }) => <>{children}</>,
}))

// T-3300: the Start button reads the startable list; this suite renders without a query client (tested in startProcess.test).
vi.mock('@/hooks/useStartableEntries', () => ({ useStartableEntries: () => ({ data: undefined }) }))
vi.mock('@/components/canvas/ProcessCanvas', () => ({ default: () => null }))
vi.mock('@/components/canvas/NodePalette', () => ({ default: () => null }))
vi.mock('@/components/canvas/PropertyPanel', () => ({ default: () => null }))
vi.mock('@/components/canvas/ValidationSummaryBar', () => ({ default: () => null }))

vi.mock('react-router-dom', async () => {
  const actual = await vi.importActual<typeof import('react-router-dom')>('react-router-dom')
  return {
    ...actual,
    useParams: vi.fn(),
    useBlocker: vi.fn(() => ({ state: 'unblocked' as const })),
  }
})

vi.mock('@tanstack/react-query', async () => {
  const actual = await vi.importActual('@tanstack/react-query')
  return {
    ...(actual as object),
    useQueryClient: vi.fn(() => ({ invalidateQueries: vi.fn() })),
  }
})

vi.mock('@/hooks/useDefinitions', () => ({
  useDefinition: vi.fn(),
  useCreateDefinition: vi.fn(() => ({ mutateAsync: vi.fn(), isPending: false })),
  // REQ-431 — DefinitionEditorPage now also calls these; this suite doesn't
  // exercise save/release, so bare no-op stubs are sufficient.
  useValidateDefinition: vi.fn(() => ({ mutateAsync: vi.fn(), isPending: false })),
  useActivateDefinition: vi.fn(() => ({ mutateAsync: vi.fn(), isPending: false })),
}))

vi.mock('@/auth/AuthContext', () => ({
  useAuth: vi.fn(),
}))

vi.mock('@/auth/useTenantContext', () => ({
  useTenantContext: vi.fn(),
}))

vi.mock('@/api/definitions', () => ({
  definitionsApi: {
    promote: vi.fn(),
    exportJson: vi.fn(),
    update: vi.fn(),
  },
}))

vi.mock('@/stores/canvasHistoryStore', () => ({
  useCanvasHistoryStore: Object.assign(vi.fn(() => undefined), {
    getState: vi.fn(() => ({ clear: vi.fn() })),
  }),
}))

// ── Imports after mocks ───────────────────────────────────────────────────────

import { useParams } from 'react-router-dom'
import { useDefinition } from '@/hooks/useDefinitions'
import { useAuth } from '@/auth/AuthContext'
import { useTenantContext } from '@/auth/useTenantContext'
import DefinitionEditorPage from '@/pages/definitions/DefinitionEditorPage'
import { renderWithAccess } from '@/auth/access/testing'

const mockUseParams = vi.mocked(useParams)
const mockUseDefinition = vi.mocked(useDefinition)
const mockUseAuth = vi.mocked(useAuth)
const mockUseTenantContext = vi.mocked(useTenantContext)

// ── Fixtures ──────────────────────────────────────────────────────────────────

const ACTIVE_DEFINITION = {
  id: 'def-123',
  name: 'Onboarding Flow',
  version: '1.0.0',
  description: null,
  status: 'ACTIVE' as const,
  graph: {
    nodes: [
      { id: 'start', node_type: 'START', label: null, attributes: null },
      { id: 'end', node_type: 'END', label: null, attributes: null },
    ],
    edges: [{ id: 'e1', source: 'start', target: 'end' }],
  },
}

const DESIGNER_SESSION = {
  token: 'tok',
  display_name: 'Alice',
  loginSource: null as null,
  tenant_slug: 'acme-test',
  tenant_display_name: 'Acme Test',
  tenant_id: 'tid-001',
  tenant_type: 'test' as const,
}

const AUTH_VALUE_BASE = {
  isAuthenticated: true,
  isLoading: false,
  loginSource: null as null,
  login: vi.fn(),
  logout: vi.fn(),
  setSession: vi.fn(),
    switchTenant: vi.fn(),
    switchingToTenantSlug: null,
}

// ── Tests ─────────────────────────────────────────────────────────────────────

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

describe('ENV-04 — DefinitionEditorPage promote button', () => {
  it('TC-ENV04-06: Promote to Production button shown when test tenant with ACTIVE definition and designer role', () => {
    mockUseParams.mockReturnValue({ id: 'def-123' })
    mockUseDefinition.mockReturnValue({ data: ACTIVE_DEFINITION, isLoading: false } as unknown as ReturnType<typeof useDefinition>)
    mockUseAuth.mockReturnValue({ ...AUTH_VALUE_BASE, session: DESIGNER_SESSION })
    mockUseTenantContext.mockReturnValue({
      tenantType: 'test',
      tenantSlug: 'acme-test',
      tenantId: 'tid-001',
      tenantDisplayName: 'Acme Test',
      isUnknown: false,
    })

    renderWithAccess(<DefinitionEditorPage />, 'platformAdmin')

    // VERDICT: Screen shows Promote to Production button for test tenant with ACTIVE definition
    expect(screen.getByTestId('promote-to-production-btn')).toBeInTheDocument()
    expect(screen.getByTestId('promote-to-production-btn')).toHaveTextContent('Promote to Production')
  })

  it.each(['designer', 'tenantAdmin'] as const)(
    'TC-ENV04-06b: no Promote button for a %s session without platform-admin access on a test tenant (REQ-470)',
    access => {
      mockUseParams.mockReturnValue({ id: 'def-123' })
      mockUseDefinition.mockReturnValue({ data: ACTIVE_DEFINITION, isLoading: false } as unknown as ReturnType<typeof useDefinition>)
      mockUseAuth.mockReturnValue({ ...AUTH_VALUE_BASE, session: DESIGNER_SESSION })
      mockUseTenantContext.mockReturnValue({
        tenantType: 'test',
        tenantSlug: 'acme-test',
        tenantId: 'tid-001',
        tenantDisplayName: 'Acme Test',
        isUnknown: false,
      })

      renderWithAccess(<DefinitionEditorPage />, access)

      expect(screen.queryByTestId('promote-to-production-btn')).not.toBeInTheDocument()
    },
  )

  it('TC-ENV04-07: Promote to Production button absent when tenantType is production', () => {
    mockUseParams.mockReturnValue({ id: 'def-123' })
    mockUseDefinition.mockReturnValue({ data: ACTIVE_DEFINITION, isLoading: false } as unknown as ReturnType<typeof useDefinition>)
    mockUseAuth.mockReturnValue({
      ...AUTH_VALUE_BASE,
      session: {
        ...DESIGNER_SESSION,
        tenant_type: 'production' as const,
      },
    })
    mockUseTenantContext.mockReturnValue({
      tenantType: 'production',
      tenantSlug: 'acme-prod',
      tenantId: 'tid-002',
      tenantDisplayName: 'Acme Production',
      isUnknown: false,
    })

    renderWithAccess(<DefinitionEditorPage />, 'platformAdmin')

    // VERDICT: Promote to Production button is absent for production tenant
    expect(screen.queryByTestId('promote-to-production-btn')).not.toBeInTheDocument()
  })

  it('TC-ENV04-07b: Promote to Production button absent when definition status is DRAFT (test tenant)', () => {
    const DRAFT_DEFINITION = { ...ACTIVE_DEFINITION, status: 'DRAFT' as const }
    mockUseParams.mockReturnValue({ id: 'def-123' })
    mockUseDefinition.mockReturnValue({ data: DRAFT_DEFINITION, isLoading: false } as unknown as ReturnType<typeof useDefinition>)
    mockUseAuth.mockReturnValue({ ...AUTH_VALUE_BASE, session: DESIGNER_SESSION })
    mockUseTenantContext.mockReturnValue({
      tenantType: 'test',
      tenantSlug: 'acme-test',
      tenantId: 'tid-001',
      tenantDisplayName: 'Acme Test',
      isUnknown: false,
    })

    renderWithAccess(<DefinitionEditorPage />, 'designer')

    // VERDICT: DRAFT definitions must not show the Promote button even on a test tenant
    expect(screen.queryByTestId('promote-to-production-btn')).not.toBeInTheDocument()
  })

  it.each([
    ['en', 'Asset write-off'],
    ['ru', 'Списание актива'],
    ['kk', 'Активті есептен шығару'],
  ] as const)('T1/T3/T6: editor header and promote sentence show the %s friendly name; the id stays as second line', (locale, label) => {
    act(() => useUiLocaleStore.getState().setLocale(locale))
    mockUseParams.mockReturnValue({ id: 'def-123' })
    mockUseDefinition.mockReturnValue({
      data: { ...ACTIVE_DEFINITION, name: 'assets_writeoff' },
      isLoading: false,
    } as unknown as ReturnType<typeof useDefinition>)
    mockUseAuth.mockReturnValue({ ...AUTH_VALUE_BASE, session: DESIGNER_SESSION })
    mockUseTenantContext.mockReturnValue({
      tenantType: 'test',
      tenantSlug: 'acme-test',
      tenantId: 'tid-001',
      tenantDisplayName: 'Acme Test',
      isUnknown: false,
    })

    renderWithAccess(<DefinitionEditorPage />, 'platformAdmin')

    expect(screen.getByRole('heading', { level: 2 })).toHaveTextContent(label)
    expect(screen.getByTestId('definition-technical-id')).toHaveTextContent('assets_writeoff')
    fireEvent.click(screen.getByTestId('promote-to-production-btn'))
    expect(screen.getByTestId('promote-confirm-modal')).toHaveTextContent(`promote '${label}' to production`)
    act(() => useUiLocaleStore.getState().setLocale('en'))
  })

  it('T5: a name without a catalog entry stays plain text in the header', () => {
    mockUseParams.mockReturnValue({ id: 'def-123' })
    mockUseDefinition.mockReturnValue({ data: ACTIVE_DEFINITION, isLoading: false } as unknown as ReturnType<typeof useDefinition>)
    mockUseAuth.mockReturnValue({ ...AUTH_VALUE_BASE, session: DESIGNER_SESSION })
    mockUseTenantContext.mockReturnValue({
      tenantType: 'test',
      tenantSlug: 'acme-test',
      tenantId: 'tid-001',
      tenantDisplayName: 'Acme Test',
      isUnknown: false,
    })

    renderWithAccess(<DefinitionEditorPage />, 'platformAdmin')

    expect(screen.getByRole('heading', { level: 2 })).toHaveTextContent('Onboarding Flow')
    expect(screen.queryByTestId('definition-technical-id')).not.toBeInTheDocument()
  })
})
