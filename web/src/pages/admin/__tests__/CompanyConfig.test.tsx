// @vitest-environment jsdom
/** T-3814 — logo and configuration bundle sections on the appearance screen (BP-TENANT-ADMIN-17, 18). */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { companyConfigMessages } from '../companyConfigMessages'
import { CompanyLogo } from '../CompanyLogo'
import { CompanyConfigBundle } from '../CompanyConfigBundle'

expect.extend(jestDomMatchers)

const clientMock = vi.hoisted(() => ({
  get: vi.fn(),
  post: vi.fn(),
  putRaw: vi.fn(),
  delete: vi.fn(),
}))
vi.mock('@/api/client', async (importOriginal) => ({ ...(await importOriginal<object>()), client: clientMock }))
const toastMock = vi.hoisted(() => ({ success: vi.fn(), error: vi.fn(), info: vi.fn(), warning: vi.fn() }))
vi.mock('@/hooks/useToast', () => ({ useToast: () => toastMock }))
const saveBlobMock = vi.hoisted(() => vi.fn())
vi.mock('@/lib/saveBlob', () => ({ saveBlob: saveBlobMock }))

const en = companyConfigMessages.en

function wrap(ui: React.ReactElement) {
  const qc = new QueryClient({ defaultOptions: { queries: { retry: false }, mutations: { retry: false } } })
  return render(<QueryClientProvider client={qc}>{ui}</QueryClientProvider>)
}
function choose(testId: string, file: File) {
  fireEvent.change(screen.getByTestId(testId), { target: { files: [file] } })
}

function confirmImport() {
  fireEvent.click(screen.getAllByRole('button', { name: en.bundleImport }).slice(-1)[0])
}

beforeEach(() => {
  for (const m of [...Object.values(clientMock), ...Object.values(toastMock), saveBlobMock]) m.mockReset()
})
afterEach(() => cleanup())

describe('company logo', () => {
  it('uploads a png as raw bytes with its own content type', async () => {
    clientMock.putRaw.mockResolvedValue({ content_type: 'image/png' })
    wrap(<CompanyLogo />)
    expect(screen.getByTestId('company-logo-upload')).toBeDisabled()
    expect(screen.getByText(en.logoFirst)).toBeInTheDocument()
    const f = new File(['x'], 'l.png', { type: 'image/png' })
    choose('dropzone-input', f)
    await waitFor(() => expect(screen.getByTestId('company-logo-upload')).toBeEnabled())
    fireEvent.click(screen.getByTestId('company-logo-upload'))
    await waitFor(() => expect(clientMock.putRaw).toHaveBeenCalledWith('/api/v1/tenant/logo', f, 'image/png'))
    await waitFor(() => expect(toastMock.success).toHaveBeenCalledWith(en.logoUploaded))
  })

  it('refuses a wrong type and an oversize file without a request', async () => {
    wrap(<CompanyLogo />)
    choose('dropzone-input', new File(['x'], 'l.gif', { type: 'image/gif' }))
    expect(await screen.findByText(en.logoInvalid)).toBeInTheDocument()
    choose('dropzone-input', new File([new Uint8Array(524_289)], 'l.png', { type: 'image/png' }))
    expect(await screen.findByText(en.logoInvalid)).toBeInTheDocument()
    expect(screen.getByTestId('company-logo-upload')).toBeDisabled()
    expect(clientMock.putRaw).not.toHaveBeenCalled()
  })

  it('drops a chosen logo when a replacement is refused', async () => {
    wrap(<CompanyLogo />)
    choose('dropzone-input', new File(['x'], 'l.png', { type: 'image/png' }))
    await waitFor(() => expect(screen.getByTestId('company-logo-upload')).toBeEnabled())
    choose('dropzone-input', new File(['x'], 'l.gif', { type: 'image/gif' }))
    expect(await screen.findByText(en.logoInvalid)).toBeInTheDocument()
    expect(screen.getByTestId('company-logo-upload')).toBeDisabled()
    expect(clientMock.putRaw).not.toHaveBeenCalled()
  })

  it('shows a failed removal inside the open dialog', async () => {
    clientMock.delete.mockRejectedValueOnce({ status: 404, message: 'Not found' })
    wrap(<CompanyLogo />)
    fireEvent.click(screen.getByTestId('company-logo-remove'))
    fireEvent.click(screen.getAllByRole('button', { name: en.logoRemove }).slice(-1)[0])
    const dialog = await screen.findByRole('dialog')
    await waitFor(() => expect(within(dialog).getByText(en.logoNotAvailable)).toBeInTheDocument())
  })

  it('removes the logo, and says so when there is none or the feature is off (404)', async () => {
    clientMock.delete.mockResolvedValueOnce({ deleted: true })
    wrap(<CompanyLogo />)
    fireEvent.click(screen.getByTestId('company-logo-remove'))
    expect(clientMock.delete).not.toHaveBeenCalled()
    fireEvent.click(screen.getAllByRole('button', { name: en.logoRemove }).slice(-1)[0])
    await waitFor(() => expect(clientMock.delete).toHaveBeenCalledWith('/api/v1/tenant/logo'))
    await waitFor(() => expect(toastMock.success).toHaveBeenCalledWith(en.logoRemoved))
    clientMock.delete.mockRejectedValueOnce({ status: 404, message: 'Not found' })
    fireEvent.click(screen.getByTestId('company-logo-remove'))
    fireEvent.click(screen.getAllByRole('button', { name: en.logoRemove }).slice(-1)[0])
    expect(await screen.findByText(en.logoNotAvailable)).toBeInTheDocument()
  })
})

