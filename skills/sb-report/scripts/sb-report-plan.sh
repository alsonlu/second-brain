#!/usr/bin/env bash
#
# sb-report-plan.sh — build the bounded, per-project query plan for a report.
#
# **Writes nothing, anywhere.** It reads project headers and prints queries. It
# does not call a source system either: an agent without the captain's
# authorization reaches none of them (docs/design.md §8.8), and the plan has to
# come out the same for both.
#
# It is a script rather than prose in SKILL.md for one reason: a report that
# builds its own queries each run builds different ones each run, so "nothing
# happened on this project" and "I asked a slightly different question this
# time" become indistinguishable. Pinning the query shape is what makes two
# reports comparable, and what makes a too-vague `keywords:` line show up as a
# pattern instead of as a bad week.
#
# Usage:
#   sb-report-plan.sh [--window 2w] [--today YYYY-MM-DD] [--until YYYY-MM-DD]
#                     [--project SLUG]... [--workspace PATH]
#
#   --window SPEC   anything scripts/sb-window.sh accepts; default 2w
#   --project SLUG  restrict to these projects; default every resident project
#
# Output: a `window.*` block, then one block per project carrying its name, its
# staleness, the query for each surface its claim patterns justify, and the
# surfaces it cannot be asked about at all.
#
# Env: SB_WORKSPACE, SB_STALE_DAYS (default 14, from the root context's own
#      two-week instruction), SB_MAX_WINDOW_DAYS
#
# Exit: 0 planned, 1 usage error, 2 no workspace or no such project.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
SHARED="$HERE/../../../scripts"
ROUTE="$SHARED/sb-route.sh"
WINDOW="$SHARED/sb-window.sh"

usage() {
  cat >&2 <<'USAGE'
usage: sb-report-plan.sh [--window 2w] [--today YYYY-MM-DD] [--until YYYY-MM-DD]
                         [--project SLUG]... [--workspace PATH]
USAGE
  exit 1
}

WORKSPACE="${SB_WORKSPACE:-$HOME/Documents/workspace/second-brain}"
STALE_DAYS="${SB_STALE_DAYS:-14}"
SPEC="2w"
ONLY=""
WIN_ARGS=()

while [ "$#" -gt 0 ]; do
  case "$1" in
    --window)  [ "$#" -ge 2 ] || usage; SPEC="$2"; shift 2 ;;
    --today)   [ "$#" -ge 2 ] || usage; WIN_ARGS+=(--today "$2"); shift 2 ;;
    --until)   [ "$#" -ge 2 ] || usage; WIN_ARGS+=(--until "$2"); shift 2 ;;
    --project) [ "$#" -ge 2 ] || usage; ONLY="$ONLY,$2"; shift 2 ;;
    --workspace) [ "$#" -ge 2 ] || usage; WORKSPACE="$2"; shift 2 ;;
    *) usage ;;
  esac
done

[ -d "$WORKSPACE" ] || { printf 'sb-report-plan.sh: no workspace at %s\n' "$WORKSPACE" >&2; exit 2; }

# Validated before anything is printed: a report naming a project that does not
# exist is worse than one that refuses, because its empty section reads as "no
# activity" rather than as "wrong name".
for want in $(printf '%s' "${ONLY#,}" | tr ',' ' '); do
  [ -d "$WORKSPACE/projects/$want" ] || { printf 'sb-report-plan.sh: no such project: %s\n' "$want" >&2; exit 2; }
done

# stderr passes straight through, so a clamped window reaches the caller: a
# narrower window than was asked for changes what the report may claim.
win=$("$WINDOW" "$SPEC" "${WIN_ARGS[@]+"${WIN_ARGS[@]}"}") || exit 1

kv() { printf '%s\n' "$win" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }
SINCE="$(kv since)"; UNTIL="$(kv until)"; DAYS="$(kv days)"; CLAMPED="$(kv clamped)"; LABEL="$(kv label)"

headers=$("$ROUTE" list --workspace "$WORKSPACE") || exit 2
printf '%s\n' "$headers" | grep '^warning=' | sed 's/^warning=/warning: /' >&2 || true

