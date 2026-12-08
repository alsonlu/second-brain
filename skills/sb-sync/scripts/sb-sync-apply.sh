#!/usr/bin/env bash
#
# sb-sync-apply.sh — record what a sync run found, for one project.
#
# **This is the first code in the project that writes the store from external
# evidence, which makes it the first that can silently damage it** (design §7).
# Every guard below exists because of that, and none of them is a style choice:
#
#   1. IT FLAGS. IT DOES NOT DELETE AND IT DOES NOT CORRECT. There is no mode
#      that edits or removes an existing line; the only write to a fact stream
#      goes through sb-capture's `sb-append.sh`, which appends. A sync that
#      rewrites the store destroys the original wording, which is provenance
#      collapse (§8.6), and it does so in the one skill with no human reading
#      each item.
#   2. A FLAG NAMES WHICH SOURCES WERE SEARCHED, AND WHICH COULD NOT BE REACHED.
#      With six systems searchable, "no trace of this project" is only a signal
#      if you know where you looked. `--searched` is therefore required for any
#      conclusion about absence, and a conclusion of absence with nothing
#      searched is refused outright (§8.8).
#   3. `src: captain` IS NEVER DEMOTED FOR LACK OF EVIDENCE (§10 D3). This script
#      cannot change a project's `status:` or its `src:` at all. A project that
#      verified against nothing gets a flag saying so, which the captain reads;
#      it does not get archived by a script that failed to find it.
#   4. `as-of:` IS RESTAMPED ONLY ON A COMPLETE SWEEP. Restamping after a run
#      that could not reach Slack would mark the project fresh having not looked
#      — an undeclared partial sweep, which §8.8 names as the failure rather
#      than the partial sweep itself. `--unreachable` therefore blocks the
#      restamp, loudly, and the old stamp survives so the next run still knows
#      the project is stale.
#   5. THE ROOT-CONTEXT BUDGET IS A LOUD FAILURE (§5, §10 D1). Checked before
#      the write, refused with a reason, never a silent 61st line.
#   6. NOTHING CHANGED MEANS NOTHING COMMITTED. A commit per run regardless of
#      findings makes `git log` useless for the one question local git is here
#      to answer — when did this become wrong (§8.1).
#
# Usage:
#   sb-sync-apply.sh --project SLUG --searched LIST [options]
#
#   --project SLUG      the project this run looked at
#   --searched LIST     comma list of sources actually read this run. Required.
#                       `none` is accepted and is honest, but it blocks every
#                       conclusion about absence.
#   --unreachable LIST  comma list of sources that could not be reached. Any
#                       value makes the sweep partial and blocks the restamp.
#   --found TEXT        something the run verified. Repeatable. Appended as a
#                       fact with its own src:.
#   --src SRC           the src: for the NEXT --found or --drift only. Consumed
#                       by it, so each finding states its own evidence and a
#                       src: cannot leak silently onto a later, unrelated one.
#                       A --drift with no --src before it is recorded as
#                       `src: sb-sync` — the agent's own reading, which is what
#                       it is.
#   --drift TEXT        a difference between the store and the sources.
#                       Repeatable. Appended as an inference — the agent's
#                       reading, labelled as such forever (§8.6).
#   --no-trace          this run found no trace of the project anywhere it
#                       looked. Refused unless --searched names something.
#   --restamp DATE      restamp the project's as-of: to DATE. Refused when
#                       --unreachable is non-empty.
#   --commit            commit the workspace afterwards, and only if something
#                       actually changed.
#   --dry-run           print every line it would write; write nothing
#   --workspace PATH    default $SB_WORKSPACE or ~/Documents/workspace/second-brain
#
# Env: SB_LINE_BUDGET (default 60)
#
# Exit: 0 applied (including "nothing to apply"), 1 usage error,
#       2 refused — and when it refuses, nothing was written.
#
# Strictly local. Takes findings as arguments and calls no source system: the
# agent reads the sources, this script records what it says it found.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
APPEND="$HERE/../../sb-capture/scripts/sb-append.sh"

