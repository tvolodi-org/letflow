// @vitest-environment jsdom
/**
 * Process binding B8 (T-4881): the bind block on the definition screen and the strip on a module screen.
 * B1 a copy with the permission binds (PUT body: definition_id, reason, based_on_version); B2 an empty reason cannot be saved;
 * B3 an inactive copy cannot be chosen and says why; B4 a refused write shows the text of its code; B5 a bound copy goes
 * back to the standard from the block and from the strip; B6 the strip is absent without the permission, absent
 * when nothing of the module is bound, and warns when the standard is newer; B7 the texts exist in en, ru and kk;
 * B8 the standard key of a copy is read from its name.
 */
import { describe, it, expect, vi, afterEach } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { screen, cleanup, fireEvent } from '@testing-library/react'
expect.extend(jestDomMatchers)

const h = vi.hoisted(() => ({
  bindMutate: vi.fn(),
  unbindMutate: vi.fn(),
  list: { data: { items: [] as unknown[] }, isError: false, refetch: vi.fn() },
  bindState: { isPending: false, isError: false, error: null as unknown },
  standardVersion: '3',
}))

vi.mock('@/hooks/useProcessBindings', () => ({
  useProcessBindingsList: vi.fn(() => h.list),
  useStandardProcess: vi.fn(() => ({ data: { version: h.standardVersion } })),
  useBindProcess: vi.fn(() => ({ mutate: h.bindMutate, ...h.bindState })),
  useUnbindProcess: vi.fn(() => ({ mutate: h.unbindMutate, isPending: false, isError: false, error: null })),
}))
vi.mock('@/hooks/useDefinitions', () => ({ useDefinition: vi.fn(() => ({ data: { name: 'stock_receipt-copy' } })) }))
vi.mock('@/hooks/useToast', () => ({ useToast: () => ({ success: vi.fn(), error: vi.fn() }) }))

import { renderWithAccess } from '@/auth/access/testing'
import { ACCESS_FIXTURES } from '@/auth/access/fixtures'
import type { AccessState } from '@/auth/access/types'
import { ProcessBindingBlock } from '../ProcessBindingBlock'
import { ProcessBindingStrip } from '../ProcessBindingStrip'
import { bindErrorText, processBindingsMessages, standardKeyOfCopy } from '../processBindingsMessages'
import type { ProcessDefinition } from '@/types/api'

const COPY = {
  id: 'copy-1', name: 'stock_receipt-copy', version: '1', status: 'ACTIVE', graph: { nodes: [], edges: [] },
  created_by: 'u', created_at: '2026-01-01T00:00:00Z', updated_at: '2026-01-01T00:00:00Z',
} as unknown as ProcessDefinition

const BINDER: AccessState = {
  status: 'ready',
  info: { ...ACCESS_FIXTURES.tenantAdmin, permissions: [...ACCESS_FIXTURES.tenantAdmin.permissions, 'ProcessBindingsManage'] },
}

const BOUND = { standard_key: 'stock_receipt', definition_id: 'copy-1', based_on_key: 'stock_receipt', based_on_version: 2 }

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
  h.list.data = { items: [] }
  h.bindState = { isPending: false, isError: false, error: null }
  h.standardVersion = '3'
})

describe('ProcessBindingBlock', () => {
  it('B1 binds the copy with the reason and the standard version', () => {
    renderWithAccess(<ProcessBindingBlock def={COPY} />, 'tenantAdmin')
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'copy' } })
    fireEvent.change(screen.getByTestId('process-binding-reason'), { target: { value: ' new approver ' } })
    fireEvent.click(screen.getByTestId('process-binding-save'))
    expect(h.bindMutate).toHaveBeenCalledWith(
      { standardKey: 'stock_receipt', body: { definition_id: 'copy-1', reason: 'new approver', based_on_version: 3 } },
      expect.any(Object),
    )
  })

  it('B2 an empty reason keeps Save disabled', () => {
    renderWithAccess(<ProcessBindingBlock def={COPY} />, 'tenantAdmin')
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'copy' } })
    expect(screen.getByTestId('process-binding-save')).toBeDisabled()
  })

  it('B3 a draft copy cannot be chosen and the block says why', () => {
    renderWithAccess(<ProcessBindingBlock def={{ ...COPY, status: 'DRAFT' }} />, 'tenantAdmin')
    expect(screen.getByText(processBindingsMessages.en.needsActive)).toBeInTheDocument()
    expect(screen.getByRole('option', { name: processBindingsMessages.en.useCopy })).toBeDisabled()
  })

  it('B4 a refused write shows the text of its code', () => {
    h.bindState = { isPending: false, isError: true, error: { status: 422, code: 'locked_node_changed', message: 'x' } }
    renderWithAccess(<ProcessBindingBlock def={COPY} />, 'tenantAdmin')
    expect(screen.getByText(processBindingsMessages.en.errLocked)).toBeInTheDocument()
  })

  it('B5 a copy that is bound goes back to the standard', () => {
    h.list.data = { items: [BOUND] }
    renderWithAccess(<ProcessBindingBlock def={COPY} />, 'tenantAdmin')
    expect(screen.getByRole('combobox')).toHaveValue('copy')
    fireEvent.change(screen.getByRole('combobox'), { target: { value: 'standard' } })
    fireEvent.click(screen.getByTestId('process-binding-save'))
    expect(h.unbindMutate).toHaveBeenCalledWith('stock_receipt', expect.any(Object))
  })

  it('B8 a definition that is not a copy shows no block', () => {
    renderWithAccess(<ProcessBindingBlock def={{ ...COPY, name: 'stock_receipt' }} />, 'tenantAdmin')
    expect(screen.queryByTestId('process-binding-block')).toBeNull()
    expect(standardKeyOfCopy('stock_receipt-copy')).toBe('stock_receipt')
    expect(standardKeyOfCopy('stock_receipt')).toBeNull()
  })
})

describe('ProcessBindingStrip', () => {
  it('B6 shows the copy to the administrator and goes back to the standard', () => {
    h.list.data = { items: [BOUND] }
    renderWithAccess(<ProcessBindingStrip keyPrefix="stock_" />, BINDER)
    expect(screen.getByTestId('process-binding-strip')).toHaveTextContent('stock_receipt-copy')
    expect(screen.getByTestId('process-binding-strip')).toHaveTextContent(processBindingsMessages.en.stale.slice(0, 20))
    fireEvent.click(screen.getByTestId('process-binding-back-stock_receipt'))
    expect(h.unbindMutate).toHaveBeenCalledWith('stock_receipt', expect.any(Object))
  })

  it('B6 is absent without the permission and when nothing of the module is bound', () => {
    h.list.data = { items: [BOUND] }
    const { unmount } = renderWithAccess(<ProcessBindingStrip keyPrefix="stock_" />, 'taskWorker')
    expect(screen.queryByTestId('process-binding-strip')).toBeNull()
    unmount()
    renderWithAccess(<ProcessBindingStrip keyPrefix="assets_" />, BINDER)
    expect(screen.queryByTestId('process-binding-strip')).toBeNull()
  })
})

describe('texts', () => {
  it('B7 every language has every text, and kk differs from ru', () => {
    const en = Object.keys(processBindingsMessages.en)
    for (const l of ['ru', 'kk'] as const) {
      expect(Object.keys(processBindingsMessages[l])).toEqual(en)
    }
    expect(processBindingsMessages.kk.save).not.toBe(processBindingsMessages.ru.save)
    expect(bindErrorText({ status: 403 }, processBindingsMessages.en)).toBe(processBindingsMessages.en.errForbidden)
  })
})
