#!/usr/bin/env bash
#
# Tests skills/sb-meeting-notes/scripts/*.
#
# One property carries this whole suite, and it is the trap docs/design.md §5
# names: recurring meetings accumulate into ONE GROWING DOCUMENT PER SERIES,
# appended to per occurrence. A cursor keyed on file id therefore marks a series
# done after its first occurrence and silently ingests nothing from it again,
# forever — the skill reports success and every subsequent week is lost.
#
# So the central cases below are:
#   - a document that GROWS between runs still yields the new occurrence;
#   - a newest-first capped run does NOT strand the older occurrences, which is
#     the second version of the same bug that the obvious fix walks into;
#   - there is no way to ask whether a *document* is done.
#
# Everything runs offline against a temporary workspace.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
CURSOR="$HERE/../../skills/sb-meeting-notes/scripts/sb-meet-cursor.sh"
DOCH="$HERE/../../skills/sb-meeting-notes/scripts/sb-meet-doc.sh"
INIT="$HERE/../sb-init-workspace.sh"
NOW=2026-10-05

setup_tmp
printf 'test: sb-meeting-notes\n'

f() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }
pend_list() { printf '%s\n' "$1" | awk -F= '$1 == "pending" { print $2 }' | tr '\n' ' '; }

WS="$TMPROOT/ws"
"$INIT" "$WS" >/dev/null 2>&1
DOC="1AbCdEfGhIjKlMnOpQrStUvWxYz"

# =============================================================================
# THE TRAP: one growing document per series
# =============================================================================

# --- run 1: the series has two occurrences so far ----------------------------
out=$(SB_TODAY=2026-09-09 "$CURSOR" pending --workspace "$WS" --doc "$DOC" \
  --occurrences "2026-09-01,2026-09-08" 2>&1); rc=$?
assert_eq 0 "$rc" "asking a fresh cursor what is pending exits 0"
assert_eq "2" "$(f occurrences_in_document "$out")" "both occurrences in the document are seen"
assert_eq "0" "$(f already_ingested "$out")" "nothing is ingested yet"
assert_eq "NONE" "$(f watermark "$out")" "and the watermark is NONE rather than a date that implies progress"
assert_eq "2" "$(f pending_total "$out")" "both are pending"
assert_eq "2026-09-08 2026-09-01 " "$(pend_list "$out")" "newest first"

SB_TODAY=2026-09-09 "$CURSOR" mark --workspace "$WS" --doc "$DOC" \
  --occurrence 2026-09-01 --occurrence 2026-09-08 >/dev/null 2>&1
out=$(SB_TODAY=2026-09-09 "$CURSOR" pending --workspace "$WS" --doc "$DOC" \
  --occurrences "2026-09-01,2026-09-08" 2>&1)
assert_eq "0" "$(f pending_total "$out")" "once both are marked, nothing is pending"
assert_eq "2026-09-08" "$(f watermark "$out")" "and the derived watermark has caught up"
assert_contains "NOT the same as the document being done" "$out" \
  "and the cursor says so explicitly, because a series grows and this is where the trap bites"

# --- run 2: THE DOCUMENT GREW. Same file id, a third occurrence appended. ----
# This is the case a processed-set keyed on file id gets wrong: the document is
# "done", so nothing is ingested, forever, with no error anywhere.
out=$(SB_TODAY=2026-09-16 "$CURSOR" pending --workspace "$WS" --doc "$DOC" \
  --occurrences "2026-09-01,2026-09-08,2026-09-15" 2>&1)
assert_eq "3" "$(f occurrences_in_document "$out")" "the grown document has three occurrences"
assert_eq "1" "$(f pending_total "$out")" \
  "the new occurrence is pending even though this exact document was fully processed last run"
assert_eq "2026-09-15 " "$(pend_list "$out")" "and it is the new one"
assert_eq "2026-09-08" "$(f watermark "$out")" "the watermark still reads where the series was actually caught up to"

