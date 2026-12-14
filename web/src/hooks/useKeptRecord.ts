/** useKeptRecord — T-4553. The record of an open panel, still returned after a reload no longer lists it while
 *  `keep` is true (a save is running, or it answered 404), so the panel and the typed values stay on the screen. */
import { useState } from 'react'

export function useKeptRecord<T extends { record_id: string }>(
  found: T | null | undefined,
  id: string | null | undefined,
  keep: boolean,
): T | undefined {
  const [seen, setSeen] = useState<T | undefined>(undefined)
  if (found && found !== seen) setSeen(found)
  if (found) return found
  return keep && seen !== undefined && seen.record_id === id ? seen : undefined
}
