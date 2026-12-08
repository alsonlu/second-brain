#!/usr/bin/env bash
#
# Tests skills/sb-project/scripts/sb-new-project.sh. This is the skill that
# establishes the claim patterns everything downstream depends on, so the
# properties under test are the ones whose cost is paid for months: it writes
# the §6 header shape exactly, it never invents a pattern that was not given, it
# refuses a claim another project already owns, and it enforces the root-context
# budget before writing rather than after.
#
# Every case runs against a temporary workspace. Nothing here touches
# ~/Documents/workspace/second-brain, and nothing reaches a source system.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
NEW="$HERE/../../skills/sb-project/scripts/sb-new-project.sh"
INIT="$HERE/../sb-init-workspace.sh"
ROUTE="$HERE/../sb-route.sh"
LOADER="$HERE/../sb-load-context.sh"
TODAY="$(date +%Y-%m-%d)"

setup_tmp
printf 'test: sb-project/sb-new-project.sh\n'

fresh_ws() { # fresh_ws <name> -> path
  local ws="$TMPROOT/$1"
  "$INIT" "$ws" >/dev/null 2>&1
  printf '%s' "$ws"
}

WS="$(fresh_ws main)"

# --- dry run first: nothing is written ---------------------------------------
out=$("$NEW" --workspace "$WS" --slug catalog-migration --name "Catalog migration" \
  --goal "retire the legacy catalog read path" --jira "CAT-4134, CAT" \
  --keywords "catalog, cms, deprecat" --dry-run 2>&1); rc=$?
assert_eq 0 "$rc" "a dry run exits 0"
assert_contains "would create projects/catalog-migration/CLAUDE.md" "$out" "the dry run names the file it would create"
assert_contains "would register at root" "$out" "the dry run shows the root line it would add"
assert_contains "root context would be" "$out" "the dry run reports the budget cost up front"
if [ -e "$WS/projects/catalog-migration" ]; then
  failed "a dry run writes nothing" "the project directory was created"
else
  pass "a dry run writes nothing"
fi
assert_not_contains "catalog-migration" "$(cat "$WS/CLAUDE.md")" "a dry run does not register at root"

# --- the header is the shape §6 specifies ------------------------------------
out=$("$NEW" --workspace "$WS" --slug catalog-migration --name "Catalog migration" \
  --goal "retire the legacy catalog read path" --end-state "no service reads the legacy catalog" \
  --jira "CAT-4134, CAT" --repos "acme/content" \
  --keywords "catalog, cms, deprecat" --people "dana, raj" \
  --sources-consulted "jira, github" --sources-unreachable "slack" 2>&1); rc=$?
assert_eq 0 "$rc" "creating a project exits 0"
PF="$WS/projects/catalog-migration/CLAUDE.md"
assert_file "$PF" "the project context file is created"
hdr=$(cat "$PF")
assert_contains "project:  Catalog migration" "$hdr" "header carries the project name"
assert_contains "slug:     catalog-migration" "$hdr" "header carries the slug"
assert_contains "status:   active" "$hdr" "header defaults to active"
assert_contains "as-of:    $TODAY" "$hdr" "header carries its own as-of stamp"
assert_contains "src:      captain" "$hdr" "header defaults to src: captain"
assert_contains "# Claim patterns" "$hdr" "header has the claim-pattern block"
assert_contains "jira:     CAT-4134, CAT" "$hdr" "jira: is written as given"
assert_contains "repos:    acme/content" "$hdr" "repos: is written as given"
assert_contains "keywords: catalog, cms, deprecat" "$hdr" "keywords: is written as given"
assert_contains "people:   dana, raj" "$hdr" "people: is written as given"
assert_contains "retire the legacy catalog read path" "$hdr" "the goal is in the project file"
assert_contains "no service reads the legacy catalog" "$hdr" "the end state is in the project file"
assert_contains "Sources read when this project was opened: jira, github." "$hdr" "the header records what was consulted"
assert_contains "Could not reach: slack." "$hdr" "the header records what could not be reached"
assert_contains "sb-sync should revisit" "$hdr" "a partial header says it is partial and who should revisit it"
assert_contains "Keep this file short" "$hdr" "the file says why it must stay lean"
assert_contains "log.md" "$hdr" "the file points at where the fact stream lives"

# the header the router reads back is the header that was written
out=$("$ROUTE" list --workspace "$WS" 2>&1)
assert_contains "slug=catalog-migration" "$out" "the resolver parses the header this skill wrote"
assert_eq "0" "$(printf '%s\n' "$out" | grep -c 'unparseable=')" "the written header is parseable"
assert_eq "0" "$(printf '%s\n' "$out" | grep -c 'placeholder=')" "the written header leaves no template placeholder behind"
out=$("$ROUTE" resolve --workspace "$WS" --jira CAT-4134 2>&1)
assert_contains "tier=1" "$out" "the project it just wrote claims its own Jira key deterministically"

