#!/usr/bin/env bash
#
# sb-meet-doc.sh — read a transcript document's title and find its occurrences.
#
# Two jobs, both mechanical, both wrong often enough in prose to be worth code:
#
#   `title`       normalise one of the naming forms Gemini produces into a
#                 series name, so two spellings of the same weekly are one
#                 series and not two. docs/design.md §5 found at least three
#                 forms in the captain's own Drive — `Notes - <Meeting>`,
#                 `[notes] <Meeting>` and `[Notes] <Meeting>` — so matching has
#                 to be loose, and loose matching done by eye is inconsistent
#                 between runs.
#
#   `occurrences` find the occurrence boundaries inside the document text. This
#                 is the unit of work (§5): a recurring meeting is ONE growing
#                 document appended to per occurrence, so "which occurrences are
#                 in this text" is the question, and "is this document done" is
#                 not a question with an answer.
#
# Usage:
#   sb-meet-doc.sh title "<document title>"
#   sb-meet-doc.sh occurrences [--max-bytes N] < document-text
#
# Exit: 0 fine, 1 usage error.
#
# Strictly local. Takes a title and a stream; calls no source system. The agent
# fetches the document — there is no range-read in the verified inventory (§4),
# which is exactly why the caps in SKILL.md are hard rather than advisory.

set -u

usage() {
  cat >&2 <<'USAGE'
usage:
  sb-meet-doc.sh title "<document title>"
  sb-meet-doc.sh occurrences [--max-bytes N] < document-text
USAGE
  exit 1
}

[ "$#" -ge 1 ] || usage
MODE="$1"; shift
case "$MODE" in title|occurrences) ;; *) usage ;; esac

if [ "$MODE" = "title" ]; then
  [ "$#" -eq 1 ] || usage
  printf '%s\n' "$1" | awk '
  function slugify(s,   t) {
    t = tolower(s)
    gsub(/[^a-z0-9]+/, "-", t)
    gsub(/^-+|-+$/, "", t)
    return t
  }
  {
    raw = $0
    s = raw
    form = "bare"

    # The three forms §5 observed, plus the two obvious neighbours of each. Order
    # matters: the bracketed forms are stripped before the dash form, so
    # "[Notes] Weekly - Platform" does not lose its own dash.
    if (match(s, /^[[:space:]]*\[[Nn][Oo][Tt][Ee][Ss]?\][[:space:]]*/)) {
      form = "bracketed"
      s = substr(s, RSTART + RLENGTH)
    } else if (match(s, /^[[:space:]]*[Nn][Oo][Tt][Ee][Ss]?[[:space:]]*[-–—:][[:space:]]*/)) {
      form = "dashed"
      s = substr(s, RSTART + RLENGTH)
    } else if (match(s, /^[[:space:]]*[Tt][Rr][Aa][Nn][Ss][Cc][Rr][Ii][Pp][Tt][[:space:]]*[-–—:][[:space:]]*/)) {
      form = "transcript"
      s = substr(s, RSTART + RLENGTH)
    }

    # A trailing date or date range is part of the occurrence, not of the series
    # name: "Weekly Sync - 2026-09-08" and "Weekly Sync" are one series.
    gsub(/[[:space:]]*[-–—][[:space:]]*[0-9]{4}[-\/][0-9]{1,2}[-\/][0-9]{1,2}[[:space:]]*$/, "", s)
    gsub(/[[:space:]]*\([0-9]{4}[-\/][0-9]{1,2}[-\/][0-9]{1,2}\)[[:space:]]*$/, "", s)

    gsub(/^[[:space:]]+|[[:space:]]+$/, "", s)
    gsub(/[[:space:]]+/, " ", s)

    printf "title=%s\n", raw
    printf "form=%s\n", form
    if (s == "") {
      printf "series=\nseries_slug=\n"
      printf "unnamed=the title carries a notes prefix and nothing else, so it names no series. Do not group it with anything — ask, or file the occurrence by its own date.\n"
    } else {
      printf "series=%s\n", s
      printf "series_slug=%s\n", slugify(s)
    }
  }'
  exit 0
fi

# --- occurrences -------------------------------------------------------------
MAX_BYTES="${SB_MEET_MAX_BYTES:-2000000}"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --max-bytes) [ "$#" -ge 2 ] || usage; MAX_BYTES="$2"; shift 2 ;;
    *) usage ;;
  esac
done
case "$MAX_BYTES" in *[!0-9]*) printf 'sb-meet-doc.sh: --max-bytes must be a whole number\n' >&2; exit 1 ;; esac

