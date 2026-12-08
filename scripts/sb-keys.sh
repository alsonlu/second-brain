#!/usr/bin/env bash
#
# sb-keys.sh — pull Jira issue keys out of free text, titles and branch names.
#
# Shared on purpose: sb-route.sh needs the key in a PR title for tier 1 of the
# routing contract (docs/design.md §6), and sb-report resolves the keys it finds
# in PR titles and branch names so a report says what the work *was* (§5).
#
# Usage:
#   sb-keys.sh extract [--lax] [text ...]    # no text argument: reads stdin
#
# Output: one key per line, uppercase, de-duplicated, first-appearance order.
# Exit:   0 when the subcommand is known — finding no key is not an error.
#         1 usage error.

set -u

usage() {
  printf 'usage: sb-keys.sh extract [--lax] [text ...]   (reads stdin with no text)\n' >&2
  exit 1
}

[ "$#" -ge 1 ] || usage
case "$1" in
  extract) shift ;;
  *) usage ;;
esac

LAX=0
if [ "${1:-}" = "--lax" ]; then
  LAX=1
  shift
fi

if [ "$#" -gt 0 ]; then
  printf '%s\n' "$*"
else
  cat
fi | awk -v lax="$LAX" '
{
  s = $0
  if (lax) s = toupper(s)
  while (match(s, /[A-Z][A-Z]+-[0-9]+/)) {
    key  = substr(s, RSTART, RLENGTH)
    prev = (RSTART > 1) ? substr(s, RSTART - 1, 1) : ""
    # A left boundary is the whole guard: awk greedily consumes the digits, so
    # the right side can only be a non-digit anyway.
    if (prev !~ /[A-Za-z0-9]/ && !(key in seen)) {
      seen[key] = 1
      print key
    }
    s = substr(s, RSTART + RLENGTH)
  }
}
'
