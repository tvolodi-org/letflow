/** HrOpenProcessesPanel — the panel "My open HR processes" of the home page (gap analysis P-15, BP-HR-73).
 *
 *  It lists the open hirings the caller started (`GET /hirings?mine=true`, T-4838) and, for each, the step
 *  that is open and a Continue button that opens the hiring (`/admin/hr/hirings/:id`), where the form of the
 *  next step is. The registry (`web/src/modules/registry.ts`) hands the panel to the home page; the page
 *  shows it to a holder of the HR access only, so a caller without it sees no panel.
 */
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { Button } from '@/components/ui/Button'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { hrApi } from './hr.api'
import { HrIntlProvider } from './hrMessages'
import { useHrQueryKeys } from './hrQueryKeys'

function PanelInner() {
  const intl = useIntl()
  const keys = useHrQueryKeys()
  const navigate = useNavigate()
  const q = useQuery({ queryKey: keys.hiringsMine(), queryFn: () => hrApi.myOpenHirings() })
  const state: RendererState = q.isLoading ? 'loading' : q.isError ? classifyError(q.error) : 'success'
  const items = q.data?.items ?? []
  return (
    <section className="lf-card" data-testid="hr-open-processes-panel" aria-labelledby="hr-open-processes-title" style={{ padding: 'var(--space-4)' }}>
      <h2 id="hr-open-processes-title" style={{ fontSize: '.75rem', fontWeight: 600, textTransform: 'uppercase' }}>
        {intl.formatMessage({ id: 'hr.home.open.title' })}
      </h2>
      <QueryStateBoundary state={state} onRetry={() => { void q.refetch() }}>
        {items.length === 0 ? (
          <p data-testid="hr-open-processes-empty">{intl.formatMessage({ id: 'hr.home.open.empty' })}</p>
        ) : (
          <ul style={{ listStyle: 'none', padding: 0, margin: 0 }}>
            {items.map((h) => (
              <li
                key={h.id}
                data-testid="hr-open-process-row"
                style={{ display: 'flex', gap: '.75rem', alignItems: 'center', justifyContent: 'space-between', padding: '.25rem 0' }}
              >
                <span>
                  {intl.formatMessage({ id: 'hr.home.open.next' })}
                  {': '}
                  {h.next_step ? intl.formatMessage({ id: `hr.hiring.step.${h.next_step}` }) : '—'}
                </span>
                <Button variant="secondary" onClick={() => navigate(`/admin/hr/hirings/${h.id}`)}>
                  {intl.formatMessage({ id: 'hr.home.open.continue' })}
                </Button>
              </li>
            ))}
          </ul>
        )}
      </QueryStateBoundary>
    </section>
  )
}

export default function HrOpenProcessesPanel() {
  return (
    <HrIntlProvider>
      <PanelInner />
    </HrIntlProvider>
  )
}
