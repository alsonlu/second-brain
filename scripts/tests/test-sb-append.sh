#!/usr/bin/env bash
#
# Tests skills/sb-capture/scripts/sb-append.sh. Three properties have to hold on
# every capture or the store quietly rots: it appends rather than rewrites, it
# stamps src: and as-of:, and it writes the reason for its route on the line.
# Each gets a test, including the cases where the capture is refused.
#
# Every case runs against a temporary workspace built by sb-init-workspace.sh.
# Nothing here touches ~/Documents/workspace/second-brain, and nothing reaches a
# source system.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
APPEND="$HERE/../../skills/sb-capture/scripts/sb-append.sh"
INIT="$HERE/../sb-init-workspace.sh"
TODAY="$(date +%Y-%m-%d)"
MONTH="$(date +%Y-%m)"

setup_tmp
printf 'test: sb-capture/sb-append.sh\n'

WS="$TMPROOT/ws"
"$INIT" "$WS" >/dev/null 2>&1
mkdir -p "$WS/projects/catalog-migration" "$WS/projects/checkout-latency"
cat > "$WS/projects/catalog-migration/CLAUDE.md" <<'EOF'
project:  Catalog migration
slug:     catalog-migration
status:   active
as-of:    2026-09-30
src:      captain

# Claim patterns
jira:     CAT-4134, CAT
repos:    acme/content
keywords: catalog, cms, deprecat
people:   dana
EOF
cat > "$WS/projects/checkout-latency/CLAUDE.md" <<'EOF'
project:  Checkout latency
slug:     checkout-latency
status:   active
as-of:    2026-09-28
src:      captain

# Claim patterns
jira:     PLAT-900
repos:
keywords: latency
people:
EOF
LOG="$WS/projects/catalog-migration/log.md"
INBOX="$WS/inbox/$MONTH.md"
f() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }

# --- a deterministic capture -------------------------------------------------
out=$("$APPEND" --workspace "$WS" --kind decision --src CAT-4134 --jira CAT-4134 \
        --text "Checkout stops reading the legacy catalog on Nov 1" 2>&1); rc=$?
assert_eq 0 "$rc" "a routed capture exits 0"
assert_eq "projects/catalog-migration" "$(f route "$out")" "the capture is routed by its Jira key"
assert_eq "true" "$(f appended "$out")" "the capture reports that it was written"
assert_file "$LOG" "the first capture into a project creates its log.md"
body=$(cat "$LOG")
assert_contains "- $TODAY decision: Checkout stops reading the legacy catalog on Nov 1 (src: CAT-4134, as-of: $TODAY)" \
  "$body" "the line carries its kind, its words, its src: and its as-of:"
assert_contains "  ↳ matched jira:CAT-4134" "$body" \
  "the line carries the reason it was routed there — a wrong route must be auditable, not invisible"
assert_contains "log.md" "$(printf '%s\n' "$out")" "the capture says which file it wrote"
# the facts go in log.md, never into the context file the project loads on read
assert_not_contains "legacy catalog" "$(cat "$WS/projects/catalog-migration/CLAUDE.md")" \
  "a capture does not touch the project CLAUDE.md that every read of the project loads"

# --- appends, never rewrites ---------------------------------------------------
before=$(cat "$LOG")
"$APPEND" --workspace "$WS" --src CAT-4134 --jira CAT-4134 --text "Second thing entirely" >/dev/null 2>&1
after=$(cat "$LOG")
case "$after" in
  "$before"*) pass "the existing content is still there, byte for byte, at the top of the file" ;;
  *) failed "appends rather than rewrites" "the earlier content changed" ;;
esac
assert_contains "Second thing entirely" "$after" "the new capture is at the end"
assert_eq 2 "$(grep -c '^- ' "$LOG")" "two captures, two lines"

# --- a duplicate is reported, and nothing is written -------------------------
out=$("$APPEND" --workspace "$WS" --src CAT-4134 --jira CAT-4134 --text "Second thing entirely" 2>&1); rc=$?
assert_eq 0 "$rc" "a duplicate exits 0 — there was simply nothing to add"
assert_contains "duplicate: already in" "$out" "the duplicate is reported rather than filed twice"
assert_eq "false" "$(f appended "$out")" "the duplicate reports that nothing was appended"
assert_eq 2 "$(grep -c '^- ' "$LOG")" "the duplicate added no line"
"$APPEND" --workspace "$WS" --src CAT-4134 --jira CAT-4134 --text "Second thing entirely" --allow-duplicate >/dev/null 2>&1
assert_eq 3 "$(grep -c '^- ' "$LOG")" "--allow-duplicate files it anyway"
# the same words from a different source are not a duplicate
"$APPEND" --workspace "$WS" --src "https://github.com/x/y/pull/1" --jira CAT-4134 --text "Second thing entirely" >/dev/null 2>&1
assert_eq 4 "$(grep -c '^- ' "$LOG")" "the same words from a different source are a different fact"

# --- refusing to route writes to inbox/, with its candidates -----------------
out=$("$APPEND" --workspace "$WS" --src captain --text "Renew the parking permit in March" 2>&1); rc=$?
assert_eq 0 "$rc" "an unroutable capture exits 0 — refusing to route is a success"
assert_eq "inbox" "$(f route "$out")" "an unroutable capture goes to inbox/"
assert_eq "3" "$(f tier "$out")" "it is reported as a tier 3 outcome"
assert_file "$INBOX" "the inbox file for the month is created"
body=$(cat "$INBOX")
assert_contains "Renew the parking permit in March (src: captain, as-of: $TODAY)" "$body" "the inbox line is stamped like any other"
assert_contains "nothing claimed it" "$body" "the inbox line says why nothing claimed it"
assert_contains "error rate" "$body" "the inbox file says what it is for"