usage() {
  cat >&2 <<'USAGE'
usage: sb-sync-apply.sh --project SLUG --searched LIST
         [--unreachable LIST] [--src SRC --found TEXT]... [--drift TEXT]...
         [--no-trace] [--restamp YYYY-MM-DD] [--commit] [--dry-run]
         [--workspace PATH]
USAGE
  exit 1
}
refuse() { printf 'refused: %s\n' "$1" >&2; exit 2; }

WORKSPACE="${SB_WORKSPACE:-$HOME/Documents/workspace/second-brain}"
BUDGET="${SB_LINE_BUDGET:-60}"
TODAY="${SB_TODAY:-$(date +%Y-%m-%d)}"
SLUG=""; SEARCHED=""; UNREACHABLE=""; RESTAMP=""
NO_TRACE=0; COMMIT=0; DRY=0
PENDING_SRC=""
ITEMS=()   # kind<TAB>src<TAB>text

while [ "$#" -gt 0 ]; do
  case "$1" in
    --project)     [ "$#" -ge 2 ] || usage; SLUG="$2"; shift 2 ;;
    --searched)    [ "$#" -ge 2 ] || usage; SEARCHED="$2"; shift 2 ;;
    --unreachable) [ "$#" -ge 2 ] || usage; UNREACHABLE="$2"; shift 2 ;;
    --src)         [ "$#" -ge 2 ] || usage; PENDING_SRC="$2"; shift 2 ;;
    --found)       [ "$#" -ge 2 ] || usage
                   [ -n "$PENDING_SRC" ] || { printf 'sb-sync-apply.sh: --found needs a --src before it — an unstamped fact becomes stale confidence with no way to check it (design §8.1)\n' >&2; exit 1; }
                   ITEMS+=("fact	$PENDING_SRC	$2"); PENDING_SRC=""; shift 2 ;;
    --drift)       [ "$#" -ge 2 ] || usage
                   ITEMS+=("inference	${PENDING_SRC:-sb-sync}	$2"); PENDING_SRC=""; shift 2 ;;
    --restamp)     [ "$#" -ge 2 ] || usage; RESTAMP="$2"; shift 2 ;;
    --workspace)   [ "$#" -ge 2 ] || usage; WORKSPACE="$2"; shift 2 ;;
    --no-trace)    NO_TRACE=1; shift ;;
    --commit)      COMMIT=1; shift ;;
    --dry-run)     DRY=1; shift ;;
    *) usage ;;
  esac
done

[ -n "$SLUG" ] || { printf 'sb-sync-apply.sh: --project is required\n' >&2; usage; }
# Required, with no default. A run that does not say where it looked cannot be
# read later, and "I assumed it searched everything" is how a partial sweep
# becomes a conclusion (§8.8).
[ -n "$SEARCHED" ] || { printf 'sb-sync-apply.sh: --searched is required — a finding that does not say which sources were read cannot be weighed, and absence of findings in an unnamed set of sources means nothing (design §8.8)\n' >&2; exit 1; }
if [ -n "$RESTAMP" ]; then
  case "$RESTAMP" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
    *) printf 'sb-sync-apply.sh: --restamp must be YYYY-MM-DD (got: %s)\n' "$RESTAMP" >&2; exit 1 ;;
  esac
fi

[ -d "$WORKSPACE" ] || refuse "no workspace at $WORKSPACE — run scripts/sb-init-workspace.sh first"
PDIR="$WORKSPACE/projects/$SLUG"
PFILE="$PDIR/CLAUDE.md"
[ -d "$PDIR" ] || refuse "no such project: projects/$SLUG. sb-sync refreshes projects that exist; it does not create them — sb-project and sb-bootstrap do, with the captain in the loop."
[ -f "$PFILE" ] || refuse "projects/$SLUG has no CLAUDE.md — its header is what a sync verifies against, so there is nothing to sync. Open it with sb-project."
[ -x "$APPEND" ] || refuse "cannot run $APPEND — every store write goes through sb-capture's appender so that this script has no way to rewrite a line"