# --- registered at root, inside the budget -----------------------------------
root=$(cat "$WS/CLAUDE.md")
assert_contains "- catalog-migration — retire the legacy catalog read path (as-of: $TODAY, src: captain)" \
  "$root" "the root line is the one-line-per-project shape the template asks for"
assert_not_contains "_none yet" "$root" "the placeholder line is replaced by the first real project"
assert_contains "## Active portfolio" "$root" "the portfolio heading survives registration"
assert_contains "## Where each kind of fact lives" "$root" "the rest of the root context survives registration"
out=$(SB_WORKSPACE="$WS" "$LOADER" 2>&1)
assert_not_contains "BUDGET EXCEEDED" "$out" "a registered project still loads inside the loader's budget"

# the second project is appended after the first, not on top of it
"$NEW" --workspace "$WS" --slug checkout-latency --name "Checkout latency" \
  --goal "get p95 checkout under 400ms" --jira "PLAT-900" --keywords "latency" >/dev/null 2>&1
root=$(cat "$WS/CLAUDE.md")
first=$(printf '%s\n' "$root" | grep -n 'catalog-migration' | head -1 | cut -d: -f1)
second=$(printf '%s\n' "$root" | grep -n 'checkout-latency' | head -1 | cut -d: -f1)
if [ "$second" -gt "$first" ]; then
  pass "projects accumulate in the order they were opened"
else
  failed "projects accumulate in order" "second project landed at line $second, before line $first"
fi
assert_eq 2 "$(awk '/^## Active portfolio/{s=1;next} s&&/^## /{s=0} s&&/^- /{n++} END{print n+0}' "$WS/CLAUDE.md")" \
  "both projects are resident at root"

# --- never invents a claim pattern -------------------------------------------
BARE="$(fresh_ws bare)"
out=$("$BARE" 2>/dev/null; "$NEW" --workspace "$BARE" --slug design-phase-work --name "Design phase work" \
  --goal "work out whether this is even the right shape" 2>&1); rc=$?
assert_eq 0 "$rc" "a project with no claim patterns at all is allowed"
hdr=$(cat "$BARE/projects/design-phase-work/CLAUDE.md")
for empty in jira repos slack keywords people; do
  assert_eq 1 "$(grep -c "^${empty}:\$" "$BARE/projects/design-phase-work/CLAUDE.md")" \
    "an unanswered ${empty}: is written bare and empty, not guessed and not padded"
done
assert_eq "0" "$(printf '%s\n' "$hdr" | grep -c '<')" "no placeholder is left for a later pass to mistake for a pattern"
assert_contains "Every claim pattern above is empty, deliberately" "$hdr" "the file records that the emptiness is deliberate"
assert_contains "An empty" "$hdr" "the file carries the reason an empty line is preferred to a guess"
assert_contains "src:      captain" "$hdr" "a project on their word alone is recorded as src: captain"
assert_contains "No source system was read" "$hdr" "a header written without research says so"
assert_contains "will claim nothing on its own" "$out" "the run says out loud what an empty header will and will not do"
assert_contains "legitimate state for work still in design" "$out" "and that this is a legitimate state, not a defect"
# and such a project is inert, not a wildcard
out=$("$ROUTE" resolve --workspace "$BARE" --text "something entirely unrelated" 2>&1)
assert_contains "tier=3" "$out" "a project with empty patterns claims nothing"

# --- refuses a claim another project already owns ----------------------------
out=$("$NEW" --workspace "$WS" --slug catalog-phase-two --name "Catalog phase two" \
  --goal "the next slice" --jira "CAT" 2>&1); rc=$?
assert_eq 2 "$rc" "a duplicated Jira claim is refused"
assert_contains "CAT is already claimed by projects/catalog-migration" "$out" "the refusal names the key and the project that owns it"
assert_contains "makes tier 1 refuse for both of them" "$out" "the refusal explains the consequence it is preventing"
if [ -e "$WS/projects/catalog-phase-two" ]; then
  failed "a refused project is not written" "the directory exists"
else
  pass "a refused project is not written"
fi
assert_not_contains "catalog-phase-two" "$(cat "$WS/CLAUDE.md")" "a refused project is not registered at root"

out=$("$NEW" --workspace "$WS" --slug catalog-phase-two --name "Catalog phase two" \
  --goal "the next slice" --jira "CAT-4134" 2>&1); rc=$?
assert_eq 2 "$rc" "a duplicated full key is refused too"

