#!/usr/bin/env bash
#
# Tests skills/sb-sync/scripts/*. sb-sync is the first skill that writes the
# store on the basis of external evidence (docs/design.md §7), so the properties
# under test are the ones that stop it damaging the store silently:
#
#   - the window per project comes from that project's own staleness, so cost
#     scales with staleness and not with corpus size;
#   - it flags and never corrects or deletes;
#   - a conclusion about absence requires a named set of sources searched;
#   - `as-of:` is restamped only after a complete sweep — restamping after a
#     partial one is the undeclared partial sweep §8.8 names as the failure;
#   - nothing changed means nothing committed.
#
# Every fixture is a temporary workspace with its own git repo. Nothing here
# touches ~/Documents/workspace/second-brain and nothing reaches a network.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
PLAN="$HERE/../../skills/sb-sync/scripts/sb-sync-plan.sh"
APPLY="$HERE/../../skills/sb-sync/scripts/sb-sync-apply.sh"
NEW="$HERE/../../skills/sb-project/scripts/sb-new-project.sh"
INIT="$HERE/../sb-init-workspace.sh"
LOADER="$HERE/../sb-load-context.sh"
NOW=2026-10-05

setup_tmp
printf 'test: sb-sync\n'

f() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }
blk() { printf '%s\n' "$2" | awk -v want="$1" '$0 == "project=" want { p = 1; next } p && /^project=/ { p = 0 } p'; }
gitws() { git -C "$1" init -q && git -C "$1" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init; }
commit_all() { git -C "$1" add -A && git -C "$1" -c user.email=t@t -c user.name=t commit -q -m wip; }

WS="$TMPROOT/ws"
"$INIT" "$WS" >/dev/null 2>&1
"$NEW" --workspace "$WS" --slug very-stale --name "Very stale" --goal "the oldest thing here" \
  --as-of 2026-06-01 --jira "OLD" --repos "acme/old" --keywords "legacy" >/dev/null 2>&1
"$NEW" --workspace "$WS" --slug mid-stale --name "Mid stale" --goal "a fortnight behind" \
  --as-of 2026-09-20 --jira "MID" --slack "#proj-mid" >/dev/null 2>&1
"$NEW" --workspace "$WS" --slug stamped-today --name "Stamped today" --goal "just synced" \
  --as-of "$NOW" --jira "NEW" >/dev/null 2>&1

# =============================================================================
# sb-sync-plan.sh — the window is the project's own staleness
# =============================================================================
out=$(SB_TODAY="$NOW" "$PLAN" --workspace "$WS" 2>/dev/null); rc=$?
assert_eq 0 "$rc" "planning a sync exits 0"
assert_eq "$NOW" "$(f run.today "$out")" "the run states the date it reasoned from"
assert_eq "3" "$(f run.projects_resident "$out")" "every resident project is accounted for"

vs=$(blk very-stale "$out")
assert_eq "126" "$(f age-days "$vs")" "the age of each stamp is measured, not guessed"
assert_eq "staleness" "$(f window_basis "$vs")" "and the window comes from that age"
assert_eq "true" "$(f window_clamped "$vs")" "a 126-day staleness clamps at the 90-day ceiling"
assert_eq "90" "$(f window_days "$vs")" "to the ceiling exactly"
assert_contains "jql=project in (OLD)" "$vs" "the project's own claim patterns become the queries"
assert_contains "pr_search=repo:acme/old" "$vs" "every claimed surface is asked"

ms=$(blk mid-stale "$out")
assert_eq "15" "$(f age-days "$ms")" "a fortnight-old stamp is a fifteen-day question"
assert_eq "15" "$(f window_days "$ms")" "and the window is exactly that, not a fixed default"
assert_eq "2026-09-20" "$(f window_since "$ms")" "the window opens at the stamp itself"
assert_eq "$NOW" "$(f window_until "$ms")" "and closes today"
assert_contains "slack_query=in:#proj-mid" "$ms" "the Slack channel scope is carried through from the report planner"

# a project stamped today is not a question
st=$(blk stamped-today "$out")
assert_eq "true" "$(f skip "$st")" "a project stamped today is skipped"
assert_contains "no interval to re-search" "$st" "and says why, so the skip is not mistaken for a failure"
assert_not_contains "jql=" "$st" "no query is built for a zero-day window"