# --- the guards, all before any write ---------------------------------------
case "$SEARCHED" in
  none|NONE|"") SEARCHED_ANY=0 ;;
  *)            SEARCHED_ANY=1 ;;
esac

if [ "$NO_TRACE" -eq 1 ] && [ "$SEARCHED_ANY" -eq 0 ]; then
  refuse "--no-trace with --searched none is not a finding, it is a run that did not happen. \"No trace of this project\" is only a signal if the set of places looked at is known (design §8.8) — and this is the shape of the failure that would eventually get a live project archived."
fi

PARTIAL=0
[ -z "$UNREACHABLE" ] || PARTIAL=1

if [ -n "$RESTAMP" ] && [ "$PARTIAL" -eq 1 ]; then
  refuse "$(printf 'will not restamp as-of: to %s — this run could not reach: %s.\nRestamping marks the project verified as of that date; doing it after a partial sweep is the undeclared partial sweep that design §8.8 names as the failure. The old stamp survives on purpose, so the next run still knows this project is stale. Re-run when those sources are reachable, or drop --restamp and let the flag stand.' "$RESTAMP" "$UNREACHABLE")"
fi
if [ -n "$RESTAMP" ] && [ "$SEARCHED_ANY" -eq 0 ]; then
  refuse "will not restamp as-of: to $RESTAMP after searching nothing. A stamp asserts that someone looked."
fi

# The root-context budget, checked before the write rather than discovered after
# (§10 D1). sb-sync does not add portfolio lines, but it is the skill that runs
# unattended, so it is the one that must notice the file has drifted over.
ROOT="$WORKSPACE/CLAUDE.md"
if [ -f "$ROOT" ]; then
  root_lines=$(awk 'END { print NR }' "$ROOT")
  if [ "$root_lines" -gt "$BUDGET" ]; then
    refuse "$(printf 'the root context is %d lines against a budget of %d (design §10 D1) — nothing was written.\nEvery session pays for that file, and a sync run is the wrong place to quietly make it worse. Archive a project or trim the file, then re-run. Do not raise the budget.' "$root_lines" "$BUDGET")"
  fi
fi

# --- compose what will be written -------------------------------------------
PROVENANCE="sources searched: $SEARCHED"
[ -z "$UNREACHABLE" ] || PROVENANCE="$PROVENANCE; unreachable: $UNREACHABLE"

if [ "$NO_TRACE" -eq 1 ]; then
  # A flag, never a verdict. The wording matters: it says what was looked at and
  # what was not found, and it explicitly does not conclude the project is dead.
  ITEMS+=("inference	sb-sync	no trace of this project found in: $SEARCHED (window per sb-sync-plan). This is a flag, not a verdict — a project can be real, active and invisible to its own claim patterns, and src: captain stands on the captain's word alone. Check the claim patterns before the project.")
fi

written=0
printed=0
APPEND_ARGS_COMMON=(--workspace "$WORKSPACE" --dest "projects/$SLUG" --as-of "$TODAY")
[ -z "$UNREACHABLE" ] || APPEND_ARGS_COMMON+=(--sources-unreachable "$UNREACHABLE")

emit() { # emit <kind> <src> <text>
  local kind="$1" src="$2" text="$3"
  local args=("${APPEND_ARGS_COMMON[@]}" --kind "$kind" --src "$src" --text "$text ($PROVENANCE)")
  args+=(--dest-reason "re-verified by sb-sync against projects/$SLUG's own claim patterns — $PROVENANCE")
  [ "$DRY" -eq 0 ] || args+=(--dry-run)
  if "$APPEND" "${args[@]}"; then
    return 0
  fi
  return 1
}

if [ "${#ITEMS[@]}" -eq 0 ]; then
  printf 'project=%s\nitems=0\nwritten=0\nrestamped=false\ncommitted=false\n' "$SLUG"
  printf 'note=nothing to record for %s — the run looked (%s) and found nothing worth a line. That is a clean result, not a failure, and it is why no commit happens.\n' "$SLUG" "$SEARCHED"
  exit 0