# overlapping keywords are a warning, not a refusal: tier 2 has a margin for this
out=$("$NEW" --workspace "$WS" --slug catalog-phase-two --name "Catalog phase two" \
  --goal "the next slice" --jira "CAT2-1" --keywords "catalog" 2>&1); rc=$?
assert_eq 0 "$rc" "overlapping keywords do not block a project"
assert_contains "already used by another project" "$out" "the overlap is reported"
assert_contains "will go to inbox/" "$out" "the report says what the overlap will cost"

# --- refuses a keyword that cannot work --------------------------------------
out=$("$NEW" --workspace "$WS" --slug short-keyword --name "Short" --goal "g" --keywords "ab, catalog" 2>&1); rc=$?
assert_eq 2 "$rc" "a two-character keyword is refused"
assert_contains "too short to search with: ab" "$out" "the refusal names the offending keyword"
assert_contains "lexical" "$out" "the refusal gives the reason: search here is lexical"

# --- `slack:` is normalised to one stored form -------------------------------
# Design §6: the bare lower-case name, no leading `#`. The captain writes the
# sigil and the query needs it back, so storing it would eventually produce
# `in:##channel` — a query that matches nothing and looks correct.
SL="$(fresh_ws slack)"
out=$("$NEW" --workspace "$SL" --slug pipeline-audit --name "Pipeline audit" \
  --goal "audit the pipeline read path" --slack "#proj-pipeline-audit" 2>&1); rc=$?
assert_eq 0 "$rc" "a channel given with the leading # is accepted"
assert_contains "slack:    proj-pipeline-audit" "$(cat "$SL/projects/pipeline-audit/CLAUDE.md")" \
  "and is stored bare, because the sigil is re-added exactly once at query time"

out=$("$NEW" --workspace "$SL" --slug pipeline-two --name "Pipeline two" \
  --goal "the second slice" --slack "proj-pipeline-two" 2>&1); rc=$?
assert_eq 0 "$rc" "a channel given without the # is accepted too"
assert_contains "slack:    proj-pipeline-two" "$(cat "$SL/projects/pipeline-two/CLAUDE.md")" \
  "both spellings reach the same stored form"

out=$("$NEW" --workspace "$SL" --slug many-channels --name "Many channels" \
  --goal "spread across rooms" --slack "#Proj-Alpha, beta-room ,#gamma_room" 2>&1); rc=$?
assert_eq 0 "$rc" "several channels are accepted"
assert_contains "slack:    proj-alpha, beta-room, gamma_room" "$(cat "$SL/projects/many-channels/CLAUDE.md")" \
  "case is folded, whitespace trimmed, underscores kept, and the list order is preserved"

# never invented: whatever is not passed is written empty, like every other pattern
out=$("$NEW" --workspace "$SL" --slug no-channel --name "No channel" \
  --goal "has no room of its own" --keywords "quokka" 2>&1); rc=$?
assert_eq 0 "$rc" "a project with no channel is allowed"
assert_eq 1 "$(grep -c '^slack:$' "$SL/projects/no-channel/CLAUDE.md")" \
  "an unanswered slack: is written bare and empty — an empty line is honest, a guessed channel is not"

# a channel that cannot match is invisible rather than wrong, so it is a refusal
out=$("$NEW" --workspace "$SL" --slug bad-channel --name "Bad" --goal "g" \
  --slack "Proj Pipeline#audit" 2>&1); rc=$?
assert_eq 2 "$rc" "a malformed channel name is refused"
assert_contains "not usable as a Slack channel name: proj pipeline#audit" "$out" "the refusal names the offending channel"
assert_contains "cannot match is invisible, not wrong" "$out" "and gives the reason it is a refusal rather than a warning"
if [ -e "$SL/projects/bad-channel" ]; then
  failed "a refused channel writes nothing" "the directory exists"
else
  pass "a refused channel writes nothing"
fi

# a project whose only claim pattern is its channel has a real one
out=$("$NEW" --workspace "$SL" --slug channel-only --name "Channel only" \
  --goal "lives entirely in Slack" --slack "#proj-channel-only" 2>&1); rc=$?
assert_eq 0 "$rc" "a project claiming only a channel is allowed"
assert_not_contains "Every claim pattern above is empty" "$(cat "$SL/projects/channel-only/CLAUDE.md")" \
  "and is not described as having no claim patterns, because slack: is one"

# --- the root-context budget is enforced before the write --------------------
CAPPED="$(fresh_ws capped)"
i=1
while [ "$i" -le 10 ]; do
  "$NEW" --workspace "$CAPPED" --slug "p$i" --name "P$i" --goal "goal $i" --jira "K$i-1" >/dev/null 2>&1
  i=$((i + 1))
