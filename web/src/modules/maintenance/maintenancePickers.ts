/** maintenancePickers — REQ-970 slice D. The options and the loaders of the shared search-and-choose picker
 *  (web/src/components/ui/RefPicker.tsx) for the screens of the maintenance module.
 *
 *  The lists of this module are NOT the list of the product: the equipment is read by the query route of the
 *  assets module (one page of 200 cards), the classes by the route of the module (`GET /classes`) and the people
 *  by the route of the identity (`GET /identity/users`). So the pickers of the module ask the server as the user
 *  types, through the route the screen already reads: the list they show is then partial, and the picker says so
 *  (the shared line of the partial list, the design's point 3).
 *
 *  The display of each kind (rule 17 of the design system, the display of the family of REQ-970):
 *  - the EQUIPMENT is `CODE – Title`: its inventory number is what people type and read aloud;
 *  - the CLASS, the METER and the PERSON are the translated name first and the code small;
 *  - the METER names its unit next to the name ('Run hours (h)'): a person types the value into the field beside
 *    it and must know the unit before typing it.
 *  Never an id and never a UUID: the name and the code are the only two things a picker shows. */
import { useCallback } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { usersApi } from '@/api/identity'
import { entitiesApi } from '@/api/entities'
import { ACTIVE_TRUE, DELETED_FALSE, fetchCardsPage, searchCards } from '@/modules/assets/assets.api'
import type { RefPickerLoader, RefPickerOption } from '@/components/ui/RefPicker'
import { matchReference } from '@/lib/references/refMatch'
import type { EntityRecord, User } from '@/types/api'
import { maintenanceApi, type MaintenanceClass, type MeterRow } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'

/** The type of the equipment card (the assets module). */
export const ASSET_CARD = 'assets_card'

/** The size of the page of the equipment: the same one the screen read before the picker. */
export const EQUIPMENT_PAGE_SIZE = 200

/** The size of the page of the people: the same one the screen read before the picker. */
export const PEOPLE_PAGE_SIZE = 200

/** The equipment as the picker shows it: `CODE – Title`. */
export function cardOption(card: EntityRecord): RefPickerOption {
  const number = String(card.field_values['inventory_number'] ?? '')
  const name = String(card.field_values['name'] ?? '')
  return { value: card.record_id, name, code: number === '' ? undefined : number }
}

/** The text of an equipment, for a screen that shows it outside a picker (the read-only field of a form
 *  that opens with an equipment): the display of the picker, `CODE – Title`. The same kind is shown the same
 *  way everywhere, so a person reads it the same in the field and in the list. */
export function cardText(card: EntityRecord): string {
  const number = String(card.field_values['inventory_number'] ?? '')
  const name = String(card.field_values['name'] ?? '')
  return name === '' ? number : `${number} – ${name}`
}

/** The class of the equipment: the name first and the code small. */
export function classOption(c: MaintenanceClass): RefPickerOption {
  return { value: c.id, name: c.name, code: c.code }
}

/** The text of a class, for a screen that shows it outside a picker (the chip of the filter of the
 *  calendar): the name first and the code small, the way the picker shows it. */
export function classText(c: { code: string | null; name: string | null }): string {
  const name = c.name ?? ''
  const code = c.code ?? ''
  if (name === '') return code
  if (code === '' || code === name) return name
  return `${name} – ${code}`
}

/** The meter of a reading: the name first and the code small. The UNIT is part of the name ('Run hours (h)'):
 *  a person types the value into the field beside it and must know the unit before typing it (the design of
 *  1 Jan 2027). A meter without a name shows its unit alone. */
export function meterOption(m: MeterRow): RefPickerOption {
  const name = (m.name ?? '').trim()
  const unit = (m.unit ?? '').trim()
  const title = name === '' ? unit : unit === '' ? name : `${name} (${unit})`
  return { value: m.id, name: title, code: m.code }
}

/** The person who does the work: the display name first and the user name small (the way the Organization
 *  family shows a user account, REQ-966). */
export function userOption(u: Pick<User, 'id' | 'username' | 'display_name'>): RefPickerOption {
  return { value: u.id, name: u.display_name !== '' ? u.display_name : u.username, code: u.username }
}

/** The loader of the equipment picker: the server is asked as the user types, through the query route the
 *  screen already reads (the number of the card and its name are two searches there). The list it shows is
 *  partial, and the picker says so.
 *
 *  `currentId` is the equipment the field holds: an equipment that the list does not hold (retired, or past
 *  the page) is read by its id and stays visible by its name. */
