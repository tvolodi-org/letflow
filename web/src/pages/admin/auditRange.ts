/** auditRange — the bounds of the Audit log's date filter (T-5120, GUI audit F15).
 *
 *  The server reads `from`/`to` as ISO8601 INSTANTS: `lib/letflow/routers/audit.ex` parses them with
 *  `DateTime.from_iso8601/1`, which refuses a bare day (`2026-12-01` -> `{:error, :invalid_format}`), so the
 *  screen turns the day the person picked into the two instants of that day in the tenant time zone: the From
 *  bound is the start of the day, the To bound is its last millisecond. No server change: the route keeps
 *  reading instants.
 *
 *  The zone is the tenant's own (`Letflow.Identity.TenantTimezone`: the setting of the tenant, else
 *  `Asia/Almaty`). A zone the browser does not know cannot place a day, so the platform's default stands in
 *  for it — the same fallback the server makes. */
import { addDays } from '@/components/ui/dateTimeModel'
import { localToIsoInZone } from '@/i18n/format'

/** The zone of the platform: the default of `Letflow.Identity.TenantTimezone`. */
export const DEFAULT_TENANT_ZONE = 'Asia/Almaty'

/** The zone the days of the filter are placed in: the tenant's own, the platform's default when the tenant
 *  has none, and the platform's default again when the browser does not know the tenant's zone. */
export function auditZone(tenantZone?: string | null): string {
  if (!tenantZone) return DEFAULT_TENANT_ZONE
  return localToIsoInZone('2026-01-01T00:00', tenantZone) ? tenantZone : DEFAULT_TENANT_ZONE
}

/** The instant of the start of the day (`YYYY-MM-DD`) in the zone — the From bound. */
export function auditFromInstant(day: string, zone: string): string | null {
  const start = localToIsoInZone(`${day}T00:00`, zone)
  if (!start) return null
  return new Date(start).toISOString()
}

/** The instant of the last millisecond of the day (`YYYY-MM-DD`) in the zone — the To bound. */
export function auditToInstant(day: string, zone: string): string | null {
  const nextStart = localToIsoInZone(`${addDays(day, 1)}T00:00`, zone)
  if (!nextStart) return null
  return new Date(new Date(nextStart).getTime() - 1).toISOString()
}
