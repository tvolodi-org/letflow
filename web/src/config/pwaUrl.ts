/** Address of the mobile app's PWA (T-3526, problem report SR-8).
 *
 *  `VITE_PWA_URL` is a build-time Vite variable, so each environment sets its own. Unset means the QA address
 *  below; empty or anything that is not an http(s) address means "no PWA here" and the caller shows no link.
 */
const DEFAULT_PWA_URL = 'https://pwa.letflow.qa.bizdala.com'

export function pwaUrl(): string | null {
  const url = ((import.meta.env.VITE_PWA_URL as string | undefined) ?? DEFAULT_PWA_URL).trim()
  return /^https?:\/\/\S+$/i.test(url) ? url : null
}
