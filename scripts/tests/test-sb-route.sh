#!/usr/bin/env bash
#
# The routing contract (docs/design.md §6) decides whether this system works, and
# a misroute is invisible rather than wrong-and-visible (§8.2), so each tier is
# tested explicitly rather than through one happy path. The cases that matter
# most are the ones where the resolver must *refuse*: tier 3 is a first-class
# success, and it is the only reason the error rate is observable at all.
#
# Every fixture is a temporary workspace. Nothing here reads
# ~/Documents/workspace/second-brain, and nothing here reaches a source system.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
ROUTE="$HERE/../sb-route.sh"

setup_tmp
printf 'test: sb-route.sh\n'

mkproject() { # mkproject <workspace> <dir>  (header on stdin)
  mkdir -p "$1/projects/$2"
  cat > "$1/projects/$2/CLAUDE.md"
}
mkws() { mkdir -p "$1/projects" "$1/inbox"; }
field() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }

# --- fixture A: two well-formed projects with distinct claim patterns ---------
A="$TMPROOT/a"; mkws "$A"
mkproject "$A" catalog-migration <<'EOF'
project:  Catalog migration
slug:     catalog-migration
status:   active
as-of:    2026-09-30
src:      captain

# Claim patterns
jira:     CAT-4134, CAT
repos:    acme/content, acme/storefront
slack:    proj-catalog
keywords: catalog, cms, deprecat
people:   dana, raj
EOF
mkproject "$A" checkout-latency <<'EOF'
project:  Checkout latency
slug:     checkout-latency
status:   active
as-of:    2026-09-28
src:      captain

# Claim patterns
jira:     PLAT-900
repos:    acme/orders-api
keywords: checkout, latency
people:
EOF

# --- list: the parsed header is what the other skills build on ---------------
out=$("$ROUTE" list --workspace "$A" 2>&1); rc=$?
assert_eq 0 "$rc" "list exits 0"
assert_contains "projects=2" "$out" "list counts the projects it parsed"
assert_contains "slug=catalog-migration" "$out" "list reports a slug"
assert_contains "keywords=catalog, cms, deprecat" "$out" "list reports the claim patterns verbatim"
assert_contains "slack=proj-catalog" "$out" "list carries slack: through for sb-report to consume"
assert_contains "path=projects/checkout-latency/CLAUDE.md" "$out" "list reports where each header lives"
assert_contains "as-of=2026-09-30" "$out" "list carries the as-of stamp so a caller can see staleness"
assert_not_contains "unparseable=" "$out" "a well-formed header is not flagged"

# --- tier 1: deterministic claim ---------------------------------------------
out=$("$ROUTE" resolve --workspace "$A" --jira CAT-4134 2>&1); rc=$?
assert_eq 0 "$rc" "a tier 1 resolution exits 0"
assert_eq "1" "$(field tier "$out")" "an exact jira: key match is tier 1"
assert_eq "projects/catalog-migration" "$(field route "$out")" "tier 1 routes to the claiming project"
assert_contains "reason=matched jira:CAT-4134" "$out" "tier 1 states which claim matched"

out=$("$ROUTE" resolve --workspace "$A" --jira cat-4134 2>&1)
assert_eq "1" "$(field tier "$out")" "a lowercase key still matches — keys are normalised, not rejected"

# rule B: the repo is claimed and the title carries a key of its Jira project
out=$("$ROUTE" resolve --workspace "$A" --repo acme/content --title "CAT-9001 drop the legacy reader" 2>&1)
assert_eq "1" "$(field tier "$out")" "repos: match plus a key in the title is tier 1"
assert_contains "matched repos:acme/content on a title carrying CAT-9001" "$out" "tier 1 names the repo and the key"

out=$("$ROUTE" resolve --workspace "$A" --title "CAT-9001 drop the legacy reader" 2>&1)
assert_eq "3" "$(field tier "$out")" "a key matching only a bare jira: prefix, with no repo, is not a tier 1 claim"
assert_contains "best score 3" "$out" "a bare prefix on its own is a scored signal worth 3, below the minimum"