describe('company configuration bundle', () => {
  it('exports the bundle as a downloaded file', async () => {
    clientMock.get.mockResolvedValue({ bundle_schema_version: 2 })
    wrap(<CompanyConfigBundle />)
    fireEvent.click(screen.getByTestId('config-bundle-export'))
    await waitFor(() => expect(clientMock.get).toHaveBeenCalledWith('/api/v1/tenant/config-bundle'))
    await waitFor(() => expect(saveBlobMock).toHaveBeenCalledTimes(1))
    expect(saveBlobMock.mock.calls[0][1]).toBe('company-configuration.json')
  })

  it('imports a chosen JSON object and shows a server refusal as is', async () => {
    clientMock.post.mockResolvedValueOnce({})
    wrap(<CompanyConfigBundle />)
    expect(screen.getByTestId('config-bundle-import')).toBeDisabled()
    choose('dropzone-input', new File(['{"bundle_schema_version":2}'], 'b.json', { type: 'application/json' }))
    await waitFor(() => expect(screen.getByTestId('config-bundle-import')).toBeEnabled())
    fireEvent.click(screen.getByTestId('config-bundle-import'))
    expect(clientMock.post).not.toHaveBeenCalled()
    confirmImport()
    await waitFor(() =>
      expect(clientMock.post).toHaveBeenCalledWith('/api/v1/tenant/config-bundle/import', { bundle_schema_version: 2 }),
    )
    await waitFor(() => expect(toastMock.success).toHaveBeenCalledWith(en.bundleImported))

    clientMock.post.mockRejectedValueOnce({ status: 422, message: 'x', details: { detail: 'unknown_bundle_schema_version: supported 1, 2' } })
    choose('dropzone-input', new File(['{"a":1}'], 'b.json', { type: 'application/json' }))
    await waitFor(() => expect(screen.getByTestId('config-bundle-import')).toBeEnabled())
    fireEvent.click(screen.getByTestId('config-bundle-import'))
    confirmImport()
    expect(await screen.findByText(/unknown_bundle_schema_version/)).toBeInTheDocument()
  })

  it('drops a chosen bundle when a replacement is refused, and states the merge semantics', async () => {
    wrap(<CompanyConfigBundle />)
    choose('dropzone-input', new File(['{"a":1}'], 'b.json', { type: 'application/json' }))
    await waitFor(() => expect(screen.getByTestId('config-bundle-import')).toBeEnabled())
    choose('dropzone-input', new File(['x'], 'b.txt', { type: 'text/plain' }))
    expect(await screen.findByText(en.bundleInvalid)).toBeInTheDocument()
    expect(screen.getByTestId('config-bundle-import')).toBeDisabled()
    expect(en.bundleImportBody).toMatch(/kept as it is/)
    expect(en.bundleImportBody).not.toMatch(/overwrites/)
    expect(clientMock.post).not.toHaveBeenCalled()
  })

  it('refuses a file that is not a JSON object and sends nothing', async () => {
    wrap(<CompanyConfigBundle />)
    choose('dropzone-input', new File(['[1]'], 'b.json', { type: 'application/json' }))
    expect(await screen.findByText(en.bundleBadFile)).toBeInTheDocument()
    choose('dropzone-input', new File(['not json'], 'b.json', { type: 'application/json' }))
    await waitFor(() => expect(screen.getByText(en.bundleBadFile)).toBeInTheDocument())
    expect(screen.getByTestId('config-bundle-import')).toBeDisabled()
    expect(clientMock.post).not.toHaveBeenCalled()
  })
})
