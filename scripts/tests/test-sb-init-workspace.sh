#!/usr/bin/env bash
#
# The initializer is the captain's own command and runs against a path that may
# already hold work. Idempotence and refusal are therefore the two properties
# worth proving. Every case runs against a temporary directory — never against
# ~/Documents/workspace/second-brain.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
INIT="$HERE/../sb-init-workspace.sh"
LOADER="$HERE/../sb-load-context.sh"

setup_tmp
printf 'test: sb-init-workspace.sh\n'

# --- creates the five PARA directories, the repo, and the root template -------
WS="$TMPROOT/fresh"
first=$("$INIT" "$WS" 2>&1); rc=$?
assert_eq 0 "$rc" "fresh init exits 0"
for d in inbox projects areas resources archives; do
  assert_dir "$WS/$d" "creates $d/"
done
assert_dir "$WS/.git" "git-inits the workspace"
assert_file "$WS/CLAUDE.md" "writes the root context template"
assert_file "$WS/.sb-workspace" "writes its own marker"
assert_eq "" "$(git -C "$WS" remote 2>/dev/null)" "adds no git remote — this store is local by decision"

# prints exactly what it created
assert_contains "created: inbox/" "$first" "reports the inbox it created"
assert_contains "created: CLAUDE.md (as-of: $(date +%Y-%m-%d))" "$first" "reports the root context with its stamp"
assert_not_contains "exists:" "$first" "a fresh run reports nothing as pre-existing"

# --- the template carries its stamp, the portfolio, and the routing table -----
root=$(cat "$WS/CLAUDE.md")
assert_contains "as-of: $(date +%Y-%m-%d)" "$root" "template carries its own as-of stamp"
assert_contains "## Active portfolio" "$root" "template has the active-portfolio section"
assert_contains "at most 10 active projects" "$root" "template states the project cap"
assert_contains "## Where each kind of fact lives" "$root" "template says where each kind of fact lives"
for home in "data/captain.md" "data/learnings.md" "AGENTS.md" "lives here"; do
  assert_contains "$home" "$root" "fact routing names $home"
done
assert_contains "docs/design.md" "$root" "the compact routing summary points at the full table"
assert_contains "two weeks" "$root" "template carries the two-week staleness instruction"
assert_contains "budget: 60 lines" "$root" "template states the budget it is governed by"
assert_contains "refusing to route is on purpose" "$root" "template says inbox/ refusal is deliberate"
for d in inbox/ projects/ areas/ resources/ archives/; do
  assert_contains "$d" "$root" "template describes $d"
done
assert_contains "src: captain" "$root" "template records that a project may stand on the captain's word"
assert_contains "never be demoted for lack of evidence" "$root" "provenance keeps the src: captain rule"
assert_contains "never promoted to fact by a later pass" "$root" "provenance keeps the inference rule"
assert_contains "as-of:" "$root" "provenance keeps the as-of: requirement"

BUDGET=60
HEADROOM_FLOOR=20
CEILING=$((BUDGET - HEADROOM_FLOOR))
lines=$(awk 'END { print NR }' "$WS/CLAUDE.md")
headroom=$((BUDGET - lines))
if [ "$lines" -le "$CEILING" ]; then
  pass "template is ${lines} lines — leaves ${headroom} lines of headroom inside the ${BUDGET}-line budget"
else
  failed "template leaves at least ${HEADROOM_FLOOR} lines of headroom" \
    "template is ${lines} lines, want <= ${CEILING} (headroom ${headroom}, want >= ${HEADROOM_FLOOR})"
fi

GROWN="$TMPROOT/grown"
cp -R "$WS" "$GROWN"
{
  i=1
  while [ "$i" -le 10 ]; do
    printf -- '- project-%d — goal (as-of: 2026-10-01, src: captain)\n' "$i"
    i=$((i + 1))
  done
  printf 'A line of my own.\nAnd another.\nAnd a third.\n'
} >> "$GROWN/CLAUDE.md"
grown_lines=$(awk 'END { print NR }' "$GROWN/CLAUDE.md")
out=$(SB_WORKSPACE="$GROWN" "$LOADER" 2>&1)
assert_not_contains "BUDGET EXCEEDED" "$out" \
  "template plus 10 projects and 3 lines of prose is ${grown_lines} lines — still inside the budget"
out=$(SB_WORKSPACE="$WS" "$LOADER" 2>&1)
assert_not_contains "BUDGET EXCEEDED" "$out" "a freshly initialized workspace loads without a budget warning"

# --- idempotent ---------------------------------------------------------------
cp "$WS/CLAUDE.md" "$TMPROOT/claude.before"
printf -- '- my-project — goal (as-of: 2026-10-01, src: captain)\n' >> "$WS/CLAUDE.md"
cp "$WS/CLAUDE.md" "$TMPROOT/claude.edited"
second=$("$INIT" "$WS" 2>&1); rc=$?
assert_eq 0 "$rc" "re-running on its own workspace exits 0"
assert_not_contains "created:" "$second" "re-run creates nothing"
assert_contains "exists:  CLAUDE.md (left untouched)" "$second" "re-run reports the root context as untouched"
assert_contains "nothing to do" "$second" "re-run says there was nothing to do"
if cmp -s "$TMPROOT/claude.edited" "$WS/CLAUDE.md"; then
  pass "re-run does not clobber captain edits to the root context"
else
  failed "re-run does not clobber captain edits to the root context" "CLAUDE.md changed"
fi

# a missing PARA directory is restored without touching anything else
rm -rf "$WS/areas"
third=$("$INIT" "$WS" 2>&1)
assert_contains "created: areas/" "$third" "re-run restores a deleted PARA directory"
assert_contains "exists:  inbox/" "$third" "re-run leaves the directories that are already there"

# --- refuses rather than clobbers --------------------------------------------
BUSY="$TMPROOT/busy"
mkdir -p "$BUSY"
printf 'my notes\n' > "$BUSY/notes.md"
out=$("$INIT" "$BUSY" 2>&1); rc=$?
assert_eq 2 "$rc" "a non-empty unmarked target is refused with exit 2"
assert_contains "refused:" "$out" "the refusal says so"
assert_contains "notes.md" "$out" "the refusal names what it found"
assert_eq "my notes" "$(cat "$BUSY/notes.md")" "the refused target is left untouched"
assert_eq "" "$(ls -A "$BUSY" | grep -v '^notes.md$')" "the refused target gains no PARA directories"

# a hidden file counts as occupied too
HID="$TMPROOT/hidden"
mkdir -p "$HID"
printf 'x\n' > "$HID/.secret"
out=$("$INIT" "$HID" 2>&1); rc=$?
assert_eq 2 "$rc" "a target holding only a hidden file is refused"

# a file where a directory should be is refused, not overwritten
printf 'not a directory\n' > "$TMPROOT/afile"
out=$("$INIT" "$TMPROOT/afile" 2>&1); rc=$?
assert_eq 2 "$rc" "a non-directory target is refused"
assert_eq "not a directory" "$(cat "$TMPROOT/afile")" "the non-directory target is left untouched"

PRE="$TMPROOT/prepared"
mkdir -p "$PRE"
git init -q "$PRE"
out=$("$INIT" "$PRE" 2>&1); rc=$?
assert_eq 0 "$rc" "an empty prepared git repo is accepted"
assert_contains "exists:  .git/" "$out" "the prepared repo is reused, not re-inited"

summary "sb-init-workspace.sh"
