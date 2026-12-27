// @vitest-environment jsdom
/** T-3584: the voice SAVE command through the REAL form: the draft is saved by the Save path, the form stays open and says Сохранено. */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, fireEvent, screen, waitFor } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { stockMessages } from '../stockMessages'
import { LIST, MASTERS, fakeMasters, renderStock, stockDoc, withPost } from './stockTestKit'

expect.extend(jestDomMatchers)
vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { token: 'tok', tenant_id: 'tid-stock' }, isAuthenticated: true }) }))
const clientMock = vi.hoisted(() => ({ post: vi.fn(), patch: vi.fn(), get: vi.fn(), put: vi.fn(), delete: vi.fn() }))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const rec = vi.hoisted(() => ({ perm: vi.fn(), start: vi.fn() }))
vi.mock('../voice/recorder', async (importOriginal) => ({ ...(await importOriginal<object>()), queryMicPermission: rec.perm, startRecording: rec.start }))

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
    fireEvent.click(await screen.findByTestId('voice-options'))
    fireEvent.change(await screen.findByTestId('voice-typed'), { target: { value: 'сохрани' } })
    fireEvent.click(screen.getByTestId('voice-typed-send')); await act(async () => {})
    expect(clientMock.put).toHaveBeenCalledTimes(1)
    expect(await screen.findByText('Сохранено')).toBeInTheDocument()
    expect(screen.getByTestId('document-form')).toBeInTheDocument()
  })
  it('a confirmed voice post refreshes the document and the list (no stale draft behind the closed form)', async () => {
    const doc = stockDoc({ kind: 'receipt' })
    const get = clientMock.get.getMockImplementation()!
    const detail = vi.fn(async () => doc)
    clientMock.get.mockImplementation(async (path: string, ...rest: unknown[]) => (path.endsWith('/d1') ? detail() : get(path, ...rest)))
    clientMock.put.mockResolvedValue(doc)
    rec.start.mockResolvedValueOnce({ stop: vi.fn().mockResolvedValue(new Blob(['c'], { type: 'audio/webm' })), cancel: vi.fn() }).mockRejectedValue(new Error('no mic'))
    clientMock.post.mockImplementation(async (path: string) => (path.endsWith('/post-intent') ? { token: 't', spoken: 'Провести?' } : path.endsWith('/post-confirm') ? { outcome: 'posted', reason: null }
      : { kind: 'unknown', items: [], location: null, to_location: null, quantity: null, transcript: 'проведи', command: 'post' }))
    renderStock(`${LIST}/d1`, withPost)
    fireEvent.click(await screen.findByRole('button', { name: stockMessages.ru['stock.doc.action.edit'] }))
    await screen.findByTestId('document-form')
    fireEvent.click(await screen.findByTestId('voice-speak'))
    fireEvent.click(await screen.findByTestId('voice-stop'))
    fireEvent.click(await screen.findByText('Подтверждаю'))
    await screen.findByText('Проведён')
    const before = detail.mock.calls.length
    fireEvent.click(screen.getByText('Закрыть'))
    await waitFor(() => expect(detail.mock.calls.length).toBeGreaterThan(before))
  })
})
