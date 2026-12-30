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
 *
 *  The hook lives under `web/src/hooks/` because it calls `useQuery(`: the source scan of the
 *  product (`web/tests/guards/forbidlist.ts`, the `missing-query-state-boundary` rule) exempts
 *  that folder only, so a hook anywhere else would be reported. A hook never imports a module,
 *  so the screen passes the module's key and the module's reader (the rule of
 *  `useHrEmployeePickerQueries`; the keys of `useHrOrgOptions` are passed the same way). */
import { useQuery } from '@tanstack/react-query'

/** The languages that share one file, per form. */
export type PrintCapabilities = Record<string, string[]>

/** The answer of the read: the languages per form. */
export interface HrPrintLanguagesAnswer {
  forms: PrintCapabilities
}

/** The answer changes when the company changes its own copy of a form, not every minute. */
const PRINT_LANGUAGES_STALE_MS = 60_000

export function useHrPrintLanguages(args: {
  /** The module's query key (`useHrQueryKeys().printLanguages()`): the screen passes it in. */
  readKey: readonly unknown[]
  /** The module's reader (`hrApi.printLanguages`): the screen passes it in. */
  read: () => Promise<HrPrintLanguagesAnswer>
}): PrintCapabilities {
  const query = useQuery({
    queryKey: args.readKey,
    queryFn: args.read,
    staleTime: PRINT_LANGUAGES_STALE_MS,
  })
  return query.data?.forms ?? {}
}