# --- run 3: it grew again, twice over ----------------------------------------
SB_TODAY=2026-09-16 "$CURSOR" mark --workspace "$WS" --doc "$DOC" --occurrence 2026-09-15 >/dev/null 2>&1
out=$(SB_TODAY=2026-09-30 "$CURSOR" pending --workspace "$WS" --doc "$DOC" \
  --occurrences "2026-09-01,2026-09-08,2026-09-15,2026-09-22,2026-09-29" 2>&1)
assert_eq "2" "$(f pending_total "$out")" "two more weeks of the same file are pending"
assert_eq "2026-09-29 2026-09-22 " "$(pend_list "$out")" "newest first, and only the unprocessed ones"

# =============================================================================
# THE SECOND VERSION OF THE SAME BUG: a capped newest-first run must not strand
# the older occurrences behind a single advancing date.
# =============================================================================
D2="2ZyXwVuTsRqPoNmLkJiHgFeDcBa"
out=$(SB_TODAY="$NOW" "$CURSOR" pending --workspace "$WS" --doc "$D2" \
  --occurrences "2026-08-04,2026-08-11,2026-08-18" --cap 1 2>&1)
assert_eq "3" "$(f pending_total "$out")" "all three are pending"
assert_eq "1" "$(f pending_now "$out")" "but the cap takes one"
assert_eq "2026-08-18 " "$(pend_list "$out")" "the newest"
assert_eq "2026-08-11,2026-08-04" "$(f deferred "$out")" "and names what it deferred"
assert_contains "were NOT ingested this run and remain pending" "$out" \
  "loudly — a run that silently deferred half a series reads as a complete one"

SB_TODAY="$NOW" "$CURSOR" mark --workspace "$WS" --doc "$D2" --occurrence 2026-08-18 >/dev/null 2>&1
out=$(SB_TODAY="$NOW" "$CURSOR" pending --workspace "$WS" --doc "$D2" \
  --occurrences "2026-08-04,2026-08-11,2026-08-18" 2>&1)
assert_eq "2" "$(f pending_total "$out")" \
  "the two older occurrences are STILL pending after the newest was processed — a single advancing date would have stranded them"
assert_eq "2026-08-11 2026-08-04 " "$(pend_list "$out")" "and both are still named"
assert_eq "NONE" "$(f watermark "$out")" \
  "the derived watermark refuses to advance past an unprocessed occurrence, so it cannot be used to strand one"

SB_TODAY="$NOW" "$CURSOR" mark --workspace "$WS" --doc "$D2" --occurrence 2026-08-04 >/dev/null 2>&1
out=$(SB_TODAY="$NOW" "$CURSOR" pending --workspace "$WS" --doc "$D2" \
  --occurrences "2026-08-04,2026-08-11,2026-08-18" 2>&1)
assert_eq "2026-08-04" "$(f watermark "$out")" "the watermark advances only through the contiguous run"
assert_eq "1" "$(f pending_total "$out")" "with the hole still pending"

# =============================================================================
# the cursor will not answer the question that has no answer
# =============================================================================
out=$(SB_TODAY="$NOW" "$CURSOR" status --workspace "$WS" --doc "$DOC" 2>&1)
assert_eq "3" "$(f already_ingested "$out")" "status reports what has been ingested for a document"
assert_eq "undetermined" "$(f watermark "$out")" "but will not derive a watermark against an unknown occurrence set"
assert_contains "no way to ask whether this DOCUMENT is done" "$out" \
  "and says outright that the document-level question has no correct answer for a growing series"

# the keyed-on-pair design, asserted against the state file itself
STATE="$WS/.sb/meeting-cursor.tsv"
assert_file "$STATE" "the cursor state is one local file"
assert_eq "3" "$(awk -F'\t' -v d="$DOC" '$1 == d && NF >= 2' "$STATE" | grep -c .)" \
  "one record per (document, occurrence) — not one per document"
assert_contains "The key is the PAIR" "$(cat "$STATE")" \
  "and the file says why, so a future hand-edit cannot collapse it back to a per-file set"
