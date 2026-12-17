/** Narrowing of the side menu by the text of its search field (T-4632, slice 3 of docs/bp/platform-side-menu.md,
 *  requirement R2). Pure: a built tree and the text in, the narrowed tree out. */
import type { NavTreeNode } from './NavTree'
import type { NavItem } from './navVisibility'

/** How labels and the typed text are compared: without case, and with "ё" read as "е" (R2.2). */
export const searchKey = (text: string): string => text.normalize('NFC').toLocaleLowerCase().replace(/ё/g, 'е')

/** A matching item stays with all its parents; a match on a group's name keeps the whole group (R2.3).
 *  `labelOf` is the text the link shows. Blank text narrows nothing. */
export function narrowNavTree(nodes: NavTreeNode[], text: string, labelOf: (item: NavItem) => string): NavTreeNode[] {
  const needle = searchKey(text.trim())
  if (needle === '') return nodes
  const matches = (label: string) => searchKey(label).includes(needle)
  const narrow = (node: NavTreeNode): NavTreeNode[] => {
    if (node.kind === 'item') return matches(labelOf(node.item)) ? [node] : []
    if (matches(node.group.label)) return [node]
    const children = node.children.flatMap(narrow)
    return children.length > 0 ? [{ ...node, children }] : []
  }
  return nodes.flatMap(narrow)
}

/** The number of links in a tree. */
export function countNavItems(nodes: NavTreeNode[]): number {
  return nodes.reduce((n, node) => n + (node.kind === 'item' ? 1 : countNavItems(node.children)), 0)
}
