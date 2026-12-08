#!/usr/bin/env bash
#
# The window is the structural mitigation for docs/design.md §8.5 — every read
# into a shared org-wide gateway is bounded. So the two properties worth proving
# are that the arithmetic is right across month and year ends, and that the
# ceiling clamps loudly rather than silently. Deterministic throughout: every
# case pins "today" rather than reading the clock.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
WIN="$HERE/../sb-window.sh"

setup_tmp
printf 'test: sb-window.sh\n'

f() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }

out=$("$WIN" 7d --today 2026-10-02 2>/dev/null); rc=$?
assert_eq 0 "$rc" "a plain day window resolves"
assert_eq "2026-09-25" "$(f since "$out")" "7d counts back seven days"
assert_eq "2026-10-02" "$(f until "$out")" "until defaults to today"
assert_eq "7" "$(f days "$out")" "the day count is reported"
assert_eq "false" "$(f clamped "$out")" "a window inside the ceiling is not clamped"
assert_contains "label=the last 7 days (2026-09-25 to 2026-10-02)" "$out" "the label is printable verbatim in a report"

assert_eq "2026-09-18" "$(f since "$($WIN 2w --today 2026-10-02 2>/dev/null)")" "2w is fourteen days"
assert_eq "2026-09-02" "$(f since "$($WIN 1m --today 2026-10-02 2>/dev/null)")" "1m is thirty days"

# --- arithmetic across the awkward boundaries --------------------------------
assert_eq "2026-02-25" "$(f since "$($WIN 7d --today 2026-03-04 2>/dev/null)")" "crosses a 28-day February"
assert_eq "2024-02-24" "$(f since "$($WIN 7d --today 2024-03-02 2>/dev/null)")" "crosses a leap-year February"
assert_eq "2025-12-29" "$(f since "$($WIN 5d --today 2026-01-03 2>/dev/null)")" "crosses a year end"
assert_eq "2026-10-01" "$(f since "$($WIN 1d --today 2026-10-02 2>/dev/null)")" "the smallest window is one day"

# --- an explicit since date ---------------------------------------------------
out=$("$WIN" 2026-09-01 --today 2026-09-30 2>/dev/null)
assert_eq "2026-09-01" "$(f since "$out")" "an ISO date is taken as the since bound"
assert_eq "29" "$(f days "$out")" "the span of an explicit window is computed"
assert_contains "label=2026-09-01 to 2026-09-30 (29 days)" "$out" "an explicit window labels itself by its dates"

out=$("$WIN" --until 2026-09-10 2026-09-03 --today 2026-10-02 2>/dev/null)
assert_eq "2026-09-10" "$(f until "$out")" "--until overrides today"
assert_eq "7" "$(f days "$out")" "the span is measured against --until, not today"

# --- the ceiling clamps, loudly ----------------------------------------------
err=$("$WIN" 400d --today 2026-10-02 2>&1 >/dev/null); rc=$?
out=$("$WIN" 400d --today 2026-10-02 2>/dev/null)
assert_eq 0 "$rc" "an over-long window is clamped, not rejected"
assert_eq "90" "$(f days "$out")" "the clamp lands on the ceiling"
assert_eq "true" "$(f clamped "$out")" "the output says it was clamped so a caller cannot miss it"
assert_contains "exceeds the 90-day ceiling" "$err" "the clamp is announced on stderr"
assert_contains "never by accident" "$err" "the clamp message says how to raise it deliberately"

out=$(SB_MAX_WINDOW_DAYS=365 "$WIN" 400d --today 2026-10-02 2>/dev/null)
assert_eq "365" "$(f days "$out")" "the ceiling is raisable on purpose"
assert_eq "true" "$(f clamped "$out")" "a raised ceiling still clamps when exceeded"

# an explicit date range is clamped on the same terms as a relative one
out=$("$WIN" 2024-01-01 --today 2026-10-02 2>/dev/null)
assert_eq "90" "$(f days "$out")" "a years-wide explicit window is clamped too"

# --- deterministic by env, for callers and for tests -------------------------
out=$(SB_TODAY=2026-05-05 "$WIN" 1d 2>/dev/null)
assert_eq "2026-05-04" "$(f since "$out")" "SB_TODAY pins the clock"

# --- span: unclamped distance, for staleness checks --------------------------
# A staleness of 400 days must report 400. Routing the measurement through the
# window ceiling would report 90 and make a year-old project look two months
# stale, which is failure mode §8.1 with a reassuring number attached.
assert_eq "days=2" "$("$WIN" span 2026-09-30 2026-10-02)" "span measures the distance between two dates"
assert_eq "days=639" "$("$WIN" span 2025-01-01 2026-10-02)" "span is not clamped by the window ceiling"
assert_eq "days=0" "$("$WIN" span 2026-10-02 2026-10-02)" "the same date twice is zero days"
assert_eq "days=-3" "$("$WIN" span 2026-10-05 2026-10-02)" "a reversed span is negative rather than an error — the caller decides what that means"
assert_eq "days=366" "$("$WIN" span 2024-01-01 2025-01-01)" "span crosses a leap year correctly"
out=$("$WIN" span 2026-10-02 2>&1); rc=$?
assert_eq 1 "$rc" "span with one date is a usage error"
out=$("$WIN" span 2026-10-02 nonsense 2>&1); rc=$?
assert_eq 1 "$rc" "span with a malformed date is refused"

# --- refuses what it cannot honour -------------------------------------------
out=$("$WIN" 2>&1); rc=$?
assert_eq 1 "$rc" "no spec is a usage error"
out=$("$WIN" lastweek --today 2026-10-02 2>&1); rc=$?
assert_eq 1 "$rc" "an unparseable spec is refused rather than guessed at"
assert_contains "cannot parse window spec" "$out" "the refusal names the spec it could not parse"
out=$("$WIN" 0d --today 2026-10-02 2>&1); rc=$?
assert_eq 1 "$rc" "a zero-day window is refused"
out=$("$WIN" 2026-10-05 --today 2026-10-02 2>&1); rc=$?
assert_eq 1 "$rc" "a since date after until is refused"
assert_contains "is after until" "$out" "the refusal says which bound is wrong"
out=$("$WIN" 7d --today nonsense 2>&1); rc=$?
assert_eq 1 "$rc" "a malformed --today is refused"

banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$WIN"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "window arithmetic reaches nothing"

summary "sb-window.sh"