# a near-miss carries the candidates it considered, so the gap is diagnosable
out=$("$APPEND" --workspace "$WS" --src captain --text "the latency is still bad" 2>&1)
assert_eq "inbox" "$(f route "$out")" "a single weak keyword hit is refused"
assert_contains "candidates considered: checkout-latency:2" "$(cat "$INBOX")" \
  "the refused line records the candidate it declined, so a too-vague keywords: line is visible"

# --- provenance is not optional ----------------------------------------------
out=$("$APPEND" --workspace "$WS" --text "no source for this" 2>&1); rc=$?
assert_eq 1 "$rc" "a capture with no --src is refused"
assert_contains "--src is required" "$out" "the refusal says what is missing"
assert_contains "stale confidence" "$out" "the refusal says why it matters"
out=$("$APPEND" --workspace "$WS" --src captain 2>&1); rc=$?
assert_eq 1 "$rc" "a capture with no --text is refused"
out=$("$APPEND" --workspace "$WS" --src captain --text "x" --as-of "last tuesday" 2>&1); rc=$?
assert_eq 1 "$rc" "an as-of: that is not a date is refused rather than written"

# src: captain stands alone, and inference stays labelled
out=$("$APPEND" --workspace "$WS" --src captain --jira CAT-4134 --text "Still blocked on the data fix" 2>&1)
assert_eq "true" "$(f appended "$out")" "src: captain needs no corroborating evidence"
assert_contains "(src: captain," "$(cat "$LOG")" "src: captain is recorded verbatim"
"$APPEND" --workspace "$WS" --src "PR 412" --jira CAT-4134 --kind inference \
  --text "This looks like the same root cause as the September incident" >/dev/null 2>&1
assert_contains "inference: This looks like the same root cause" "$(cat "$LOG")" \
  "an agent's own reading is labelled inference on the line, permanently"
out=$("$APPEND" --workspace "$WS" --src captain --text "x" --kind guess 2>&1); rc=$?
assert_eq 1 "$rc" "an unknown --kind is refused — the four kinds are the vocabulary"

# --- a degraded run declares itself ------------------------------------------
"$APPEND" --workspace "$WS" --src captain --jira CAT-4134 \
  --text "Rollout slipped a week" --sources-unreachable "jira,slack" >/dev/null 2>&1
assert_contains "sources unreachable on this run: jira,slack" "$(cat "$LOG")" \
  "a run that could not reach a source says so in the store, so sb-sync can revisit it"

# --- the captain's override is recorded as an override, not as a match -------
out=$("$APPEND" --workspace "$WS" --src captain --dest projects/checkout-latency \
        --text "Belongs here, I know it does not look like it" 2>&1)
assert_eq "projects/checkout-latency" "$(f route "$out")" "--dest files it where it was told to"
assert_eq "0" "$(f tier "$out")" "a hand-filed capture is reported as tier 0, outside the contract"
assert_contains "captain override, not a pattern match" "$(cat "$WS/projects/checkout-latency/log.md")" \
  "an override never reads as evidence that the claim patterns worked"

out=$("$APPEND" --workspace "$WS" --src captain --dest projects/does-not-exist --text "x" 2>&1); rc=$?
assert_eq 2 "$rc" "a destination that does not exist is refused, not created"
assert_contains "Open the project with sb-project first" "$out" "the refusal says what to do instead"
assert_dir "$WS/projects" "the refusal created no stray directory"
if [ -d "$WS/projects/does-not-exist" ]; then
  failed "a refused destination is not created" "projects/does-not-exist exists"
else
  pass "a refused destination is not created"
fi

# --- dry run writes nothing ---------------------------------------------------
lines_before=$(awk 'END { print NR }' "$LOG")
out=$("$APPEND" --workspace "$WS" --src CAT-4134 --jira CAT-4134 --text "Only a preview" --dry-run 2>&1); rc=$?
assert_eq 0 "$rc" "a dry run exits 0"
assert_contains "would append to: projects/catalog-migration/log.md" "$out" "the dry run names the destination"
assert_contains "↳ matched jira:CAT-4134" "$out" "the dry run shows the exact lines, reason included"
assert_eq "$lines_before" "$(awk 'END { print NR }' "$LOG")" "a dry run leaves the file untouched"
assert_not_contains "Only a preview" "$(cat "$LOG")" "a dry run writes nothing"

# --- a broken project header is surfaced to the captain, not swallowed -------
mkdir -p "$WS/projects/half-typed"
printf 'project:  I started this and stopped\nstatus:   active\n' > "$WS/projects/half-typed/CLAUDE.md"
err=$("$APPEND" --workspace "$WS" --src captain --text "something about nothing" 2>&1 >/dev/null)
assert_contains "warning: projects/half-typed/CLAUDE.md has no slug: field" "$err" \
  "an unparseable header is reported on the capture that noticed it"

# --- no workspace -------------------------------------------------------------
out=$("$APPEND" --workspace "$TMPROOT/absent" --src captain --text "x" 2>&1); rc=$?
assert_eq 2 "$rc" "capturing into a workspace that does not exist is refused"
assert_contains "run scripts/sb-init-workspace.sh first" "$out" "the refusal says how to fix it"

# --- strictly local -----------------------------------------------------------
banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$APPEND"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "capture is a pure local write and reaches no source system"

summary "sb-capture/sb-append.sh"