# --- order and caps ----------------------------------------------------------
# Stalest first, so a cap drops the freshest — the ones that lose least by
# waiting for the next run.
order=$(printf '%s\n' "$out" | awk '/^project=/ { print substr($0, 9) }' | tr '\n' ' ')
assert_eq "very-stale mid-stale stamped-today " "$order" "projects are planned stalest-first"
assert_eq "stalest-first" "$(f run.order "$out")" "and the order is stated rather than implied"

cap=$(SB_TODAY="$NOW" "$PLAN" --workspace "$WS" --cap 2 2>/dev/null)
assert_eq "2" "$(f run.projects_planned "$cap")" "a cap limits the run"
assert_eq "stamped-today" "$(f run.dropped "$cap")" "and drops the freshest project, not an arbitrary one"
assert_contains "were NOT searched this run" "$cap" "what was dropped is stated loudly — a silent cap reads as a clean sweep"
assert_not_contains "project=stamped-today" "$cap" "the dropped project gets no block"

# --- an unmeasurable stamp cannot bound a window, and says so ----------------
mkdir -p "$WS/projects/unstamped"
printf 'project:  Unstamped\nslug:     unstamped\nstatus:   active\nsrc:      captain\n\n# Claim patterns\njira:     UNS\nrepos:\nslack:\nkeywords:\npeople:\n' \
  > "$WS/projects/unstamped/CLAUDE.md"
outu=$(SB_TODAY="$NOW" "$PLAN" --workspace "$WS" 2>/dev/null)
un=$(blk unstamped "$outu")
assert_eq "unknown" "$(f age-days "$un")" "an unstamped header has an unknown age, not a zero one"
assert_eq "ceiling" "$(f window_basis "$un")" "so its window comes from the ceiling rather than from evidence"
assert_contains "Restamp the header and the next run gets cheaper" "$un" "and the plan says what would make it cheaper"
assert_eq "90" "$(f window_days "$un")" "the ceiling bounds it, so even this case is bounded"
first=$(printf '%s\n' "$outu" | awk '/^project=/ { print substr($0, 9); exit }')
assert_eq "unstamped" "$first" "an unmeasurable stamp is asked about first, while the caps still have room"

# a stamp in the future is a defect, named rather than read as freshness
mkdir -p "$WS/projects/ahead"
printf 'project:  Ahead\nslug:     ahead\nstatus:   active\nas-of:    2026-12-01\nsrc:      captain\n\n# Claim patterns\njira:     AHD\nrepos:\nslack:\nkeywords:\npeople:\n' \
  > "$WS/projects/ahead/CLAUDE.md"
outa=$(SB_TODAY="$NOW" "$PLAN" --workspace "$WS" 2>/dev/null)
ah=$(blk ahead "$outa")
assert_eq "ceiling" "$(f window_basis "$ah")" "a future stamp cannot bound a window either"
assert_contains "cannot be read as freshness" "$ah" "and is named as the defect it is"
rm -rf "$WS/projects/unstamped" "$WS/projects/ahead"

# --- the plan writes nothing --------------------------------------------------
fingerprint() { find "$1" -type f | sort | while IFS= read -r p; do printf '%s %s\n' "$p" "$(cksum < "$p")"; done; }
before=$(fingerprint "$WS")
SB_TODAY="$NOW" "$PLAN" --workspace "$WS" >/dev/null 2>&1
assert_eq "$before" "$(fingerprint "$WS")" "the plan changes no file — planning and applying are separate on purpose"

# --- it refuses before printing a plan it cannot stand behind ----------------
out=$("$PLAN" --workspace "$WS" --project nope 2>&1); rc=$?
assert_eq 2 "$rc" "a project that does not exist is refused"
assert_contains "no such project: nope" "$out" "the refusal names it"
assert_not_contains "run.today" "$out" "and refuses before printing anything that could read as coverage"
out=$("$PLAN" --workspace "$TMPROOT/absent" 2>&1); rc=$?
assert_eq 2 "$rc" "a missing workspace is refused"
out=$("$PLAN" --workspace "$WS" --today "last tuesday" 2>&1); rc=$?
assert_eq 1 "$rc" "an unparseable --today is a usage error rather than a guess"
out=$("$PLAN" --workspace "$WS" --cap two 2>&1); rc=$?
assert_eq 1 "$rc" "a non-numeric cap is a usage error"

