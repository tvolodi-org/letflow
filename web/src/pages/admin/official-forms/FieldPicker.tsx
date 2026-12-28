/** FieldPicker — T-4258 (BP-PLATFORM-41). The names a company may insert into its copy of an official form,
 *  grouped, with a search box and a Copy button per name. The list is the server's closed vocabulary. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import type { TemplateFieldEntry } from '@/api/officialFormTemplates'
import { useOfficialFormFields } from '@/hooks/useOfficialFormTemplates'
import { useToast } from '@/hooks/useToast'
import { classifyError } from '@/utils/classifyError'

export function FieldPicker({ form }: { form: string }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const q = useOfficialFormFields(form)
  const [search, setSearch] = useState('')
  const needle = search.trim().toLowerCase()
  // An English screen shows the English caption when the name has one, else the Russian text of the form.
  const captionOf = (c: TemplateFieldEntry['caption']) =>
    c == null ? '' : intl.locale === 'kk' ? c.kk : intl.locale === 'en' && c.en ? c.en : c.ru
  const isFormText = (c: TemplateFieldEntry['caption']) => intl.locale === 'en' && c != null && !c.en

  const copy = async (placeholder: string) => {
    try {
      await navigator.clipboard.writeText(placeholder)
      toast.success(t('officialForms.fields.copied', { name: placeholder }))
    } catch {
      toast.error(t('officialForms.fields.copyByHand', { name: placeholder }))
    }
  }

  const groups = (q.data?.groups ?? [])
    .map((g) => ({
      ...g,
      entries: g.entries.filter((e) => needle === '' || [e.placeholder, ...e.localized].some((p) => p.toLowerCase().includes(needle)) || captionOf(e.caption).toLowerCase().includes(needle)),
    }))
    .filter((g) => g.entries.length > 0)

  return (
    <QueryStateBoundary state={q.isError ? classifyError(q.error) : 'success'} onRetry={() => void q.refetch()}>
      <div className="lf-form" data-testid="official-forms-fields" aria-busy={q.isLoading || undefined}>
        <p className="caption lf-faint">{t('officialForms.fields.hint')}</p>
        <Field label={t('officialForms.fields.search')} width="m">
          <input type="text" value={search} onChange={(e) => setSearch(e.target.value)} />
        </Field>
        {!q.isLoading && groups.length === 0 && <p className="caption lf-faint">{t('officialForms.fields.none')}</p>}
        {groups.map((g) => (
          <section key={`${g.group}-${g.table ?? 0}`} data-testid={`official-forms-fields-${g.group}`}>
            <h4>{t(`officialForms.fields.group.${g.group}`, { n: g.table ?? 0 })}</h4>
            {g.group === 'table' && <p className="caption lf-faint">{t('officialForms.fields.note.table')}</p>}
            <ul>
              {g.entries.map((e) => (
                <li key={e.name} className="lf-form__row lf-of-name">
                  <span className="mono">{e.placeholder}</span>
                  {e.caption && (
                    <span className="caption lf-faint">
                      {captionOf(e.caption)}
                      {isFormText(e.caption) ? ` ${t('officialForms.fields.formText')}` : ''}
                    </span>
                  )}
                  <span className="lf-btn-row lf-of-name__copy">
                    <Button variant="ghost" size="sm" onClick={() => void copy(e.placeholder)} data-testid={`official-forms-field-copy-${e.name}`}>
                      {t('officialForms.fields.copy')}
                      <span className="sr-only"> {e.name}</span>
                    </Button>
                    {e.localized.map((placeholder) => (
                      <Button key={placeholder} variant="ghost" size="sm" title={placeholder} onClick={() => void copy(placeholder)} data-testid={`official-forms-field-copy-${placeholder.slice(2, -2)}`}>
                        {placeholder.slice(-4, -2)}
                        <span className="sr-only"> {placeholder.slice(2, -2)}</span>
                      </Button>
                    ))}
                  </span>
                </li>
              ))}
            </ul>
          </section>
        ))}
      </div>
    </QueryStateBoundary>
  )
}