export function useEquipmentLoader(currentId = '', emptyChoice = ''): RefPickerLoader {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  return useCallback(
    async (term: string) => {
      const q = term.trim()
      const page =
        q === ''
          ? await fetchCardsPage(ASSET_CARD, [DELETED_FALSE, ACTIVE_TRUE], undefined, EQUIPMENT_PAGE_SIZE)
          : await searchCards(ASSET_CARD, [DELETED_FALSE, ACTIVE_TRUE], q)
      const options = page.items.map(cardOption)
      if (emptyChoice !== '') options.unshift({ value: '', name: emptyChoice })
      const truncated = 'truncated' in page ? page.truncated : page.next_cursor !== null
      let current: RefPickerOption | undefined
      if (currentId !== '' && !options.some((o) => o.value === currentId)) {
        // The equipment of the field is not in the list: it is read by its id, so it stays visible by its name.
        current = await queryClient
          .fetchQuery({
            queryKey: maintenanceQueryKeys.equipment(tenantId, currentId),
            queryFn: async () => {
              const res = await entitiesApi.queryRecords(ASSET_CARD, {
                filters: [{ field: 'record_id', op: 'in' as const, value: [currentId] }],
                page_size: 1,
              })
              return res.items.find((r) => r.record_id === currentId) ?? null
            },
            retry: false,
          })
          .then((card) => (card == null ? undefined : cardOption(card)), () => undefined)
      }
      return { options, truncated, current }
    },
    [currentId, emptyChoice, queryClient, tenantId],
  )
}

/** The loader of the class picker: the route of the module has no search of its own, so the list it answers is
 *  narrowed by the term on the screen. The list is partial (the route answers one page), and the picker says
 *  so. The empty choice of a filter stands first in the list.
 *
 *  A list that does not come must not take the filter in force away: the class of the address is read by its
 *  id, so the pick always names the filter that is in force and is never an empty control. The shared picker
 *  shows the load error OR the value of a field, not both at once, so the value wins here; the load error with
 *  its retry stays with the case where no filter is in force (there is then no value to keep). */
export function useClassLoader(emptyChoice: string, currentId = '', unknownWord = ''): RefPickerLoader {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  return useCallback(
    async (term: string) => {
      const listed = await queryClient
        .fetchQuery({
          queryKey: maintenanceQueryKeys.calendarClasses(tenantId),
          queryFn: () => maintenanceApi.listClasses(true),
          retry: false,
        })
        .then(
          (page) => ({ page, error: null as unknown }),
          (error: unknown) => ({ page: null, error }),
        )
      const all = listed.page?.rows ?? []
      const rows = all.filter((c) => matchReference({ name: c.name, code: c.code }, term))
      const options = [{ value: '', name: emptyChoice }, ...rows.map(classOption)]
      let current: RefPickerOption | undefined
      if (currentId !== '' && !all.some((c) => c.id === currentId)) {
        // The class of the filter is not in the list: it is read by its id, so it stays visible by its name. A
        // class the server does not know any more keeps the word of the screen (never its id).
        current = await queryClient
          .fetchQuery({
            queryKey: maintenanceQueryKeys.class(tenantId, currentId),
            queryFn: () => maintenanceApi.getClass(currentId),
            retry: false,
          })
          .then(
            (c) =>
              c != null && typeof c.id === 'string'
                ? classOption(c)
                : unknownWord === ''
                  ? undefined
                  : { value: currentId, name: unknownWord },
            () => (unknownWord === '' ? undefined : { value: currentId, name: unknownWord }),
          )
      }
      if (listed.error !== null && current === undefined) {
        // No filter is in force: the pick says that the list did not come, and the person asks again.
        throw listed.error
      }
      return { options, truncated: listed.page !== null && listed.page.next_cursor !== null, current }
    },
    [currentId, emptyChoice, queryClient, tenantId, unknownWord],
  )
}

/** The loader of the person picker: the server matches the user name, the display name and the e-mail of the
 *  active accounts of the tenant (the route the screen already reads). The list is partial, and the picker
 *  says so.
 *
 *  `currentId` is the person the field holds: a person the list does not hold (retired, or past the page) is
 *  read by its id and stays visible by its name, never as an id. A person the server does not know any more
 *  keeps the word of the screen (`unknownWord`). */
export function usePeopleLoader(currentId = '', unknownWord = ''): RefPickerLoader {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  return useCallback(
    async (term: string) => {
      const search = term.trim()
      const page = await queryClient.fetchQuery({
        queryKey: maintenanceQueryKeys.people(tenantId, search),
        queryFn: () => usersApi.list({ search: search === '' ? undefined : search, status: 'active', page_size: PEOPLE_PAGE_SIZE }),
        retry: false,
      })
      const options = page.items.filter((u) => u.status === 'active').map(userOption)
      let current: RefPickerOption | undefined
      if (currentId !== '' && !options.some((o) => o.value === currentId)) {
        // The person of the field is not in the list: it is read by its id, so it stays visible by its name.
        // A person the server does not know any more keeps the word of the screen (never its id).
        current = await queryClient
          .fetchQuery({
            queryKey: maintenanceQueryKeys.person(tenantId, currentId),
            queryFn: () => usersApi.get(currentId),
            retry: false,
          })
          .then(
            (u) =>
              u != null && typeof u.id === 'string'
                ? userOption(u)
                : unknownWord === ''
                  ? undefined
                  : { value: currentId, name: unknownWord },
            () => (unknownWord === '' ? undefined : { value: currentId, name: unknownWord }),
          )
      }
      return { options, truncated: page.next_cursor != null, current }
    },
    [currentId, queryClient, tenantId, unknownWord],
  )
}
