/** The query keys of the HR module's screens. They live in the module's folder: a new read of the module adds no line
 *  to `@/api/queryKeys`. Tenant-scoped like every core group: the tenant id leads the key and is only a cache part,
 *  never a request field. Screens take them bound to the active tenant from `useHrQueryKeys()`. */
import { useQueryKeyTenantId } from '@/api/useTenantScopedQueryKeys'

export const hrQueryKeys = {
  all: (tenantId: string) => ['tenant', tenantId, 'hr'] as const,
  /** HR slice H1 (row W2): the employee cards of the tenant and the org options of the create form. */
  employees: (tenantId: string, filter: string) => [...hrQueryKeys.all(tenantId), 'employees', filter] as const,
  /** The prefix of every list of the employee cards: a change of a card invalidates the list whatever its
   *  filter is (the key of a list carries the filter). */
  employeesAll: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'employees'] as const,
  employee: (tenantId: string, id: string) => [...hrQueryKeys.all(tenantId), 'employees', 'one', id] as const,
  employeeHistory: (tenantId: string, id: string) => [...hrQueryKeys.all(tenantId), 'employees', 'history', id] as const,
  /** HR slice H7 (row H7-3): the documents of one employee (the orders that name the employee or carry
   *  it in a line) and the kinds the company offers under "New document". */
  employeeDocuments: (tenantId: string, id: string) =>
    [...hrQueryKeys.all(tenantId), 'employees', 'documents', id] as const,
  /** HR slice H5 (row H5-6): the leave balance register of one card. */
  leaveBalance: (tenantId: string, id: string) => [...hrQueryKeys.all(tenantId), 'leave-balance', id] as const,
  /** REQ-941 part 3 (SR-21, BP-HR-32): the labour contract of one card (its terms, the number of its
   *  register row and the state of that row). A save of the contract invalidates this key and the key of
   *  the card (the status of the card follows the contract). */
  employeeContract: (tenantId: string, id: string) =>
    [...hrQueryKeys.all(tenantId), 'employees', 'contract', id] as const,
  orgUnits: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'org-units'] as const,
  orgPositions: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'org-positions'] as const,
  /** HR slice H1 (row W3): the signer periods of one company (the panel of the legal-entity record). */
  signers: (tenantId: string, legalEntityId: string) =>
    [...hrQueryKeys.all(tenantId), 'signers', legalEntityId] as const,
  /** T-5366: the signers a document may name, by the employee card, the date and the creator. */
  signerChoices: (tenantId: string, cardId: string, date: string, author: string) =>
    [...hrQueryKeys.all(tenantId), 'signer-choices', cardId, date, author] as const,
  /** HR slice H2 (row W1): the order register and one order of it. */
  orders: (tenantId: string, filters?: Record<string, string>) =>
    [...hrQueryKeys.all(tenantId), 'orders', filters ?? {}] as const,
  /** T-4699: the director's list of the orders waiting for signature and one order of it (read-only). */
  signOrders: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'sign-orders'] as const,
  signOrder: (tenantId: string, id: string, lang: string) =>
    [...hrQueryKeys.all(tenantId), 'sign-orders', id, lang] as const,
  order: (tenantId: string, id: string) => [...hrQueryKeys.all(tenantId), 'orders', id] as const,
  /** T-4829 (the gap analysis P-03, BP-HR-23): the history of one order (the facts of its life). */
  orderHistory: (tenantId: string, id: string) =>
    [...hrQueryKeys.all(tenantId), 'orders', id, 'history'] as const,
  /** T-4750: the kinds of the register the caller may create, with the start of each one. The
   *  "New order" menu of the register is built from this list (the registry of the server owns it). */
  orderKinds: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'order-kinds'] as const,
  /** T-5464: which languages of a card document come out of ONE file (the labour contract is one
   *  Word file with a Kazakh and a Russian column, so its print asks no language). */
  printLanguages: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'print-languages'] as const,
  /** HR slice H2 (row W2): the numbering of the HR series (the counters and the gap log). */
  series: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'series'] as const,
  /** HR slice H6 (row H6-4): the month sheet and its history. */
  timesheet: (tenantId: string, year: number, month: number) =>
    [...hrQueryKeys.all(tenantId), 'timesheet', year, month] as const,
  timesheetHistory: (tenantId: string, year: number, month: number) =>
    [...hrQueryKeys.all(tenantId), 'timesheet', year, month, 'history'] as const,
  /** HR slice H3 (row B8): the hirings list and one hiring with its five steps. */
  hirings: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'hirings'] as const,
  /** BP-HR-73: the open hirings the caller started (the home page panel). */
  hiringsMine: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'hirings-mine'] as const,
  hiring: (tenantId: string, id: string) => [...hrQueryKeys.all(tenantId), 'hirings', id] as const,
  /** The departments and positions the application form of the hiring offers (row B8). */
  orgRefs: (tenantId: string) => [...hrQueryKeys.all(tenantId), 'org-refs'] as const,
  /** HR slice H3 (row B10): the two registers of the hiring (the contracts and the assignments);
   *  the period filter is part of the key. */
  registers: (tenantId: string, tab: string, from: string, to: string) =>
    [...hrQueryKeys.all(tenantId), 'registers', tab, from, to] as const,
}