# rule C: a full claimed key in a branch name, lowercase as git usually has it
out=$("$ROUTE" resolve --workspace "$A" --branch "feat/plat-900-cache-warm" 2>&1)
assert_eq "1" "$(field tier "$out")" "a full claimed key in a branch name is tier 1"
assert_eq "projects/checkout-latency" "$(field route "$out")" "the branch key routes to its project"

# THE ordering property: tier 1 wins outright over a far stronger tier 2 signal.
out=$("$ROUTE" resolve --workspace "$A" --jira PLAT-900 \
  --text "Catalog migration: dana and raj agreed to deprecat the cms catalog" 2>&1)
assert_eq "1" "$(field tier "$out")" "tier 1 runs before tier 2, not alongside it"
assert_eq "projects/checkout-latency" "$(field route "$out")" \
  "a deterministic key beats an explicit mention plus three keyword hits plus two people"
assert_not_contains "score" "$out" "a tier 1 decision does no scoring at all"

# --- tier 1 conflict: one project matches or none do -------------------------
C="$TMPROOT/conflict"; mkws "$C"
for d in alpha beta; do
  mkproject "$C" "$d" <<EOF
project:  Project ${d}
slug:     ${d}
status:   active
as-of:    2026-10-01
src:      captain

# Claim patterns
jira:     CAT-4134
repos:
keywords:
people:
EOF
done
out=$("$ROUTE" resolve --workspace "$C" --jira CAT-4134 2>&1); rc=$?
assert_eq 0 "$rc" "a claim conflict is reported, not an error exit"
assert_eq "3" "$(field tier "$out")" "two projects claiming one key goes to inbox, not to a coin flip"
assert_contains "warning=two or more projects make the same deterministic claim" "$out" "the duplicated claim pattern is named loudly"
assert_contains "alpha" "$out" "the conflict names the first claimant"
assert_contains "beta" "$out" "the conflict names the second claimant"
assert_contains "refusing to guess which one owns it" "$out" "the refusal says what it refused to do"

# --- tier 2: weighted score ---------------------------------------------------
out=$("$ROUTE" resolve --workspace "$A" --text "the cms catalog reader is nearly gone" 2>&1)
assert_eq "2" "$(field tier "$out")" "two keyword hits with no rival is tier 2"
assert_contains "keywords:catalog/cms" "$out" "tier 2 names the keywords that scored"
assert_contains "score 4 vs 0 runner-up" "$out" "tier 2 shows the score and the runner-up it beat"

out=$("$ROUTE" resolve --workspace "$A" --mention catalog-migration --person dana \
  --text "we agreed to hold the line" 2>&1)
assert_eq "2" "$(field tier "$out")" "an explicit mention plus a people: hit is tier 2"
assert_contains "mention(+4)" "$out" "the mention is shown as a scoring signal"
assert_contains "people:dana(+1)" "$out" "the people: overlap is shown as a scoring signal"

# a key-less PR in a claimed repo: tier 1 cannot see it, tier 2 must
out=$("$ROUTE" resolve --workspace "$A" --repo acme/orders-api --title "bump deps" 2>&1)
assert_eq "3" "$(field tier "$out")" "a claimed repo alone is a candidate, not a claim"
assert_contains "checkout-latency:3" "$out" "the repo signal scores and is reported"
out=$("$ROUTE" resolve --workspace "$A" --repo acme/orders-api --title "speed up checkout" 2>&1)
assert_eq "2" "$(field tier "$out")" "a claimed repo plus a keyword hit clears the minimum"

# --- tier 3: refusing to route is the success case ---------------------------
out=$("$ROUTE" resolve --workspace "$A" --text "remember to renew the parking permit" 2>&1); rc=$?
assert_eq 0 "$rc" "refusing to route exits 0 — it is a first-class outcome, not a failure"
assert_eq "3" "$(field tier "$out")" "an item nothing claims is tier 3"
assert_eq "inbox" "$(field route "$out")" "tier 3 routes to inbox/"
assert_contains "no project matched any signal" "$out" "tier 3 says why it refused"