fi

for item in "${ITEMS[@]}"; do
  kind="${item%%	*}"; rest="${item#*	}"
  src="${rest%%	*}"; text="${rest#*	}"
  if [ "$DRY" -eq 1 ]; then
    printf '=== would append (%s, src: %s)\n' "$kind" "$src"
  fi
  if out=$(emit "$kind" "$src" "$text" 2>&1); then
    printf '%s\n' "$out"
    case "$out" in
      *appended=true*) written=$((written + 1)) ;;
    esac
    printed=$((printed + 1))
  else
    printf '%s\n' "$out" >&2
    refuse "the appender refused item: $text"
  fi
done

# --- the restamp, which is the only edit to an existing file ------------------
restamped=false
if [ -n "$RESTAMP" ]; then
  if [ "$DRY" -eq 1 ]; then
    printf '=== would restamp projects/%s/CLAUDE.md as-of: to %s\n' "$SLUG" "$RESTAMP"
    restamped=would
  else
    # Only the `as-of:` line in the header, and only its date. Nothing else in
    # the file is touched — not status:, not src:, not a claim pattern, not a
    # logged fact. A sync that could rewrite those could quietly undo the
    # captain's own words.
    tmp="$PFILE.sb-sync.$$"
    awk -v stamp="$RESTAMP" '
      BEGIN { done = 0; inhdr = 1 }
      inhdr && /^##[[:space:]]/ { inhdr = 0 }
      inhdr && !done && /^as-of:/ { printf "%-9s %s\n", "as-of:", stamp; done = 1; next }
      { print }
      END { if (!done) printf "sb-sync-apply.sh: no as-of: line in the header to restamp\n" > "/dev/stderr" }
    ' "$PFILE" > "$tmp" && mv "$tmp" "$PFILE"
    restamped=true
    printf 'restamped: projects/%s/CLAUDE.md as-of: %s (complete sweep of %s)\n' "$SLUG" "$RESTAMP" "$SEARCHED"
  fi
elif [ "$PARTIAL" -eq 1 ]; then
  printf 'not restamped: this run could not reach %s, so the old as-of: stands and this project stays stale until a complete sweep. An undeclared partial sweep is the failure, not a partial sweep (design §8.8).\n' "$UNREACHABLE"
fi

# --- commit, only if something actually changed ------------------------------
committed=false
if [ "$COMMIT" -eq 1 ] && [ "$DRY" -eq 0 ]; then
  if ! git -C "$WORKSPACE" rev-parse --git-dir >/dev/null 2>&1; then
    printf 'not committed: %s is not a git repository. The findings are written; history is not available for them.\n' "$WORKSPACE" >&2
  elif [ -z "$(git -C "$WORKSPACE" status --porcelain 2>/dev/null)" ]; then
    printf 'not committed: nothing changed. A commit per run regardless of findings makes git log useless for the one question it is here to answer.\n'
  else
    git -C "$WORKSPACE" add -A >/dev/null 2>&1
    if git -C "$WORKSPACE" commit -q -m "sb-sync: $SLUG — $written line(s), searched $SEARCHED${UNREACHABLE:+, unreachable $UNREACHABLE}" >/dev/null 2>&1; then
      committed=true
      printf 'committed: sb-sync %s\n' "$SLUG"
    else
      printf 'not committed: git refused the commit. The findings are written.\n' >&2
    fi
  fi
fi

printf 'project=%s\nitems=%s\nwritten=%s\nrestamped=%s\ncommitted=%s\nsearched=%s\nunreachable=%s\npartial=%s\n' \
  "$SLUG" "${#ITEMS[@]}" "$written" "$restamped" "$committed" "$SEARCHED" "$UNREACHABLE" \
  "$([ "$PARTIAL" -eq 1 ] && printf true || printf false)"
