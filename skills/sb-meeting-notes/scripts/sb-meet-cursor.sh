#!/usr/bin/env bash
#
# sb-meet-cursor.sh — what has already been ingested, per occurrence.
#
# ===========================================================================
# THE BUG THIS SCRIPT EXISTS TO MAKE IMPOSSIBLE
#
# So a processed-set cursor keyed on file id marks a whole series done after its
# *first* occurrence, and silently ingests nothing from it again, forever.
# Nothing errors. The skill reports success, the series looks processed, and
# every subsequent week of that meeting is lost without a trace — which is the
# shape of every failure mode in §8.
#
# **The unit of work is an occurrence, not a file.** Every operation here is
# keyed on the pair (document, occurrence). There is deliberately no way to ask
# this script whether a *document* is done, because that question has no correct
# answer for a series that is still growing.
#
# AND THE SECOND VERSION OF THE SAME BUG, which the obvious fix walks into:
# a single "last occurrence processed" date, advanced after a newest-first
# capped run, loses every older occurrence in the same document. Process
# 2026-09-15 out of a document also holding 09-01 and 09-08, set the watermark
# to 09-15, and those two are now behind it — unreachable, silently, forever.
#
# So what is stored is the set of (document, occurrence) pairs actually
# ingested, and the watermark is **derived**: the newest date below which
# nothing is left unprocessed. Reporting it is useful to a human; deciding with
# it is not, and `pending` does not. One line per occurrence ever processed is
# a few hundred lines for years of a weekly, which is not a size problem worth
# trading correctness for.
# ===========================================================================
#
# State lives in `<workspace>/.sb/meeting-cursor.tsv`, one record per line:
#   <document-id>\t<occurrence-date>\t<date-marked>
# It is append-only, diffable, and outside the PARA tree on purpose — it is
# machinery, not a fact about the captain's work, and nothing should route to it.
#
# Modes:
#   sb-meet-cursor.sh pending --doc ID --occurrences LIST [--cap N]
#       which occurrences in LIST have not been ingested, newest first.
#       Whatever a cap excludes is printed; nothing is dropped silently.
#   sb-meet-cursor.sh mark --doc ID --occurrence DATE [--occurrence DATE]...
#       record occurrences as ingested. Idempotent.
#   sb-meet-cursor.sh status --doc ID [--occurrences LIST]
#       what is recorded for one document, and the derived watermark.
#   sb-meet-cursor.sh docs
#       every document with any recorded occurrence.
#
# Env: SB_WORKSPACE, SB_TODAY
#
# Exit: 0 fine, 1 usage error, 2 no workspace.
#
# Strictly local. Reads and writes one local TSV and calls no source system.

set -u

usage() {
  cat >&2 <<'USAGE'
usage:
  sb-meet-cursor.sh pending --doc ID --occurrences YYYY-MM-DD,... [--cap N]
  sb-meet-cursor.sh mark    --doc ID --occurrence YYYY-MM-DD [--occurrence ...]
  sb-meet-cursor.sh status  --doc ID [--occurrences YYYY-MM-DD,...]
  sb-meet-cursor.sh docs
  (all modes: [--workspace PATH])
USAGE
  exit 1
}

[ "$#" -ge 1 ] || usage
MODE="$1"; shift
case "$MODE" in pending|mark|status|docs) ;; *) usage ;; esac

WORKSPACE="${SB_WORKSPACE:-$HOME/Documents/workspace/second-brain}"
TODAY="${SB_TODAY:-$(date +%Y-%m-%d)}"
DOC=""; OCCS=""; CAP=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --doc)         [ "$#" -ge 2 ] || usage; DOC="$2"; shift 2 ;;
    --occurrences) [ "$#" -ge 2 ] || usage; OCCS="$OCCS,$2"; shift 2 ;;
    --occurrence)  [ "$#" -ge 2 ] || usage; OCCS="$OCCS,$2"; shift 2 ;;
    --cap)         [ "$#" -ge 2 ] || usage; CAP="$2"; shift 2 ;;
    --workspace)   [ "$#" -ge 2 ] || usage; WORKSPACE="$2"; shift 2 ;;
    *) usage ;;
  esac
done
OCCS="${OCCS#,}"

case "$CAP" in *[!0-9]*) printf 'sb-meet-cursor.sh: --cap must be a whole number (got: %s)\n' "$CAP" >&2; exit 1 ;; esac
[ -d "$WORKSPACE" ] || { printf 'sb-meet-cursor.sh: no workspace at %s\n' "$WORKSPACE" >&2; exit 2; }