# below the minimum: one weak hit is a candidate, and the candidate is carried
out=$("$ROUTE" resolve --workspace "$A" --text "the checkout page" 2>&1)
assert_eq "3" "$(field tier "$out")" "a single keyword hit is below the minimum score"
assert_contains "best score 2 is below the minimum of 4" "$out" "the refusal names the score and the threshold"
assert_contains "candidates=checkout-latency:2" "$out" "tier 3 carries the candidates it considered"

# THE margin property: two projects that both match, too close to separate.
M="$TMPROOT/margin"; mkws "$M"
for d in batch-migration-a batch-migration-b; do
  mkproject "$M" "$d" <<EOF
project:  ${d}
slug:     ${d}
status:   active
as-of:    2026-10-01
src:      captain

# Claim patterns
jira:
repos:
keywords: migration, batch
people:
EOF
done
out=$("$ROUTE" resolve --workspace "$M" --text "kicked off the batch migration tonight" 2>&1)
assert_eq "3" "$(field tier "$out")" "two projects matching the same keywords fall through to inbox"
assert_contains "margin 0 is under the required 2" "$out" "the refusal names the margin it needed"
assert_contains "batch-migration-a:4" "$out" "both candidates are carried, with their scores"
assert_contains "batch-migration-b:4" "$out" "both candidates are carried, with their scores"

# the thresholds are tunable, because step 1 exists to tune them by real use
out=$(SB_MARGIN=0 "$ROUTE" resolve --workspace "$M" --text "kicked off the batch migration tonight" 2>&1)
assert_eq "2" "$(field tier "$out")" "SB_MARGIN=0 lets the tie resolve — the threshold is honoured, not hardcoded"
out=$(SB_MIN_SCORE=2 "$ROUTE" resolve --workspace "$A" --text "the checkout page" 2>&1)
assert_eq "2" "$(field tier "$out")" "SB_MIN_SCORE is honoured"

# --- an empty keywords: line is honest, and must match nothing ---------------
# design §5: "an empty keywords: line is honest, a guessed one poisons routing
# for months". Honest means inert — not a wildcard.
E="$TMPROOT/empty"; mkws "$E"
mkproject "$E" design-phase-work <<'EOF'
project:  Design phase work
slug:     design-phase-work
status:   active
as-of:    2026-10-01
src:      captain

# Claim patterns
jira:
repos:
keywords:
people:
EOF
out=$("$ROUTE" resolve --workspace "$E" --text "an arbitrary sentence about nothing in particular" 2>&1)
assert_eq "3" "$(field tier "$out")" "a project with every claim pattern empty claims nothing"
assert_eq "" "$(field candidates "$out")" "an empty keywords: line produces no candidate at all"
assert_eq "0" "$(field warnings "$out")" "declaring a pattern empty is not a defect and is not warned about"
out=$("$ROUTE" list --workspace "$E" 2>&1)
assert_contains "keywords=" "$out" "list reports the empty keywords: line as empty"
assert_not_contains "unparseable=" "$out" "an empty claim pattern is still a parseable header"
# and it is still reachable by name, which is what makes src: captain projects usable
out=$("$ROUTE" resolve --workspace "$E" --mention design-phase-work --text "status is unchanged" 2>&1)
assert_eq "2" "$(field tier "$out")" "a project with no claim patterns is still reachable when named outright"

# --- an unparseable header is reported, never silently skipped ----------------
U="$TMPROOT/unparseable"; mkws "$U"
mkproject "$U" broken <<'EOF'
project:  Something I started typing
status:   active

# Claim patterns
keywords: widget
EOF
mkproject "$U" sound <<'EOF'
project:  A sound project
slug:     sound
status:   active
as-of:    2026-10-01
src:      captain

