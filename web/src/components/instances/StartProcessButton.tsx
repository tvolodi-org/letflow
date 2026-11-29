/** T-3300 (START-3) — "Start process" on the definition page and the instance page. Shown only for a process the server
 *  lists as startable for the caller (`GET /definitions/startable`, the same checks as the start itself): hide, not
 *  forbid. A listed process that nobody can start now is disabled with the reason. */
import { Play } from 'lucide-react'
import type { StartableEntry } from '@/api/definitions'
import { Button } from '@/components/ui/Button'
import { useFeedbackMessages } from '@/components/ui/feedbackMessages'
import { useStartableEntries } from '@/hooks/useStartableEntries'
import { useStartProcess } from '@/hooks/useStartProcess'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { startEntryMessages, startErrorText } from '@/pages/start/startEntryMessages'

export function StartProcessButton({ name }: { name: string | undefined }) {
  const entry = useStartableEntries().data?.items?.find((e) => e.name === name)
  return entry ? <StartButton entry={entry} /> : null
}

function StartButton({ entry }: { entry: StartableEntry }) {
  const m = startEntryMessages[useUiLocale()]
  const feedback = useFeedbackMessages()
  const { start, pending, error } = useStartProcess()

  return (
    <span className="lf-btn-row">
      <Button
        variant="secondary"
        size="sm"
        icon={<Play className="lf-icon" aria-hidden="true" />}
        data-testid="start-process-button"
        onClick={() => void start(entry.name)}
        disabled={!entry.may_start}
        loading={pending}
      >
        {pending ? m.starting : m.start}
      </Button>
      {!entry.may_start && <span className="lf-muted" data-testid="start-process-blocked">{m.blocked}</span>}
      {error != null && <span role="alert" data-testid="start-process-error">{startErrorText(error, m, feedback)}</span>}
    </span>
  )
}
