#!/usr/bin/env bash
#
# sb-sync-plan.sh — what to re-search, per project, bounded by that project's own
# staleness.
#
# **Writes nothing.** Planning and applying are separate scripts on purpose:
# sb-sync is the first skill that writes the store from external evidence
# (docs/design.md §7), so the decision about *what to look at* is inspectable
# before anything decides what to change.
#
# The bound is the design's, not a preference: the window for each project is
# the age of its own `as-of:` stamp, so **cost scales with staleness rather than
# with corpus size** (§5). A project stamped yesterday is a one-day question; a
# project stamped in June is a ninety-day one. A fixed window would re-read the
# whole portfolio every run, which is the rate-limit failure mode in §8.5.
#
# It builds no queries of its own. The query shapes live in exactly one place —
# `skills/sb-report/scripts/sb-report-plan.sh` — and this script calls it once
# per project with that project's window. A second query-builder here would
# drift from the first, and then "sb-report found nothing" and "sb-sync found
# nothing" would stop meaning the same thing.
#
# Usage:
#   sb-sync-plan.sh [--project SLUG]... [--today YYYY-MM-DD] [--cap N]
#                   [--workspace PATH]
#
#   --project SLUG  restrict to these projects; default every resident project
#   --cap N         plan at most N projects this run, stalest first. What was
#                   dropped is printed. Default 0 = no cap.
#
# Output: a `run.*` block, then one block per project in stalest-first order,
# carrying its measured age, the window that age implies, and the queries that
# window justifies.
#
# Order is stalest-first and that matters: a per-run cap then drops the freshest
# projects, which are the ones that lose least by waiting for the next run.
#
# Env: SB_WORKSPACE, SB_MAX_WINDOW_DAYS (the ceiling, applied by sb-window.sh)
#
# Exit: 0 planned, 1 usage error, 2 no workspace or no such project.
#
# Strictly local. Reads project headers and prints queries; calls no source
# system. An agent without the captain's authorization reaches none of them
# (§8.8) and the plan has to come out the same for both.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SHARED="$HERE/../../../scripts"
ROUTE="$SHARED/sb-route.sh"
WINDOW="$SHARED/sb-window.sh"
REPORT_PLAN="$HERE/../../sb-report/scripts/sb-report-plan.sh"

usage() {
  cat >&2 <<'USAGE'
usage: sb-sync-plan.sh [--project SLUG]... [--today YYYY-MM-DD] [--cap N]
                       [--workspace PATH]
USAGE
  exit 1
}

WORKSPACE="${SB_WORKSPACE:-$HOME/Documents/workspace/second-brain}"
TODAY="${SB_TODAY:-$(date +%Y-%m-%d)}"
ONLY=""
CAP=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --project) [ "$#" -ge 2 ] || usage; ONLY="$ONLY,$2"; shift 2 ;;
    --today)   [ "$#" -ge 2 ] || usage; TODAY="$2"; shift 2 ;;
    --cap)     [ "$#" -ge 2 ] || usage; CAP="$2"; shift 2 ;;
    --workspace) [ "$#" -ge 2 ] || usage; WORKSPACE="$2"; shift 2 ;;
    *) usage ;;
  esac
done

case "$TODAY" in
  [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
  *) printf 'sb-sync-plan.sh: --today must be YYYY-MM-DD (got: %s)\n' "$TODAY" >&2; exit 1 ;;
esac
case "$CAP" in
  *[!0-9]*) printf 'sb-sync-plan.sh: --cap must be a whole number (got: %s)\n' "$CAP" >&2; exit 1 ;;
esac

[ -d "$WORKSPACE" ] || { printf 'sb-sync-plan.sh: no workspace at %s\n' "$WORKSPACE" >&2; exit 2; }
[ -x "$REPORT_PLAN" ] || { printf 'sb-sync-plan.sh: cannot run %s — the query shapes live there and are not duplicated here\n' "$REPORT_PLAN" >&2; exit 2; }

for want in $(printf '%s' "${ONLY#,}" | tr ',' ' '); do
  [ -d "$WORKSPACE/projects/$want" ] || { printf 'sb-sync-plan.sh: no such project: %s\n' "$want" >&2; exit 2; }
done

headers=$("$ROUTE" list --workspace "$WORKSPACE") || exit 2
printf '%s\n' "$headers" | grep '^warning=' | sed 's/^warning=/warning: /' >&2 || true

# A deliberately unreachable spec, so sb-window.sh clamps it to its own ceiling
# (SB_MAX_WINDOW_DAYS, default 90) and reports the clamp. Used only where no
# measurable stamp exists to derive a window from.
CEILING_SPEC="99999d"

bkv() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }

slugs=$(printf '%s\n' "$headers" | awk '/^dir=/ { print substr($0, 5) }')
if [ -n "$ONLY" ]; then
  slugs=$(printf '%s\n' "$slugs" | awk -v only=",${ONLY#,}," '{ if (index(only, "," $0 ",")) print }')
fi

