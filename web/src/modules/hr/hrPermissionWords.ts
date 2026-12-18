/** The words of the HR permissions on the groups page: the plain-word names and the plain line under the box of the
 *  HR access (T-4555, owner D-276 point 1, and the owner's question of 15 Dec 2026): the grant is per ROLE, and the
 *  built-in roles have many holders -- the card says so where the administrator ticks the box. kk: machine draft. */
import type { ModuleWords } from '@/modules/types'

export const hrPermissionLabels: ModuleWords = {
  en: {
    HrAccess: 'Work with HR: employee cards, orders and time sheets',
    HrOrdersSignRead: 'Read the HR orders waiting for signature',
  },
  ru: {
    HrAccess: 'Работать с HR: карточки сотрудников, приказы и табели',
    HrOrdersSignRead: 'Читать приказы HR, ожидающие подписи',
  },
  kk: {
    HrAccess: 'HR бойынша жұмыс: қызметкерлердің карточкалары, бұйрықтар мен табельдер',
    HrOrdersSignRead: 'Қолтаңбасы күтіп жатқан HR бұйрықтарын оқу',
  },
}

export const hrPermissionNotes: ModuleWords = {
  en: {
    HrAccess: 'Every user who holds this role gets it — pick a role with few holders.',
  },
  ru: {
    HrAccess: 'Это право получает каждый, кто имеет эту роль — выбирайте роль, где людей мало.',
  },
  kk: {
    HrAccess: 'Бұл құқықты осы рөлді ұстаған әркім алады — адамдары аз рөлді таңдаңыз.',
  },
}
