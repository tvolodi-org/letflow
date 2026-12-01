#!/usr/bin/env bash
# T-3443 -- the guards of the live restore of ONE tenant schema (variant A): the checks that
# decide whether a restore may happen at all. Sourced by scripts/backup/restore_preflight.sh (the
# operator's read-only pre-check) and by scripts/backup/restore_one_tenant.sh (the restore itself).
# A guard answers with a refusal (die <code> <detail token> <message>) or returns; a guard never
# writes to the database, so the refusal comes before the destructive work. The guards leave their
# verdict in SET_DIR, SET_NAME, TENANT, TID, FILE_NAME, DUMP_FILE, ROW_PGV.

# the id of the tenant in the live registry: the guards set it, the queries read it
TID=""

# restore_guards_parse_args <args...>: the arguments of the restore and of its pre-check.
restore_guards_parse_args() {
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --set | --tenant)
        [[ -n "${2:-}" && "$2" != --* ]] || { log "$1 needs a value"; exit 2; }
        if [[ "$1" == --set ]]; then SET_DIR="$2"; else TENANT="$2"; fi
        shift 2 ;;
      --expect-quiesced) EXPECT_QUIESCED=1; shift ;;
      *) log "usage: --tenant SCHEMA [--set DIR] [--expect-quiesced]"; exit 2 ;;
    esac
  done
}

# restore_q <sql>: one read-only query; the name and the id are psql variables (INV-7).
restore_q() {
  pgc psql -X -At -d "$LETFLOW_DATABASE" -v ON_ERROR_STOP=1 -v "t=$TENANT" -v "tid=$TID" <<<"$1"
}