# Claim patterns
jira:     SND-1
repos:
keywords: sprocket
people:
EOF
out=$("$ROUTE" resolve --workspace "$U" --text "a widget problem" 2>&1); rc=$?
assert_eq 0 "$rc" "a broken header does not break resolution for the others"
assert_contains "warning=projects/broken/CLAUDE.md has no slug: field" "$out" "the unparseable header is named, with its path"
assert_contains "excluded from routing" "$out" "the warning says what the consequence is"
assert_contains "lands in inbox/" "$out" "the warning says where its items will go instead"
assert_eq "1" "$(field warnings "$out")" "the warning is counted so a caller can notice it"
assert_eq "1" "$(field projects_considered "$out")" "the broken project is excluded from the candidate set"
assert_eq "3" "$(field tier "$out")" "its keywords do not route, because its header cannot be trusted"
out=$("$ROUTE" list --workspace "$U" 2>&1)
assert_contains "unparseable=no slug: field" "$out" "list flags the unparseable header too"
assert_contains "undeclared=" "$out" "list distinguishes fields that were never declared"
# list and resolve report header defects in the same shape, so a caller has one
# thing to grep for rather than two
assert_contains "warning=projects/broken/CLAUDE.md has no slug: field" "$out" \
  "list emits the defect as a warning= line, the same shape resolve uses"
# the sound project beside it still works
out=$("$ROUTE" resolve --workspace "$U" --jira SND-1 2>&1)
assert_eq "1" "$(field tier "$out")" "a sound header beside a broken one still resolves"

# a header whose slug disagrees with its directory: reported, and the directory wins
mkproject "$U" mismatched <<'EOF'
project:  Renamed at some point
slug:     old-name
status:   active
as-of:    2026-10-01
src:      captain

# Claim patterns
jira:     MIS-1
repos:
keywords:
people:
EOF
out=$("$ROUTE" resolve --workspace "$U" --jira MIS-1 2>&1)
assert_contains "header and directory disagree" "$out" "a slug that disagrees with its directory is reported"
assert_eq "projects/mismatched" "$(field route "$out")" "routing uses the directory, which is where the files actually are"

# the template placeholder left unfilled is not a claim pattern
P="$TMPROOT/placeholder"; mkws "$P"
mkproject "$P" half-filled <<'EOF'
project:  Half filled in
slug:     half-filled
status:   active
as-of:    2026-10-01
src:      captain

# Claim patterns
jira:     <keys, or empty>
repos:    acme/thing
keywords: sprocket
people:   <names>
EOF
out=$("$ROUTE" resolve --workspace "$P" --repo acme/thing --text "a sprocket question" 2>&1)
assert_contains "left the template placeholder in: jira" "$out" "an unfilled placeholder is reported"
assert_contains "people" "$out" "every unfilled placeholder is reported, not just the first"
assert_eq "2" "$(field tier "$out")" "the patterns that were filled in still work"
out=$("$ROUTE" resolve --workspace "$P" --jira "<keys" 2>&1)
assert_eq "3" "$(field tier "$out")" "a placeholder is scored as empty, never as a literal key"

# --- `slack:` is carried, and deliberately scores nothing --------------------
# An exact channel match would be a strong deterministic signal and arguably
# belongs in tier 1 beside jira: and repos:, but that is a change to the
# resolution order in §6 — the load-bearing decision in the design — so it is a
# recorded follow-up, not a quiet addition. The router carries the field for
# sb-report and routes on none of it. If someone later teaches it to, this test
# fails, which is the point: the contract changes visibly or not at all.
S="$TMPROOT/slackonly"; mkws "$S"
mkproject "$S" quiet-work <<'EOF'
project:  Quiet work
slug:     quiet-work
status:   active
as-of:    2026-10-01
src:      captain

# Claim patterns
jira:
repos:
slack:    proj-pipeline-audit, shared-catalog
keywords:
people:
EOF
out=$("$ROUTE" resolve --workspace "$S" --text "decided this in #proj-pipeline-audit this morning" 2>&1); rc=$?
assert_eq 0 "$rc" "resolving against a channel-only header exits 0"
assert_eq "3" "$(field tier "$out")" "a channel named in the text does not route — slack: is not a routing tier (§6)"
assert_eq "" "$(field candidates "$out")" "and it is not even a tier-2 candidate"
out=$("$ROUTE" list --workspace "$S" 2>&1)
assert_contains "slack=proj-pipeline-audit, shared-catalog" "$out" "but list carries every declared channel through verbatim"
assert_not_contains "unparseable=" "$out" "a header whose only claim pattern is its channel is well formed"
assert_not_contains "undeclared=" "$out" "and declares the whole §6 field set"

