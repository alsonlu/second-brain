#!/usr/bin/env bash
#
# Tests skills/sb-report/scripts/sb-report-plan.sh. Two properties carry the
# weight: the plan writes NOTHING anywhere — which is the whole reason sb-report
# comes before sb-sync in the build order — and the queries it builds are
# derived from the claim patterns rather than invented per run, so two reports
# a fortnight apart are actually comparable.
#
# The plan is also what has to behave identically for an agent with none of the
# captain's source-system authorizations, so none of this reaches a network.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
PLAN="$HERE/../../skills/sb-report/scripts/sb-report-plan.sh"
NEW="$HERE/../../skills/sb-project/scripts/sb-new-project.sh"
INIT="$HERE/../sb-init-workspace.sh"

setup_tmp
printf 'test: sb-report/sb-report-plan.sh\n'

WS="$TMPROOT/ws"
"$INIT" "$WS" >/dev/null 2>&1
"$NEW" --workspace "$WS" --slug catalog-migration --name "Catalog migration" \
  --goal "retire the legacy catalog read path" --as-of 2026-09-30 \
  --jira "CAT-4134, CAT" --repos "acme/content, acme/storefront" \
  --keywords "catalog, cms, deprecat" --people "dana, raj" >/dev/null 2>&1
"$NEW" --workspace "$WS" --slug design-phase --name "Design phase work" \
  --goal "work out whether this is the right shape" --as-of 2026-06-01 >/dev/null 2>&1

f() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }
blk() { printf '%s\n' "$2" | awk -v want="$1" '$0 == "project=" want { p = 1; next } p && /^project=/ { p = 0 } p'; }

# --- it writes nothing, anywhere ---------------------------------------------
# The strongest available statement of the property: fingerprint every path and
# every byte under the workspace, run the plan, and compare.
fingerprint() { find "$1" -type f | sort | while IFS= read -r p; do printf '%s %s\n' "$p" "$(cksum < "$p")"; done; }
before=$(fingerprint "$WS")
out=$("$PLAN" --workspace "$WS" --window 2w --today 2026-10-02 2>/dev/null); rc=$?
after=$(fingerprint "$WS")
assert_eq 0 "$rc" "planning a report exits 0"
assert_eq "$before" "$after" "the plan changes no file in the workspace — sb-report writes nothing, anywhere"
# and it creates nothing either
assert_eq "$(find "$WS" | sort | cksum)" "$(find "$WS" | sort | cksum)" "the workspace tree is unchanged"
if grep -qE '>[[:space:]]*"\$(TARGET|ROOT|WORKSPACE)' "$PLAN"; then
  failed "the plan has no redirection into the workspace" "found one"
else
  pass "the plan source contains no redirection into the workspace"
fi

# --- the window is explicit and printed --------------------------------------
assert_eq "2026-09-18" "$(f window.since "$out")" "the window start is stated"
assert_eq "2026-10-02" "$(f window.until "$out")" "the window end is stated"
assert_eq "14" "$(f window.days "$out")" "2w is the default-shaped two-week window"
assert_eq "false" "$(f window.clamped "$out")" "an unclamped window says so"
assert_contains "window.label=the last 14 days" "$out" "the window carries a label a report can print verbatim"
assert_eq "2" "$(f projects "$out")" "both resident projects are planned for"

out7=$("$PLAN" --workspace "$WS" --window 7d --today 2026-10-02 2>/dev/null)
assert_eq "2026-09-25" "$(f window.since "$out7")" "the window honours what was asked for"

# a clamped window is announced, because it changes what the report may claim
err=$("$PLAN" --workspace "$WS" --window 400d --today 2026-10-02 2>&1 >/dev/null)
outc=$("$PLAN" --workspace "$WS" --window 400d --today 2026-10-02 2>/dev/null)
assert_eq "true" "$(f window.clamped "$outc")" "a clamped window is reported as clamped"
assert_eq "90" "$(f window.days "$outc")" "the clamp lands on the 90-day ceiling"
assert_contains "exceeds the 90-day ceiling" "$err" "the clamp reaches the caller on stderr"

