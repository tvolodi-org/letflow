#!/usr/bin/env bash
# T-3443 -- the pre-check of the live restore of ONE tenant schema (variant A): the guards of
# scripts/backup/restore_guards.sh, run read-only against the live database and the set. The
# restore itself (restore_one_tenant.sh) runs the same guards again before it touches the schema.
# One report line on stdout; everything else goes to stderr. See scripts/backup/README.md.
#
#   restore_preflight.sh --tenant SCHEMA [--set DIR] [--expect-quiesced]
#
# Exit codes: 0 the set can restore that tenant; 1 a content check failed (the registry, the
#             pause); 2 bad input / server version mismatch / a refusal (the platform tenant, a
#             purged tenant, a host without the owner's word); 3 no usable backup set; 4 checksum
#             mismatch (the backup file is damaged).
set -euo pipefail
set +x
# shellcheck source=scripts/backup/lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"
# shellcheck source=scripts/backup/restore_guards.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/restore_guards.sh"

SET_DIR=""
TENANT=""
restore_guards_parse_args "$@"

STEP="init"
SECONDS=0
report() {
  if [[ "$STATUS_RC" -eq 0 ]]; then
    printf 'restore_preflight PASS env=%s db=%s set=%s tenant=%s seconds=%s\n' \
      "${BACKUP_ENV:-unknown}" "${LETFLOW_DATABASE:-unknown}" "${SET_NAME:--}" "$TENANT" "$SECONDS"
  else
    printf 'restore_preflight FAIL step=%s exit=%s detail=%s\n' "$STEP" "$STATUS_RC" "${STATUS_DETAIL:-unknown}"
  fi
}
status_begin restore_preflight report
common_env
take_lock restore
restore_guard_all
STEP="done"