STATE_DIR="$WORKSPACE/.sb"
STATE="$STATE_DIR/meeting-cursor.tsv"
# Scratch goes to $TMPDIR, never into the workspace. The workspace holds the
# captain's facts and one cursor file; it is not a place to leave debris.
SCRATCH="${TMPDIR:-/tmp}/sb-meet-cursor.$$"
trap 'rm -f "$SCRATCH".*' EXIT

# A document id is used as a key, so it may not contain the field separator or a
# newline. Refused rather than mangled: a truncated key silently merges two
# series' cursors, and then both lose occurrences.
case "$DOC" in
  *"	"*|*"
"*) printf 'sb-meet-cursor.sh: a document id may not contain a tab or a newline — it is the cursor key, and a mangled key silently merges two series\n' >&2; exit 1 ;;
esac

# Normalise and validate a comma/space list of ISO dates. An occurrence that is
# not a date cannot be ordered against a watermark, so it is refused rather than
# sorted lexically next to one.
# The awk is the last command on purpose: ending the pipeline with `sort` would
# mask its exit status, and a silently-dropped bad date is exactly the class of
# failure this skill exists to avoid. Sorting happens in a second step.
norm_occs() {
  local ok
  ok=$(printf '%s' "$1" | tr ', ' '\n\n' | awk '
    /^$/ { next }
    /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/ { print; next }
    { printf "sb-meet-cursor.sh: not an occurrence date: %s\n", $0 > "/dev/stderr"; bad = 1 }
    END { if (bad) exit 1 }
  ') || return 1
  printf '%s\n' "$ok" | grep . | sort -u
}

if [ "$MODE" = "docs" ]; then
  if [ ! -f "$STATE" ]; then
    printf 'docs=0\n'
    printf 'note=nothing has been ingested yet — no cursor file at %s. A first run with an empty cursor is normal, not an error.\n' "${STATE#"$WORKSPACE"/}"
    exit 0
  fi
  printf 'docs=%s\n' "$(awk -F'\t' '$1 ~ /^#/ { next } NF >= 2 { seen[$1] = 1 } END { print length(seen) }' "$STATE")"
  awk -F'\t' '
    $1 ~ /^#/ { next }
    NF >= 2 { n[$1]++; if (max[$1] == "" || $2 > max[$1]) max[$1] = $2 }
    END { for (d in n) printf "doc=%s\toccurrences=%d\tnewest=%s\n", d, n[d], max[d] }
  ' "$STATE" | sort
  exit 0
fi

[ -n "$DOC" ] || { printf 'sb-meet-cursor.sh: --doc is required\n' >&2; usage; }

recorded() {
  [ -f "$STATE" ] || return 0
  awk -F'\t' -v doc="$DOC" '$1 ~ /^#/ { next } $1 == doc && NF >= 2 { print $2 }' "$STATE" | sort -u
}

# The watermark is DERIVED, never stored and never used to decide anything: the
# newest date below which no known occurrence is unprocessed. It exists so a
# human can read "this series is caught up to the 8th" in one line.
derive_watermark() { # derive_watermark <known-list-file> <recorded-list-file>
  awk '
    NR == FNR { rec[$0] = 1; next }
    { known[++n] = $0 }
    END {
      wm = "NONE"
      for (i = 1; i <= n; i++) {
        if (!(known[i] in rec)) break
        wm = known[i]
      }
      print wm
    }
  ' "$2" "$1"
}

case "$MODE" in
  mark)
    [ -n "$OCCS" ] || { printf 'sb-meet-cursor.sh: mark needs at least one --occurrence\n' >&2; usage; }
    want=$(norm_occs "$OCCS") || exit 1
    mkdir -p "$STATE_DIR"
    if [ ! -f "$STATE" ]; then
      # Bootstrapping fallback: the absence of the cursor is the normal state of
      # a workspace that has never ingested a transcript.
      printf '# sb-meeting-notes cursor — one record per (document, occurrence) ingested.\n' > "$STATE"
      printf '# The key is the PAIR. A cursor keyed on document id alone marks a recurring\n' >> "$STATE"
      printf '# series done after its first occurrence and never ingests from it again.\n' >> "$STATE"
      printf '# doc-id\toccurrence\tmarked-on\n' >> "$STATE"
      printf 'created: %s\n' "${STATE#"$WORKSPACE"/}"
    fi
    have=$(recorded)
    added=0; already=0
    for occ in $want; do
      if printf '%s\n' "$have" | grep -qxF "$occ"; then
        already=$((already + 1))
        continue
      fi
      printf '%s\t%s\t%s\n' "$DOC" "$occ" "$TODAY" >> "$STATE"
      added=$((added + 1))
    done
    printf 'doc=%s\nmarked=%s\nalready_recorded=%s\n' "$DOC" "$added" "$already"
    printf 'total_recorded=%s\n' "$(recorded | grep -c . || true)"
    ;;

  pending)
    [ -n "$OCCS" ] || { printf 'sb-meet-cursor.sh: pending needs --occurrences — the occurrences found in the document this run. Without them there is nothing to compare the cursor against, and "no pending work" would be a guess.\n' >&2; usage; }
    known=$(norm_occs "$OCCS") || exit 1
    have=$(recorded)
    printf '%s\n' "$known" | grep . | sort > "$SCRATCH.known"
    printf '%s\n' "$have"  | grep . | sort > "$SCRATCH.have"
    pend=$(comm -23 "$SCRATCH.known" "$SCRATCH.have" | sort -r)
    wm=$(derive_watermark "$SCRATCH.known" "$SCRATCH.have")

    nknown=$(printf '%s\n' "$known" | grep -c . || true)
    nhave=$(printf '%s\n' "$have" | grep -c . || true)
    npend=$(printf '%s\n' "$pend" | grep -c . || true)

    printf 'doc=%s\n' "$DOC"
    printf 'occurrences_in_document=%s\n' "$nknown"
    printf 'already_ingested=%s\n' "$nhave"
    printf 'watermark=%s\n' "$wm"
    printf 'pending_total=%s\n' "$npend"

    take="$pend"
    dropped=""
    if [ "$CAP" -gt 0 ] && [ "$npend" -gt "$CAP" ]; then
      take=$(printf '%s\n' "$pend" | sed -n "1,${CAP}p")
      dropped=$(printf '%s\n' "$pend" | sed -n "$((CAP + 1)),\$p" | tr '\n' ',' | sed 's/,$//')
    fi
    printf 'cap=%s\n' "$CAP"
    printf 'pending_now=%s\n' "$(printf '%s\n' "$take" | grep -c . || true)"
    printf '%s\n' "$take" | grep . | while IFS= read -r occ; do printf 'pending=%s\n' "$occ"; done
    if [ -n "$dropped" ]; then
      # Newest-first and capped, so what is deferred is the oldest — and it stays
      # reachable, because the cursor records pairs rather than advancing a single
      # date past them. Printed anyway: a run that silently deferred half a series
      # reads as a complete one.
      printf 'deferred=%s\n' "$dropped"
      printf 'deferred_note=these occurrences were NOT ingested this run and remain pending — they stay reachable because the cursor records occurrences, not a single high-water date. Say they were deferred rather than implying the series is caught up.\n'
    else
      printf 'deferred=\n'
    fi
    if [ "$npend" -eq 0 ] && [ "$nknown" -gt 0 ]; then
      printf 'note=every occurrence currently in this document has been ingested. This is NOT the same as the document being done: a recurring series grows, and the next occurrence appears in this same file.\n'
    fi
    ;;

  status)
    have=$(recorded)
    nhave=$(printf '%s\n' "$have" | grep -c . || true)
    printf 'doc=%s\n' "$DOC"
    printf 'already_ingested=%s\n' "$nhave"
    printf '%s\n' "$have" | grep . | while IFS= read -r occ; do printf 'ingested=%s\n' "$occ"; done
    if [ -n "$OCCS" ]; then
      known=$(norm_occs "$OCCS") || exit 1
      printf '%s\n' "$known" | grep . | sort > "$SCRATCH.known"
      printf '%s\n' "$have"  | grep . | sort > "$SCRATCH.have"
      printf 'watermark=%s\n' "$(derive_watermark "$SCRATCH.known" "$SCRATCH.have")"
    else
      printf 'watermark=undetermined\n'
      printf 'watermark_note=a watermark is only meaningful against the occurrences actually in the document — pass --occurrences to derive one. There is deliberately no way to ask whether this DOCUMENT is done, because for a growing series that question has no correct answer.\n'
    fi
    ;;
esac
