/** useHrPrintLanguages — T-5464: which languages of a card document come out of ONE file.
 *
 *  The labour contract is one Word file with a Kazakh and a Russian column (T-5358): whatever
 *  language the caller asks for, the same paper comes out, so the print dialog asks no
 *  language. The server says which languages share one file (the print languages of the
 *  tenant), so no screen carries a list of form names.
 *
 *  The answer is a list per form: an empty list means the form prints a file per language and
 *  the language stays asked. A read that fails leaves the answer empty: the dialog then asks
 *  the language, the way it did before.
 */
import { useQuery } from '@tanstack/react-query'
import { hrApi } from '@/modules/hr/hr.api'
import { useHrQueryKeys } from '@/modules/hr/hrQueryKeys'

/** The languages that share one file, per form. */
export type PrintCapabilities = Record<string, string[]>

/** The answer changes when the company changes its own copy of a form, not every minute. */
const PRINT_LANGUAGES_STALE_MS = 60_000

export function useHrPrintLanguages(): PrintCapabilities {
  const keys = useHrQueryKeys()
  const query = useQuery({
    queryKey: keys.printLanguages(),
    queryFn: () => hrApi.printLanguages(),
    staleTime: PRINT_LANGUAGES_STALE_MS,
  })
  return query.data?.forms ?? {}
}
