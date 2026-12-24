/** T-4632 (slice 3 of docs/bp/platform-side-menu.md): the matching of the menu search, R2.2 and R2.3. */
import { describe, expect, it } from 'vitest'
import { buildNavTree, type NavGroupRecord, type NavTreeNode } from '../NavTree'
import { countNavItems, narrowNavTree } from '../navSearch'
import type { NavItem } from '../navVisibility'
import { P } from '@/auth/access'
import { NAV_ITEMS, tenantAdminGroupRecords } from '../AppShell'

const item = (label: string, parent?: string, order = 0): NavItem => ({ to: `/${label}`, label, group: 'work', permission: P.TasksRead, parent, order })
const groups: NavGroupRecord[] = [
  { key: 'warehouse', order: 10, label: 'Склад' },
  { key: 'operations', parent: 'warehouse', order: 10, label: 'Операции' },
  { key: 'reports', parent: 'warehouse', order: 20, label: 'Отчёты' },
]
const tree = buildNavTree(
  [
    item('Мои задачи'),
    item('Складские документы', 'operations', 10),
    item('Инвентаризации', 'operations', 20),
    item('Остатки', 'reports', 10),
    item('Движения', 'reports', 20),
  ],
  groups,
)

/** The drawn tree as text: a group is `name[children]`. */
const draw = (nodes: NavTreeNode[]): string =>
  nodes.map((n) => (n.kind === 'item' ? n.item.label : `${n.group.label}[${draw(n.children)}]`)).join(', ')
const search = (text: string) => draw(narrowNavTree(tree, text, (i) => i.label))

describe('narrowNavTree', () => {
  it('keeps a matching item with all its parents, and nothing beside it', () => {
    expect(search('Остатки')).toBe('Склад[Отчёты[Остатки]]')
  })

  it('a match on the name of a group keeps the whole group', () => {
    expect(search('операции')).toBe('Склад[Операции[Складские документы, Инвентаризации]]')
  })

  it('a match on the name of the top group keeps everything under it', () => {
    expect(search('склад')).toBe('Склад[Операции[Складские документы, Инвентаризации], Отчёты[Остатки, Движения]]')
  })

  it('matches any part of the label and ignores upper and lower case', () => {
    expect(search('ВЕНТАР')).toBe('Склад[Операции[Инвентаризации]]')
    expect(search('ОИ ЗАД')).toBe('Мои задачи')
  })

  it('"е" finds "ё"', () => {
    expect(search('отчеты')).toBe('Склад[Отчёты[Остатки, Движения]]')
    expect(search('ОТЧЁТЫ')).toBe('Склад[Отчёты[Остатки, Движения]]')
  })

  it('no match gives an empty tree', () => {
    expect(narrowNavTree(tree, 'zzz', (i) => i.label)).toEqual([])
    expect(countNavItems([])).toBe(0)
  })

  it('blank text is the tree as it is', () => {
    expect(narrowNavTree(tree, '', (i) => i.label)).toBe(tree)
    expect(narrowNavTree(tree, '   ', (i) => i.label)).toBe(tree)
  })

  it('matches the text the link shows, not the record\'s own label', () => {
    expect(draw(narrowNavTree(tree, 'tasks', (i) => (i.label === 'Мои задачи' ? 'My tasks' : i.label)))).toBe('Мои задачи')
  })

  it('counts the links, not the groups', () => {
    expect(countNavItems(tree)).toBe(5)
    expect(countNavItems(narrowNavTree(tree, 'склад', (i) => i.label))).toBe(4)
  })

  // REQ-945: the groups of the section Company administration are groups of the tree too.
  it('REQ-945 a match on the name of a group keeps the whole group', () => {
    const routes = ['/admin/users', '/admin/groups', '/admin/tokens', '/webhooks']
    const admin = buildNavTree(NAV_ITEMS.filter((n) => routes.includes(n.to)), tenantAdminGroupRecords('ru'))
    const drawAdmin = (text: string) => draw(narrowNavTree(admin, text, (i) => i.label))
    // The name of the group keeps the whole group.
    expect(drawAdmin('люди')).toBe('Люди и доступ[Users, Groups]')
    // A match on an item keeps the item under its group.
    expect(drawAdmin('tokens')).toBe('Интеграции[Tokens]')
  })
})
