/** CompanyLogo — T-3814 (BP-TENANT-ADMIN-17). Uploads, replaces or removes the company logo through
 *  `PUT|DELETE /api/v1/tenant/logo`. Type and size are checked here for a fast answer; the server checks
 *  both again, with the file signature. A 404 means the logo feature is off on this installation. */
import { useRef, useState } from 'react'
import { useMutation } from '@tanstack/react-query'
import { LOGO_MAX_BYTES, LOGO_TYPES, tenantConfigApi } from '@/api/tenantConfig'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { useToast } from '@/hooks/useToast'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { apiErrorText } from '@/pages/me/MySettingsPage'
import { companyConfigMessages } from './companyConfigMessages'

export function CompanyLogo() {
  const m = companyConfigMessages[useUiLocale()]
  const toast = useToast()
  const input = useRef<HTMLInputElement>(null)
  const [file, setFile] = useState<File | null>(null)
  const [error, setError] = useState<string | null>(null)

  const fail = (err: unknown) =>
    setError((err as { status?: number })?.status === 404 ? m.logoNotAvailable : apiErrorText(err, m.logoError))

  const upload = useMutation({
    mutationFn: (f: File) => tenantConfigApi.putLogo(f, f.type),
    onSuccess: () => {
      setError(null)
      setFile(null)
      if (input.current) input.current.value = ''
      toast.success(m.logoUploaded)
    },
    onError: fail,
  })
  const remove = useMutation({
    mutationFn: () => tenantConfigApi.deleteLogo(),
    onSuccess: () => {
      setError(null)
      toast.success(m.logoRemoved)
    },
    onError: fail,
  })

  function pick(f: File | null) {
    setFile(null)
    if (!f) return setError(null)
    if (!(LOGO_TYPES as readonly string[]).includes(f.type)) return setError(m.logoBadType)
    if (f.size > LOGO_MAX_BYTES) return setError(m.logoTooBig)
    setError(null)
    setFile(f)
  }

  return (
    <div data-testid="company-logo">
      <FormSection title={m.logoTitle}>
        <p className="lf-hint">{m.logoLede}</p>
        {error && <Banner tone="danger">{error}</Banner>}
        <label htmlFor="company-logo-file">{m.logoPick}</label>
        <input
          id="company-logo-file"
          ref={input}
          type="file"
          accept={LOGO_TYPES.join(',')}
          data-testid="company-logo-file"
          onChange={(e) => pick(e.target.files?.[0] ?? null)}
        />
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
              loading={remove.isPending}
              onClick={() => remove.mutate()}
              data-testid="company-logo-remove"
            >
              {m.logoRemove}
            </Button>
          }
        />
      </FormSection>
    </div>
  )
}
