/** The picture of "Report a problem" (T-3565, SR-8 version 1): the visible page, drawn in the browser at the click.
 *  Nothing leaves the browser here. Every failure (secret screen, drawing, blanking, time, size) gives no picture. */
import { toCanvas } from 'html-to-image'
import type { ReportImage } from './images'

export const MAX_SHOT_BYTES = 400_000
const TIMEOUT_MS = 2000
const MAX_WIDTH = 1600
/** [scale, JPEG quality], tried in order until the picture fits. */
const ATTEMPTS = [[1, 0.8], [1, 0.5], [0.7, 0.5], [0.5, 0.5]] as const
/** Screens that show secrets (router.tsx): access tokens, webhooks, users and passwords, sign-up and sign-in. A new
 *  such screen is added here, with its test row. */
const SECRET_SCREENS = ['/admin/tokens', '/webhooks', '/admin/users', '/signup', '/login', '/auth']

export function isSecretScreen(pathname: string): boolean {
  try {
    // The router ignores case and doubled slashes and decodes the path, so the check does too.
    const path = decodeURIComponent(pathname).toLowerCase().replace(/\/{2,}/g, '/')
    return SECRET_SCREENS.some((s) => path === s || path.startsWith(`${s}/`))
  } catch {
    return true
  }
}

/** Blanking: these elements are not copied into the drawn page. `data-secret` marks any other secret. */
export function keepInPicture(node: Node): boolean {
  return !(node instanceof Element && node.matches('input[type="password"], input[autocomplete*="password"], [data-secret]'))
}

/** The library copies elements without their scroll offsets, so a scrolled pane would be drawn from its top. For the
 *  time of the drawing the children of each scrolled element are moved by its offsets (a transform is copied with the
 *  style); the returned function puts every inline style back. */
export function shiftScrolled(root: HTMLElement): () => void {
  const saved: Array<[HTMLElement, string]> = []
  root.querySelectorAll<HTMLElement>('*').forEach((el) => {
    const { scrollTop: top, scrollLeft: left } = el
    if (!top && !left) return
    for (const child of Array.from(el.children)) {
      if (!(child instanceof HTMLElement)) continue
      saved.push([child, child.style.transform])
      const own = getComputedStyle(child).transform
      child.style.transform = `translate(${-left}px, ${-top}px)${own && own !== 'none' ? ` ${own}` : ''}`
    }
  })
  return () => saved.forEach(([el, transform]) => { el.style.transform = transform })
}

function encode(source: HTMLCanvasElement): ReportImage | null {
  for (const [scale, quality] of ATTEMPTS) {
    const canvas = document.createElement('canvas')
    canvas.width = Math.round(source.width * scale)
    canvas.height = Math.round(source.height * scale)
    const ctx = canvas.getContext('2d')
    if (!ctx) return null
    ctx.drawImage(source, 0, 0, canvas.width, canvas.height)
    const preview = canvas.toDataURL('image/jpeg', quality)
    if (!preview.startsWith('data:image/jpeg;base64,')) return null
    const dataBase64 = preview.slice(preview.indexOf(',') + 1)
    const size = atob(dataBase64).length
    if (size <= MAX_SHOT_BYTES) return { dataBase64, contentType: 'image/jpeg', preview, name: 'screen.jpg', size }
  }
  return null
}

export async function takeScreenshot(): Promise<ReportImage | null> {
  const path = window.location.pathname
  // A browser without a 2D canvas cannot give a picture: answer at once, not after the time limit.
  if (isSecretScreen(path) || !document.createElement('canvas').getContext('2d')) return null
  let timer: number | undefined
  let restore = () => {}
  try {
    restore = shiftScrolled(document.body)
    const { innerWidth: width, innerHeight: height, scrollX, scrollY } = window
    const scale = Math.min(1, MAX_WIDTH / width)
    const drawing = toCanvas(document.body, {
      width,
      height,
      canvasWidth: Math.round(width * scale),
      canvasHeight: Math.round(height * scale),
      pixelRatio: 1,
      backgroundColor: getComputedStyle(document.body).backgroundColor,
      style: { transform: `translate(${-scrollX}px, ${-scrollY}px)` },
      filter: keepInPicture,
    })
    const late = new Promise<null>((resolve) => { timer = window.setTimeout(() => resolve(null), TIMEOUT_MS) })
    const canvas = await Promise.race([drawing, late])
    // The user may have moved on while the page was drawn: the picture could then show another screen.
    return canvas && window.location.pathname === path ? encode(canvas) : null
  } catch {
    return null
  } finally {
    window.clearTimeout(timer)
    restore()
  }
}
