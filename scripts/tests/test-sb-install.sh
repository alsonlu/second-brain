#!/usr/bin/env bash
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"

setup_tmp
printf 'test: sb-install.sh\n'

CLONE="$TMPROOT/it's a clone/second-brain"
mkdir -p "$CLONE"
cp -R "$HERE/../../scripts" "$HERE/../../skills" "$CLONE/"
CLONE="$(cd "$CLONE" && pwd -P)"
INSTALL="$CLONE/scripts/sb-install.sh"

snapshot() {
  ( cd "$1" && find . -print | LC_ALL=C sort | while IFS= read -r p; do
      if [ -L "$p" ]; then printf 'L %s -> %s\n' "$p" "$(readlink "$p")"
      elif [ -f "$p" ]; then printf 'F %s %s\n' "$p" "$(cksum < "$p")"
      else printf 'D %s\n' "$p"; fi
    done )
}

fresh_home() {
  local h="$TMPROOT/$1"
  mkdir -p "$h/.claude"
  printf '%s\n' '{"theme":"dark","hooks":{"SessionStart":[{"matcher":"","hooks":[{"type":"command","command":"echo other-hook","timeout":5}]}]}}' > "$h/.claude/settings.json"
  printf '%s' "$h"
}

run() { local h="$1"; shift; HOME="$h" SB_WORKSPACE= "$INSTALL" "$@" 2>&1; }

if ! command -v jq >/dev/null 2>&1; then
  failed "jq is available for the installer tests" "jq is required by sb-install.sh and is absent"
  summary "sb-install.sh"
  exit $?
fi

NOJQ="$TMPROOT/nojq-bin"
mkdir -p "$NOJQ"
for tool in dirname sed cat basename; do ln -s "$(command -v "$tool")" "$NOJQ/$tool"; done
H=$(fresh_home nojq)
before=$(snapshot "$H")
out=$(HOME="$H" PATH="$NOJQ" /bin/bash "$INSTALL" 2>&1); rc=$?
assert_eq 2 "$rc" "without jq the installer refuses"
assert_contains "jq is required" "$out" "and says why"
assert_eq "$before" "$(snapshot "$H")" "and changes nothing"

H=$(fresh_home dry)
before=$(snapshot "$H")
out=$(run "$H" --dry-run); rc=$?
assert_eq 0 "$rc" "a dry run exits 0"
assert_contains "would link: $H/.claude/skills/sb-capture -> $CLONE/skills/sb-capture" "$out" "a dry run names each link it would make"
assert_contains "would add: SessionStart hook" "$out" "and the hook it would add"
assert_contains "would create: store at $H/Documents/workspace/second-brain" "$out" "and the store it would create"
assert_eq "$before" "$(snapshot "$H")" "a dry run changes nothing"

H=$(fresh_home home)
WS="$H/Documents/workspace/second-brain"
out=$(run "$H"); rc=$?
assert_eq 0 "$rc" "the first run exits 0"
assert_contains "install: 8 change(s)" "$out" "the first run reports what it changed"
for name in sb-bootstrap sb-capture sb-meeting-notes sb-project sb-report sb-sync; do
  assert_eq "$CLONE/skills/$name" "$(readlink "$H/.claude/skills/$name")" "$name is linked into ~/.claude/skills from the clone"
done
cmd=$(jq -r '.hooks.SessionStart[].hooks[].command | select(contains("sb-load-context.sh"))' "$H/.claude/settings.json")
assert_contains "s a clone/second-brain/scripts/sb-load-context.sh" "$cmd" "the hook path is computed from where the repo is cloned"
assert_eq "echo other-hook" "$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$H/.claude/settings.json")" "an existing hook is kept"
assert_eq "dark" "$(jq -r '.theme' "$H/.claude/settings.json")" "and so is every other setting"
assert_eq 10 "$(jq -r '.hooks.SessionStart[1].hooks[0].timeout' "$H/.claude/settings.json")" "the hook carries the 10 s timeout"
assert_file "$H/.claude/settings.json.sb-install.bak" "the previous settings.json is backed up"
loaded=$(cd "$TMPROOT" && HOME="$H" bash -c "$cmd" 2>&1)
assert_contains "[second-brain]" "$loaded" "the registered hook command runs, even through a quote and a space in the path"
assert_contains "from $WS" "$loaded" "and loads the store it created"
assert_file "$WS/CLAUDE.md" "the store has a root context"
assert_contains "_none yet" "$(cat "$WS/CLAUDE.md")" "and its portfolio ships empty"
assert_eq ".gitkeep" "$(ls -A "$WS/projects")" "and it has no projects"

marker="$TMPROOT/after-first-run"
sleep 1
: > "$marker"
before=$(snapshot "$H")
out=$(run "$H"); rc=$?
assert_eq 0 "$rc" "the second run exits 0"
assert_contains "nothing to do — already installed" "$out" "the second run says there is nothing to do"
assert_not_contains "linked:" "$out" "the second run links nothing"
assert_not_contains "added:" "$out" "the second run adds no hook"
assert_not_contains "created:" "$out" "the second run creates nothing"
assert_eq "$before" "$(snapshot "$H")" "the second run leaves every file, link and directory as it was"
assert_eq "" "$(find "$H" -newer "$marker" -print)" "and writes to nothing, so no timestamp moves either"
assert_eq 1 "$(jq '[.hooks.SessionStart[].hooks[] | select(.command | contains("sb-load-context.sh"))] | length' "$H/.claude/settings.json")" "the loader is registered exactly once"