# a header written before slack: existed is missing a field, not broken
mkproject "$S" older-header <<'EOF'
project:  Older header
slug:     older-header
status:   active
as-of:    2026-09-01
src:      captain

# Claim patterns
jira:     OLD-1
repos:
keywords:
people:
EOF
out=$("$ROUTE" list --workspace "$S" 2>&1)
assert_contains "undeclared=slack" "$out" "a header predating slack: is reported as never having declared it"
out=$("$ROUTE" resolve --workspace "$S" --jira OLD-1 2>&1)
assert_eq "1" "$(field tier "$out")" "and still routes on the patterns it does declare"
assert_eq "0" "$(field warnings "$out")" "an undeclared field is not a defect — it is a header to extend, not to fix"

# --- degrades honestly -------------------------------------------------------
out=$("$ROUTE" resolve --workspace "$TMPROOT/nope" --text "x" 2>&1); rc=$?
assert_eq 2 "$rc" "a missing workspace is an error, not a silent inbox route"
assert_contains "no workspace at" "$out" "the missing workspace is named"

N="$TMPROOT/noprojects"; mkws "$N"
out=$("$ROUTE" resolve --workspace "$N" --text "my very first capture" 2>&1); rc=$?
assert_eq 0 "$rc" "an empty projects/ resolves cleanly — the first capture takes this path"
assert_eq "3" "$(field tier "$out")" "with no project to claim it, the first capture goes to inbox/"
assert_contains "not a fallback" "$out" "the empty-portfolio route says inbox/ is the correct destination"
out=$("$ROUTE" list --workspace "$N" 2>&1)
assert_contains "projects=0" "$out" "list on an empty portfolio reports zero rather than failing"

out=$("$ROUTE" 2>&1); rc=$?
assert_eq 1 "$rc" "no subcommand is a usage error"
out=$("$ROUTE" sideways 2>&1); rc=$?
assert_eq 1 "$rc" "an unknown subcommand is a usage error"
out=$("$ROUTE" resolve --jira 2>&1); rc=$?
assert_eq 1 "$rc" "a flag missing its value is a usage error, not an empty signal"

# --- path-scoped repos: owner/repo:path/ --------------------------------------
P="$TMPROOT/p"; mkws "$P"
mkproject "$P" pipeline-audit <<'EOF'
project:  Pipeline audit
slug:     pipeline-audit
status:   active
as-of:    2026-10-05
src:      captain

# Claim patterns
jira:     AUD
repos:    acme/content:ingest-api/, acme/content:jobs, acme/ingest-client:src/gps/
keywords: gps
people:
EOF
mkproject "$P" whole-repo <<'EOF'
project:  Whole repo
slug:     whole-repo
status:   active
as-of:    2026-10-05
src:      captain

# Claim patterns
jira:     WEB
repos:    acme/storefront
keywords:
people:
EOF

out=$("$ROUTE" list --workspace "$P" 2>&1)
assert_contains "repos=acme/content:ingest-api/, acme/content:jobs," "$out" "list reports the scoped repos: line verbatim"

out=$("$ROUTE" resolve --workspace "$P" --repo acme/content --title "fix" \
  --path ingest-api/src/a.ts --path README.md 2>&1)
assert_eq 3 "$(field tier "$out")" "a key-less scoped match scores 3, under the minimum of 4 — same as a whole-repo match"
assert_contains "best score 3 is below the minimum" "$out" "and the reason is the score, not the path gate"

out=$("$ROUTE" resolve --workspace "$P" --repo acme/content --title "AUD-12 fix" \
  --path ingest-api/src/a.ts --path README.md 2>&1)
assert_eq 1 "$(field tier "$out")" "a changed file under a scoped path lets the repo claim (tier 1)"
assert_eq projects/pipeline-audit "$(field route "$out")" "and routes to the project"