done
assert_eq 10 "$(awk '/^## Active portfolio/{s=1;next} s&&/^## /{s=0} s&&/^- /{n++} END{print n+0}' "$CAPPED/CLAUDE.md")" \
  "ten projects fit, which is the cap the design sets"
out=$(SB_WORKSPACE="$CAPPED" "$LOADER" 2>&1)
assert_not_contains "BUDGET EXCEEDED" "$out" "the full ten still load inside the 60-line budget — the headroom is real"
out=$("$NEW" --workspace "$CAPPED" --slug p11 --name "P11" --goal "one too many" --jira "K11-1" 2>&1); rc=$?
assert_eq 2 "$rc" "the eleventh resident project is refused"
assert_contains "cap is 10" "$out" "the refusal names the cap"
assert_contains "Archive one first" "$out" "the refusal says what to do instead"
assert_contains "Raising the cap is not the fix" "$out" "the refusal forecloses the obvious wrong fix"
if [ -e "$CAPPED/projects/p11" ]; then
  failed "the refused eleventh project is not written" "the directory exists"
else
  pass "the refused eleventh project is not written"
fi
assert_eq 10 "$(awk '/^## Active portfolio/{s=1;next} s&&/^## /{s=0} s&&/^- /{n++} END{print n+0}' "$CAPPED/CLAUDE.md")" \
  "the root context is unchanged by the refusal"

# the line budget refuses independently of the project cap
TIGHT="$(fresh_ws tight)"
out=$(SB_LINE_BUDGET=20 "$NEW" --workspace "$TIGHT" --slug p1 --name "P1" --goal "g" 2>&1); rc=$?
assert_eq 2 "$rc" "a project that would push the root context over the line budget is refused"
assert_contains "against a budget of 20" "$out" "the refusal names the budget it would have broken"
assert_contains "do not raise the budget" "$out" "the refusal forecloses raising the budget"

# --- validation --------------------------------------------------------------
V="$(fresh_ws validate)"
out=$("$NEW" --workspace "$V" --slug "Not A Slug" --name "N" --goal "g" 2>&1); rc=$?
assert_eq 2 "$rc" "a slug with spaces and capitals is refused"
out=$("$NEW" --workspace "$V" --name "N" --goal "g" 2>&1); rc=$?
assert_eq 1 "$rc" "a missing --slug is a usage error"
out=$("$NEW" --workspace "$V" --slug s --name "N" 2>&1); rc=$?
assert_eq 1 "$rc" "a missing --goal is a usage error"
assert_contains "cannot be reported on or archived" "$out" "the usage error says why a goal is required"
out=$("$NEW" --workspace "$V" --slug s --name "N" --goal "line one
line two" 2>&1); rc=$?
assert_eq 2 "$rc" "a multi-line goal is refused — the root context prints it verbatim"
out=$("$NEW" --workspace "$V" --slug s --name "N" --goal "g" --as-of 2026 2>&1); rc=$?
assert_eq 2 "$rc" "an as-of that is not a date is refused"
"$NEW" --workspace "$V" --slug taken --name "Taken" --goal "g" >/dev/null 2>&1
out=$("$NEW" --workspace "$V" --slug taken --name "Taken again" --goal "g2" 2>&1); rc=$?
assert_eq 2 "$rc" "an existing slug is refused rather than overwritten"
assert_contains "already exists" "$out" "the refusal says the slug is taken"
assert_contains "Taken" "$(cat "$V/projects/taken/CLAUDE.md")" "the existing project file is untouched"

out=$("$NEW" --workspace "$TMPROOT/absent" --slug s --name "N" --goal "g" 2>&1); rc=$?
assert_eq 2 "$rc" "a workspace that does not exist is refused"
assert_contains "sb-init-workspace.sh" "$out" "the refusal points at the initializer"

NOROOT="$TMPROOT/noroot"; mkdir -p "$NOROOT/projects"
out=$("$NEW" --workspace "$NOROOT" --slug s --name "N" --goal "g" 2>&1); rc=$?
assert_eq 2 "$rc" "a workspace with no root context is refused"
WRONGROOT="$TMPROOT/wrongroot"; mkdir -p "$WRONGROOT/projects"
printf '# something else entirely\n' > "$WRONGROOT/CLAUDE.md"
out=$("$NEW" --workspace "$WRONGROOT" --slug s --name "N" --goal "g" 2>&1); rc=$?
assert_eq 2 "$rc" "a root context with no portfolio section is refused, not guessed at"
assert_contains "Active portfolio" "$out" "the refusal names the section it needed"

# --- strictly local -----------------------------------------------------------
# This skill's SKILL.md tells the agent to read source systems; the script that
# writes the store does not, so a degraded run still writes a correct header.
banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$NEW"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "the writer reaches no source system — research is the agent's job, not the script's"

summary "sb-project/sb-new-project.sh"
