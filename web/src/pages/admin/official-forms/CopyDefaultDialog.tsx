/** CopyDefaultDialog — T-4258. One short single-answer action: pick the language and copy the standard form of the
 *  company's country as a new draft. Errors stay inside the dialog. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import type { TemplateLocale } from '@/api/officialFormTemplates'
import { Dialog } from '@/components/ui/Dialog'
import { Select } from '@/components/ui/Select'
import { TEMPLATE_LOCALES } from './officialFormsModel'

interface Props {
  loading: boolean
  /** Message id of the failed attempt, or null. */
  errorKey: string | null
  onConfirm: (locale: TemplateLocale) => void
  onCancel: () => void
}

export function CopyDefaultDialog({ loading, errorKey, onConfirm, onCancel }: Props) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const [locale, setLocale] = useState<TemplateLocale>('default')
  return (
    <Dialog
      open
      testId="official-forms-copy-dialog"
      title={t('officialForms.copy.title')}
      confirmText={t('officialForms.copy.confirm')}
      cancelText={t('officialForms.dialog.cancel')}
      isLoading={loading}
      error={errorKey ? t(errorKey) : null}
      onConfirm={() => onConfirm(locale)}
      onCancel={onCancel}
    >
      <Select
        label={t('officialForms.upload.language')}
        width="s"
        value={locale}
        onChange={(v) => setLocale(v as TemplateLocale)}
        options={TEMPLATE_LOCALES.map((l) => ({ value: l, label: t(`officialForms.locale.${l}`) }))}
      />
    </Dialog>
  )
}