# --- the queries come from the claim patterns --------------------------------
cms=$(blk catalog-migration "$out")
assert_contains "name=Catalog migration" "$cms" "the block carries the project name"
assert_contains 'project in (CAT)' "$cms" "a bare Jira project key becomes a project clause"
assert_contains 'key in (CAT-4134) OR parent in (CAT-4134)' "$cms" \
  "a full key becomes a key clause and picks up the children of the epic, where the work happens"
assert_contains 'updated >= "2026-09-18" AND updated <= "2026-10-02"' "$cms" "the JQL is bounded by the window on both sides"
assert_contains "ORDER BY updated DESC" "$cms" "the JQL is newest-first, so a cap takes the recent end"
assert_contains "repo:acme/content repo:acme/storefront" "$cms" "every claimed repo is in the PR search"
assert_contains "is:pr updated:2026-09-18..2026-10-02" "$cms" "the PR search is bounded by the same window"
assert_contains "slack_terms=catalog OR cms OR deprecat" "$cms" "the Slack terms are the keywords verbatim — search here is lexical"
assert_contains "people=dana, raj" "$cms" "the people on the project are carried through"
# the date bound is deliberately NOT asserted into the Slack query
assert_not_contains "slack_terms=catalog OR cms OR deprecat after" "$cms" \
  "the window is not folded into the Slack query, whose date modifiers are not in the verified inventory"
assert_contains "slack_window=filter results to 2026-09-18..2026-10-02" "$cms" \
  "so the plan tells the caller to apply the window to the results instead"

# --- `slack:` asks a different question from `keywords:`, and only one of them
# A declared channel is the strongest Slack signal a project has (design §6); a
# term list is the weak lexical tier (§4). Emitting both would mix a precise
# answer and a guess into one result set with no way to tell them apart.
"$NEW" --workspace "$WS" --slug pipeline-audit --name "Pipeline audit" \
  --goal "audit the pipeline read path" --as-of 2026-10-01 \
  --slack "#proj-pipeline-audit" --keywords "pipeline, audit" >/dev/null 2>&1
"$NEW" --workspace "$WS" --slug many-rooms --name "Many rooms" \
  --goal "spread across rooms" --as-of 2026-10-01 \
  --slack "proj-alpha, #Beta-Room" >/dev/null 2>&1
outs=$("$PLAN" --workspace "$WS" --window 2w --today 2026-10-02 2>/dev/null)

ca=$(blk pipeline-audit "$outs")
assert_eq "channel" "$(f slack_scope "$ca")" "a project with a channel is asked a channel-scoped question"
assert_contains "slack_query=in:#proj-pipeline-audit" "$ca" "the channel is rendered as in:#<channel>, with the sigil added back exactly once"
assert_not_contains "in:##" "$ca" "and never twice, whichever way the captain wrote it"
assert_not_contains "slack_terms=" "$ca" \
  "the keyword term list is NOT also emitted — a channel scope and a term list are different searches"
assert_contains "slack_window=filter results to 2026-09-18..2026-10-02" "$ca" \
  "the window note stays: the window still is not expressible in the query"
assert_eq "jira repos people" "$(f no-claim-pattern-for "$ca")" \
  "a project claiming a channel is not reported as missing one"

mr=$(blk many-rooms "$outs")
assert_contains "slack_query=in:#proj-alpha" "$mr" "every declared channel gets its own query"
assert_contains "slack_query=in:#beta-room" "$mr" "including the second one, normalised to the stored form"
assert_eq "2" "$(printf '%s\n' "$mr" | grep -c '^slack_query=')" \
  "one query per channel rather than one disjunction — a query that silently scopes to the first channel reads as no activity in the others"

