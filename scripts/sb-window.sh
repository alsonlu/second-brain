#!/usr/bin/env bash
#
# sb-window.sh — turn "last week" into a bounded, explicit date window.
#
# Shared because docs/design.md §8.5 makes the bound structural, not a nicety:
# every read into a shared org-wide MCP gateway is windowed, never a corpus
# sweep. A skill that builds its own window in prose builds a different one each
# run, and the run that forgets the bound is the rate-limit incident. So the
# window is computed here, clamped here, and printed so the report can say which
# window it actually used.
#
# Date arithmetic is done in awk with a days-from-civil conversion rather than
# `date -v` (BSD) or `date -d` (GNU), because the two disagree and this has to
# be right on both. There is exactly one copy of that arithmetic in this file,
# and both modes below go through it.
#
# Usage:
#   sb-window.sh <spec> [--today YYYY-MM-DD] [--until YYYY-MM-DD]
#   sb-window.sh span <from-date> <to-date>
#
#   <spec>   7d | 2w | 3m | YYYY-MM-DD   (d days, w weeks, m = 30-day months)
#
# `span` answers "how many days between these two dates", unclamped and with no
# window semantics. It exists so that callers measuring staleness — how old is
# this project's `as-of:` stamp — do not reimplement the arithmetic. A staleness
# of 400 days must report 400, not the window ceiling.
#
# Env:
#   SB_TODAY             today's date, for deterministic callers and tests
#   SB_MAX_WINDOW_DAYS   hard ceiling, default 90
#
# Output (key=value lines):
#   since=YYYY-MM-DD
#   until=YYYY-MM-DD
#   days=N
#   clamped=true|false
#   label=<human phrase a report can print verbatim>
#
# `span` prints `days=N` alone, and N may be negative if the dates are reversed.
#
# Exit: 0 resolved (including clamped), 1 usage or unparseable spec.

set -u

usage() {
  printf 'usage: sb-window.sh <7d|2w|3m|YYYY-MM-DD> [--today YYYY-MM-DD] [--until YYYY-MM-DD]\n' >&2
  printf '       sb-window.sh span <from-date> <to-date>\n' >&2
  exit 1
}
isdate() {
  case "$1" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) return 0 ;;
    *) return 1 ;;
  esac
}
notadate() { printf 'sb-window.sh: not a date: %s\n' "$1" >&2; exit 1; }

MAX_DAYS="${SB_MAX_WINDOW_DAYS:-90}"
TODAY="${SB_TODAY:-$(date +%Y-%m-%d)}"
MODE="window"
UNTIL=""
SPEC=""
FROM=""

if [ "${1:-}" = "span" ]; then
  [ "$#" -eq 3 ] || usage
  isdate "$2" || notadate "$2"
  isdate "$3" || notadate "$3"
  MODE="span"; FROM="$2"; UNTIL="$3"
else
  while [ "$#" -gt 0 ]; do
    case "$1" in
      --today) [ "$#" -ge 2 ] || usage; TODAY="$2"; shift 2 ;;
      --until) [ "$#" -ge 2 ] || usage; UNTIL="$2"; shift 2 ;;
      -*) usage ;;
      *) [ -z "$SPEC" ] || usage; SPEC="$1"; shift ;;
    esac
  done
  [ -n "$SPEC" ] || usage
  isdate "$TODAY" || notadate "$TODAY"
  [ -n "$UNTIL" ] || UNTIL="$TODAY"
  isdate "$UNTIL" || notadate "$UNTIL"
fi

awk -v mode="$MODE" -v spec="$SPEC" -v from="$FROM" -v until_="$UNTIL" -v maxdays="$MAX_DAYS" '
function days_from_civil(y, m, d,   era, yoe, doy, doe) {
  if (m <= 2) y -= 1
  era = int((y >= 0 ? y : y - 399) / 400)
  yoe = y - era * 400
  doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
  doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
  return era * 146097 + doe - 719468
}
function civil_from_days(z,   era, doe, yoe, y, doy, mp, d, m) {
  z += 719468
  era = int((z >= 0 ? z : z - 146096) / 146097)
  doe = z - era * 146097
  yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365)
  y   = yoe + era * 400
  doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
  mp  = int((5 * doy + 2) / 153)
  d   = doy - int((153 * mp + 2) / 5) + 1
  m   = mp + (mp < 10 ? 3 : -9)
  if (m <= 2) y += 1
  return sprintf("%04d-%02d-%02d", y, m, d)
}
function to_epoch_days(iso,   p) {
  split(iso, p, "-")
  return days_from_civil(p[1] + 0, p[2] + 0, p[3] + 0)
}
BEGIN {
  u = to_epoch_days(until_)

  if (mode == "span") {
    printf "days=%d\n", u - to_epoch_days(from)
    exit 0
  }

  if (spec ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) {
    s = to_epoch_days(spec)
    if (s > u) {
      printf "sb-window.sh: since (%s) is after until (%s)\n", spec, until_ > "/dev/stderr"
      exit 1
    }
    n = u - s
    explicit = 1
  } else if (spec ~ /^[0-9]+[dwm]$/) {
    unit = substr(spec, length(spec), 1)
    n    = substr(spec, 1, length(spec) - 1) + 0
    if (unit == "w") n = n * 7
    if (unit == "m") n = n * 30
  } else {
    printf "sb-window.sh: cannot parse window spec: %s\n", spec > "/dev/stderr"
    exit 1
  }

  if (n < 1) {
    printf "sb-window.sh: a window must cover at least one day\n" > "/dev/stderr"
    exit 1
  }

  clamped = "false"
  if (n > maxdays) {
    # Loud, not silent: a caller that asked for a year gets 90 days and is told
    # so, because an undeclared narrowing reads as full coverage (design §8.8).
    printf "sb-window.sh: window of %d days exceeds the %d-day ceiling — clamped (raise SB_MAX_WINDOW_DAYS deliberately, never by accident)\n", n, maxdays > "/dev/stderr"
    n = maxdays
    clamped = "true"
    explicit = 0
  }

  since = civil_from_days(u - n)
  printf "since=%s\n", since
  printf "until=%s\n", until_
  printf "days=%d\n", n
  printf "clamped=%s\n", clamped
  if (explicit)
    printf "label=%s to %s (%d days)\n", since, until_, n
  else
    printf "label=the last %d days (%s to %s)\n", n, since, until_
}
'
