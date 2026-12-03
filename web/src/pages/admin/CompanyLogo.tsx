/** CompanyLogo — T-3814 (BP-TENANT-ADMIN-17). Uploads, replaces or removes the company logo through
 *  `PUT|DELETE /api/v1/tenant/logo`. Type and size are checked here for a fast answer; the server checks
 *  both again, with the file signature. A 404 means the logo feature is off on this installation. */
import { useState } from 'react'
import { useMutation } from '@tanstack/react-query'
import { LOGO_MAX_BYTES, LOGO_TYPES, tenantConfigApi } from '@/api/tenantConfig'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DropZone } from '@/components/ui/DropZone'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { useToast } from '@/hooks/useToast'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { apiErrorText } from '@/pages/me/MySettingsPage'
import { companyConfigMessages } from './companyConfigMessages'

export function CompanyLogo() {
  const m = companyConfigMessages[useUiLocale()]
  const toast = useToast()
  const [file, setFile] = useState<File | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [confirmRemove, setConfirmRemove] = useState(false)

  const fail = (err: unknown) =>
    setError((err as { status?: number })?.status === 404 ? m.logoNotAvailable : apiErrorText(err, m.logoError))

  const upload = useMutation({
    mutationFn: (f: File) => tenantConfigApi.putLogo(f, f.type),
    onSuccess: () => {
      setError(null)
      setFile(null)
      toast.success(m.logoUploaded)
    },
    onError: fail,
  })
  const remove = useMutation({
    mutationFn: () => tenantConfigApi.deleteLogo(),
    onSuccess: () => {
      setError(null)
      setConfirmRemove(false)
      toast.success(m.logoRemoved)
    },
    onError: fail,
  })

  return (
    <div data-testid="company-logo">
      <FormSection title={m.logoTitle}>
        <p className="lf-hint">{m.logoLede}</p>
        {error && <Banner tone="danger">{error}</Banner>}
        <DropZone
          accept={LOGO_TYPES.join(',')}
          maxBytes={LOGO_MAX_BYTES}
          title={m.logoPick}
          limits={m.logoLimits}
          invalidText={m.logoInvalid}
          chosen={file ? { file } : null}
          onFile={(f) => {
            setError(null)
            setFile(f)
          }}
        />
        {!file && <p className="lf-hint">{m.logoFirst}</p>}
        <FormActions
          saving={upload.isPending}
          primary={
            <Button
              variant="primary"
              loading={upload.isPending}
              disabled={!file}
              onClick={() => file && upload.mutate(file)}
              data-testid="company-logo-upload"
            >
              {m.logoUpload}
            </Button>
          }
          secondary={
            <Button
              variant="secondary"
              onClick={() => setConfirmRemove(true)}
              data-testid="company-logo-remove"
            >
              {m.logoRemove}
            </Button>
          }
        />
      </FormSection>
      <ConfirmDialog
        open={confirmRemove}
        title={m.logoRemoveTitle}
        body={m.logoRemoveBody}
        confirmText={m.logoRemove}
        cancelText={m.cancel}
        confirmVariant="danger"
        isLoading={remove.isPending}
        onConfirm={() => remove.mutate()}
        onCancel={() => setConfirmRemove(false)}
      />
    </div>
  )
}