# --- measure every stamp first, then order by it ----------------------------
# Unstamped and unparseable stamps sort to the very front. They are not "fresh
# by default": an age that cannot be measured is the one case where the window
# has to come from the ceiling rather than from evidence, and that is the most
# expensive question in the run — so it is asked first, while the caps still
# have room.
measured=""
for slug in $slugs; do
  [ -n "$slug" ] || continue
  block=$(printf '%s\n' "$headers" | awk -v want="$slug" '
    $0 == "dir=" want { inblk = 1; next }
    inblk && /^dir=/  { inblk = 0 }
    inblk             { print }
  ')
  asof="$(bkv as-of "$block")"
  case "$asof" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])
      age=$("$WINDOW" span "$asof" "$TODAY" 2>/dev/null | sed -n 's/^days=//p')
      [ -n "$age" ] || age="unknown"
      ;;
    *) asof="${asof:-UNSTAMPED}"; age="unknown" ;;
  esac
  # 99999 sorts an unmeasurable stamp ahead of any real age.
  case "$age" in
    unknown) sortkey=99999 ;;
    -*)      sortkey=99998 ;;   # a future stamp is a defect, asked about early
    *)       sortkey="$age" ;;
  esac
  measured="$measured$sortkey|$slug|$asof|$age
"
done

ordered=$(printf '%s' "$measured" | grep . | sort -t'|' -k1,1nr -k2,2)
total=$(printf '%s' "$ordered" | grep -c . || true)

planned="$ordered"
dropped=""
if [ "$CAP" -gt 0 ] && [ "$total" -gt "$CAP" ]; then
  planned=$(printf '%s\n' "$ordered" | sed -n "1,${CAP}p")
  dropped=$(printf '%s\n' "$ordered" | sed -n "$((CAP + 1)),\$p" | awk -F'|' '{ printf "%s%s", (NR > 1 ? "," : ""), $2 }')
fi
nplanned=$(printf '%s' "$planned" | grep -c . || true)

printf 'run.today=%s\n' "$TODAY"
printf 'run.projects_resident=%s\n' "$total"
printf 'run.projects_planned=%s\n' "$nplanned"
printf 'run.order=stalest-first\n'
if [ -n "$dropped" ]; then
  # No silent caps (§8.8). A run that quietly covered half the portfolio reads
  # as a clean sweep, which is the undeclared-partial-sweep failure exactly.
  printf 'run.cap=%s\n' "$CAP"
  printf 'run.dropped=%s\n' "$dropped"
  printf 'run.dropped_note=these were NOT searched this run — they are the freshest, so they lose least by waiting, but a report of this run must say they were skipped\n'
else
  printf 'run.cap=%s\n' "$CAP"
  printf 'run.dropped=\n'
fi

printf '%s\n' "$planned" | while IFS='|' read -r _sortkey slug asof age; do
  [ -n "$slug" ] || continue

  printf '\nproject=%s\n' "$slug"
  printf 'as-of=%s\n' "$asof"

  case "$age" in
    unknown)
      printf 'age-days=unknown\n'
      printf 'window_basis=ceiling\n'
      printf 'window_note=no measurable as-of: stamp, so the window cannot be derived from staleness — this run asks the widest question it is allowed to and the answer is bounded by the ceiling, not by evidence. Restamp the header and the next run gets cheaper.\n'
      spec="$CEILING_SPEC"
      ;;
    -*)
      printf 'age-days=%s\n' "$age"
      printf 'window_basis=ceiling\n'
      printf 'window_note=as-of: is dated in the future, so it cannot be read as freshness and cannot bound a window. Fix the stamp; until then this project costs a full-ceiling sweep every run.\n'
      spec="$CEILING_SPEC"
      ;;
    0)
      printf 'age-days=0\n'
      printf 'skip=true\n'
      printf 'skip_reason=stamped today — there is no interval to re-search, and a zero-day window is not a question\n'
      continue
      ;;
    *)
      printf 'age-days=%s\n' "$age"
      printf 'window_basis=staleness\n'
      spec="${age}d"
      ;;
  esac
  printf 'skip=false\n'

  # The query shapes come from sb-report's planner, called with this project's
  # own window. stderr passes through, so a clamped window reaches the caller.
  sub=$("$REPORT_PLAN" --workspace "$WORKSPACE" --project "$slug" \
        --window "$spec" --today "$TODAY" 2>/dev/null) || {
    printf 'plan_error=could not plan %s — its header parsed but the planner refused. Nothing was searched for it and nothing may be concluded about it.\n' "$slug"
    continue
  }
  printf 'window_since=%s\n' "$(bkv window.since "$sub")"
  printf 'window_until=%s\n' "$(bkv window.until "$sub")"
  printf 'window_days=%s\n'  "$(bkv window.days "$sub")"
  printf 'window_clamped=%s\n' "$(bkv window.clamped "$sub")"

  # Relay the project's own query lines verbatim. The staleness and the as-of
  # lines are this script's; everything below is sb-report-plan's, unmodified,
  # so a reader comparing a sync plan with a report plan sees the same strings.
  printf '%s\n' "$sub" | awk '
    /^project=/ { inblk = 1; next }
    inblk && /^(jql|pr_search|pr_path_filter|pr_path_filter_note|slack_scope|slack_query|slack_terms|slack_precision|slack_window|people|no-claim-pattern-for|coverage-note|stale|stale-note)=/ { print }
  '
done