/** `hrQueryKeys` with the active tenant applied. */
export function useHrQueryKeys() {
  const tenantId = useQueryKeyTenantId()
  return {
    all: () => hrQueryKeys.all(tenantId),
    employees: (filter: string) => hrQueryKeys.employees(tenantId, filter),
    /** Every list of the employee cards, whatever its filter: a create or a change invalidates them all. */
    employeesAll: () => hrQueryKeys.employeesAll(tenantId),
    /** T-5464: the languages that share one file, per card document. */
    printLanguages: () => hrQueryKeys.printLanguages(tenantId),
    employee: (id: string) => hrQueryKeys.employee(tenantId, id),
    employeeHistory: (id: string) => hrQueryKeys.employeeHistory(tenantId, id),
    employeeDocuments: (id: string) => hrQueryKeys.employeeDocuments(tenantId, id),
    leaveBalance: (id: string) => hrQueryKeys.leaveBalance(tenantId, id),
    employeeContract: (id: string) => hrQueryKeys.employeeContract(tenantId, id),
    signOrders: () => hrQueryKeys.signOrders(tenantId),
    signOrder: (id: string, lang: string) => hrQueryKeys.signOrder(tenantId, id, lang),
    orgUnits: () => hrQueryKeys.orgUnits(tenantId),
    orgPositions: () => hrQueryKeys.orgPositions(tenantId),
    signers: (legalEntityId: string) => hrQueryKeys.signers(tenantId, legalEntityId),
    signerChoices: (cardId: string, date: string, author: string) =>
      hrQueryKeys.signerChoices(tenantId, cardId, date, author),
    orders: (filters?: Record<string, string>) => hrQueryKeys.orders(tenantId, filters),
    order: (id: string) => hrQueryKeys.order(tenantId, id),
    orderHistory: (id: string) => hrQueryKeys.orderHistory(tenantId, id),
    orderKinds: () => hrQueryKeys.orderKinds(tenantId),
    series: () => hrQueryKeys.series(tenantId),
    timesheet: (year: number, month: number) => hrQueryKeys.timesheet(tenantId, year, month),
    timesheetHistory: (year: number, month: number) => hrQueryKeys.timesheetHistory(tenantId, year, month),
    hirings: () => hrQueryKeys.hirings(tenantId),
    hiringsMine: () => hrQueryKeys.hiringsMine(tenantId),
    hiring: (id: string) => hrQueryKeys.hiring(tenantId, id),
    orgRefs: () => hrQueryKeys.orgRefs(tenantId),
    registers: (tab: string, from: string, to: string) => hrQueryKeys.registers(tenantId, tab, from, to),
  }
}

export type HrQueryKeys = ReturnType<typeof useHrQueryKeys>
