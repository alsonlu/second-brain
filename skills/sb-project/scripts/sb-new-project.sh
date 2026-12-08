#!/usr/bin/env bash
#
# sb-new-project.sh — write a project's claim-pattern header and register it at
# root.
#
# This is a script and not prose in SKILL.md because four things have to be true
# every time, and three of them are the kind of thing an agent in a hurry skips:
#
#   1. THE HEADER IS THE SHAPE IN docs/design.md §6, exactly. Everything
#      downstream parses it.
#   2. A CLAIM PATTERN IS NEVER INVENTED. Whatever is not passed is written
#      empty. An empty `keywords:` line is honest; a guessed one poisons routing
#      for months (§5). The script cannot judge whether a keyword is justified —
#      that is the interview's job — but it refuses the mechanically bad ones
#      and it never fills a blank in for you.
#   3. THE ROOT-CONTEXT BUDGET IS ENFORCED BEFORE THE WRITE, not discovered
#      after it: 60 lines, at most 10 resident projects (§10 D1). Over budget is
#      a refusal with a reason, never a silent 61st line that every future
#      session pays for.
#   4. A CLAIM PATTERN ALREADY OWNED BY ANOTHER PROJECT IS A REFUSAL. Two
#      projects claiming one Jira key is the tier-1 conflict in §6 — it does not
#      misroute, it sends every matching item to inbox/ forever.
#
# Usage: sb-new-project.sh --slug SLUG --name NAME --goal GOAL [options]
#   --slug SLUG         directory name under projects/; lower-case, dashes
#   --name NAME         human name, as the captain says it
#   --goal GOAL         one line. What this project is for.
#   --status S          default active
#   --as-of DATE        default today
#   --repos LIST        owner/name, comma separated
#   --slack LIST        channel names, comma separated, `#` optional. Normalised
#                       to the bare lower-case name (§6) — the sigil is re-added
#                       at query time, never stored. The strongest Slack signal
#                       a project has; empty is honest, invented is not.
#   --keywords LIST     comma separated. Load-bearing: Slack search is lexical,
#                       not semantic (§4), so a vague keyword returns nothing.
#   --people LIST       comma separated
#   --sources-consulted LIST    which source systems were actually read
#   --sources-unreachable LIST  which could not be reached from this session
#   --notes TEXT        anything else worth having in the project file
#   --dry-run           print both files and write nothing
#   --workspace PATH    default $SB_WORKSPACE or ~/Documents/workspace/second-brain
#
# Env: SB_LINE_BUDGET (default 60), SB_PROJECT_CAP (default 10)
#
# Exit: 0 created, 1 usage error, 2 refused (and nothing was written)

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
ROUTE="$HERE/../../../scripts/sb-route.sh"

usage() {
  cat >&2 <<'USAGE'
usage: sb-new-project.sh --slug SLUG --name NAME --goal GOAL
         [--end-state TEXT] [--status S] [--as-of YYYY-MM-DD] [--src SRC]
         [--jira LIST] [--repos LIST] [--slack LIST] [--keywords LIST]
         [--people LIST]
         [--sources-consulted LIST] [--sources-unreachable LIST]
         [--notes TEXT] [--dry-run] [--workspace PATH]
USAGE
  exit 1
}
refuse() { printf 'refused: %s\n' "$1" >&2; exit 2; }