H2=$(fresh_home stale)
jq '.hooks.SessionStart += [{matcher: "", hooks: [{type: "command", command: "/old/clone/scripts/sb-load-context.sh", timeout: 10}]}]' "$H2/.claude/settings.json" > "$TMPROOT/s.json" && cp "$TMPROOT/s.json" "$H2/.claude/settings.json"
before=$(snapshot "$H2")
out=$(run "$H2"); rc=$?
assert_eq 2 "$rc" "a loader from another clone is refused rather than doubled"
assert_contains "/old/clone/scripts/sb-load-context.sh" "$out" "and the refusal names it"
assert_eq "$before" "$(snapshot "$H2")" "and nothing is changed"

H7=$(fresh_home byhand)
jq --arg cmd "$CLONE/scripts/sb-load-context.sh" '.hooks.SessionStart += [{matcher: "", hooks: [{type: "command", command: $cmd, timeout: 10}]}]' "$H7/.claude/settings.json" > "$TMPROOT/s.json" && cp "$TMPROOT/s.json" "$H7/.claude/settings.json"
out=$(run "$H7"); rc=$?
assert_eq 2 "$rc" "a loader for this clone registered by hand, without quoting or a store path, is refused rather than doubled"
out=$(run "$H7" --uninstall); rc=$?
assert_contains "removed:  SessionStart hook" "$out" "and --uninstall recognises and removes it"
assert_eq "echo other-hook" "$(jq -r '[.hooks.SessionStart[].hooks[].command] | join(",")' "$H7/.claude/settings.json")" "leaving only the other hook"
out=$(run "$H7"); rc=$?
assert_eq 0 "$rc" "after which the installer registers its own entry"

H3=$(fresh_home foreign)
mkdir -p "$H3/.claude/skills/sb-report"
before=$(snapshot "$H3")
out=$(run "$H3"); rc=$?
assert_eq 2 "$rc" "a skill directory the installer did not make is refused"
assert_contains "$H3/.claude/skills/sb-report already exists" "$out" "and the refusal names it"
assert_eq "$before" "$(snapshot "$H3")" "and nothing is changed — no partial install"

H4=$(fresh_home occupied)
mkdir -p "$H4/Documents/workspace/second-brain"
: > "$H4/Documents/workspace/second-brain/notes.txt"
out=$(run "$H4"); rc=$?
assert_eq 2 "$rc" "a store path holding someone else's files is refused"
assert_eq "" "$(ls -A "$H4/.claude/skills" 2>/dev/null)" "and no skill is linked"
assert_not_contains "sb-load-context.sh" "$(cat "$H4/.claude/settings.json")" "and no hook is added"

H5=$(fresh_home badjson)
printf '{"hooks": ' > "$H5/.claude/settings.json"
before=$(snapshot "$H5")
out=$(run "$H5"); rc=$?
assert_eq 2 "$rc" "a settings.json that is not valid JSON is refused"
assert_eq "$before" "$(snapshot "$H5")" "and left exactly as it was"

H6=$(fresh_home custom)
out=$(run "$H6" --workspace "$H6/elsewhere/brain"); rc=$?
assert_eq 0 "$rc" "--workspace installs against another store path"
assert_file "$H6/elsewhere/brain/CLAUDE.md" "and creates the store there"
assert_contains "elsewhere/brain" "$(jq -r '.hooks.SessionStart[1].hooks[0].command' "$H6/.claude/settings.json")" "and the hook loads that store"

before=$(snapshot "$H")
out=$(run "$H" --uninstall --dry-run); rc=$?
assert_eq 0 "$rc" "an uninstall dry run exits 0"
assert_contains "would remove: $H/.claude/skills/sb-capture" "$out" "and names what it would remove"
assert_eq "$before" "$(snapshot "$H")" "and changes nothing"

out=$(run "$H" --uninstall); rc=$?
assert_eq 0 "$rc" "uninstall exits 0"
assert_eq "" "$(ls -A "$H/.claude/skills")" "uninstall removes every skill link"
assert_not_contains "sb-load-context.sh" "$(cat "$H/.claude/settings.json")" "uninstall removes the hook"
assert_eq "echo other-hook" "$(jq -r '.hooks.SessionStart[0].hooks[0].command' "$H/.claude/settings.json")" "and keeps the other hook"
assert_file "$WS/CLAUDE.md" "uninstall leaves the store in place"
out=$(run "$H" --uninstall); rc=$?
assert_contains "nothing to do — already uninstalled" "$out" "a second uninstall changes nothing"

banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$INSTALL"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "the installer source contains no network or source-system command"

summary "sb-install.sh"
