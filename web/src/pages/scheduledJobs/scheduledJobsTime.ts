/** Tenant-zone <-> UTC for the first-run field (the date-time field reads and shows the tenant zone, Asia/Almaty;
 *  the server stores a UTC instant). A small copy of the helpers every module keeps for itself. */
const TZ = 'Asia/Almaty'

function offsetMinutes(ms: number): number {
  const parts = new Intl.DateTimeFormat('en', {
    timeZone: TZ, hourCycle: 'h23', year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', minute: '2-digit', second: '2-digit',
  }).formatToParts(new Date(ms))
  const g = (t: string) => Number(parts.find((p) => p.type === t)?.value)
  const asUtc = Date.UTC(g('year'), g('month') - 1, g('day'), g('hour'), g('minute'), g('second'))
  return Math.round((asUtc - Math.floor(ms / 1000) * 1000) / 60000)
}
const pad = (n: number): string => String(n).padStart(2, '0')

/** `2026-12-10T11:30` in the tenant zone -> UTC instant `2026-12-10T06:30:00Z`; null when malformed. */
export function localToUtcIso(local: string): string | null {
  const m = /^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2})$/.exec(local)
  if (!m) return null
  const asUtc = Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5])
  const off = offsetMinutes(asUtc - offsetMinutes(asUtc) * 60000)
  return new Date(asUtc - off * 60000).toISOString().replace(/\.\d{3}Z$/, 'Z')
}

/** A UTC instant -> `YYYY-MM-DDTHH:mm` in the tenant zone; '' when empty or malformed. */
export function utcIsoToLocal(iso: string | null | undefined): string {
  const ms = iso ? Date.parse(iso) : NaN
  if (Number.isNaN(ms)) return ''
  const d = new Date(ms + offsetMinutes(ms) * 60000)
  return `${d.getUTCFullYear()}-${pad(d.getUTCMonth() + 1)}-${pad(d.getUTCDate())}T${pad(d.getUTCHours())}:${pad(d.getUTCMinutes())}`
}
