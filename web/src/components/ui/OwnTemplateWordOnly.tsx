/** OwnTemplateWordOnly -- what stands at a print button after the PDF was refused with `pdf_own_template`:
 *  the company has its own template, so the form prints as Word only. One line and the save of the Word
 *  file of the same form and language. It is not an error: no danger banner, no retry. */
import { Button } from './Button'
import { printMessage } from '@/i18n/printMessages'
import { useUiLocale } from '@/i18n/uiLocaleStore'

export interface WordOnlyOffer {
  save: () => void
}

export function OwnTemplateWordOnly({ offer, busy }: { offer: WordOnlyOffer; busy: boolean }) {
  const locale = useUiLocale()
  return (
    <div role="status" className="lf-word-only" data-testid="own-template-word-only">
      <p className="lf-hint">{printMessage('print.template.wordOnly', locale)}</p>
      <Button variant="secondary" size="sm" loading={busy} onClick={offer.save} data-testid="own-template-save-word">
        {printMessage('print.template.saveWord', locale)}
      </Button>
    </div>
  )
}