# =============================================================================
# sb-sync-apply.sh — the only writer, and every guard before the write
# =============================================================================
AWS="$TMPROOT/apply"
"$INIT" "$AWS" >/dev/null 2>&1
gitws "$AWS" >/dev/null 2>&1
"$NEW" --workspace "$AWS" --slug cat-dep --name "Catalog dep" --goal "retire the read path" \
  --as-of 2026-08-01 --jira "CAT" --repos "acme/content" >/dev/null 2>&1
commit_all "$AWS" >/dev/null 2>&1
PF="$AWS/projects/cat-dep/CLAUDE.md"
LOG="$AWS/projects/cat-dep/log.md"

# --- --searched is required, because absence in an unnamed set means nothing --
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --drift "x" 2>&1); rc=$?
assert_eq 1 "$rc" "a run that does not say where it looked is a usage error"
assert_contains "absence of findings in an unnamed set of sources means nothing" "$out" "and says why that is not a formality"

# --- a fact needs its own src: ------------------------------------------------
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --searched jira --found "something" 2>&1); rc=$?
assert_eq 1 "$rc" "a --found with no --src before it is refused"
assert_contains "stale confidence" "$out" "for the reason every unstamped fact is refused"

# --- the happy path: a flag, a fact, and a complete sweep --------------------
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep \
  --searched "jira,github,slack" \
  --src "CAT-4134" --found "epic moved to In Review on 2026-09-28" \
  --drift "header says the cutover is pending; PR 4120 merged it on 2026-09-22" \
  --restamp "$NOW" 2>&1); rc=$?
assert_eq 0 "$rc" "a complete sweep with findings exits 0"
assert_eq "2" "$(f written "$out")" "both findings are recorded"
assert_eq "true" "$(f restamped "$out")" "and a complete sweep restamps"
assert_eq "false" "$(f partial "$out")" "the run records that it was complete"
log=$(cat "$LOG")
assert_contains "fact: epic moved to In Review on 2026-09-28" "$log" "a verified finding is a fact"
assert_contains "src: CAT-4134" "$log" "carrying its own evidence"
assert_contains "inference: header says the cutover is pending" "$log" \
  "and a reading of the gap is an inference, labelled as such forever (§8.6)"
assert_contains "src: sb-sync" "$log" "an inference with no evidence of its own is attributed to the skill, not to a ticket"
assert_contains "as-of: $NOW" "$log" "every line is stamped"
assert_contains "re-verified by sb-sync against projects/cat-dep's own claim patterns" "$log" \
  "and the reason on the line is the real one, not the captain-override wording they never saw"
assert_contains "sources searched: jira,github,slack" "$log" "every line names where the run looked"
assert_contains "as-of:    $NOW" "$(cat "$PF")" "the header is restamped to the swept date"

# --- a src: is consumed by the finding that follows it, not leaked onward -----
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep \
  --searched jira --src "CAT-9" --found "a second thing" --drift "an unrelated reading" 2>&1)
log=$(cat "$LOG")
assert_contains "fact: a second thing (sources searched: jira) (src: CAT-9" "$log" "the fact carries the src: given for it"
assert_contains "inference: an unrelated reading (sources searched: jira) (src: sb-sync" "$log" \
  "and the next finding does not silently inherit it"

# --- it flags; it does not correct or delete ---------------------------------
# The strongest available statement: the store only ever grows, and the header's
# claim patterns and status survive a sync untouched.
lines_before=$(awk 'END { print NR }' "$LOG")
hdr_before=$(grep -c . "$PF")
patterns_before=$(grep -E '^(jira|repos|slack|keywords|people):' "$PF")
status_before=$(grep '^status:' "$PF")
src_before=$(grep '^src:' "$PF")
SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --searched jira \
  --drift "yet another reading" >/dev/null 2>&1
lines_after=$(awk 'END { print NR }' "$LOG")
if [ "$lines_after" -gt "$lines_before" ]; then
  pass "the fact stream only ever grows"
else
  failed "the fact stream only ever grows" "before $lines_before, after $lines_after"
fi
assert_eq "$patterns_before" "$(grep -E '^(jira|repos|slack|keywords|people):' "$PF")" \
  "a sync never edits a claim pattern — that is the captain's contract, not the skill's"
