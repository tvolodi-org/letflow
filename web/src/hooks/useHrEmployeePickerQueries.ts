/** useHrEmployeePickerQueries — the two reads of the employee picker (HR slice H2, SR-15): the card the line
 *  already holds and the matches of the typed text. A hook, so the component shows its own sentences for
 *  the empty and the refused search and the query state is returned to the caller. The module passes its
 *  own keys and readers (a hook never imports a module). */
import { useQuery } from '@tanstack/react-query'

export function useHrEmployeePickerQueries<T>(args: {
  value: string
  applied: string
  readKey: readonly unknown[]
  read: (id: string) => Promise<T>
  searchKey: readonly unknown[]
  search: (text: string) => Promise<T[]>
}) {
  const chosen = useQuery({
    queryKey: args.readKey,
    queryFn: () => args.read(args.value),
    enabled: args.value !== '',
    retry: false,
  })
  const found = useQuery({
    queryKey: args.searchKey,
    queryFn: () => args.search(args.applied),
    enabled: args.applied !== '',
    retry: false,
  })
  return { chosen, found }
}
