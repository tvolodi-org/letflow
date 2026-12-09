/** RoutePill — BP-PLATFORM-39 part C. Route / No route status: a word and a glyph, never colour alone. */
import { useIntl } from 'react-intl'
import { StatusPill } from '@/components/ui/StatusPill'

export function RoutePill({ on }: { on: boolean }) {
  const intl = useIntl()
  return (
    <StatusPill tone={on ? 'success' : 'warning'} glyph={on ? 'dot' : 'triangle'}>
      {intl.formatMessage({ id: on ? 'approvalRoutes.pill.on' : 'approvalRoutes.pill.off' })}
    </StatusPill>
  )
}
