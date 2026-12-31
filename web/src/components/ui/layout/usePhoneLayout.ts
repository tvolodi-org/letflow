/** usePhoneLayout — T-5428 (platform rule 29): true when the window is a phone (640 px and less).
 *
 *  The rule of the design system is a width of the window, so the hook reads the window and follows it
 *  when the window is resized. A host without `matchMedia` (a test) answers with the width it has. */
import { useEffect, useState } from 'react'

/** The width of the design system's phone: under it the header, the filters and the lines change. */
export const PHONE_WIDTH = 640
const PHONE_QUERY = `(max-width: ${PHONE_WIDTH}px)`

function isPhone(): boolean {
  if (typeof window === 'undefined') return false
  if (typeof window.matchMedia === 'function') return window.matchMedia(PHONE_QUERY).matches
  return window.innerWidth > 0 && window.innerWidth <= PHONE_WIDTH
}

export function usePhoneLayout(): boolean {
  const [phone, setPhone] = useState(isPhone)
  useEffect(() => {
    if (typeof window.matchMedia !== 'function') return
    const mq = window.matchMedia(PHONE_QUERY)
    const update = () => setPhone(mq.matches)
    update()
    mq.addEventListener?.('change', update)
    return () => mq.removeEventListener?.('change', update)
  }, [])
  return phone
}