# restore_guard_environment: the name, the target label and the host policy (the HOST decides).
restore_guard_environment() {
  STEP="environment"
  [[ -n "$TENANT" ]] || die 2 "tenant_missing" "--tenant is required"
  [[ "$TENANT" =~ ^[a-z_][a-z0-9_]{0,62}$ && "$TENANT" != public && "$TENANT" != pg_* && "$TENANT" != information_schema ]] ||
    die 2 "tenant_invalid" "--tenant must be a plain tenant schema name"
  [[ -n "${RESTORE_HOST:-}" ]] || die 2 "host_unset" "RESTORE_HOST must name the host that holds the live database"
  case "${RESTORE_TARGET:-live}" in
    live | container) ;;
    *) die 2 "target_invalid" "RESTORE_TARGET must be live or container" ;;
  esac
  if [[ " ${RESTORE_NONPROD_HOSTS:-} " == *" $RESTORE_HOST "* ]]; then
    case "$BACKUP_ENV" in
      qa | demo | scratch) ;;
      *) die 2 "env_mismatch" "a non-production host needs BACKUP_ENV=qa, demo or scratch" ;;
    esac
  else
    [[ "$BACKUP_ENV" == prod ]] ||
      die 2 "env_mismatch" "a host that is not a non-production host needs BACKUP_ENV=prod"
    [[ -n "${RESTORE_ENV_NAME:-}" ]] ||
      die 2 "production_confirmation_missing" "a production restore needs RESTORE_ENV_NAME"
    CONF="${RESTORE_PRODUCTION_CONFIRMATION:-}"
    [[ -n "$CONF" && -f "$CONF" ]] ||
      die 2 "production_confirmation_missing" "the owner's confirmation file is missing"
    perm="$(stat -c %a "$CONF")"
    (( (8#$perm & 002) == 0 )) ||
      die 2 "production_confirmation_missing" "the owner's confirmation file is world-writable"
    grep -q -w -F -- "$TENANT" "$CONF" ||
      die 2 "production_confirmation_missing" "the owner's confirmation does not name the tenant"
  fi
}

# restore_guard_set: the set of the restore: the stamp, its age and its manifest files.
restore_guard_set() {
  STEP="set"
  if [[ -z "$SET_DIR" ]]; then
    SET_DIR="$BACKUP_ROOT/dump/$LETFLOW_DATABASE/LATEST"
    [[ -e "$SET_DIR" ]] || die 3 "no_backup" "no LATEST set for $LETFLOW_DATABASE"
  fi
  SET_DIR="$(cd "$SET_DIR" 2>/dev/null && pwd -P)" || die 3 "no_backup" "backup set directory not found"
  SET_NAME="$(basename "$SET_DIR")"
  [[ "$SET_NAME" =~ $STAMP_RE ]] || die 3 "not_a_set" "directory name is not a backup stamp"
  MAX_AGE_HOURS="${RESTORE_MAX_AGE_HOURS:-30}"
  [[ "$MAX_AGE_HOURS" =~ ^[0-9]{1,5}$ ]] || die 2 "max_age_invalid" "RESTORE_MAX_AGE_HOURS must be a number"
  age_s=$(($(date -u +%s) - $(stamp_epoch "$SET_NAME")))
  [[ "$age_s" -le $((MAX_AGE_HOURS * 3600)) ]] ||
    die 3 "no_fresh_backup" "the newest set is older than $MAX_AGE_HOURS hours"
  for f in manifest.tsv manifest.txt; do
    [[ -s "$SET_DIR/$f" ]] || die 3 "incomplete_set" "the set is missing $f"
  done
}

# restore_guard_checksums: every file of the set matches the sha256 of manifest.tsv.
restore_guard_checksums() {
  STEP="checksum"
  need_tool sha256sum
  row="$(awk -F'\t' -v t="$TENANT" 'NR > 1 && $1 == t { print; exit }' "$SET_DIR/manifest.tsv")"
  [[ -n "$row" ]] || die 3 "tenant_not_in_set" "the set has no dump of that tenant schema"
  IFS=$'\t' read -r _schema FILE_NAME _bytes FILE_SUM _ts _fmt ROW_PGV _sv _mods <<<"$row"
  while IFS=$'\t' read -r _s fn fs; do
    [[ "$fn" =~ ^[A-Za-z0-9_.-]+$ ]] || die 3 "incomplete_set" "the manifest names an unsafe file"
    [[ -s "$SET_DIR/$fn" ]] || die 3 "incomplete_set" "the set is missing $fn"
    (cd "$SET_DIR" && printf '%s  %s\n' "$fs" "$fn" | sha256sum -c --quiet) >/dev/null 2>&1 ||
      die 4 "checksum_mismatch" "sha256 check failed: the backup file is damaged"
  done < <(awk -F'\t' 'NR > 1 { print $1 "\t" $2 "\t" $4 }' "$SET_DIR/manifest.tsv")
}

# restore_guard_version: the set MUST carry the server version and it must be the live server's.
restore_guard_version() {
  STEP="version"
  have_ver="$(pgc psql -X -At -d "$LETFLOW_DATABASE" -c 'SHOW server_version_num' </dev/null | cut -c1-2)"
  want_ver="$(sed -n 's/^pg_version=//p' "$SET_DIR/manifest.txt" | head -n1)"
  [[ "$want_ver" =~ ^[0-9]{1,3}$ ]] ||
    die 2 "pg_version_missing" "the set carries no server version"
  [[ "$ROW_PGV" == "$want_ver" ]] ||
    die 2 "pg_version_mismatch" "the set's manifest rows and its manifest.txt name different server versions"
  [[ "$have_ver" == "$want_ver" ]] ||
    die 2 "pg_version_mismatch" "the live server is version $have_ver, the dump is from $want_ver"
}

restore_guard_registry() {
  STEP="registry"
  [[ "$(restore_q "SELECT to_regclass('public.tenant_schemas') IS NOT NULL")" == t ]] ||
    die 1 "registry_row_missing" "the live database has no tenant registry"
  [[ "$(restore_q "SELECT count(*) FROM public.tenant_schemas WHERE schema_name = :'t'")" == 1 ]] ||
    die 1 "registry_row_missing" "the registry does not have exactly one row for the tenant"
  TID="$(restore_q "SELECT tenant_id::text FROM public.tenant_schemas WHERE schema_name = :'t'")"
  [[ "$TID" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] ||
    die 1 "registry_row_missing" "the registry row of the tenant has no tenant id"
  # fail closed: the pin is the only mark of the platform tenant, and the app reads it in any case
  pin="${LETFLOW_PLATFORM_TENANT_ID:-}"
  [[ "$pin" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]] ||
    die 2 "platform_pin_invalid" "LETFLOW_PLATFORM_TENANT_ID must be the platform tenant's uuid"
  [[ "${pin,,}" != "${TID,,}" ]] ||
    die 2 "platform_tenant_protected" "the platform tenant is never restored"
  if [[ "$(restore_q "SELECT to_regclass('public.tenant_lifecycles') IS NOT NULL")" == t ]]; then
    [[ "$(restore_q "SELECT count(*) FROM public.tenant_lifecycles WHERE tenant_id = :'tid'::uuid AND purged_at IS NOT NULL")" == 0 ]] ||
      die 2 "tenant_purged" "a purged tenant is never restored"
  fi
}

restore_guard_dump_schema() {
  STEP="dump"
  DUMP_FILE="$SET_DIR/$FILE_NAME"
  if [[ "$FILE_NAME" == *.gpg ]]; then
    need_tool gpg
    [[ -z "${RESTORE_GPG_HOME:-}" ]] || export GNUPGHOME="$RESTORE_GPG_HOME"
    toc="$(gpg --batch --decrypt <"$DUMP_FILE" 2>/dev/null | pgc pg_restore -l 2>/dev/null)" ||
      die 3 "dump_unreadable" "the dump of the tenant cannot be read"
  else
    toc="$(pgc pg_restore -l <"$DUMP_FILE" 2>/dev/null)" ||
      die 3 "dump_unreadable" "the dump of the tenant cannot be read"
  fi
  in_dump="$(awk -F' SCHEMA - ' '/ SCHEMA - / { split($2, a, " "); print a[1] }' <<<"$toc" | LC_ALL=C sort -u | paste -sd, -)"
  [[ "$in_dump" == "$TENANT" ]] ||
    die 3 "tenant_mismatch" "the dump carries another schema than the tenant"
}

restore_guard_paused() {
  STEP="pause"
  [[ "$(restore_q "SELECT paused_at IS NOT NULL FROM public.tenant_schemas WHERE schema_name = :'t'")" == t ]] ||
    die 1 "tenant_not_paused" "the tenant still runs its background work"
}

restore_guard_outbound_held() {
  STEP="hold"
  [[ "$(restore_q "SELECT outbound_held_at IS NOT NULL FROM public.tenant_schemas WHERE schema_name = :'t'")" == t ]] ||
    die 1 "outbound_not_held" "the outgoing mail and webhooks of the tenant are not held"
}

restore_guard_all() {
  restore_guard_environment
  restore_guard_set
  restore_guard_checksums
  restore_guard_version
  restore_guard_registry
  restore_guard_dump_schema
  if [[ "${EXPECT_QUIESCED:-0}" == 1 ]]; then
    restore_guard_paused
    restore_guard_outbound_held
  fi
}
