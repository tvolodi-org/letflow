/** Reset layout — a ghost button that forgets the remembered pane and column sizes of one screen (`screens.<id>`).
 *  T-5428 (platform rule 29a): an action that has no meaning on a phone is not shown at all — the whole
 *  layout of the screen is reset from the menu of the person, where the action stays. */
import { Button } from '../Button'
import { useLayoutPrefs } from '@/hooks/useLayoutPrefs'
import { useLayoutMessages } from './layoutMessages'
import { usePhoneLayout } from './usePhoneLayout'

export function ResetLayoutButton({ screen }: { screen: string }) {
  const store = useLayoutPrefs()
  const lm = useLayoutMessages()
  const phone = usePhoneLayout()
  if (phone) return null
  return (
    <Button variant="ghost" onClick={() => store.resetScreen(screen)} data-testid="reset-layout">
      {lm.resetLayout}
    </Button>
  )
}