assert_eq "$status_before" "$(grep '^status:' "$PF")" "and never changes status:, so it cannot archive a project it failed to find"
assert_eq "$src_before" "$(grep '^src:' "$PF")" "and never demotes src: — captain's word is never demoted for lack of evidence (§10 D3)"
if grep -qE "sed -i|^[[:space:]]*rm |truncate|> \"\\\$LOG\"" "$APPLY"; then
  failed "the writer has no in-place edit or delete" "found one"
else
  pass "the writer source contains no in-place edit and no delete"
fi

# --- absence is only a signal if you know where you looked -------------------
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --searched none --no-trace 2>&1); rc=$?
assert_eq 2 "$rc" "--no-trace after searching nothing is refused"
assert_contains "it is a run that did not happen" "$out" "and named as such"
assert_contains "get a live project archived" "$out" "with the consequence it is preventing"

out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --searched "jira,github,slack" --no-trace 2>&1); rc=$?
assert_eq 0 "$rc" "--no-trace after a real sweep is allowed"
log=$(cat "$LOG")
assert_contains "no trace of this project found in: jira,github,slack" "$log" "and records where it looked"
assert_contains "This is a flag, not a verdict" "$log" "as a flag rather than a verdict"
assert_contains "Check the claim patterns before the project" "$log" \
  "pointing at the likelier explanation first"
assert_contains "inference:" "$log" "no-trace is an inference, never a fact"

# --- a partial sweep must not restamp ----------------------------------------
# This is the §8.8 case: restamping marks the project verified as of that date,
# and doing it having not reached Slack is the undeclared partial sweep.
cp "$PF" "$TMPROOT/pf.before"
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep \
  --searched "github" --unreachable "jira,slack" --restamp "$NOW" --drift "something" 2>&1); rc=$?
assert_eq 2 "$rc" "a restamp after a partial sweep is refused"
assert_contains "undeclared partial sweep" "$out" "naming the failure mode it is preventing"
assert_contains "The old stamp survives on purpose" "$out" "and saying why the old stamp is left alone"
assert_eq "$(cksum < "$TMPROOT/pf.before")" "$(cksum < "$PF")" "and the refusal writes nothing at all"
lines_pre=$(awk 'END { print NR }' "$LOG")

# the same run without --restamp is fine, and declares itself partial
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep \
  --searched "github" --unreachable "jira,slack" --drift "something partial" 2>&1); rc=$?
assert_eq 0 "$rc" "a partial sweep that does not restamp is allowed"
assert_eq "true" "$(f partial "$out")" "and declares itself partial"
assert_contains "the old as-of: stands and this project stays stale" "$out" \
  "explaining that the project stays stale until a complete sweep"
assert_contains "unreachable: jira,slack" "$(cat "$LOG")" "the line itself records what could not be reached"
assert_contains "an undeclared partial sweep is the failure" "$(cat "$LOG")" \
  "so a degraded run is declared in the store, not only in the terminal"
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --searched none --restamp "$NOW" 2>&1); rc=$?
assert_eq 2 "$rc" "a restamp after searching nothing is refused too"
assert_contains "A stamp asserts that someone looked" "$out" "because that is what a stamp means"

# --- the root-context budget is a loud failure -------------------------------
BWS="$TMPROOT/budget"
"$INIT" "$BWS" >/dev/null 2>&1
"$NEW" --workspace "$BWS" --slug p1 --name P1 --goal g --as-of 2026-08-01 >/dev/null 2>&1
i=0; while [ "$i" -lt 40 ]; do printf 'filler line %d\n' "$i" >> "$BWS/CLAUDE.md"; i=$((i + 1)); done
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$BWS" --project p1 --searched jira --drift "x" 2>&1); rc=$?
assert_eq 2 "$rc" "an over-budget root context stops a sync write"
assert_contains "against a budget of 60" "$out" "naming both numbers"
assert_contains "Do not raise the budget" "$out" "and refusing the easy way out"
if [ -f "$BWS/projects/p1/log.md" ]; then
  failed "a budget refusal writes nothing" "the log was created"
else
  pass "a budget refusal writes nothing"
fi

# --- nothing to record is a clean result, not a failure ----------------------
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --searched "jira,github" 2>&1); rc=$?
assert_eq 0 "$rc" "a run that found nothing exits 0"
assert_eq "0" "$(f written "$out")" "and writes nothing"
assert_contains "That is a clean result, not a failure" "$out" "and says so, so an empty run is not read as a broken one"

# --- nothing changed means nothing committed ---------------------------------
commit_all "$AWS" >/dev/null 2>&1
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep \
  --searched "github" --unreachable "jira,slack" --drift "something partial" --commit 2>&1); rc=$?
