#!/usr/bin/env bash
# GH #2622: CD (QA) "tip rule" decision (design lib/letflow/design/gh2622-ci-push-concurrency-and-cd-tip.md §3).
#
# Called by .github/workflows/cd.yml, job `deploy`, step `decide`, from a checkout of `main`
# (trusted merged code) after `git fetch origin main`. Decides whether to deploy main's tip
# to QA. It never deploys anything itself and has no path rules (REQ-367's CD path gate is
# superseded: CD deploys the tested main tip whenever QA differs).
#
# Inputs, environment only (no arguments), plus the local git repository (the cwd):
#   CD_EVENT   the event of the CD run (github.event_name): `workflow_run` (or empty), `schedule`
#              or `workflow_dispatch`
#   CD_NOW     optional, for tests: the UTC time of day as HHMM (default: the clock)
#   RUN_SHA    head sha of the CI push run that fired this CD run (ignored for `schedule` and
#              `workflow_dispatch`)
#   TIP        main's tip from the GitHub API (empty on error)
#   TIP_GIT    `git rev-parse origin/main` after the fetch
#   TIP_RUN    the tip's latest CI push run: its conclusion if completed, else its status;
#              `none` if there is no run, `error` if the lookup failed (unused when RUN_SHA == TIP)
#   SHA_RUNS   optional: one line per commit, `<40-hex sha> <word>`, the latest CI push run of that
#              commit (word = its conclusion if completed, else its status). Used only by the
#              docs-tail rule below; lines that do not match are ignored.
#   QA_HEALTH  body of QA's GET /health (UNTRUSTED; empty when unreachable). Parsed with jq,
#              hex-validated before any git call, and never printed.
#
# Output: exactly two lines, `deploy=true|false` and `reason=cd-qa: <text>`. <text> is a fixed
# phrase plus validated shas or a word from a fixed list; nothing else.
# Exit: 0 = a decision (deploy or skip); 3 = red decision (rows 1-3: the step must fail, the
# two lines are still printed, deploy=false); anything else = script error (the caller reports
# `cd-qa: decide error` and fails). The caller never deploys unless exit is 0 AND deploy=true.
#
# DOCS-TAIL RULE (T-4284, owner order 8 Dec 2026). QA CD ONLY: production CD, if it ever
# exists, does NOT inherit this rule. When the tip's own push run is not green yet (rows 3-4
# would skip) and QA's sha is a known ancestor of the tip, walk the not-yet-deployed commits
# (QA..tip, first-parent) from the tip back: C = the newest commit that touches anything
# outside the DOCS-ONLY LIST. If C exists, its own push run is `success` and every commit
# after C is docs-only, the tip is deployed (`tip carries only docs commits after C, C is
# green`). Anything doubtful (shallow clone, more than 50 commits, non-linear history, a
# merge commit, an unreadable diff, no C, no run for C) = the old rule (skip).
# DOCS-ONLY LIST (exact): a path under `docs/` except docs/requirements.yaml, and the root
# files README.md and CHANGELOG.md. A *.md anywhere else is code, tests are code. Only a plain
# regular file (mode 100644) added, modified or deleted counts; a rename, copy, type change,
# mode change, symlink or submodule is code.
#
# NIGHTLY HOLD (T-5535, QA only): a `workflow_run` decision made from 22:30 up to 23:30 UTC is a
# skip (`held: nightly window`), after rows 1-2. `schedule` and `workflow_dispatch` are never held;
# they have no run sha, so row 1 does not apply to them and rows 3-4 always judge the tip's own run.
# A time that is not four digits holds nothing (fail open).
#
# First match wins. Rows 1-4 (tip and run checks) come BEFORE rows 5-9 on purpose: a reachable
# or unreachable QA must never turn a non-green or unknown tip into a deploy. Only the health
# signal (rows 5, 6, 8) fails toward deploying.

set -uo pipefail

if [ "$#" -ne 0 ]; then
  echo "cd_qa_decide.sh: takes no arguments (inputs come from the environment)" >&2
  exit 2
fi