WORKSPACE="${SB_WORKSPACE:-$HOME/Documents/workspace/second-brain}"
BUDGET="${SB_LINE_BUDGET:-60}"
CAP="${SB_PROJECT_CAP:-10}"
SLUG=""; NAME=""; GOAL=""; END_STATE=""; STATUS="active"; SRC="captain"
AS_OF="$(date +%Y-%m-%d)"
JIRA=""; REPOS=""; SLACK=""; KEYWORDS=""; PEOPLE=""
CONSULTED=""; UNREACHABLE=""; NOTES=""; DRY=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --slug)      [ "$#" -ge 2 ] || usage; SLUG="$2"; shift 2 ;;
    --name)      [ "$#" -ge 2 ] || usage; NAME="$2"; shift 2 ;;
    --goal)      [ "$#" -ge 2 ] || usage; GOAL="$2"; shift 2 ;;
    --end-state) [ "$#" -ge 2 ] || usage; END_STATE="$2"; shift 2 ;;
    --status)    [ "$#" -ge 2 ] || usage; STATUS="$2"; shift 2 ;;
    --as-of)     [ "$#" -ge 2 ] || usage; AS_OF="$2"; shift 2 ;;
    --src)       [ "$#" -ge 2 ] || usage; SRC="$2"; shift 2 ;;
    --jira)      [ "$#" -ge 2 ] || usage; JIRA="$2"; shift 2 ;;
    --repos)     [ "$#" -ge 2 ] || usage; REPOS="$2"; shift 2 ;;
    --slack)     [ "$#" -ge 2 ] || usage; SLACK="$2"; shift 2 ;;
    --keywords)  [ "$#" -ge 2 ] || usage; KEYWORDS="$2"; shift 2 ;;
    --people)    [ "$#" -ge 2 ] || usage; PEOPLE="$2"; shift 2 ;;
    --sources-consulted)   [ "$#" -ge 2 ] || usage; CONSULTED="$2"; shift 2 ;;
    --sources-unreachable) [ "$#" -ge 2 ] || usage; UNREACHABLE="$2"; shift 2 ;;
    --notes)     [ "$#" -ge 2 ] || usage; NOTES="$2"; shift 2 ;;
    --workspace) [ "$#" -ge 2 ] || usage; WORKSPACE="$2"; shift 2 ;;
    --dry-run)   DRY=1; shift ;;
    *) usage ;;
  esac
done

# --- validate, before anything is written -----------------------------------
[ -n "$SLUG" ] || { printf 'sb-new-project.sh: --slug is required\n' >&2; usage; }
[ -n "$NAME" ] || { printf 'sb-new-project.sh: --name is required\n' >&2; usage; }
[ -n "$GOAL" ] || { printf 'sb-new-project.sh: --goal is required — a project without a stated goal cannot be reported on or archived\n' >&2; usage; }
case "$SLUG" in
  *[!a-z0-9-]*|-*|*-|"") refuse "slug must be lower-case letters, digits and dashes: $SLUG" ;;
esac
case "$AS_OF" in
  [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
  *) refuse "--as-of must be YYYY-MM-DD (got: $AS_OF)" ;;
esac
# One line each: the root context carries the goal verbatim and a goal with a
# newline in it silently costs a second line of a 60-line budget.
if [ "$(printf '%s\n' "$GOAL$NAME" | wc -l | tr -d ' ')" != "1" ]; then
  refuse "--goal and --name must each be a single line — the goal is printed verbatim into the 60-line root context"
fi

[ -d "$WORKSPACE" ] || refuse "no workspace at $WORKSPACE — run scripts/sb-init-workspace.sh first"
ROOT="$WORKSPACE/CLAUDE.md"
[ -f "$ROOT" ] || refuse "no root context at $ROOT — run scripts/sb-init-workspace.sh first"
grep -q '^## Active portfolio' "$ROOT" || refuse "$ROOT has no '## Active portfolio' section to register into. Compare it with the template in scripts/sb-init-workspace.sh."
PDIR="$WORKSPACE/projects/$SLUG"
[ -e "$PDIR" ] && refuse "projects/$SLUG already exists — edit it, or pick another slug"

bad_kw=""
printf '%s' "$KEYWORDS" | tr ',' '\n' | while IFS= read -r kw; do
  kw="$(printf '%s' "$kw" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')"
  [ -n "$kw" ] || continue
  [ "${#kw}" -ge 3 ] || printf '%s\n' "$kw"
done > "${TMPDIR:-/tmp}/sb-badkw.$$"
bad_kw="$(tr '\n' ' ' < "${TMPDIR:-/tmp}/sb-badkw.$$" | sed 's/ *$//')"
rm -f "${TMPDIR:-/tmp}/sb-badkw.$$"
[ -z "$bad_kw" ] || refuse "keyword(s) too short to search with: $bad_kw. Slack search here is lexical (design §4) — a two-letter keyword matches everything and claims nothing. Drop it or make it a stem."

