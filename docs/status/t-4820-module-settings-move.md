# T-4820 progress

## What the platform already has for this
| Item | Where | Compared | Reused / Deviates |
|---|---|---|---|
| Closed key vocabulary and per-key validation | lib/letflow/identity/tenant_settings.ex, tenant.ex (settings_changeset) | stock.conclusion_warning_* (T-4605), leave.* (T-4218) | Reused: four keys added to @allowed_keys, validated with the legacy bounds |
| Settings router GET/PATCH | lib/letflow/routers/tenant_settings.ex | stock + leave keys already returned by GET | Reused: four keys added to the GET payload; PATCH unchanged |
| Admin settings screen card | web/src/pages/admin/ConclusionWarnings.tsx, CompanyNameTimezone.tsx | two cards of AppearanceSettingsPage | Reused: ModuleSettings follows the same pattern (useTenantSettings, flat PATCH, FormSection/FormActions, en/ru/kk catalog) |
| Module readers | assets/settings.ex, hr/settings.ex | assets currency (tenant currency, legacy fallback) | Reused: tenant key first, legacy module-row value second, default third |
| Backfill | none | assets currency kept a read fallback too | Deviates because: read fallback only, no migration copy. Existing tenants keep values because the reader falls back to the module row; copying per-tenant rows needs a tenant-schema migration for no behaviour gain. A tenant key set later wins over a later legacy write. The card shows empty for a value that still lives only in the module row. |
| Own settings page | AssetsSettingsPage.tsx | | Deviates because: count_enabled (module flag) and the read-only grants/currency have no tenant-settings home and D-277 forbids a new flag, so the page and its route stay with count_enabled only; the three moved fields are removed from it. |

## Done
- Backend: keys, validation, readers with fallback, GET payload (tests: tenant_settings_moved_test.exs, tenant_test.exs).
- Web: ModuleSettings card on the company settings page (en/ru/kk, test ModuleSettings.test.tsx); the assets page lost the three fields (AssetsSettingsPage.test.tsx updated).

## Follow-up
- Owner decision: where count_enabled lives, then remove AssetsSettingsPage, its route and nav entry.
- hr.unlinked_kinds is a comma-separated text field; a picker of known kinds needs an endpoint listing OrderKinds.
- Unused assets.settings.* message keys (reminders, signerRole, freeze, leadDays, err.*) can be dropped with the page.
