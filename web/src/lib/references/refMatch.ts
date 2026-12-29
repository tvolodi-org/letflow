/** refMatch — the one search rule of a reference picker (REQ-964).
 *
 *  A picker searches the NAME and the CODE of a reference, whichever of the two it shows first: the user types
 *  what they see. The case, the spaces around the term and the Russian ё (which reads as its е on a Russian
 *  keyboard) are ignored — the rule of the Organization search (web/src/modules/org/orgModel.ts::foldSearch,
 *  a private function of that module; the Organization family replaces it with an import of this helper when
 *  it is migrated, so that from then on the rule lives in one place).
 *
 *  Pure: no screen's folder, no server. */

/** A reference a picker can search: its translated name and, when it has one, its code. */
export interface RefMatchable {
  /** The translated name of the record (the display of the default). */
  name: string
  /** The code of the record, when it has one. */
  code?: string
  /** The parents of a record in a tree, searched as well. */
  parents?: string
  /** Extra text that is searched and never shown. */
  searchText?: string
}

/** The term as the search reads it: trimmed, lower-cased, the Russian ё read as its е. */
export function foldReference(text: string): string {
  return text.trim().toLowerCase().replace(/ё/g, 'е')
}

/** True when the term matches the name, the code, the parents or the extra text of the reference. An empty term matches every reference. */
export function matchReference(reference: RefMatchable, term: string): boolean {
  const t = foldReference(term)
  if (t === '') return true
  return [reference.name, reference.code, reference.parents, reference.searchText].some((s) => foldReference(s ?? '').includes(t))
}
