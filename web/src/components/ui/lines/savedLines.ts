/** The saved lines of a document (T-5604, the GUI audit of 29 Dec 2026, "Saved lines of a document:
 *  readable columns"). A blank line nobody has filled is not a saved line: the list of the saved lines
 *  does not show it, the counter of the editor counts the saved lines and the badge of the card and of
 *  the tab count them too, so the three numbers say the same thing.
 *
 *  The rule is the caller's: the editor knows no module words, so the caller says what a blank line of
 *  its own lines is (`isBlank`). */
export function countSavedLines<L>(lines: readonly L[], isBlank: (line: L) => boolean): number {
  let n = 0
  for (const line of lines) if (!isBlank(line)) n += 1
  return n
}
