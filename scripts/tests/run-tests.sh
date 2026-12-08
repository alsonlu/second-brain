#!/usr/bin/env bash
#
# Runs every script test. No arguments, no network, no fixtures outside $TMPDIR.
#   scripts/tests/run-tests.sh

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
rc=0

for t in "$HERE"/test-*.sh; do
  "$t" || rc=1
  printf '\n'
done

if [ "$rc" -eq 0 ]; then
  printf 'all suites passed\n'
else
  printf 'SUITE FAILURES — see above\n'
fi
exit "$rc"
