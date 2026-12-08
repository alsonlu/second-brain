#!/usr/bin/env bash
#
# The loader is the component that fails silently, so it is the component with the
# most tests. Each case below is tied to a named failure mode in docs/design.md.

set -u
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
. "$HERE/lib.sh"
LOADER="$HERE/../sb-load-context.sh"
LATENCY_CEILING_MS=1000

setup_tmp
printf 'test: sb-load-context.sh\n'

make_root() { # make_root <dir> <line-count> [--unstamped|<as-of value>]
  mkdir -p "$1"
  {
    printf '# Root context\n'
    case "${3:-}" in
      --unstamped) ;;
      "")          printf 'as-of: 2026-10-01\n' ;;
      *)           printf 'as-of: %s\n' "$3" ;;
    esac
    i=0
    while [ "$i" -lt "$2" ]; do
      printf 'portfolio line %d\n' "$i"
      i=$((i + 1))
    done
  } > "$1/CLAUDE.md"
}
# Every staleness case pins the clock. A test that depends on the real date
# passes today and fails in a fortnight, which is the exact failure this feature
# exists to catch.
NOW=2026-10-05

# --- degrades honestly: never break a session that has no workspace yet -------
out=$(SB_WORKSPACE="$TMPROOT/absent" "$LOADER" 2>&1); rc=$?
assert_eq 0 "$rc" "missing workspace exits clean"
assert_contains "no root context at" "$out" "missing workspace says so"
assert_eq 1 "$(printf '%s\n' "$out" | awk 'END { print NR }')" "missing workspace says it in one line"

# a workspace directory that exists but holds no root context is the same case
mkdir -p "$TMPROOT/halfbuilt"
out=$(SB_WORKSPACE="$TMPROOT/halfbuilt" "$LOADER" 2>&1); rc=$?
assert_eq 0 "$rc" "workspace without CLAUDE.md exits clean"

# --- the dated, recognisable line, so that its absence is visible -------------
make_root "$TMPROOT/ws" 20
out=$(SB_WORKSPACE="$TMPROOT/ws" "$LOADER" 2>&1); rc=$?
assert_eq 0 "$rc" "normal load exits clean"
assert_contains "[second-brain] $(date +%Y-%m-%d) root context 22/60 lines" "$out" "banner carries tag, date and line count"
assert_contains "as-of 2026-10-01" "$out" "banner surfaces the root context's own as-of stamp"
assert_contains "portfolio line 19" "$out" "root context body is printed"
assert_contains "[second-brain] end of root context." "$out" "a tail marker bounds the loaded region"

make_root "$TMPROOT/nostamp" 5 --unstamped
out=$(SB_WORKSPACE="$TMPROOT/nostamp" "$LOADER" 2>&1)
assert_contains "as-of UNSTAMPED" "$out" "an unstamped root context is called out, not passed over"

# --- staleness is measured, not merely printed --------------------------------
# The root template tells its reader to treat anything more than two weeks past
# its as-of: stamp as suspect. A human instruction next to a date is not a check:
# a five-week-stale store printed exactly like a fresh one, while the line budget
# right beside it was mechanised and loud. So the stamp gets the same treatment.
make_root "$TMPROOT/stale" 5 2026-09-01
out=$(SB_TODAY="$NOW" SB_WORKSPACE="$TMPROOT/stale" "$LOADER" 2>&1); rc=$?
assert_eq 0 "$rc" "a stale root context still exits clean — a hook must not break a session"
assert_contains "as-of 2026-09-01 (34 days old)" "$out" "the age of the stamp is in the banner"
assert_contains "STALE: root context as-of 2026-09-01 is 34 days old, past the 14-day line" "$out" \
  "past the line, a deterministic marker fires, naming both numbers like the budget check does"
assert_contains "Treat what follows as suspect" "$out" "and says what to do about it"
assert_contains "portfolio line 4" "$out" "the body is still printed — stale content is suspect, not withheld"

# the age is in the banner every session, not only when something is wrong: a
# number that appears only on failure teaches nobody what normal looks like
make_root "$TMPROOT/fresh" 5 2026-10-01
out=$(SB_TODAY="$NOW" SB_WORKSPACE="$TMPROOT/fresh" "$LOADER" 2>&1)
assert_contains "as-of 2026-10-01 (4 days old)" "$out" "a fresh stamp still reports its measured age"
assert_not_contains "STALE" "$out" "and does not warn"

# the boundary, both sides of it
make_root "$TMPROOT/at14" 3 2026-09-21
out=$(SB_TODAY="$NOW" SB_WORKSPACE="$TMPROOT/at14" "$LOADER" 2>&1)
assert_contains "(14 days old)" "$out" "exactly fourteen days is measured as fourteen"
assert_not_contains "STALE" "$out" "exactly at the two-week line does not warn"
make_root "$TMPROOT/at15" 3 2026-09-20
out=$(SB_TODAY="$NOW" SB_WORKSPACE="$TMPROOT/at15" "$LOADER" 2>&1)
assert_contains "STALE" "$out" "one day past it does"

# configurable, and the check follows it — the same env name sb-report-plan uses
out=$(SB_TODAY="$NOW" SB_STALE_DAYS=2 SB_WORKSPACE="$TMPROOT/fresh" "$LOADER" 2>&1)
assert_contains "past the 2-day line" "$out" "the threshold honours SB_STALE_DAYS"
out=$(SB_TODAY="$NOW" SB_STALE_DAYS=90 SB_WORKSPACE="$TMPROOT/stale" "$LOADER" 2>&1)
assert_not_contains "STALE" "$out" "and a raised threshold silences it"

