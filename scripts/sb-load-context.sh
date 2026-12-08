#!/usr/bin/env bash
#
# sb-load-context.sh — print the second brain's root context at session start.
#
# Registered as a global SessionStart hook; see docs/design.md, "Registering the
# loader". It reads exactly one file from the local filesystem. It makes no
# network call and no source-system call, ever: a hook runs on literally every
# session, so a shared API behind it is the rate-limit incident in docs/design.md
# multiplied by every session the captain starts.
#
# The root context's own `as-of:` stamp is measured, not merely printed. The
# template tells the reader to treat anything more than two weeks past its stamp
# as suspect — but a human instruction next to a date is not a check, and a
# five-week-stale store looked exactly like a fresh one while the line budget
# right beside it was mechanised and loud. So staleness gets the same treatment
# as the budget: an age in the banner every session, and a marker past the line.
#
# Usage:  sb-load-context.sh [workspace-path]
# Env:    SB_WORKSPACE    workspace path (wins over the argument)
#         SB_LINE_BUDGET  root-context line budget (default 60)
#         SB_STALE_DAYS   staleness threshold (default 14, the template's own
#                         two-week line; same name sb-report-plan.sh uses)
#         SB_TODAY        today's date, for deterministic callers and tests
#
# Always exits 0. A missing workspace must never break a session, and neither
# may an unmeasurable date.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
WINDOW="$HERE/sb-window.sh"

WORKSPACE="${SB_WORKSPACE:-${1:-$HOME/Documents/workspace/second-brain}}"
BUDGET="${SB_LINE_BUDGET:-60}"
STALE_DAYS="${SB_STALE_DAYS:-14}"
ROOT="$WORKSPACE/CLAUDE.md"
TAG="[second-brain]"
TODAY="${SB_TODAY:-$(date +%Y-%m-%d)}"

# Degrade honestly: one line, clean exit, no workspace required.
if [ ! -f "$ROOT" ]; then
  echo "$TAG $TODAY no root context at $ROOT — nothing loaded (run scripts/sb-init-workspace.sh to create one)."
  exit 0
fi

# NR, not `wc -l`: a file with no trailing newline still has its last line counted.
lines=$(awk 'END { print NR }' "$ROOT")
asof=$(awk '/^as-of:/ { sub(/^as-of:[[:space:]]*/, ""); print; exit }' "$ROOT")
[ -n "$asof" ] || asof="UNSTAMPED"

# --- measure the stamp -------------------------------------------------------
# The arithmetic lives in sb-window.sh and nowhere else (its own header says so),
# so this calls `span` rather than carrying a second copy. Every branch below
# ends with the loader still able to exit 0: an age that cannot be measured is
# reported as unmeasured, never guessed and never fatal.
age=""
stale_note=""
case "$asof" in
  UNSTAMPED)
    # Already handled, loudly, by the word UNSTAMPED in the banner.
    ;;
  [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])
    if [ -x "$WINDOW" ]; then
      age=$("$WINDOW" span "$asof" "$TODAY" 2>/dev/null | sed -n 's/^days=//p')
    fi
    case "$age" in
      ""|*[!0-9-]*|-) age=""; stale_note="$TAG STALENESS UNKNOWN: could not measure the age of as-of ${asof} — ${WINDOW} is missing or failed. The stamp is printed above unmeasured; unknown is not the same as current." ;;
      -*) stale_note="$TAG STAMP IN THE FUTURE: as-of ${asof} is ${age#-} day(s) ahead of ${TODAY}. A stamp that cannot have been true yet cannot be read as freshness — fix it."
          age="" ;;
      *) if [ "$age" -gt "$STALE_DAYS" ]; then
           stale_note="$TAG STALE: root context as-of ${asof} is ${age} days old, past the ${STALE_DAYS}-day line this file sets for itself. Treat what follows as suspect and say so out loud rather than planning against it."
         fi ;;
    esac
    ;;
  *)
    # A stamp that is present but not a date is the quiet case: it looks stamped.
    stale_note="$TAG STALENESS UNKNOWN: as-of \"${asof}\" is not a YYYY-MM-DD date, so the age of this file cannot be measured. Unknown is not the same as current."
    ;;
esac
# The age goes in the banner every session, stale or not, for the same reason the
# line count does: a number that only appears when something is wrong teaches
# nobody what normal looks like.
asof_shown="$asof"
[ -z "$age" ] || asof_shown="$asof (${age} days old)"

# The dated, tagged banner is the point: if the loader silently stops firing, its
# absence from the transcript is visible. A silent loader and a broken loader must
# not look the same.
if [ "$lines" -le "$BUDGET" ]; then
  echo "$TAG $TODAY root context ${lines}/${BUDGET} lines, as-of ${asof_shown}, from ${WORKSPACE}"
  [ -z "$stale_note" ] || echo "$stale_note"
  cat "$ROOT"
else
  withheld=$((lines - BUDGET))
  echo "$TAG $TODAY BUDGET EXCEEDED: root context is ${lines} lines, budget is ${BUDGET} (as-of ${asof_shown}, from ${WORKSPACE})"
  echo "$TAG Printing the first ${BUDGET} lines only. Trim CLAUDE.md or archive projects — every session pays for this file."
  [ -z "$stale_note" ] || echo "$stale_note"
  head -n "$BUDGET" "$ROOT"
  echo "$TAG ${withheld} line(s) withheld by the budget."
fi

echo "$TAG end of root context."
exit 0