printf 'window.since=%s\n' "$SINCE"
printf 'window.until=%s\n' "$UNTIL"
printf 'window.days=%s\n' "$DAYS"
printf 'window.clamped=%s\n' "$CLAMPED"
printf 'window.label=%s\n' "$LABEL"

span_days() { "$WINDOW" span "$1" "$UNTIL" | sed 's/^days=//'; }

slugs=$(printf '%s\n' "$headers" | awk '/^dir=/ { print substr($0, 5) }')
if [ -n "$ONLY" ]; then
  slugs=$(printf '%s\n' "$slugs" | awk -v only=",${ONLY#,}," '{ if (index(only, "," $0 ",")) print }')
fi
printf 'projects=%s\n' "$(printf '%s' "$slugs" | grep -c . || true)"

# One block per project. Everything below is string building over the parsed
# header — no state, no network, no writes.
printf '%s\n' "$slugs" | while IFS= read -r slug; do
  [ -n "$slug" ] || continue
  block=$(printf '%s\n' "$headers" | awk -v want="$slug" '
    $0 == "dir=" want { inblk = 1; next }
    inblk && /^dir=/  { inblk = 0 }
    inblk             { print }
  ')
  bkv() { printf '%s\n' "$block" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }
  name="$(bkv project)"; asof="$(bkv as-of)"; status="$(bkv status)"
  jira="$(bkv jira)"; repos="$(bkv repos)"; keywords="$(bkv keywords)"; people="$(bkv people)"
  slack="$(bkv slack)"

  printf '\nproject=%s\n' "$slug"
  printf 'name=%s\n' "$name"
  printf 'status=%s\n' "$status"
  printf 'as-of=%s\n' "$asof"

  # Staleness, per the root context's own two-week instruction (design §8.1). An
  # unstamped project is not "fresh by default" — it is unknown, and says so.
  case "$asof" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])
      age=$(span_days "$asof")
      printf 'as-of-age-days=%s\n' "$age"
      if [ "$age" -gt "$STALE_DAYS" ]; then
        printf 'stale=true\n'
        printf 'stale-note=the header is %s days old against a %s-day threshold — report what the sources say, and say the header may be behind\n' "$age" "$STALE_DAYS"
      else
        printf 'stale=false\n'
      fi
      ;;
    *)
      printf 'as-of-age-days=unknown\nstale=unknown\n'
      printf 'stale-note=no parseable as-of: stamp — age unknown, which is not the same as current\n'
      ;;
  esac

  empty=""

  # --- Jira: JQL over the claimed keys, bounded by the window ---------------
  if [ -n "$jira" ]; then
    jql=$(printf '%s\n' "$jira" | awk -v since="$SINCE" -v until_="$UNTIL" '
      {
        n = split(toupper($0), raw, "[, ]")
        np = 0; nk = 0
        for (i = 1; i <= n; i++) {
          t = raw[i]; gsub(/[[:space:]]/, "", t)
          if (t == "") continue
          if (t ~ /^[A-Z]+-[0-9]+$/) keys[++nk] = t
          else if (t ~ /^[A-Z]+$/)   proj[++np] = t
        }
        clause = ""
        if (np > 0) {
          p = ""
          for (i = 1; i <= np; i++) p = p (i > 1 ? ", " : "") proj[i]
          clause = "project in (" p ")"
        }
        if (nk > 0) {
          k = ""
          for (i = 1; i <= nk; i++) k = k (i > 1 ? ", " : "") keys[i]
          # parentKey covers the children of an epic the captain named, which is
          # where the work actually happens.
          kc = "key in (" k ") OR parent in (" k ")"
          clause = (clause == "") ? kc : "(" clause " OR " kc ")"
        }
        if (clause == "") exit
        printf "%s AND updated >= \"%s\" AND updated <= \"%s\" ORDER BY updated DESC", clause, since, until_
      }
    ')
    printf 'jql=%s\n' "$jql"
  else
    empty="$empty jira"
  fi

  # --- GitHub: a search qualifier string per claimed repo -------------------
  if [ -n "$repos" ]; then
    # `owner/repo:path/` is a path-scoped claim. GitHub PR search cannot filter by
    # file path, so the search stays repo-level (deduplicated) and the path
    # filter is emitted for the agent to apply to the results. A plain
    # `owner/repo` entry for the same repo means the whole repo, so it wins.
    printf '%s\n' "$repos" | awk -v since="$SINCE" -v until_="$UNTIL" '
      {
        n = split($0, raw, "[, ]")
        q = ""
        for (i = 1; i <= n; i++) {
          t = raw[i]; gsub(/[[:space:]]/, "", t)
          if (t == "") continue
          c = index(t, ":")
          if (c == 0) { r = tolower(t); whole[r] = 1 }
          else {
            r = tolower(substr(t, 1, c - 1)); p = substr(t, c + 1)
            sub(/^(\.?\/)+/, "", p); sub(/\/+$/, "", p)
            if (p == "") whole[r] = 1
            else paths[r] = paths[r] (paths[r] == "" ? "" : ",") p "/"
          }
          if (!(r in seen)) { seen[r] = 1; order[++nr] = r; q = q "repo:" r " " }
        }
        printf "pr_search=%sis:pr updated:%s..%s\n", q, since, until_
        for (i = 1; i <= nr; i++) {
          r = order[i]
          if ((r in paths) && !(r in whole)) {
            printf "pr_path_filter=%s: %s\n", r, paths[r]
            np++
          }
        }
        if (np > 0)
          printf "pr_path_filter_note=pr_search matched whole repos; for each repo named in pr_path_filter, fetch each PR files (`pr view <n> --json files` through your GitHub tool, per the skill) and DROP any PR with no changed file at or under a listed path. A dropped PR is out of scope, not missing. Say in the report that results were path-filtered.\n"
      }
    '
  else
    empty="$empty repos"
  fi

  # --- Slack: a channel scope when the header declares one, a term list only
  # when it does not. These are different questions and the plan asks exactly
  # one of them (design §6): `in:#channel` is "what happened in this project's
  # room", a term list is "where in the workspace do these words appear". Emitting
  # both as though they were one search would mix a precise answer and a lexical
  # guess into a single set of results with no way to tell which produced what.
  if [ -n "$slack" ]; then
    printf 'slack_scope=channel\n'
    # One query per declared channel, never a disjunction: the inventory in
    # design §4 does not confirm that `in:` composes, and a query that silently
    # scopes to only the first channel reads as "nothing happened in the others".
    printf '%s\n' "$slack" | tr ',' '\n' | while IFS= read -r ch; do
      ch="$(printf '%s' "$ch" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//; s/^#//')"
      [ -n "$ch" ] || continue
      printf 'slack_query=in:#%s\n' "$ch"
    done
  elif [ -n "$keywords" ]; then
    printf 'slack_scope=terms\n'
    printf 'slack_terms=%s\n' "$(printf '%s\n' "$keywords" | awk '
      {
        n = split($0, raw, ",")
        q = ""
        for (i = 1; i <= n; i++) {
          t = raw[i]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", t)
          if (t != "") q = q (q == "" ? "" : " OR ") t
        }
        print q
      }
    ')"
    printf 'slack_precision=no slack: channel declared, so this is a lexical sweep of the whole workspace rather than a scoped question — the weak signal design §4 warns about. If the project has a channel, put it in slack: and this becomes precise.\n'
  fi
  if [ -n "$slack" ] || [ -n "$keywords" ]; then
    printf 'slack_window=filter results to %s..%s after searching — the window is not in the query\n' "$SINCE" "$UNTIL"
  fi
  # Reported in header order (design §6), and `slack` is reported whenever it is
  # empty even if `keywords:` supplied a fallback: the fallback answers a
  # different, vaguer question, and calling that Slack coverage would overstate
  # what this project can be asked.
  [ -n "$slack" ]    || empty="$empty slack"
  [ -n "$keywords" ] || empty="$empty keywords"

  if [ -n "$people" ]; then
    printf 'people=%s\n' "$people"
  else
    empty="$empty people"
  fi

  if [ -n "$empty" ]; then
    printf 'no-claim-pattern-for=%s\n' "${empty# }"
    printf 'coverage-note=those claim patterns are empty, so no query was built from them — absence of findings there is absence of a claim pattern, not absence of work\n'
  fi
done