# an empty slack: falls back to the term list, and says that it is a fallback
assert_eq "terms" "$(f slack_scope "$cms")" "a project with no channel falls back to the keyword terms"
assert_contains "slack_precision=no slack: channel declared" "$cms" "and the plan says the question it asked is the vaguer one"
assert_contains "lexical sweep of the whole workspace" "$cms" "naming what the fallback actually does"
assert_not_contains "slack_query=" "$cms" "no channel query is invented for a project that declared no channel"

# --- staleness, measured not guessed -----------------------------------------
assert_contains "as-of=2026-09-30" "$cms" "the block carries the header's own as-of stamp"
assert_eq "2" "$(f as-of-age-days "$cms")" "the age of the header is measured in days"
assert_eq "false" "$(f stale "$cms")" "a two-day-old header is not stale"

dp=$(blk design-phase "$out")
assert_eq "123" "$(f as-of-age-days "$dp")" "a months-old header reports its real age, not a clamped one"
assert_eq "true" "$(f stale "$dp")" "a header past the two-week threshold is flagged stale"
assert_contains "the header may be behind" "$dp" "the stale note says what to do: trust the sources, say the header lags"
out30=$(SB_STALE_DAYS=200 "$PLAN" --workspace "$WS" --window 2w --today 2026-10-02 2>/dev/null)
assert_eq "false" "$(f stale "$(blk design-phase "$out30")")" "the staleness threshold is configurable"

# an unstamped header is unknown, which is not the same as current
mkdir -p "$WS/projects/unstamped"
printf 'project:  Unstamped\nslug:     unstamped\nstatus:   active\nsrc:      captain\n\n# Claim patterns\njira:     UNS\n' \
  > "$WS/projects/unstamped/CLAUDE.md"
outu=$("$PLAN" --workspace "$WS" --window 2w --today 2026-10-02 2>/dev/null)
un=$(blk unstamped "$outu")
assert_eq "unknown" "$(f stale "$un")" "a header with no as-of: is unknown, not fresh"
assert_contains "not the same as current" "$un" "the plan says why unknown is not current"
rm -rf "$WS/projects/unstamped"

# --- a project with no claim patterns cannot be asked, and the plan says so --
assert_not_contains "jql=" "$dp" "a project with an empty jira: line gets no JQL invented for it"
assert_not_contains "pr_search=" "$dp" "a project with an empty repos: line gets no PR search invented for it"
assert_not_contains "slack_terms=" "$dp" "a project with an empty keywords: line gets no Slack search invented for it"
assert_not_contains "slack_query=" "$dp" "and no channel query either"
assert_contains "no-claim-pattern-for=jira repos slack keywords people" "$dp" "every surface it cannot be asked about is named, slack: among them"
# `slack` is reported as missing even when `keywords:` would stand in: the
# fallback answers a vaguer question, and calling it Slack coverage overstates
# what the project can be asked.
assert_eq "slack" "$(f no-claim-pattern-for "$cms")" \
  "a project with terms but no channel is still reported as having no Slack claim pattern"
assert_contains "absence of a claim pattern, not absence of work" "$dp" \
  "and the plan says how to read that, so an empty section cannot imply an idle project"

# --- scope --------------------------------------------------------------------
one=$("$PLAN" --workspace "$WS" --window 2w --today 2026-10-02 --project design-phase 2>/dev/null)
assert_eq "1" "$(f projects "$one")" "--project narrows the scope"
assert_contains "project=design-phase" "$one" "the named project is planned"
assert_not_contains "project=catalog-migration" "$one" "the others are left out"
two=$("$PLAN" --workspace "$WS" --window 2w --today 2026-10-02 --project design-phase --project catalog-migration 2>/dev/null)
assert_eq "2" "$(f projects "$two")" "--project is repeatable"

out=$("$PLAN" --workspace "$WS" --project nope 2>&1); rc=$?
assert_eq 2 "$rc" "a project that does not exist is refused"
assert_contains "no such project: nope" "$out" "the refusal names it"
assert_not_contains "window.since" "$out" "and refuses before printing a plan, so an empty section cannot be mistaken for no activity"

