#!/usr/bin/env bash

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
KEYS="$HERE/../sb-keys.sh"

setup_tmp
printf 'test: sb-keys.sh\n'

ex() { "$KEYS" extract "$@" | tr '\n' ' ' | sed 's/ $//'; }

# --- the pattern docs/design.md §5 specifies ---------------------------------
assert_eq "CAT-4134" "$(ex 'CAT-4134: drop the legacy reader')" "a key at the start of a title"
assert_eq "CAT-4134" "$(ex 'fix(catalog): drop legacy reader [CAT-4134]')" "a key in brackets at the end"
assert_eq "CAT-4134 PLAT-12" "$(ex 'CAT-4134 and PLAT-12 both landed')" "two keys, in the order they appear"
assert_eq "CAT-4134" "$(ex 'CAT-4134 then CAT-4134 again')" "a repeated key is reported once"
assert_eq "CMS-7" "$(ex 'origin/feature/CMS-7-retry-the-thing')" "a key inside a branch path"

# --- boundaries ---------------------------------------------------------------
assert_eq "" "$(ex 'xCAT-1 is not a key')" "a key glued to a preceding word is not a key"
assert_eq "CAT-1" "$(ex 'see(CAT-1) and -CAT-1')" "punctuation and a dash are both left boundaries"
assert_eq "" "$(ex 'A-1 is one letter')" "a single-letter prefix is not a Jira key"
assert_eq "" "$(ex 'cat-4134 lowercase')" "the strict pattern is upper case, as the design specifies"

# --- lax mode, for branch names ----------------------------------------------
assert_eq "CAT-4134" "$("$KEYS" extract --lax 'feat/cat-4134-retry' | tr '\n' ' ' | sed 's/ $//')" \
  "--lax finds a lowercase key in a branch name and upper-cases it"
assert_eq "CAT-1 PLAT-2" "$("$KEYS" extract --lax 'cat-1 and PLAT-2' | tr '\n' ' ' | sed 's/ $//')" \
  "--lax does not disturb keys that were already upper case"

# --- shape-alike strings are extracted on purpose, not filtered --------------
# A denylist cannot be written without knowing the installation's project keys,
# and sb-report resolves every key it extracts — so a lookalike shows up as
# unresolved rather than as a quiet wrong answer.
assert_eq "UTF-8" "$(ex 'encode as UTF-8')" "a shape-alike is extracted rather than guessed at"

# --- stdin, and the absence of keys ------------------------------------------
out=$(printf 'PLAT-7 one\nnothing here\nUI-88 two\n' | "$KEYS" extract | tr '\n' ' ')
assert_eq "PLAT-7 UI-88 " "$out" "reads multiple lines from stdin"
out=$(printf 'no keys at all\n' | "$KEYS" extract); rc=$?
assert_eq 0 "$rc" "finding no key exits 0 — an absence is an answer"
assert_eq "" "$out" "finding no key prints nothing"
out=$(printf '' | "$KEYS" extract); rc=$?
assert_eq 0 "$rc" "empty input exits 0"

# --- usage --------------------------------------------------------------------
out=$("$KEYS" 2>&1); rc=$?
assert_eq 1 "$rc" "no subcommand is a usage error"
out=$("$KEYS" mangle x 2>&1); rc=$?
assert_eq 1 "$rc" "an unknown subcommand is a usage error"

banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$KEYS"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "extraction is pure text work and reaches nothing"

summary "sb-keys.sh"
