// @vitest-environment jsdom
/** T-3584: the voice SAVE command through the REAL form: the draft is saved by the Save path, the form stays open and says Сохранено. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import { LIST, MASTERS, fakeMasters, renderStock, stockDoc, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }) }))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const rec = vi.hoisted(() => ({ perm: vi.fn() }))
vi.mock('../voice/recorder', async (importOriginal) => ({ ...(await importOriginal<object>()), queryMicPermission: rec.perm }))

beforeEach(() => {
  for (const mock of Object.values(clientMock)) mock.mockReset()
  rec.perm.mockResolvedValue('prompt')
  fakeMasters(clientMock, MASTERS)
  useUiLocaleStore.getState().setLocaleTransient('ru')
})
afterEach(() => { cleanup(); useUiLocaleStore.getState().reloadFromEnvironment() })

describe('the voice save command in the form', () => {
  it('«сохрани» saves the draft (PUT), keeps the form open and says Сохранено', async () => {
    const doc = stockDoc({ kind: 'receipt' })
    const get = clientMock.get.getMockImplementation()!
    clientMock.get.mockImplementation(async (path: string, ...rest: unknown[]) => (path.endsWith('/d1') ? doc : get(path, ...rest)))
    clientMock.put.mockResolvedValue(doc)
    clientMock.post.mockResolvedValue({ kind: 'unknown', items: [], location: null, to_location: null, quantity: null, transcript: 'сохрани', command: 'save' })
    renderStock(`${LIST}/d1`, withPost)
    fireEvent.click(await screen.findByRole('button', { name: stockMessages.ru['stock.doc.action.edit'] }))
    await screen.findByTestId('document-form')
    fireEvent.change(await screen.findByTestId('voice-typed'), { target: { value: 'сохрани' } })
    fireEvent.click(screen.getByTestId('voice-typed-send')); await act(async () => {})
    expect(clientMock.put).toHaveBeenCalledTimes(1)
    expect(await screen.findByText('Сохранено')).toBeInTheDocument()
    expect(screen.getByTestId('document-form')).toBeInTheDocument()
  })
})
