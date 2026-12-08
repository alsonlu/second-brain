#!/usr/bin/env bash
# Shared assertions for the script tests. Source, do not execute.

PASS=0
FAIL=0
TMPROOT=""

setup_tmp() {
  TMPROOT="$(mktemp -d)"
  trap 'rm -rf "$TMPROOT"' EXIT
}

pass()   { printf '  ok    %s\n' "$1"; PASS=$((PASS + 1)); }
failed() { printf '  FAIL  %s\n' "$1"; printf '        %s\n' "$2"; FAIL=$((FAIL + 1)); }
note()   { printf '  note  %s\n' "$1"; }

assert_contains() {
  case "$2" in
    *"$1"*) pass "$3" ;;
    *) failed "$3" "expected output to contain: $1" ;;
  esac
}

assert_not_contains() {
  case "$2" in
    *"$1"*) failed "$3" "expected output NOT to contain: $1" ;;
    *) pass "$3" ;;
  esac
}

assert_eq() {
  if [ "$1" = "$2" ]; then pass "$3"; else failed "$3" "expected [$1], got [$2]"; fi
}

assert_file() {
  if [ -f "$1" ]; then pass "$2"; else failed "$2" "missing file: $1"; fi
}

assert_dir() {
  if [ -d "$1" ]; then pass "$2"; else failed "$2" "missing directory: $1"; fi
}

summary() {
  printf '\n%s: %d passed, %d failed\n' "$1" "$PASS" "$FAIL"
  [ "$FAIL" -eq 0 ]
}
