#!/usr/bin/env bash
#
# sb-vintage.sh — how old is the evidence behind a proposal, and what may be
# claimed on it.
#
# Usage:
#   sb-vintage.sh --today YYYY-MM-DD [options]
#
#   --newest DATE       newest piece of evidence found. Omit if none was.
#   --oldest DATE       oldest piece of evidence found. Defaults to --newest.
#   --count N           how many pieces of evidence. Default 0.
#   --label TEXT        what this proposal is called, for the output lines.
#
# Output (key=value): the measured span, a `vintage=`, a `verdict=`, and
# `evidence_range=` — the line every proposal must carry (§7, step 6).
#
# Env: SB_TODAY, SB_VINTAGE_CURRENT_DAYS (30), SB_VINTAGE_HISTORIC_DAYS (90)
#
# Exit: 0 assessed, 1 usage error. It never refuses to assess: a verdict of
# `do-not-propose` is the answer, not an error.
#
# Strictly local. The agent does the sweep; this weighs the dates it comes back
# with. Date arithmetic comes from scripts/sb-window.sh, the only copy.

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
WINDOW="$HERE/../../../scripts/sb-window.sh"

usage() {
  cat >&2 <<'USAGE'
usage: sb-vintage.sh --today YYYY-MM-DD [--newest DATE] [--oldest DATE]
                     [--count N] [--named-by-captain] [--label TEXT]
USAGE
  exit 1
}

TODAY="${SB_TODAY:-$(date +%Y-%m-%d)}"
CURRENT_DAYS="${SB_VINTAGE_CURRENT_DAYS:-30}"
HISTORIC_DAYS="${SB_VINTAGE_HISTORIC_DAYS:-90}"
NEWEST=""; OLDEST=""; COUNT=0; NAMED=0; LABEL=""

while [ "$#" -gt 0 ]; do
  case "$1" in
    --today)   [ "$#" -ge 2 ] || usage; TODAY="$2"; shift 2 ;;
    --newest)  [ "$#" -ge 2 ] || usage; NEWEST="$2"; shift 2 ;;
    --oldest)  [ "$#" -ge 2 ] || usage; OLDEST="$2"; shift 2 ;;
    --count)   [ "$#" -ge 2 ] || usage; COUNT="$2"; shift 2 ;;
    --label)   [ "$#" -ge 2 ] || usage; LABEL="$2"; shift 2 ;;
    --named-by-captain) NAMED=1; shift ;;
    *) usage ;;
  esac
done

isdate() { case "$1" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) return 0 ;; *) return 1 ;; esac; }
isdate "$TODAY" || { printf 'sb-vintage.sh: --today must be YYYY-MM-DD (got: %s)\n' "$TODAY" >&2; exit 1; }
case "$COUNT" in *[!0-9]*) printf 'sb-vintage.sh: --count must be a whole number (got: %s)\n' "$COUNT" >&2; exit 1 ;; esac
[ -z "$NEWEST" ] || isdate "$NEWEST" || { printf 'sb-vintage.sh: --newest must be YYYY-MM-DD (got: %s)\n' "$NEWEST" >&2; exit 1; }
[ -z "$OLDEST" ] || isdate "$OLDEST" || { printf 'sb-vintage.sh: --oldest must be YYYY-MM-DD (got: %s)\n' "$OLDEST" >&2; exit 1; }
[ -x "$WINDOW" ] || { printf 'sb-vintage.sh: cannot run %s — the date arithmetic lives there and is not duplicated here\n' "$WINDOW" >&2; exit 1; }
[ -n "$OLDEST" ] || OLDEST="$NEWEST"

span() { "$WINDOW" span "$1" "$2" | sed -n 's/^days=//p'; }

[ -z "$LABEL" ] || printf 'label=%s\n' "$LABEL"
printf 'today=%s\n' "$TODAY"
printf 'evidence_count=%s\n' "$COUNT"
printf 'named_by_captain=%s\n' "$([ "$NAMED" -eq 1 ] && printf true || printf false)"

# --- no evidence at all -------------------------------------------------------
# A legitimate, recorded state, and the one the design is most insistent about:
# "Projects with no artifact evidence are legitimate and get src: captain" (§7,
# §10 D3). Design work and conversations leave no PRs.
if [ -z "$NEWEST" ] || [ "$COUNT" -eq 0 ]; then
  printf 'evidence_range=no artifact evidence found\n'
  printf 'newest_age_days=none\nspan_days=none\nvintage=none\n'
  if [ "$NAMED" -eq 1 ]; then
    printf 'verdict=propose-as-captain-word\n'
    printf 'src=captain\n'
    printf 'reason=the captain named this project and no artifact evidence was found. That is a legitimate, recorded state (design §10 D3): it stands on their word alone and is never demoted for lack of evidence. Write the claim patterns they can justify and leave the rest empty.\n'
    printf 'claim_patterns=ask; do not infer. An empty claim-pattern line is honest, a guessed one poisons routing for months.\n'
  else
    printf 'verdict=nothing-to-propose\n'
    printf 'reason=nobody named this and nothing supports it. There is no proposal here — not a weak one, none. Inventing a project from the absence of evidence is the inference-led bootstrap §7 rejects.\n'
  fi
  exit 0