RUN_SHA="${RUN_SHA:-}"
TIP="${TIP:-}"
TIP_GIT="${TIP_GIT:-}"
TIP_RUN="${TIP_RUN:-}"
QA_HEALTH="${QA_HEALTH:-}"
SHA_RUNS="${SHA_RUNS:-}"
CD_EVENT="${CD_EVENT:-workflow_run}"
CD_NOW="${CD_NOW:-}"
PENDING_SKIP=""

# The nightly window, UTC HHMM: [start, end).
NIGHTLY_START=2230
NIGHTLY_END=2330

HEX40='^[0-9a-f]{40}$'
HEXQ='^[0-9a-f]{7,40}$'

decide() {
  printf 'deploy=%s\nreason=cd-qa: %s\n' "$1" "$2"
  exit "$3"
}
deploy() { decide true "$1" 0; }
skip() { decide false "$1" 0; }
red() { decide false "$1" 3; }

command -v jq >/dev/null 2>&1 || {
  echo "cd_qa_decide.sh: jq not found" >&2
  exit 1
}
git rev-parse --git-dir >/dev/null 2>&1 || {
  echo "cd_qa_decide.sh: not inside a git repository" >&2
  exit 1
}

# Row 1
case "$CD_EVENT" in
  schedule | workflow_dispatch) RUN_SHA="" ;;
  *) [[ $RUN_SHA =~ $HEX40 ]] || red "invalid run sha" ;;
esac

# Row 2
[[ $TIP =~ $HEX40 ]] || red "tip unreadable"
[[ $TIP_GIT =~ $HEX40 ]] || red "tip unreadable"
[[ $TIP == "$TIP_GIT" ]] || red "tip unstable (api $TIP, git $TIP_GIT)"

# Nightly hold (T-5535).
if [[ $CD_EVENT == workflow_run ]]; then
  now=${CD_NOW:-$(date -u +%H%M)}
  if [[ $now =~ ^[0-9]{4}$ ]] && ((10#$now >= NIGHTLY_START && 10#$now < NIGHTLY_END)); then
    skip "held: nightly window $NIGHTLY_START-$NIGHTLY_END UTC, tip $TIP is deployed after it"
  fi
fi

# Rows 3-4
if [[ $RUN_SHA != "$TIP" ]]; then
  [[ $TIP_RUN == error ]] && red "tip run unreadable (tip $TIP)"
  if [[ $TIP_RUN != success ]]; then
    case "$TIP_RUN" in
      none | completed | action_required | cancelled | failure | neutral | skipped | stale | \
        timed_out | startup_failure | in_progress | queued | requested | waiting | pending)
        word="$TIP_RUN"
        ;;
      *) word=other ;;
    esac
    msg="not tip (run sha $RUN_SHA, tip $TIP); tip run $word"
    [[ -n $RUN_SHA ]] || msg="$CD_EVENT run, tip $TIP; tip run $word"
    case "$word" in
      none | in_progress | queued | requested | waiting | pending) PENDING_SKIP="$msg" ;;
      *) skip "$msg" ;;
    esac
  fi
fi

# Docs-tail helpers (only reached with PENDING_SKIP set, after QA's sha resolved to an ancestor).
is_docs_path() {
  case "$1" in
    docs/requirements.yaml) return 1 ;;
    docs/?*) return 0 ;;
    README.md | CHANGELOG.md) return 0 ;;
    *) return 1 ;;
  esac
}

# 0 = docs-only, 1 = code, 2 = cannot tell (doubtful: the caller treats it as code).
classify_commit() {
  local tmp om nm status path
  tmp=$(mktemp) || return 2
  if ! git diff-tree -r -M -C --raw -z --no-commit-id "$1^1" "$1" >"$tmp" 2>/dev/null; then
    rm -f "$tmp"
    return 2
  fi
  local rc=0
  while IFS= read -r -d '' meta; do
    [[ $meta == :* ]] || { rc=2; break; }
    # ":<old mode> <new mode> <old sha> <new sha> <status>"
    read -r om nm _ _ status <<<"${meta#:}"
    case "$status" in
      A) [[ $nm == 100644 ]] || { rc=1; break; } ;;
      M) [[ $om == 100644 && $nm == 100644 ]] || { rc=1; break; } ;;
      D) [[ $om == 100644 ]] || { rc=1; break; } ;;
      *) rc=1; break ;;
    esac
    IFS= read -r -d '' path || { rc=2; break; }
    is_docs_path "$path" || { rc=1; break; }
  done <"$tmp"
  rm -f "$tmp"
  return $rc
}