# a stamp that is present but not a date is the quiet case — it looks stamped
make_root "$TMPROOT/vague" 3 "last tuesday"
out=$(SB_TODAY="$NOW" SB_WORKSPACE="$TMPROOT/vague" "$LOADER" 2>&1); rc=$?
assert_eq 0 "$rc" "an unmeasurable stamp exits clean"
assert_contains 'STALENESS UNKNOWN: as-of "last tuesday" is not a YYYY-MM-DD date' "$out" \
  "an unparseable stamp is reported rather than treated as fresh"
assert_contains "Unknown is not the same as current" "$out" "and says why that distinction matters"
assert_not_contains "days old" "$out" "no age is invented for a date that cannot be read"

# a stamp in the future cannot be read as freshness
make_root "$TMPROOT/ahead" 3 2026-12-01
out=$(SB_TODAY="$NOW" SB_WORKSPACE="$TMPROOT/ahead" "$LOADER" 2>&1); rc=$?
assert_eq 0 "$rc" "a future stamp exits clean"
assert_contains "STAMP IN THE FUTURE: as-of 2026-12-01 is 57 day(s) ahead of 2026-10-05" "$out" \
  "a stamp that cannot have been true yet is named, not silently read as fresh forever"
assert_not_contains "days old" "$out" "and is not reported as a negative age"

# staleness and the budget are independent checks, and both must be able to fire
make_root "$TMPROOT/both" 100 2026-09-01
out=$(SB_TODAY="$NOW" SB_WORKSPACE="$TMPROOT/both" "$LOADER" 2>&1); rc=$?
assert_eq 0 "$rc" "stale and over budget at once still exits clean"
assert_contains "BUDGET EXCEEDED" "$out" "the budget check still fires"
assert_contains "STALE: root context as-of 2026-09-01" "$out" "and so does the staleness marker"
assert_contains "line(s) withheld by the budget." "$out" "and the budget path is otherwise unchanged"

# an unmeasurable age must never be fatal, even if the arithmetic is unreachable
cp "$LOADER" "$TMPROOT/lone-loader.sh"
out=$(SB_TODAY="$NOW" SB_WORKSPACE="$TMPROOT/stale" "$TMPROOT/lone-loader.sh" 2>&1); rc=$?
assert_eq 0 "$rc" "a loader that cannot find sb-window.sh still exits clean"
assert_contains "STALENESS UNKNOWN" "$out" "and says the age could not be measured rather than claiming freshness"
assert_contains "portfolio line 4" "$out" "while still loading the root context, which is its actual job"

# --- the 60-line budget is enforced loudly, not silently ----------------------
make_root "$TMPROOT/bloat" 100        # 102 lines with the header and stamp
out=$(SB_WORKSPACE="$TMPROOT/bloat" "$LOADER" 2>&1); rc=$?
assert_eq 0 "$rc" "over-budget load still exits clean (a hook must not break a session)"
assert_contains "BUDGET EXCEEDED: root context is 102 lines, budget is 60" "$out" "budget check fires and names both numbers"
assert_contains "42 line(s) withheld by the budget." "$out" "the withheld count is stated"
assert_contains "portfolio line 57" "$out" "content inside the budget is printed"
assert_not_contains "portfolio line 58" "$out" "content past the budget is withheld, not silently printed"

# the boundary: exactly at budget must not warn
make_root "$TMPROOT/exact" 58         # 60 lines with the header and stamp
out=$(SB_WORKSPACE="$TMPROOT/exact" "$LOADER" 2>&1)
assert_contains "root context 60/60 lines" "$out" "exactly at budget loads normally"
assert_not_contains "BUDGET EXCEEDED" "$out" "exactly at budget does not warn"

# the budget is configurable, and the check follows it
out=$(SB_WORKSPACE="$TMPROOT/ws" SB_LINE_BUDGET=10 "$LOADER" 2>&1)
assert_contains "BUDGET EXCEEDED: root context is 22 lines, budget is 10" "$out" "budget check honours SB_LINE_BUDGET"

# --- strictly local: no network call, no source-system call, ever -------------
# A hook runs on every session, so this is asserted against the source itself
# rather than inferred from one run's behaviour.
banned=""
for cmd in curl wget nc ssh scp rsync ftp telnet openssl gh gh-axi claude npx pip; do
  if grep -qE "(^|[^[:alnum:]_-])${cmd}([^[:alnum:]_.-]|$)" "$LOADER"; then
    banned="$banned $cmd"
  fi
done
assert_eq "" "$banned" "loader source contains no network or source-system command"

# --- fast: under the latency ceiling -----------------------------------------
if command -v python3 >/dev/null 2>&1; then
  ms=$(python3 - "$LOADER" "$TMPROOT/ws" <<'PY'
import os, subprocess, sys, time
script, ws = sys.argv[1], sys.argv[2]
env = dict(os.environ, SB_WORKSPACE=ws)
best = None
for _ in range(5):
    t = time.monotonic()
    subprocess.run([script], capture_output=True, env=env)
    d = (time.monotonic() - t) * 1000.0
    best = d if best is None else min(best, d)
print(int(round(best)))
PY
  )
  note "measured ${ms} ms (best of 5 cold-ish runs, ceiling ${LATENCY_CEILING_MS} ms)"
  if [ "$ms" -lt "$LATENCY_CEILING_MS" ]; then
    pass "loader runs under the ${LATENCY_CEILING_MS} ms ceiling"
  else
    failed "loader runs under the ${LATENCY_CEILING_MS} ms ceiling" "measured ${ms} ms"
  fi
else
  failed "loader latency measured" "python3 is required for the measurement and is absent"
fi

summary "sb-load-context.sh"
