#!/usr/bin/env bash
# T-4917: the ONE place that moves the red-main tag `ci-main-red` onto a red sha of main.
# Called by full_run_marker (end of a run) and by the failing jobs themselves (backend, frontend,
# mobile: a final `if: failure()` step), so the tag appears within a minute or two of the first
# red job, not when the whole run ends. This script only SETS or MOVES FORWARD the tag; it never
# clears it (clearing stays the decision of full_run_marker).
#
# usage: ci_mark_main_red.sh [<sha>] [<message>]       (sha defaults to HEAD; remote: origin)
# idempotent: tag already on <sha> -> no-op; tag on a commit that is not an ancestor of <sha>
# (a newer or unrelated red sha) -> never moved back.
set -uo pipefail
sha=$(git rev-parse "${1:-HEAD}") || exit 1
msg=${2:-"main CI red: ci-main-red -> $sha"}
summary=${GITHUB_STEP_SUMMARY:-/dev/null}
if [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = "true" ]; then
  git fetch --unshallow --quiet origin 2>/dev/null || true
fi
git fetch --quiet origin "+refs/tags/ci-main-red:refs/tags/ci-main-red" 2>/dev/null || true
if git rev-parse -q --verify refs/tags/ci-main-red >/dev/null; then
  cur=$(git rev-parse refs/tags/ci-main-red)
  if [ "$cur" = "$sha" ]; then echo "ci-main-red already on $sha: nothing to do"; exit 0; fi
  if ! git merge-base --is-ancestor "$cur" "$sha"; then
    echo "ci-main-red is on $cur, not an ancestor of $sha: not moved"; exit 0
  fi
fi
git tag -f ci-main-red "$sha" >/dev/null && git push -f origin refs/tags/ci-main-red \
  && echo "$msg" | tee -a "$summary"