assert_eq 0 "$rc" "a finding already on the record exits 0"
assert_eq "false" "$(f committed "$out")" "an unchanged workspace is not committed"
assert_contains "makes git log useless for the one question it is here to answer" "$out" \
  "and says why a commit-every-run would cost something"

out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --searched jira \
  --drift "a genuinely new reading on $NOW" --commit 2>&1)
assert_eq "true" "$(f committed "$out")" "a real change is committed"
assert_eq "" "$(git -C "$AWS" status --porcelain)" "and leaves the workspace clean"
assert_contains "sb-sync: cat-dep" "$(git -C "$AWS" log -1 --pretty=%s)" "the commit message names the project and the run"

# a workspace with no git repo still records the findings. sb-init-workspace.sh
# git-inits, so this case only arises if the captain removed it — but the
# findings must survive that, because history is a nice-to-have and the store is
# not.
NG="$TMPROOT/nogit"
"$INIT" "$NG" >/dev/null 2>&1
rm -rf "$NG/.git"
"$NEW" --workspace "$NG" --slug p1 --name P1 --goal g --as-of 2026-08-01 >/dev/null 2>&1
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$NG" --project p1 --searched jira --drift "x" --commit 2>&1); rc=$?
assert_eq 0 "$rc" "a workspace that is not a git repo is not an error"
assert_contains "is not a git repository" "$out" "it says so"
assert_contains "The findings are written" "$out" "and does not lose the findings over it"

# --- it refuses to invent a project ------------------------------------------
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project never-opened --searched jira --drift "x" 2>&1); rc=$?
assert_eq 2 "$rc" "a project that does not exist is refused"
assert_contains "it does not create them" "$out" "because opening a project is sb-project's job, with the captain in the loop"

# --- dry run ------------------------------------------------------------------
before=$(fingerprint "$AWS")
out=$(SB_TODAY="$NOW" "$APPLY" --workspace "$AWS" --project cat-dep --searched jira \
  --drift "a dry-run reading" --restamp "$NOW" --dry-run 2>&1); rc=$?
assert_eq 0 "$rc" "a dry run exits 0"
assert_eq "$before" "$(fingerprint "$AWS")" "and writes nothing"
assert_contains "would append" "$out" "showing the line it would write"
assert_contains "would restamp" "$out" "and the restamp it would make"

# =============================================================================
# never a hook, and strictly local
# =============================================================================
# §8.5: a source-system call behind a SessionStart hook is the rate-limit
# incident multiplied by every session the captain starts. sb-sync is the skill
# most tempting to automate and the one that must never be.
assert_not_contains "sb-sync" "$(cat "$LOADER")" "the session-start loader has no path to sb-sync"
for s in "$PLAN" "$APPLY"; do
  if grep -qE "SessionStart|settings\.json|crontab|launchd" "$s"; then
    failed "$(basename "$s") does not register itself anywhere" "found a registration reference"
  else
    pass "$(basename "$s") registers itself nowhere — it is run deliberately or not at all"
  fi
done

banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  for s in "$PLAN" "$APPLY"; do
    if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$s"; then
      banned="$banned $(basename "$s"):$cmd"
    fi
  done
done
assert_eq "" "$banned" "neither script reaches a source system — the agent reads the sources, these record what it found"
if grep -qE "git .*push|git push" "$APPLY"; then
  failed "the writer never pushes" "found a push"
else
  pass "the writer commits locally and never pushes — this store has no remote by decision (§10 D2)"
fi

# --- path-scoped repos survive into the sync plan -----------------------------
"$NEW" --workspace "$WS" --slug scoped --name "Scoped" --goal "one corner of a monorepo" \
  --as-of 2026-09-20 --repos "acme/content:ingest-api/, acme/content:jobs/" >/dev/null 2>&1
out=$(SB_TODAY="$NOW" "$PLAN" --workspace "$WS" --project scoped 2>/dev/null)
sb=$(blk scoped "$out")
assert_contains "pr_search=repo:acme/content is:pr" "$sb" "the sync plan keeps the repo-level search"
assert_contains "pr_path_filter=acme/content: ingest-api/,jobs/" "$sb" "and relays the path filter the agent must apply"
assert_contains "pr_path_filter_note=" "$sb" "with its instruction"

summary "sb-sync"
