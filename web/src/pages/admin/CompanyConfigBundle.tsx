/** CompanyConfigBundle — T-3814 (BP-TENANT-ADMIN-18). Exports the company configuration as a JSON file
 *  (`GET /api/v1/tenant/config-bundle`) and imports such a file (`POST .../import`). The server decides which
 *  parts the caller may read or write and refuses the rest with its own message, shown as is. */
import { useState } from 'react'
import { useMutation } from '@tanstack/react-query'
import { BUNDLE_MAX_BYTES, tenantConfigApi } from '@/api/tenantConfig'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DropZone } from '@/components/ui/DropZone'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { saveBlob } from '@/lib/saveBlob'
import { useToast } from '@/hooks/useToast'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { apiErrorText } from '@/pages/me/MySettingsPage'
import { companyConfigMessages } from './companyConfigMessages'

function readText(f: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const r = new FileReader()
    r.onload = () => resolve(String(r.result))
    r.onerror = () => reject(r.error)
    r.readAsText(f)
  })
}

export function CompanyConfigBundle() {
  const m = companyConfigMessages[useUiLocale()]
  const toast = useToast()
  const [bundle, setBundle] = useState<Record<string, unknown> | null>(null)
  const [file, setFile] = useState<File | null>(null)
  const [confirmImport, setConfirmImport] = useState(false)
  const [error, setError] = useState<string | null>(null)

  const exportIt = useMutation({
    mutationFn: () => tenantConfigApi.exportBundle(),
    onSuccess: (data) => {
      setError(null)
      saveBlob(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }), 'company-configuration.json')
      toast.success(m.bundleExported)
    },
    onError: (err) => setError(apiErrorText(err, m.bundleExportError)),
  })
  const importIt = useMutation({
    mutationFn: (b: Record<string, unknown>) => tenantConfigApi.importBundle(b),
    onSuccess: () => {
      setError(null)
      setBundle(null)
      setFile(null)
      setConfirmImport(false)
      toast.success(m.bundleImported)
    },
    onError: (err) => {
      setConfirmImport(false)
      setError(apiErrorText(err, m.bundleError))
    },
  })

  async function pick(f: File) {
    setBundle(null)
    const refuse = () => {
      setFile(null)
      setError(m.bundleBadFile)
    }
    try {
      const parsed: unknown = JSON.parse(await readText(f))
      if (parsed === null || typeof parsed !== 'object' || Array.isArray(parsed)) return refuse()
      setError(null)
      setFile(f)
      setBundle(parsed as Record<string, unknown>)
    } catch {
      refuse()
    }
  }

  return (
    <div data-testid="company-config-bundle">
      <FormSection title={m.bundleTitle}>
        <p className="lf-hint">{m.bundleLede}</p>
        {error && <Banner tone="danger">{error}</Banner>}
        <Button
          variant="secondary"
          loading={exportIt.isPending}
          onClick={() => exportIt.mutate()}
          data-testid="config-bundle-export"
        >
          {m.bundleExport}
        </Button>
        <DropZone
          accept="application/json,.json"
          maxBytes={BUNDLE_MAX_BYTES}
          title={m.bundlePick}
          limits={m.bundleLimits}
          invalidText={m.bundleInvalid}
          chosen={file ? { file } : null}
          onFile={(f) => void pick(f)}
          onReject={() => (setFile(null), setBundle(null))}
        />
        {!bundle && <p className="lf-hint">{m.bundleFirst}</p>}
        <FormActions
          saving={importIt.isPending}
          primary={
            <Button
              variant="primary"
              loading={importIt.isPending}
              disabled={!bundle}
              onClick={() => setConfirmImport(true)}
              data-testid="config-bundle-import"
            >
              {m.bundleImport}
            </Button>
          }
        />
      </FormSection>
      <ConfirmDialog
        open={confirmImport}
        title={m.bundleImportTitle}
        body={m.bundleImportBody}
        confirmText={m.bundleImport}
        cancelText={m.cancel}
        isLoading={importIt.isPending}
        onConfirm={() => bundle && importIt.mutate(bundle)}
        onCancel={() => setConfirmImport(false)}
      />
    </div>
  )
}
