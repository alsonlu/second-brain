#!/usr/bin/env bash
#
# Tests skills/sb-bootstrap/scripts/sb-vintage.sh.
#
# docs/design.md §7: sb-bootstrap is built last because it writes the most
# content from the weakest evidence, and its failure is not blindness but
# **confident anachronism** — a well-cited project card for finished work,
# listed as active. "So recency and vintage checks are not polish on
# sb-bootstrap — they are what makes it safe at all."
#
# Everything is offline; this script weighs dates and reaches nothing.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
V="$HERE/../../skills/sb-bootstrap/scripts/sb-vintage.sh"
NOW=2026-10-05

setup_tmp
printf 'test: sb-bootstrap/sb-vintage.sh\n'

f() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }

# =============================================================================
# §7's worked example — the case the whole skill is ordered around
# =============================================================================
out=$("$V" --today "$NOW" --label catalog-migration \
  --oldest 2025-01-10 --newest 2025-03-15 --count 7 --named-by-captain 2>&1); rc=$?
assert_eq 0 "$rc" "assessing evidence exits 0"
assert_eq "catalog-migration" "$(f label "$out")" "the proposal is labelled"
assert_eq "569" "$(f newest_age_days "$out")" "the age of the newest evidence is measured"
assert_eq "64" "$(f span_days "$out")" "and so is the span it covers"
assert_eq "historic" "$(f vintage "$out")" "January–March 2025 evidence in October 2026 is historic"
assert_eq "bounded-and-finished" "$(f shape "$out")" \
  "a tight cluster that then stops is named as a finished phase — that is the shape, not the age"
assert_contains "§7 names this exact case" "$out" "and the note cites the design's own worked example, so the reader recognises it"

assert_eq "propose-active-but-do-not-use-this-evidence-for-scope" "$(f verdict "$out")" \
  "a project they named is still proposed as active"
assert_eq "captain" "$(f src "$out")" "on their word, which is a legitimate recorded state (§10 D3)"
assert_contains "EARLIER, NARROWER phase" "$out" "but the evidence is called what it probably is"
assert_contains "do NOT take the goal, the end state or the keywords from this evidence" "$out" \
  "and the instruction is explicit, because harvested keywords become a claim pattern"
assert_contains "well-cited card for finished work listed as active" "$out" \
  "naming the failure it is preventing"

out=$("$V" --today "$NOW" --oldest 2025-01-10 --newest 2025-03-15 --count 7 2>&1)
assert_eq "do-not-propose" "$(f verdict "$out")" \
  "the same evidence with nobody vouching for it proposes nothing — evidence-assisted, never inference-led"
assert_contains "confident, well-cited project card for work that finished" "$out" "and says why"
assert_contains "archives/" "$(f offer "$out")" "offering it as a one-line question about archives/ instead"
assert_contains "not as a project" "$out" "explicitly not as a project file"

# =============================================================================
# every proposal carries the date range of its evidence (§7, step 6)
# =============================================================================
out=$("$V" --today "$NOW" --oldest 2026-09-01 --newest 2026-10-02 --count 5 --named-by-captain 2>&1)
assert_contains "evidence_range=2026-09-01 to 2026-10-02 (5 item(s), newest 3 days before 2026-10-05)" "$out" \
  "the evidence range is emitted as one line a proposal can print verbatim"
assert_eq "current" "$(f vintage "$out")" "recent evidence is current"
assert_eq "propose-active" "$(f verdict "$out")" "and a project they named with current evidence is proposed outright"

# =============================================================================
# where the evidence STOPS is the signal, not how old the oldest of it is
# =============================================================================
out=$("$V" --today "$NOW" --oldest 2024-02-01 --newest 2026-10-01 --count 40 --named-by-captain 2>&1)
assert_eq "current" "$(f vintage "$out")" "a project running since 2024 with an item last week is current"
assert_eq "long-running" "$(f shape "$out")" "and is named as long-running rather than old"
assert_contains "history, not anachronism" "$out" "because old evidence inside a live span is history"
assert_contains "before you let them set the goal" "$out" \
  "with the one caution that still applies: the oldest items may describe an earlier scope"
assert_eq "propose-active" "$(f verdict "$out")" "it is proposed as active"

# a wide span that stopped long ago is not the bounded-phase shape, and is not
# claimed to be — it is a project that stalled or finished quietly
out=$("$V" --today "$NOW" --oldest 2024-01-01 --newest 2026-01-05 --count 30 --named-by-captain 2>&1)
assert_eq "historic" "$(f vintage "$out")" "a project whose newest item is nine months old is historic"
assert_eq "ordinary" "$(f shape "$out")" "but a two-year span is not the bounded-phase shape, and is not labelled one"