fi

newest_age=$(span "$NEWEST" "$TODAY")
span_days=$(span "$OLDEST" "$NEWEST")

printf 'evidence_range=%s to %s (%s item(s), newest %s days before %s)\n' \
  "$OLDEST" "$NEWEST" "$COUNT" "$newest_age" "$TODAY"
printf 'newest=%s\noldest=%s\n' "$NEWEST" "$OLDEST"
printf 'newest_age_days=%s\n' "$newest_age"
printf 'span_days=%s\n' "$span_days"

# --- evidence dated in the future --------------------------------------------
if [ "$newest_age" -lt 0 ]; then
  printf 'vintage=impossible\n'
  printf 'verdict=do-not-propose\n'
  printf 'reason=the newest evidence is dated after today. Either the sweep picked up a scheduled item as though it had happened, or a date was misread. Both make every other date in this proposal untrustworthy — re-read the evidence before proposing anything from it.\n'
  exit 0
fi

# --- the vintage of the newest evidence --------------------------------------
# The newest date is what matters. Evidence that ENDS long ago is the signal; a
# project running since 2024 with a PR last week is simply a long project.
if [ "$newest_age" -le "$CURRENT_DAYS" ]; then
  VINTAGE=current
elif [ "$newest_age" -le "$HISTORIC_DAYS" ]; then
  VINTAGE=quiet
else
  VINTAGE=historic
fi
printf 'vintage=%s\n' "$VINTAGE"
printf 'vintage_thresholds=current<=%s days, quiet<=%s days, historic beyond\n' "$CURRENT_DAYS" "$HISTORIC_DAYS"

# A tight cluster of evidence that stops long ago is the §7 worked example
# exactly: a bounded, completed earlier phase that uses the current project's
# vocabulary. Reported separately from the vintage, because "old" and "old and
# self-contained" are different claims.
if [ "$VINTAGE" = "historic" ] && [ "$span_days" -le 120 ]; then
  printf 'shape=bounded-and-finished\n'
  printf 'shape_note=the evidence spans %s days and then stops %s days ago. That is the shape of a completed earlier phase, not of current work — §7 names this exact case: a sweep for a catalog migration returning January-March 2025 evidence about an earlier, narrower predecessor that had already finished.\n' "$span_days" "$newest_age"
elif [ "$VINTAGE" != "historic" ] && [ "$span_days" -gt 365 ]; then
  printf 'shape=long-running\n'
  printf 'shape_note=the evidence spans %s days and runs up to %s days ago, so this is a long-running project rather than old evidence. Old evidence inside a live span is history, not anachronism — but check whether the oldest items describe an earlier phase with a different scope before you let them set the goal.\n' "$span_days" "$newest_age"
else
  printf 'shape=ordinary\n'
fi

# Interview-led, evidence-assisted (§7). The same dates mean different things
# depending on whether the captain put this project on the list.
if [ "$NAMED" -eq 1 ]; then
  case "$VINTAGE" in
    current)
      printf 'verdict=propose-active\n'
      printf 'src=captain\n'
      printf 'reason=the captain named it and the evidence corroborates it. Propose it with the evidence range above, and let them confirm the claim patterns.\n'
      ;;
    quiet)
      printf 'verdict=propose-active-with-note\n'
      printf 'src=captain\n'
      printf 'reason=the captain named it, so it is active on their word (§10 D3) — but the newest evidence is %s days old. Propose it and say that out loud: either it is between phases, or the claim patterns you are about to write would not have found this week'"'"'s work either.\n' "$newest_age"
      ;;
    historic)
      printf 'verdict=propose-active-but-do-not-use-this-evidence-for-scope\n'
      printf 'src=captain\n'
      printf 'reason=the captain named it, so it is real and active on their word and is never demoted for lack of evidence (§10 D3). But the newest evidence is %s days old, so it very likely describes an EARLIER, NARROWER phase of the same thing (§7). Take the project from them and the claim patterns from them; do NOT take the goal, the end state or the keywords from this evidence. A well-cited card for finished work listed as active is the failure this check exists to prevent.\n' "$newest_age"
      printf 'claim_patterns=ask; evidence this old is more likely to name the previous phase than the current one.\n'
      ;;
  esac
else
  case "$VINTAGE" in
    current)
      printf 'verdict=propose-for-confirmation\n'
      printf 'reason=the captain did not name this, but the evidence is current. Propose it as a question with the evidence range above, and write nothing until they confirm. Evidence-assisted, never inference-led (§7).\n'
      ;;
    quiet)
      printf 'verdict=propose-for-confirmation-with-doubt\n'
      printf 'reason=the captain did not name this and the newest evidence is %s days old. Worth one question — "is this still a thing?" — and nothing more. If they do not recognise it, it is not a project.\n' "$newest_age"
      ;;
    historic)
      printf 'verdict=do-not-propose\n'
      printf 'reason=the captain did not name this and the newest evidence is %s days old. This is the §7 case: proposing it produces a confident, well-cited project card for work that finished. Mention it in one line as possibly-finished work they may want in archives/, and do not write a project file for it.\n' "$newest_age"
      printf 'offer=archives/ — as a question, in one line, not as a project\n'
      ;;
  esac
fi