out=$("$ROUTE" resolve --workspace "$P" --repo acme/content --title "gps fix" --path ./ingest-api/a 2>&1)
assert_eq 2 "$(field tier "$out")" "a scoped repo match feeds the tier 2 score"
assert_contains "repos:acme/content(+3)" "$out" "and the reason names it"

out=$("$ROUTE" resolve --workspace "$P" --repo acme/content --title "AUD-12 fix" --path jobs/x.py 2>&1)
assert_eq projects/pipeline-audit "$(field route "$out")" "a path listed without a trailing slash still matches its directory"

out=$("$ROUTE" resolve --workspace "$P" --repo acme/content --title "gps fix" --path ingest-api-v2/a.ts --path jobsx/y 2>&1)
assert_eq 3 "$(field tier "$out")" "a sibling directory sharing a prefix is not under the path"
assert_contains "none of the 2 changed file(s) is under it" "$out" "and the reason says no file was under the paths"

out=$("$ROUTE" resolve --workspace "$P" --repo acme/content --title "AUD-12 fix" 2>&1)
out=$("$ROUTE" resolve --workspace "$P" --repo acme/content --title "gps fix" 2>&1)
assert_eq 3 "$(field tier "$out")" "with no file list a scoped repo is not claimed on the repo match alone"
assert_eq inbox "$(field route "$out")" "so it goes to inbox"
assert_contains "no --path/--paths-file was supplied" "$out" "and the reason line names the missing file list"
assert_contains "ingest-api/,jobs/" "$out" "and the paths it wanted"

printf 'ingest-api/a.ts\nother/b.ts\n' > "$TMPROOT/files.txt"
out=$("$ROUTE" resolve --workspace "$P" --repo acme/ingest-client --title "AUD-9 fix" --paths-file "$TMPROOT/files.txt" 2>&1)
assert_contains "none of the 2 changed file(s)" "$out" "--paths-file feeds the same gate (nothing under src/gps/)"
printf 'src/gps/map.ts\n' > "$TMPROOT/files2.txt"
out=$("$ROUTE" resolve --workspace "$P" --repo acme/ingest-client --title "gps fix" --paths-file "$TMPROOT/files2.txt" 2>&1)
assert_eq 2 "$(field tier "$out")" "a file under the listed path counts via --paths-file"
"$ROUTE" resolve --workspace "$P" --paths-file "$TMPROOT/missing.txt" >/dev/null 2>&1
assert_eq 1 "$?" "an unreadable --paths-file is a usage error, not an empty list"

out=$("$ROUTE" resolve --workspace "$P" --repo acme/storefront --title "WEB-1 thing" 2>&1)
assert_eq 1 "$(field tier "$out")" "a plain owner/repo entry still claims with no file list"
out=$("$ROUTE" resolve --workspace "$P" --repo acme/storefront --title "WEB-1 thing" --path anything/x 2>&1)
assert_eq 1 "$(field tier "$out")" "and regardless of the files"

mkproject "$P" mixed <<'EOF'
project:  Mixed
slug:     mixed
status:   active
as-of:    2026-10-05
src:      captain

# Claim patterns
jira:     MIX
repos:    acme/mono:sub/, acme/mono
keywords:
people:
EOF
out=$("$ROUTE" resolve --workspace "$P" --repo acme/mono --title "MIX-1 x" 2>&1)
assert_eq projects/mixed "$(field route "$out")" "a plain entry beside scoped ones makes the repo whole"

out=$("$ROUTE" resolve --workspace "$P" --repo Acme/Content --title "AUD-12 fix" --path ingest-api/a.ts 2>&1)
assert_eq 1 "$(field tier "$out")" "repo names match case-insensitively"

# --- strictly local ----------------------------------------------------------
# Routing runs on every capture and must never depend on a source system being
# reachable: an agent without the captain's authorization sees none of them
# (design §8.8), and a router that needed one would route everything to inbox.
banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$ROUTE"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "the resolver source contains no network or source-system command"

summary "sb-route.sh"