case "$STATE" in
  "$WS"/.sb/*) pass "the cursor lives outside the PARA tree — it is machinery, not a fact about their work" ;;
  *) failed "the cursor lives outside the PARA tree" "found at $STATE" ;;
esac
out=$(SB_TODAY="$NOW" "$CURSOR" docs --workspace "$WS" 2>&1)
assert_eq "2" "$(f docs "$out")" "docs lists every series with recorded occurrences"
assert_contains "$DOC" "$out" "naming them"

# marking twice is idempotent, which is what makes a crash between filing and
# marking cost one re-ingest rather than a lost series
out=$(SB_TODAY="$NOW" "$CURSOR" mark --workspace "$WS" --doc "$DOC" --occurrence 2026-09-15 2>&1)
assert_eq "0" "$(f marked "$out")" "marking an already-recorded occurrence adds nothing"
assert_eq "1" "$(f already_recorded "$out")" "and says it was already there"

# --- it refuses what it cannot order or key ----------------------------------
out=$(SB_TODAY="$NOW" "$CURSOR" pending --workspace "$WS" --doc "$DOC" --occurrences "last tuesday" 2>&1); rc=$?
assert_eq 1 "$rc" "an occurrence that is not a date is a usage error"
assert_contains "not an occurrence date: tuesday" "$out" "and the offending token is named"
out=$(SB_TODAY="$NOW" "$CURSOR" pending --workspace "$WS" --doc "$DOC" 2>&1); rc=$?
assert_eq 1 "$rc" "pending with no occurrence list is refused"
assert_contains "would be a guess" "$out" "because 'no pending work' derived from nothing is a guess"
out=$(SB_TODAY="$NOW" "$CURSOR" mark --workspace "$WS" --doc "$(printf 'a\tb')" --occurrence 2026-01-01 2>&1); rc=$?
assert_eq 1 "$rc" "a document id containing the field separator is refused"
assert_contains "silently merges two series" "$out" "because a mangled key loses occurrences from both"
out=$("$CURSOR" pending --workspace "$TMPROOT/absent" --doc x --occurrences 2026-01-01 2>&1); rc=$?
assert_eq 2 "$rc" "a missing workspace is refused"
out=$("$CURSOR" sideways 2>&1); rc=$?
assert_eq 1 "$rc" "an unknown mode is a usage error"

# a workspace that has never ingested anything is not an error
FRESH="$TMPROOT/fresh"
"$INIT" "$FRESH" >/dev/null 2>&1
out=$("$CURSOR" docs --workspace "$FRESH" 2>&1); rc=$?
assert_eq 0 "$rc" "a workspace with no cursor file exits 0"
assert_eq "0" "$(f docs "$out")" "reporting nothing ingested"
assert_contains "is normal, not an error" "$out" "and saying that is normal"

# =============================================================================
# sb-meet-doc.sh — loose titles, and occurrences inside the document
# =============================================================================
# §5: at least three naming forms for the same kind of document, so matching
# must be loose. Two spellings treated as two series means one of them quietly
# accumulates no cursor.
for t in "Notes - Weekly Platform Sync" "[notes] Weekly Platform Sync" \
         "[Notes] Weekly Platform Sync" "Weekly Platform Sync" \
         "Transcript: Weekly Platform Sync" "Notes - Weekly Platform Sync - 2026-09-08"; do
  out=$("$DOCH" title "$t" 2>&1)
  assert_eq "weekly-platform-sync" "$(f series_slug "$out")" "'$t' resolves to one series"
done
out=$("$DOCH" title "[Notes] Weekly Platform Sync" 2>&1)
assert_eq "bracketed" "$(f form "$out")" "the naming form it matched is reported, so a new form is noticeable"
assert_eq "Weekly Platform Sync" "$(f series "$out")" "and the series keeps the captain's own wording"

# a title that is only a prefix names no series, and is not slugged into one
out=$("$DOCH" title "[Notes]" 2>&1)
assert_eq "" "$(f series_slug "$out")" "a bare prefix produces no slug"
assert_contains "names no series" "$out" "and says so rather than grouping every meeting under 'notes'"

# --- occurrences --------------------------------------------------------------
DOCTXT="$TMPROOT/doc.txt"
{
  printf '# Weekly Platform Sync\n\n'
  printf '## 2026-09-01\n'
  printf 'agreed to split the cutover\n\n'
  printf '## September 8, 2026\n'
  printf 'dana took the migration\n\n'
  printf '## 15 September 2026\n'
  printf 'and here is a long paragraph of transcript body that happens to mention 2026-09-01 in passing, well past the heading length limit, so it must not be read as the start of another occurrence\n'
} > "$DOCTXT"
out=$("$DOCH" occurrences < "$DOCTXT" 2>&1); rc=$?
assert_eq 0 "$rc" "reading occurrences exits 0"
assert_eq "3" "$(f occurrences_found "$out")" "three date headings in three different formats are all found"
assert_eq "2026-09-15,2026-09-08,2026-09-01" "$(f occurrences "$out")" "normalised to ISO and newest first"
assert_eq "2026-09-15" "$(f newest "$out")" "the newest is named"
assert_eq "2026-09-01" "$(f oldest "$out")" "and the oldest"
assert_contains "occurrence=2026-09-01	start_line=3" "$out" "each occurrence carries the line it starts at"
assert_not_contains "occurrences_found=4" "$out" \
  "a date inside a paragraph of transcript body is a reference, not an occurrence boundary"

# the size of what was pulled is always reported — §8.5, and one weekly is 16 MB
assert_contains "doc_bytes=" "$out" "the plan reports how many bytes it was handed"
assert_contains "doc_lines=" "$out" "and how many lines"
out=$("$DOCH" occurrences --max-bytes 10 < "$DOCTXT" 2>&1)
assert_contains "size_warning=" "$out" "an oversized document is called out"
assert_contains "lower the per-run document cap rather than raising this number" "$out" \
  "with the only control that actually exists — there is no range-read in the inventory"

# an ambiguous numeric date is deliberately not guessed at
printf '# Standup\n\n## 09/08/2026\nsomething happened\n' > "$TMPROOT/ambig.txt"
out=$("$DOCH" occurrences < "$TMPROOT/ambig.txt" 2>&1)
assert_eq "0" "$(f occurrences_found "$out")" "bare MM/DD/YYYY is not parsed"
assert_contains "cannot be told from DD/MM/YYYY" "$out" "and the refusal says why guessing is worse"
assert_contains "This is a gap, not an empty document" "$out" \
  "so nothing-found is read as a gap to close by hand, not as an empty document"

# a repeated date is named rather than silently merged or split
printf '## 2026-09-01\nfirst\n\n## 2026-09-01\nsecond\n' > "$TMPROOT/dup.txt"
out=$("$DOCH" occurrences < "$TMPROOT/dup.txt" 2>&1)
assert_contains "duplicate_dates=2026-09-01" "$out" "a date heading more than one section is named"
assert_contains "merging two occurrences loses one" "$out" "with the reason it is not silently resolved"

out=$("$DOCH" 2>&1); rc=$?
assert_eq 1 "$rc" "no mode is a usage error"
out=$("$DOCH" title 2>&1); rc=$?
assert_eq 1 "$rc" "title with no argument is a usage error"

# =============================================================================
# strictly local, and never automated
# =============================================================================
banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  for s in "$CURSOR" "$DOCH"; do
    if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$s"; then
      banned="$banned $(basename "$s"):$cmd"
    fi
  done
done
assert_eq "" "$banned" "neither helper reaches a source system — the agent fetches the document, these read what it hands them"
for s in "$CURSOR" "$DOCH"; do
  if grep -qE "SessionStart|settings\.json|crontab|launchd" "$s"; then
    failed "$(basename "$s") registers itself nowhere" "found a registration reference"
  else
    pass "$(basename "$s") registers itself nowhere — this is the most rate-limit-exposed skill in the set (§8.5)"
  fi
done

summary "sb-meeting-notes"
