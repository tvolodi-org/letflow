/** phoneMedia — T-5537: the phone layout of the window (T-5428, platform rule 29c).
 *
 *  The hook of the layout (`usePhoneLayout`) reads the window with
 *  `window.matchMedia('(max-width: 640px)')`, so a test that wants the phone answers that query with
 *  `matches: true` and every other query with `matches: false`:
 *
 *      vi.stubGlobal('matchMedia', phoneMedia())
 *
 *  The stub is undone by `vi.unstubAllGlobals()` in the `afterEach` of the test. */
export function phoneMedia(phone = true) {
  return (query: string) => ({
    matches: phone && query.includes('640px'),
    media: query,
    onchange: null,
    addEventListener: () => {},
    removeEventListener: () => {},
    dispatchEvent: () => {},
  })
}

/** T-5636 — what the header of a converted page (PageHeader `primary`/`more`) is on a phone: one row,
 *  without eyebrow and lede. Returns what is wrong (an empty list when the header is the phone row). */
export function phoneHeaderFaults(header: HTMLElement): string[] {
  const faults: string[] = []
  if (!header.classList.contains('lf-pagehead--row')) faults.push('not one row')
  if (header.querySelector('.lf-pagehead__lede')) faults.push('the lede is shown')
  if (header.querySelector('.eyebrow')) faults.push('the eyebrow is shown')
  return faults
}
