/** catalogMessage — the ONE way a message catalogue of the platform is read (T-5459).
 *
 *  The catalogues carry ICU messages, so a count follows the plural rules of its own language
 *  (`{count, plural, one {# problem} other {# problems}}` in English, the four forms of Russian,
 *  the two of Kazakh) and a value is written in the message itself (`{name}`, `{time}`).
 *
 *  `react-intl`'s `createIntl/2` is the imperative reader (the `IntlProvider` of the process diagram
 *  is the declarative one, for the components that live inside it). No provider is needed here, so a
 *  shared component takes its words from its own catalogue without an ancestor.
 *
 *  The id of a message that the catalogue does not hold comes back as the id itself (react-intl logs
 *  the miss), so a missing word is visible in the screen instead of an empty line.
 */
import { createIntl, createIntlCache } from 'react-intl'
import type { UiLocale } from './uiLocaleStore'

/** The parsed messages are cached across the calls: one catalogue, one parse per message. */
const cache = createIntlCache()

/** The reader of one catalogue in the language of the screen. */
export type CatalogText = (id: string, values?: Record<string, string | number>) => string

/** The reader of `messages` in `locale`. */
export function catalogMessage(locale: UiLocale, messages: Record<string, string>): CatalogText {
  const intl = createIntl({ locale, defaultLocale: 'en', messages }, cache)
  return (id, values) => intl.formatMessage({ id }, values)
}
