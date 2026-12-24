/** AssetsHelpPage — T-1560. Static help of one assets screen, `admin/assets/help/:topic`. The topic is matched against
 *  the closed list before any message id is built from it. */
import { useIntl } from 'react-intl'
import { useParams } from 'react-router-dom'
import { RequirePermission } from '@/auth/access'
import { PageTypeDeclaration } from '@/components/layout/pageType'
import { HelpTopicView } from '@/components/help/HelpTopicView'
import { readTopic } from '@/components/help/helpTopicText'
import { NotFoundPage } from '@/pages/NotFoundPage'
import { AssetsIntlProvider } from '../AssetsIntlProvider'
import { ASSETS_HELP_PERMISSION, isAssetsHelpTopic, type AssetsHelpTopic } from './assetsHelpTopics'

const SCREEN_PATH: Record<AssetsHelpTopic, string> = {
  cards: '/admin/assets/cards',
  documents: '/admin/assets/documents',
  balances: '/admin/assets/balances',
  movements: '/admin/assets/movements',
}

function Topic({ topic, withBack }: { topic: AssetsHelpTopic; withBack: boolean }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  return (
    <RequirePermission permission={ASSETS_HELP_PERMISSION[topic]}>
      <HelpTopicView
        text={readTopic('assets', topic, t)}
        headings={{ purpose: t('assets.help.h.purpose'), tasks: t('assets.help.h.tasks'), refusals: t('assets.help.h.refusals') }}
        back={withBack ? { to: SCREEN_PATH[topic], label: t('assets.help.back') } : undefined}
      />
    </RequirePermission>
  )
}

/** The topic text without the route chrome, for the Help side panel (T-1872). */
export function AssetsHelpBody({ topic }: { topic: AssetsHelpTopic }) {
  return (
    <AssetsIntlProvider>
      <Topic topic={topic} withBack={false} />
    </AssetsIntlProvider>
  )
}

export default function AssetsHelpPage() {
  const { topic } = useParams()
  return (
    <AssetsIntlProvider>
      {/* T-5102: the type of the page — the help is long text (the measure column). The
          declaration sits here, so EVERY state of the screen declares it (the topic and the
          unknown-topic branch). */}
      <PageTypeDeclaration type="reading" />
      {isAssetsHelpTopic(topic) ? <Topic topic={topic} withBack /> : <NotFoundPage />}
    </AssetsIntlProvider>
  )
}