# --- degrades honestly --------------------------------------------------------
EMPTY="$TMPROOT/empty"
"$INIT" "$EMPTY" >/dev/null 2>&1
out=$("$PLAN" --workspace "$EMPTY" --window 2w --today 2026-10-02 2>/dev/null); rc=$?
assert_eq 0 "$rc" "a workspace with no projects plans cleanly"
assert_eq "0" "$(f projects "$out")" "it reports zero projects rather than inventing one"
assert_contains "window.since" "$out" "the window is still stated"

out=$("$PLAN" --workspace "$TMPROOT/absent" 2>&1); rc=$?
assert_eq 2 "$rc" "a workspace that does not exist is refused"
out=$("$PLAN" --workspace "$WS" --window lastweek 2>&1); rc=$?
assert_eq 1 "$rc" "an unparseable window is refused rather than guessed at"
out=$("$PLAN" --workspace "$WS" --nonsense 2>&1); rc=$?
assert_eq 1 "$rc" "an unknown flag is a usage error"

# a broken project header is surfaced, not swallowed
mkdir -p "$WS/projects/broken"
printf 'project:  I stopped halfway\nstatus:   active\n' > "$WS/projects/broken/CLAUDE.md"
err=$("$PLAN" --workspace "$WS" --window 2w --today 2026-10-02 2>&1 >/dev/null)
assert_contains "warning: projects/broken/CLAUDE.md has no slug: field" "$err" \
  "an unparseable header is reported to whoever is building the report"
rm -rf "$WS/projects/broken"

# --- strictly local -----------------------------------------------------------
# The plan must come out the same for an agent with none of the captain's
# authorizations: it builds query strings and calls nothing (design §8.8).
banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$PLAN"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "the planner builds queries and calls nothing"

# --- path-scoped repos --------------------------------------------------------
"$NEW" --workspace "$WS" --slug scoped --name "Scoped" --goal "one corner of a monorepo" \
  --as-of 2026-09-30 \
  --repos "acme/content:ingest-api/, acme/content:jobs/, acme/ingest-client:src/gps, acme/storefront" \
  >/dev/null 2>&1
out=$("$PLAN" --workspace "$WS" --window 2w --today 2026-10-02 2>/dev/null)
sc=$(blk scoped "$out")
assert_eq "repo:acme/content repo:acme/ingest-client repo:acme/storefront is:pr updated:2026-09-18..2026-10-02" \
  "$(f pr_search "$sc")" "the PR search stays repo-level, with the path suffix stripped and repeats collapsed"
assert_contains "pr_path_filter=acme/content: ingest-api/,jobs/" "$sc" "the path filter is emitted for a scoped repo"
assert_contains "pr_path_filter=acme/ingest-client: src/gps/" "$sc" "one filter line per scoped repo"
assert_not_contains "pr_path_filter=acme/storefront" "$sc" "a whole-repo entry gets no filter"
assert_contains "pr_path_filter_note=" "$sc" "the instruction to apply the filter is in the plan"
assert_contains "--json files" "$sc" "and says how to fetch the changed files"
assert_not_contains "pr_path_filter" "$(blk catalog-migration "$out")" "a project with only whole-repo claims emits no filter"

"$NEW" --workspace "$WS" --slug upgraded --name "Upgraded" --goal "whole repo wins" --as-of 2026-09-30 \
  --repos "acme/mono:sub/, acme/mono" >/dev/null 2>&1
out=$("$PLAN" --workspace "$WS" --project upgraded --window 2w --today 2026-10-02 2>/dev/null)
assert_not_contains "pr_path_filter" "$out" "a plain entry beside a scoped one for the same repo means no filter"
assert_contains "pr_search=repo:acme/mono is:pr" "$out" "and the repo is searched once"

summary "sb-report/sb-report-plan.sh"
