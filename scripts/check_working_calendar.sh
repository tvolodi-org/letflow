#!/usr/bin/env bash
# T-5635: report when a country pack lacks a working calendar that is needed now or soon.
#
# Run by .github/workflows/working-calendar-check.yml (scheduled), never by the per-change CI: it
# goes red by DATE. Needed: the current year, and from 1 December also the next year.
#
# Usage: check_working_calendar.sh [YYYY-MM-DD [pack dir]]
#   the date defaults to today (UTC), the directory to priv/country_pack.
# Exit: 0 = every needed calendar is there; 1 = one is missing; 2 = bad arguments.
set -uo pipefail

today="${1:-$(date -u +%F)}"
dir="${2:-$(dirname "$0")/../priv/country_pack}"

if [[ ! "$today" =~ ^([0-9]{4})-([0-9]{2})-[0-9]{2}$ ]] || [ ! -d "$dir" ]; then
  echo "usage: check_working_calendar.sh [YYYY-MM-DD [pack dir]]" >&2
  exit 2
fi

year="${BASH_REMATCH[1]}"
month="${BASH_REMATCH[2]}"
years=("$year")
[ "$month" = "12" ] && years+=("$((10#$year + 1))")

checked=0
missing=0
for pack in "$dir"/*/pack.json; do
  [ -f "$pack" ] || continue
  country="$(basename "$(dirname "$pack")")"
  for y in "${years[@]}"; do
    checked=$((checked + 1))
    if [ ! -f "$(dirname "$pack")/working_calendar_$y.json" ]; then
      echo "::error::country pack $country has no working calendar for $y (add working_calendar_$y.json from official sources)"
      missing=1
    fi
  done
done

if [ "$checked" -eq 0 ]; then
  echo "::error::no country pack found under $dir"
  exit 1
fi

[ "$missing" -eq 0 ] && echo "working calendars present for ${years[*]}"
exit "$missing"