# --- `slack:` normalisation --------------------------------------------------
# One stored form, per design §6: the bare lower-case channel name, no leading
# `#`. The captain writes channels with the sigil and the query needs it back,
# so it is stripped on the way in and re-added exactly once by sb-report-plan.sh
# — storing it would eventually produce `in:##channel`, which matches nothing and
# looks fine.
#
# A malformed channel is a refusal rather than a warning for the same reason a
# two-letter keyword is: a claim pattern that can never match is invisible, not
# wrong. `#` mid-name, spaces and upper case are all the shape of a channel
# pasted out of prose rather than copied from Slack.
slack_pick() { # slack_pick good|bad <list>
  printf '%s' "$2" | awk -v RS=',' -v want="$1" '
    {
      c = tolower($0)
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", c)
      sub(/^#/, "", c)
      if (c == "") next
      ok = (c ~ /^[a-z0-9][a-z0-9_-]*$/)
      if ((want == "good") == (ok == 1)) out = out (out == "" ? "" : ", ") c
    }
    END { print out }
  '
}
bad_ch="$(slack_pick bad "$SLACK")"
[ -z "$bad_ch" ] || refuse "not usable as a Slack channel name: $bad_ch. Expected channel names as Slack shows them — lower-case letters, digits, dashes and underscores, with or without a leading '#' (design §6). A channel scope that cannot match is invisible, not wrong."
SLACK="$(slack_pick good "$SLACK")"

# --- claim-pattern collisions ------------------------------------------------
# A duplicated deterministic claim is worse than a missing one: §6 tier 1 then
# refuses for both projects and every matching item lands in inbox/ forever.
existing="$("$ROUTE" list --workspace "$WORKSPACE" 2>/dev/null)" || existing=""
collide=""
overlap=""
if [ -n "$existing" ]; then
  collide="$(printf '%s\n' "$existing" | awk -v want="$JIRA" '
    function norm(s, out,   raw, n, i, t, c) {
      n = split(toupper(s), raw, "[, ]"); c = 0
      for (i = 1; i <= n; i++) { t = raw[i]; gsub(/[[:space:]]/, "", t); if (t != "") out[++c] = t }
      return c
    }
    BEGIN { nw = norm(want, w) }
    /^dir=/  { dir = substr($0, 5) }
    /^jira=/ {
      nh = norm(substr($0, 6), h)
      for (i = 1; i <= nw; i++) for (j = 1; j <= nh; j++)
        if (w[i] == h[j]) print w[i] " is already claimed by projects/" dir
    }
  ')"
  overlap="$(printf '%s\n' "$existing" | awk -v want="$KEYWORDS" '
    function norm(s, out,   raw, n, i, t, c) {
      n = split(tolower(s), raw, ","); c = 0
      for (i = 1; i <= n; i++) { t = raw[i]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", t); if (t != "") out[++c] = t }
      return c
    }
    BEGIN { nw = norm(want, w) }
    /^dir=/      { dir = substr($0, 5) }
    /^keywords=/ {
      nh = norm(substr($0, 10), h); hits = ""
      for (i = 1; i <= nw; i++) for (j = 1; j <= nh; j++)
        if (w[i] == h[j]) hits = hits (hits == "" ? "" : ", ") w[i]
      if (hits != "") print dir ": " hits
    }
  ')"
fi
[ -z "$collide" ] || refuse "$(printf 'claim-pattern collision — nothing was written:\n%s\nTwo projects claiming one Jira key makes tier 1 refuse for both of them, and every matching item then goes to inbox/ forever. Give this project its own keys, or widen the other one.' "$collide")"

# --- the root-context budget, checked before the write ----------------------
resident=$(awk '
  /^## Active portfolio/ { insec = 1; next }
  insec && /^## /         { insec = 0 }
  insec && /^- /          { if ($0 !~ /_none yet/) n++ }
  END { print n + 0 }
' "$ROOT")
if [ "$resident" -ge "$CAP" ]; then
  refuse "the root context already carries $resident resident projects and the cap is $CAP (design §10 D1). Archive one first — archives/ exists for exactly this. Raising the cap is not the fix: every session pays for this file."
fi
root_lines=$(awk 'END { print NR }' "$ROOT")
placeholder=$(grep -c '_none yet' "$ROOT" || true)
prospective=$((root_lines + 1 - placeholder))
if [ "$prospective" -gt "$BUDGET" ]; then
  refuse "registering this project would put the root context at $prospective lines against a budget of $BUDGET (design §10 D1). Trim it or archive a project; do not raise the budget."
fi

# --- compose ------------------------------------------------------------------
ROOT_LINE="- $SLUG — $GOAL (as-of: $AS_OF, src: $SRC)"
patterns_given=0
for p in "$JIRA" "$REPOS" "$SLACK" "$KEYWORDS" "$PEOPLE"; do
  [ -z "$p" ] || patterns_given=$((patterns_given + 1))
done

# An empty claim pattern is written as a bare `jira:` with nothing after it, not
# as `jira:` plus padding. Trailing whitespace is invisible, and an invisible
# difference between "empty" and "empty-looking" is the last thing this header
# needs.
field() {
  if [ -z "$2" ]; then printf '%s:\n' "$1"; else printf '%-9s %s\n' "$1:" "$2"; fi
}

project_file() {
  field project "$NAME"
  field slug "$SLUG"
  field status "$STATUS"
  field as-of "$AS_OF"
  field src "$SRC"
  printf '\n# Claim patterns\n'
  field jira "$JIRA"
  field repos "$REPOS"
  field slack "$SLACK"
  field keywords "$KEYWORDS"
  field people "$PEOPLE"
  printf '\n## Goal\n\n%s\n' "$GOAL"
  if [ -n "$END_STATE" ]; then
    printf '\n## End state\n\n%s\n' "$END_STATE"
  fi
  printf '\n## Provenance of this header\n\n'
  if [ -n "$CONSULTED" ]; then
    printf 'Sources read when this project was opened: %s.\n' "$CONSULTED"
  else
    printf 'No source system was read when this project was opened.\n'
  fi
  if [ -n "$UNREACHABLE" ]; then
    printf 'Could not reach: %s. The claim patterns above are therefore partial —\n' "$UNREACHABLE"
    printf 'sb-sync should revisit them once those sources are reachable. An\n'
    printf 'undeclared partial sweep is the failure, not a partial sweep (design §8.8).\n'
  fi
  if [ "$patterns_given" -eq 0 ]; then
    printf '\nEvery claim pattern above is empty, deliberately: nothing justified one\n'
    printf 'yet. This project is reachable by name (`--mention %s`) and by hand,\n' "$SLUG"
    printf 'and will claim nothing on its own until a pattern is filled in. An empty\n'
    printf 'line is honest; a guessed one would poison routing for months.\n'
  fi
  if [ -n "$NOTES" ]; then
    printf '\n## Notes\n\n%s\n' "$NOTES"
  fi
  printf '\n---\n\n'
  printf 'Keep this file short. It is loaded into context whenever anything under\n'
  printf 'this project is read, so it holds the header and the current state; the\n'
  printf 'append-only stream of facts lives in `log.md` beside it.\n'
}

if [ "$DRY" -eq 1 ]; then
  printf '=== would create projects/%s/CLAUDE.md\n' "$SLUG"
  project_file
  printf '\n=== would register at root (CLAUDE.md, under ## Active portfolio)\n%s\n' "$ROOT_LINE"
  printf '\n=== root context would be %d/%d lines, %d/%d resident projects\n' \
    "$prospective" "$BUDGET" "$((resident + 1))" "$CAP"
  [ -z "$overlap" ] || printf '\nwarning: keywords already used by another project — %s\n' "$overlap"
  exit 0
fi

# --- write --------------------------------------------------------------------
mkdir -p "$PDIR"
project_file > "$PDIR/CLAUDE.md"
printf 'created: projects/%s/CLAUDE.md\n' "$SLUG"

ins=$(awk '
  /^## Active portfolio/ { insec = 1; last = NR; next }
  insec && /^## /         { insec = 0 }
  insec && NF            { last = NR }
  END { print last + 0 }
' "$ROOT")
ph=$(awk '/_none yet/ { print NR; exit }' "$ROOT")
[ -n "$ph" ] || ph=0

tmp="$ROOT.sb-new-project.$$"
awk -v ins="$ins" -v ph="$ph" -v line="$ROOT_LINE" '
  { if (NR != ph) print }
  NR == ins { print line }
' "$ROOT" > "$tmp" && mv "$tmp" "$ROOT"
printf 'registered: %s\n' "$ROOT_LINE"

now=$(awk 'END { print NR }' "$ROOT")
printf 'root context: %d/%d lines, %d/%d resident projects\n' "$now" "$BUDGET" "$((resident + 1))" "$CAP"
[ -z "$overlap" ] || printf 'warning: these keywords are already used by another project — %s. Tier 2 needs a margin over the runner-up (design §6), so items matching both will go to inbox/ rather than to either.\n' "$overlap" >&2
if [ "$patterns_given" -eq 0 ]; then
  printf 'note: every claim pattern is empty, so this project will claim nothing on its own. That is a legitimate state for work still in design (design §10 D3) — fill a pattern in when one is justified, not before.\n'
fi
