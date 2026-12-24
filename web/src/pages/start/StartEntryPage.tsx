/** StartEntryPage — T-3298 / T-3300 (START-2b, START-3). The page a "start a process" side menu entry opens. A click on
 *  the entry (router state `start`) starts the process at once and goes to its first task, or to the instance page when
 *  there is none. A direct URL, a reload or a failed start shows the Start button instead: nothing is started by merely
 *  loading the address. A name the server does not list is the not-found page (hide, not forbid). States: loading
 *  skeleton, load error with retry, starting, start failed, may start, blocked. */
import { useEffect } from 'react'
import { useLocation, useNavigate, useParams } from 'react-router-dom'
import { isStartRequest } from '@/components/layout/startableNav'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { useFeedbackMessages } from '@/components/ui/feedbackMessages'
import { FetchError } from '@/components/ui/FetchError'
import { PageTypeDeclaration } from '@/components/layout/pageType'
import { PageHeader } from '@/components/ui/PageHeader'
import { Skeleton } from '@/components/ui/Skeleton'
import { useStartableEntries } from '@/hooks/useStartableEntries'
import { useStartProcess } from '@/hooks/useStartProcess'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { NotFoundPage } from '@/pages/NotFoundPage'
import { startEntryMessages, startErrorText } from './startEntryMessages'

export default function StartEntryPage() {
  const { name = '' } = useParams()
  // Keyed by the process: another entry gets its own state, and a start left in flight does not pull the user back.
  return <StartEntry key={name} name={name} />
}

function StartEntry({ name }: { name: string }) {
  const locale = useUiLocale()
  const m = startEntryMessages[locale]
  const feedback = useFeedbackMessages()
  const location = useLocation()
  const navigate = useNavigate()
  const startable = useStartableEntries()
  const { start, pending, error } = useStartProcess()
  const entry = startable.data?.items.find((e) => e.name === name)
  const requested = isStartRequest(location.state)
  const startNow = requested && entry?.may_start === true

  useEffect(() => {
    if (!startNow) return
    // Consume the request first: a reload or "back" must not start a second instance.
    navigate(location.pathname + location.search, { replace: true, state: null })
    void start(name, { replace: true })
  }, [startNow, name, start, navigate, location.pathname, location.search])

  // T-5101: the type of the page is declared in EVERY state of the screen (the header is conditional here).
  if (startable.isError && !startable.data)
    return (
      <>
        <PageTypeDeclaration type="form" />
        <FetchError onRetry={() => void startable.refetch()} />
      </>
    )
  if (!startable.data) {
    return (
      <>
        <PageTypeDeclaration type="form" />
        <div data-testid="start-entry-loading" aria-busy="true" aria-label={m.loading}>
          <Skeleton width="60%" />
        </div>
      </>
    )
  }
  // The name the server does not list is the not-found page: it declares its own type (`reading`).
  if (!entry) return <NotFoundPage />

  const busy = pending || startNow
  return (
    <div className="lf-form" data-testid="start-entry-page">
      <PageTypeDeclaration type="form" />
      <div data-testid={entry.may_start ? 'start-entry-ready' : 'start-entry-blocked'}>
        <PageHeader
          eyebrow={m.eyebrow}
          title={entry.label[locale]}
          lede={entry.may_start ? m.lede : m.blocked}
          actions={
            entry.may_start ? (
              <Button variant="primary" size="md" data-testid="start-entry-button" onClick={() => void start(name, { replace: true })} loading={busy}>
                {busy ? m.starting : m.start}
              </Button>
            ) : undefined
          }
        />
      </div>
      {error != null && (
        <Banner tone="danger">
          <span role="alert" data-testid="start-entry-error">{startErrorText(error, m, feedback)}</span>
        </Banner>
      )}
    </div>
  )
}