awk -v maxb="$MAX_BYTES" '
function pad(n) { return (n < 10 ? "0" n : "" n) }
function month_num(m,   i, names) {
  m = tolower(substr(m, 1, 3))
  names = "jan feb mar apr may jun jul aug sep oct nov dec"
  i = index(names, m)
  return (i == 0) ? 0 : int(i / 4) + 1
}
# Returns an ISO date if this line looks like an occurrence heading, else "".
#
# Deliberately NOT recognised: bare MM/DD/YYYY and DD/MM/YYYY. The two are
# indistinguishable and this installation gives no way to tell which Gemini
# wrote, so a guess would file half the year in the wrong month — silently, and
# in the one skill with no human reading each item. An unrecognised heading
# shows up as a gap, which is recoverable.
function occurrence_date(line,   s, y, m, d, mn) {
  s = line
  gsub(/^[[:space:]#*>_]+|[[:space:]]+$/, "", s)
  if (s == "") return ""

  # ISO or slashed-ISO, anywhere in a short heading: 2026-09-08, 2026/09/08
  if (match(s, /(^|[^0-9])[0-9]{4}[-\/][0-9]{1,2}[-\/][0-9]{1,2}([^0-9]|$)/)) {
    t = substr(s, RSTART, RLENGTH)
    if (match(t, /[0-9]{4}[-\/][0-9]{1,2}[-\/][0-9]{1,2}/)) {
      t = substr(t, RSTART, RLENGTH)
      split(t, p, /[-\/]/)
      y = p[1] + 0; m = p[2] + 0; d = p[3] + 0
      if (m >= 1 && m <= 12 && d >= 1 && d <= 31) return y "-" pad(m) "-" pad(d)
    }
  }
  # "September 8, 2026" / "Sep 8 2026"
  if (match(s, /[A-Za-z]+[[:space:]]+[0-9]{1,2}(st|nd|rd|th)?,?[[:space:]]+[0-9]{4}/)) {
    t = substr(s, RSTART, RLENGTH)
    split(t, p, /[[:space:],]+/)
    mn = month_num(p[1]); d = p[2] + 0; y = p[3] + 0
    if (mn > 0 && d >= 1 && d <= 31) return y "-" pad(mn) "-" pad(d)
  }
  # "8 September 2026"
  if (match(s, /[0-9]{1,2}(st|nd|rd|th)?[[:space:]]+[A-Za-z]+,?[[:space:]]+[0-9]{4}/)) {
    t = substr(s, RSTART, RLENGTH)
    split(t, p, /[[:space:],]+/)
    d = p[1] + 0; mn = month_num(p[2]); y = p[3] + 0
    if (mn > 0 && d >= 1 && d <= 31) return y "-" pad(mn) "-" pad(d)
  }
  return ""
}
{
  bytes += length($0) + 1
  lines = NR
  text[NR] = $0
  # A heading is short. A date mentioned inside a paragraph of transcript is a
  # reference to a date, not the start of an occurrence, and treating it as one
  # splits a single meeting into several.
  if (length($0) <= 120) {
    d = occurrence_date($0)
    if (d != "") {
      n++
      occ[n] = d
      at[n] = NR
    }
  }
}
END {
  printf "doc_lines=%d\n", lines + 0
  printf "doc_bytes=%d\n", bytes + 0
  if (bytes > maxb) {
    printf "size_warning=this document is %d bytes against a %d-byte expectation. There is no range-read in the verified tool inventory, so the whole thing was pulled into context to get here — lower the per-run document cap rather than raising this number.\n", bytes, maxb
  }
  printf "occurrences_found=%d\n", n + 0

  if (n == 0) {
    printf "occurrences=\n"
    printf "note=no occurrence heading recognised. This is a gap, not an empty document: bare MM/DD/YYYY is deliberately not parsed because it cannot be told from DD/MM/YYYY, and a guess would misfile half the year silently. Read the top of the document and pass the occurrence date by hand.\n"
    exit 0
  }

  # Newest first, and each occurrence runs to the line before the next heading.
  # Sorting here rather than trusting document order: a series appended to by a
  # tool is usually chronological, and "usually" is not something the unit of
  # work should rest on.
  for (i = 1; i <= n; i++) {
    endl[i] = (i < n) ? at[i + 1] - 1 : lines
    if (endl[i] < at[i]) endl[i] = at[i]
  }
  for (i = 1; i <= n; i++) ord[i] = i
  for (i = 1; i <= n; i++)
    for (j = i + 1; j <= n; j++)
      if (occ[ord[j]] > occ[ord[i]]) { t = ord[i]; ord[i] = ord[j]; ord[j] = t }

  list = ""
  for (i = 1; i <= n; i++) {
    k = ord[i]
    printf "occurrence=%s\tstart_line=%d\tend_line=%d\tlines=%d\n", occ[k], at[k], endl[k], endl[k] - at[k] + 1
    list = list (i > 1 ? "," : "") occ[k]
  }
  printf "occurrences=%s\n", list
  printf "newest=%s\n", occ[ord[1]]
  printf "oldest=%s\n", occ[ord[n]]

  # A repeated date is a real shape: a meeting that ran twice in a day, or a
  # heading duplicated by the transcript tool. Named rather than deduplicated,
  # because merging two occurrences loses one and splitting one invents one.
  for (i = 1; i <= n; i++) seen[occ[i]]++
  dup = ""
  for (d in seen) if (seen[d] > 1) dup = dup (dup == "" ? "" : ",") d
  if (dup != "") {
    printf "duplicate_dates=%s\n", dup
    printf "duplicate_note=the same date heads more than one section. The cursor keys on (document, occurrence), so these collapse into one unit of work — read them together and file one condensation, or pass a distinguishing date by hand. They are NOT resolved here: merging two occurrences loses one and splitting one invents one, and neither is a call a script should make.\n"
  }
}
'
