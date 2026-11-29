/** StartEntryPage — T-3298 (START-2b). The page a "start a process" side menu entry opens. It starts nothing yet (the
 *  Start action is a later slice): it names the process and shows today's way to start it. A name the server does not
 *  list is the not-found page (hide, not forbid). States: loading skeleton, load error with retry, may start, blocked. */
import { Link, useParams } from 'react-router-dom'
import { P, useAccess } from '@/auth/access'
import { navMessages } from '@/components/layout/navMessages'
import { FetchError } from '@/components/ui/FetchError'
import { PageHeader } from '@/components/ui/PageHeader'
import { Skeleton } from '@/components/ui/Skeleton'
import { useStartableEntries } from '@/hooks/useStartableEntries'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { instancesMessages } from '@/pages/instances/instancesMessages'
import { NotFoundPage } from '@/pages/NotFoundPage'
import { startEntryMessages } from './startEntryMessages'

export default function StartEntryPage() {
  const { name = '' } = useParams()
  const locale = useUiLocale()
  const m = startEntryMessages[locale]
  const mayRead = useAccess().can(P.InstancesRead)
  const startable = useStartableEntries()

  if (startable.isError) return <FetchError onRetry={() => void startable.refetch()} />
  if (!startable.data) {
    return (
      <div data-testid="start-entry-loading" aria-busy="true" aria-label={m.loading}>
        <Skeleton width="60%" />
      </div>
    )
  }
  const entry = startable.data.items.find((e) => e.name === name)
  if (!entry) return <NotFoundPage />

  const how = m.how
    .replace('{page}', navMessages[locale].items['/instances'])
    .replace('{button}', instancesMessages[locale].startInstance)
    .replace('{name}', () => entry.name)

  return (
    <div data-testid="start-entry-page">
      <div data-testid={entry.may_start ? 'start-entry-how' : 'start-entry-blocked'}>
        <PageHeader
          eyebrow={m.eyebrow}
          title={entry.label[locale]}
          lede={entry.may_start ? `${m.lede} ${how}` : m.blocked}
          actions={
            entry.may_start && mayRead ? (
              <Link className="lf-btn lf-btn--primary" to={`/instances?definitionName=${encodeURIComponent(entry.name)}`}>
                {m.open}
              </Link>
            ) : undefined
          }
        />
      </div>
    </div>
  )
}