# Prints the reason and returns 0 when the tip is deployable by the docs-tail rule.
docs_tail_ok() {
  local base=$1 commits total c st code=""
  [[ $(git rev-parse --is-shallow-repository 2>/dev/null) == false ]] || return 1
  commits=$(git rev-list --first-parent "$base..$TIP" 2>/dev/null) || return 1
  total=$(git rev-list --count "$base..$TIP" 2>/dev/null) || return 1
  [[ $total =~ ^[0-9]+$ && $total -ge 1 && $total -le 50 ]] || return 1
  [[ $(printf '%s\n' "$commits" | wc -l) -eq $total ]] || return 1
  for c in $commits; do
    [[ $c =~ $HEX40 ]] || return 1
    [[ $(git rev-list --parents -n 1 "$c" | wc -w) -eq 2 ]] || return 1
    classify_commit "$c"
    st=$?
    if [[ $st -ne 0 ]]; then
      code=$c
      break
    fi
  done
  [[ -n $code ]] || return 1
  printf '%s\n' "$SHA_RUNS" | grep -qE "^$code success\$" || return 1
  printf 'tip carries only docs commits after %s, C is green' "$code"
}

# Row 5: the health signal. jq -j prints no trailing newline (and no CR on Windows hosts).
[[ -z $PENDING_SKIP ]] || [[ -n $QA_HEALTH ]] || skip "$PENDING_SKIP"
[[ -n $QA_HEALTH ]] || deploy "QA sha unknown (unreachable), deploying tip $TIP"

kind=$(printf '%s' "$QA_HEALTH" | jq -j '
  if type != "object" then "notjson"
  elif .sha == null then "null"
  elif (.sha | type) != "string" then "nothex"
  else "string" end' 2>/dev/null) || kind=notjson

[[ -z $PENDING_SKIP || $kind == string ]] || skip "$PENDING_SKIP"
case "$kind" in
  string) ;;
  null) deploy "QA sha unknown (null), deploying tip $TIP" ;;
  nothex) deploy "QA sha unknown (not-hex), deploying tip $TIP" ;;
  *) deploy "QA sha unknown (not-json), deploying tip $TIP" ;;
esac

q=$(printf '%s' "$QA_HEALTH" | jq -j '.sha' 2>/dev/null) || q=""
[[ -z $PENDING_SKIP || $q =~ $HEXQ ]] || skip "$PENDING_SKIP"
[[ $q =~ $HEXQ ]] || deploy "QA sha unknown (not-hex), deploying tip $TIP"

# Row 6: resolve against the fetched repository only (never a string-prefix comparison). A short
# sha that is ambiguous or unknown fails `--verify`.
full=$(git rev-parse --verify --quiet "${q}^{commit}" 2>/dev/null) || full=""
[[ -z $PENDING_SKIP || $full =~ $HEX40 ]] || skip "$PENDING_SKIP"
[[ $full =~ $HEX40 ]] || deploy "QA sha $q unresolvable, deploying tip $TIP"

# Row 7
[[ $full != "$TIP" ]] || skip "${PENDING_SKIP:-QA already at tip $TIP}"

# Row 8
if [[ -n $PENDING_SKIP ]]; then
  git merge-base --is-ancestor "$full" "$TIP" >/dev/null 2>&1 || skip "$PENDING_SKIP"
  if tail_reason=$(docs_tail_ok "$full"); then
    deploy "$tail_reason"
  fi
  skip "$PENDING_SKIP"
fi
git merge-base --is-ancestor "$full" "$TIP" >/dev/null 2>&1 ||
  deploy "QA sha $q not an ancestor of tip $TIP, deploying tip"

# Row 9
deploy "QA sha $q behind tip $TIP, deploying tip"