# =============================================================================
# the quiet middle — worth a sentence, not a verdict either way
# =============================================================================
out=$("$V" --today "$NOW" --oldest 2026-06-01 --newest 2026-08-15 --count 6 --named-by-captain 2>&1)
assert_eq "quiet" "$(f vintage "$out")" "evidence between the thresholds is quiet"
assert_eq "propose-active-with-note" "$(f verdict "$out")" "a project they named is proposed, with a note"
assert_contains "between phases" "$out" "offering the benign reading"
assert_contains "would not have found this week" "$out" "and the one that is actually actionable: the claim patterns may be wrong"

out=$("$V" --today "$NOW" --oldest 2026-06-01 --newest 2026-08-15 --count 6 2>&1)
assert_eq "propose-for-confirmation-with-doubt" "$(f verdict "$out")" \
  "the same evidence unnamed is worth one question"
assert_contains "it is not a project" "$out" "and nothing more if they do not recognise it"

# the thresholds are configurable, and the verdict follows them
out=$(SB_VINTAGE_CURRENT_DAYS=600 "$V" --today "$NOW" --newest 2025-03-15 --count 2 --named-by-captain 2>&1)
assert_eq "current" "$(f vintage "$out")" "the current threshold is configurable"
assert_contains "vintage_thresholds=current<=600 days" "$out" "and the thresholds in force are printed, so a run is reproducible"

# =============================================================================
# no evidence is a legitimate state, not a weak one (§7, §10 D3)
# =============================================================================
out=$("$V" --today "$NOW" --label design-phase --named-by-captain 2>&1); rc=$?
assert_eq 0 "$rc" "no evidence is not an error"
assert_eq "none" "$(f vintage "$out")" "the vintage is none"
assert_eq "no artifact evidence found" "$(f evidence_range "$out")" "and the range says exactly that"
assert_eq "propose-as-captain-word" "$(f verdict "$out")" \
  "a project they named with no artifact trace is still proposed — design work leaves no PRs"
assert_eq "captain" "$(f src "$out")" "as src: captain"
assert_contains "never demoted for lack of evidence" "$out" "which sb-sync may never undo"
assert_contains "An empty claim-pattern line is honest" "$out" "and its claim patterns are asked for, not inferred"

out=$("$V" --today "$NOW" 2>&1)
assert_eq "nothing-to-propose" "$(f verdict "$out")" "nothing named and nothing found proposes nothing"
assert_contains "not a weak one, none" "$out" "and says so without hedging"
assert_contains "inference-led bootstrap" "$out" "naming the thing it is refusing to be"

# --count 0 with dates is still no evidence — a date with nothing behind it is
# not evidence, and must not become a vintage
out=$("$V" --today "$NOW" --newest 2026-10-01 --count 0 --named-by-captain 2>&1)
assert_eq "none" "$(f vintage "$out")" "a date with a zero count is not evidence"

# =============================================================================
# a date that cannot be true makes every other date suspect
# =============================================================================
out=$("$V" --today "$NOW" --newest 2026-12-01 --count 3 --named-by-captain 2>&1)
assert_eq "impossible" "$(f vintage "$out")" "evidence dated after today is impossible, not current"
assert_eq "do-not-propose" "$(f verdict "$out")" "and nothing is proposed from it"
assert_contains "scheduled item as though it had happened" "$out" "naming the likeliest cause"
assert_contains "make every other date in this proposal untrustworthy" "$out" \
  "and why one bad date disqualifies the whole proposal rather than just itself"

# =============================================================================
# usage
# =============================================================================
out=$("$V" --today "nonsense" 2>&1); rc=$?
assert_eq 1 "$rc" "an unparseable --today is a usage error"
out=$("$V" --today "$NOW" --newest "march" --count 1 2>&1); rc=$?
assert_eq 1 "$rc" "an unparseable --newest is a usage error rather than a guess"
out=$("$V" --today "$NOW" --count many 2>&1); rc=$?
assert_eq 1 "$rc" "a non-numeric count is a usage error"
out=$("$V" --today "$NOW" --nonsense 2>&1); rc=$?
assert_eq 1 "$rc" "an unknown flag is a usage error"
# --oldest defaults to --newest, so a single-item proposal needs one date
out=$("$V" --today "$NOW" --newest 2026-10-01 --count 1 --named-by-captain 2>&1)
assert_eq "0" "$(f span_days "$out")" "a single item spans zero days"
assert_contains "2026-10-01 to 2026-10-01" "$out" "and its range reads as the one date it is"

# =============================================================================
# strictly local, and it writes nothing
# =============================================================================
banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$V"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "the gate reaches no source system — the agent sweeps, this weighs the dates"
# It is a pure function of its arguments: the whole point is that it can be run
# before anything is written, on a workspace that does not exist yet.
if grep -qE '>[[:space:]]*"\$(TARGET|ROOT|WORKSPACE|PFILE|STATE)' "$V"; then
  failed "the gate writes nothing" "found a redirection into a store path"
else
  pass "the gate writes nothing — it runs before anything exists to write to"
fi
out=$("$V" --today "$NOW" --newest 2026-10-01 --count 1 2>&1)
assert_eq 0 "$?" "and needs no workspace at all to run"

summary "sb-bootstrap/sb-vintage.sh"
