/** CalendarGrid — a read-only month grid (BP-MAINTENANCE-30, M-10). The first shared calendar component: it knows
 *  dates and cells only. The caller gives the month, the weekday labels and, per ISO date, the cell content; the grid
 *  never writes and has no drag. Below 640 px the CSS turns the month into a stacked list of the days that have items. Weeks start on Monday. Dates are ISO `YYYY-MM-DD` strings handled in UTC, so the
 *  grid does not move with the browser's time zone. */
import type { ReactNode } from 'react'

export interface CalendarGridProps {
  /** The month shown, `YYYY-MM`. */
  month: string
  /** Seven labels, Monday first. */
  weekdayLabels: readonly string[]
  /** The ISO date that is "today" for the highlight (the server's date, never the browser's). */
  today?: string | null
  /** The content of one day; `null` for an empty cell. */
  renderDay: (iso: string) => ReactNode
  /** Accessible name of the grid. */
  label: string
}

const pad = (n: number) => String(n).padStart(2, '0')

/** The ISO dates of the weeks that cover the month, Monday first; the days outside the month are included. */
export function monthCells(month: string): { iso: string; inMonth: boolean }[] {
  const [y, m] = month.split('-').map(Number)
  const first = new Date(Date.UTC(y, m - 1, 1))
  const lead = (first.getUTCDay() + 6) % 7
  const days = new Date(Date.UTC(y, m, 0)).getUTCDate()
  const total = Math.ceil((lead + days) / 7) * 7
  return Array.from({ length: total }, (_, i) => {
    const d = new Date(Date.UTC(y, m - 1, 1 - lead + i))
    return { iso: `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}`, inMonth: d.getUTCMonth() === m - 1 }
  })
}

/** The month `YYYY-MM` shifted by `delta` months. */
export function shiftMonth(month: string, delta: number): string {
  const [y, m] = month.split('-').map(Number)
  const d = new Date(Date.UTC(y, m - 1 + delta, 1))
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}`
}

export function CalendarGrid({ month, weekdayLabels, today, renderDay, label }: CalendarGridProps) {
  const cells = monthCells(month)
  return (
    <div className="lf-calendar" role="group" aria-label={label} data-testid="calendar-grid">
      <div className="lf-calendar__head" aria-hidden="true">
        {weekdayLabels.map((w) => (
          <div key={w} className="lf-calendar__weekday">
            {w}
          </div>
        ))}
      </div>
      <ol className="lf-calendar__body">
        {cells.map((c) => (
          <li
            key={c.iso}
            className={`lf-calendar__day${c.inMonth ? '' : ' lf-calendar__day--out'}${c.iso === today ? ' lf-calendar__day--today' : ''}`}
            data-date={c.iso}
            data-testid="calendar-day"
          >
            <span className="lf-calendar__num mono">
              <span className="lf-calendar__num-short">{Number(c.iso.slice(8))}</span>
              <span className="lf-calendar__num-full">{c.iso}</span>
            </span>
            {c.inMonth ? renderDay(c.iso) : null}
          </li>
        ))}
      </ol>
    </div>
  )
}
