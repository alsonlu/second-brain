#!/usr/bin/env bash
#
# sb-route.sh — resolve which project an item belongs to. The routing contract
# of docs/design.md §6, in code.
#
# §6 is the load-bearing decision in the whole design and all three skills
# depend on it. If each SKILL.md described the resolution in prose there would
# be three implementations that drift, and a misroute is invisible rather than
# wrong-and-visible (design §8.2). So the resolution lives here once, is unit
# tested in scripts/tests/test-sb-route.sh, and the skills call it.
#
# Modes:
#   sb-route.sh list    [--workspace P]           parsed project headers, as kv
#   sb-route.sh resolve [--workspace P] <signals> one routing decision, as kv
#
# resolve signals — all optional, those marked (*) repeatable:
#   --jira KEY        (*) the item's own Jira key
#   --repo OWNER/NAME (*) the item's repository
#   --title TEXT          PR / issue / message title
#   --branch TEXT         branch name
#   --text TEXT           the item's body, or the note being captured
#   --path FILE       (*) a file the item changed, repo-relative
#   --paths-file F        the same, one per line, from a file
#   --person NAME     (*) a person on the item
#   --mention SLUG    (*) a project the captain named outright
#
# ---------------------------------------------------------------------------
# Tier 1 — deterministic claim. Unscored. One project matches or none do.
#   A. an exact `jira:` key match on the item's own key
#   B. an exact `repos:` match on a PR whose title or branch carries a key this
#      project claims
#   C. an exact full `jira:` key found in the title or branch
# Two projects claiming the same key is a store defect, not an ambiguity to
# score: it is reported loudly and the item goes to inbox/ rather than to a
# coin-flip winner.
#
# Tier 2 — weighted score. Runs only when tier 1 is silent. Needs both a
# minimum score and a margin over the runner-up:
#   explicit mention                        4
#   each distinct `keywords:` hit           2
#   exact `repos:` match without a key      3
#   `jira:` prefix match without a repo     3
#   each `people:` hit                      1
# §6 names three of these (keyword hits, people overlap, explicit mention). The
# two key-less ones exist because tier 1 deliberately requires a *key*: §6 puts
# a Jira key in 25 of the captain's 30 most recent PR titles, so the other ~17%
# are PRs in a claimed repo with no key, and without a scored repos signal they
# would have no path to their project at all. They are scored, never
# deterministic.
#
# Tier 3 — inbox/, carrying the candidates it considered. **A first-class
# success, not a failure path**: tier 3 existing is the only reason this
# system's error rate is observable (§6, §8.2). Exit status is 0.
#
# Path-scoped repo claims. A `repos:` entry written `owner/repo:path/` claims
# the repo only under that path (repeatable for the same repo); a plain
# `owner/repo` still claims the whole repo, and wins when both are listed. A
# scoped repo match counts — in tier 1 rule B and in the tier 2 score alike —
# only when one of the item's changed files (--path / --paths-file) is at or
# under a listed path. GitHub PR search cannot filter by path, so the caller has
# to bring the file list; with none supplied the repo match alone is NOT a
# claim, and the tier-3 reason line says that is why.
#
# `slack:` is parsed and reported by `list`, and scores nothing in any tier. An
# exact channel match would be a strong deterministic signal and arguably
# belongs in tier 1 beside `jira:` and `repos:`, but adding it changes the
# resolution order above — the load-bearing decision in the design — so it is
# recorded in docs/follow-ups.md rather than built. `sb-report` consumes the
# field; the router only carries it.
# ---------------------------------------------------------------------------
#
# Env:
#   SB_WORKSPACE    workspace path (default ~/Documents/workspace/second-brain)
#   SB_MIN_SCORE    tier 2 minimum, default 4
#   SB_MARGIN       tier 2 margin over the runner-up, default 2
#
# Exit: 0 decided (any tier, including inbox), 1 usage error, 2 no workspace.
#
# Strictly local. Reads project headers off the filesystem and nothing else.

set -u

usage() {
  cat >&2 <<'USAGE'
usage:
  sb-route.sh list    [--workspace PATH]
  sb-route.sh resolve [--workspace PATH] [--jira KEY] [--repo OWNER/NAME]
                      [--title TEXT] [--branch TEXT] [--text TEXT]
                      [--path FILE]... [--paths-file FILE] [--person NAME]
                      [--mention SLUG]
USAGE
  exit 1
}

[ "$#" -ge 1 ] || usage
MODE="$1"; shift
case "$MODE" in list|resolve) ;; *) usage ;; esac

WORKSPACE="${SB_WORKSPACE:-$HOME/Documents/workspace/second-brain}"
MIN_SCORE="${SB_MIN_SCORE:-4}"
MARGIN="${SB_MARGIN:-2}"
J_KEYS=""; REPOS=""; TITLE=""; BRANCH=""; TEXT=""; PEOPLE=""; MENTIONS=""; ITEM_PATHS=""

add() { # add <var-value> <item> -> comma-joined
  if [ -z "$1" ]; then printf '%s' "$2"; else printf '%s,%s' "$1" "$2"; fi
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --workspace) [ "$#" -ge 2 ] || usage; WORKSPACE="$2"; shift 2 ;;
    --jira)      [ "$#" -ge 2 ] || usage; J_KEYS=$(add "$J_KEYS" "$2"); shift 2 ;;
    --repo)      [ "$#" -ge 2 ] || usage; REPOS=$(add "$REPOS" "$2"); shift 2 ;;
    --path)      [ "$#" -ge 2 ] || usage; ITEM_PATHS="$ITEM_PATHS$2"$'\n'; shift 2 ;;
    --paths-file) [ "$#" -ge 2 ] || usage
                 [ -r "$2" ] || { printf 'sb-route.sh: cannot read --paths-file %s\n' "$2" >&2; exit 1; }
                 ITEM_PATHS="$ITEM_PATHS$(cat "$2")"$'\n'; shift 2 ;;
    --person)    [ "$#" -ge 2 ] || usage; PEOPLE=$(add "$PEOPLE" "$2"); shift 2 ;;
    --mention)   [ "$#" -ge 2 ] || usage; MENTIONS=$(add "$MENTIONS" "$2"); shift 2 ;;
    --title)     [ "$#" -ge 2 ] || usage; TITLE="$2"; shift 2 ;;
    --branch)    [ "$#" -ge 2 ] || usage; BRANCH="$2"; shift 2 ;;
    --text)      [ "$#" -ge 2 ] || usage; TEXT="$2"; shift 2 ;;
    *) usage ;;
  esac
done

if [ ! -d "$WORKSPACE" ]; then
  printf 'sb-route.sh: no workspace at %s (run scripts/sb-init-workspace.sh, or set SB_WORKSPACE)\n' "$WORKSPACE" >&2
  exit 2
fi
PROJECTS="$WORKSPACE/projects"

# --- header parsing ---------------------------------------------------------
# One record per field as TSV: <dir>\t<field>\t<value>, plus a __missing row per
# field a header never declared, so the caller can tell "declared and empty"
# (honest — an empty keywords: line is a real answer) from "never declared".
parse_headers() {
  local f dir
  for f in "$PROJECTS"/*/CLAUDE.md; do
    [ -f "$f" ] || continue
    dir="${f%/CLAUDE.md}"; dir="${dir##*/}"
    awk -v dir="$dir" -v OFS='\t' '
      BEGIN {
        split("project slug status as-of src jira repos slack keywords people", w, " ")
        for (i in w) want[w[i]] = 1
        inhdr = 1
      }
      # The header is the top of the file; the first "## " section ends it, so a
      # curated summary further down cannot be mistaken for a claim pattern.
      inhdr && /^##[[:space:]]/ { inhdr = 0 }
      inhdr && match($0, /^[A-Za-z][A-Za-z-]*:/) {
        key = tolower(substr($0, 1, RLENGTH - 1))
        val = substr($0, RLENGTH + 1)
        gsub(/^[[:space:]]+/, "", val)
        gsub(/[[:space:]]+$/, "", val)
        if (!(key in want) || (key in got)) next
        got[key] = 1
        # `jira: <keys, or empty>` is the template placeholder from design §6.
        # Left unfilled it is not a claim pattern, and treating it as one would
        # make "<keys" a Jira key. Report it; score it as empty.
        if (val ~ /^<.*>$/) {
          print dir, "__placeholder", key
          val = ""
        }
        print dir, key, val
      }
      END { for (k in want) if (!(k in got)) print dir, "__missing", k }
    ' "$f"
  done
}

HEADERS="$(parse_headers)"

if [ "$MODE" = "list" ]; then
  if [ -z "$HEADERS" ]; then
    printf 'projects=0\n'
    printf 'note=no project headers under %s — nothing claims anything yet\n' "$PROJECTS"
    exit 0
  fi
  printf '%s\n' "$HEADERS" | awk -F'\t' -v projects_dir="projects" '
    { v[$1, $2] = $3; if (!($1 in seen)) { seen[$1] = 1; dirs[++n] = $1 } }
    $2 == "__missing"     { miss[$1] = miss[$1] " " $3 }
    $2 == "__placeholder" { ph[$1]   = ph[$1]   " " $3 }
    END {
      # Header defects go out as `warning=` lines first, in the same shape
      # `resolve` uses, so a caller has one thing to grep for rather than two.
      # They are repeated as fields inside each block below for a reader.
      for (i = 1; i <= n; i++) {
        d = dirs[i]
        if (v[d, "slug"] == "")
          printf "warning=%s/%s/CLAUDE.md has no slug: field — header unparseable, excluded from routing. Fix the header; until then everything that belongs to it lands in inbox/.\n", projects_dir, d
        else if (v[d, "slug"] != d)
          printf "warning=%s/%s/CLAUDE.md declares slug: %s — header and directory disagree. Routing uses the directory; fix one of them.\n", projects_dir, d, v[d, "slug"]
        if (d in ph)
          printf "warning=%s/%s/CLAUDE.md left the template placeholder in:%s — scored as empty, which it effectively is.\n", projects_dir, d, ph[d]
      }
      printf "projects=%d\n", n
      for (i = 1; i <= n; i++) {
        d = dirs[i]
        printf "\ndir=%s\n", d
        printf "path=%s/%s/CLAUDE.md\n", projects_dir, d
        nf = split("project slug status as-of src jira repos slack keywords people", f, " ")
        for (j = 1; j <= nf; j++) printf "%s=%s\n", f[j], v[d, f[j]]
        if (d in miss) printf "undeclared=%s\n", substr(miss[d], 2)
        if (d in ph)   printf "placeholder=%s\n", substr(ph[d], 2)
        if (v[d, "slug"] == "")          printf "unparseable=no slug: field — this project cannot be routed to\n"
        else if (v[d, "slug"] != d)      printf "slug-mismatch=header says %s, directory is %s\n", v[d, "slug"], d
      }
    }
  '
  exit 0
fi

# --- resolve ----------------------------------------------------------------
# No project exists yet. Refusing to route is the right answer here too, and the
# first capture of a new workspace takes this path.
if [ -z "$HEADERS" ]; then
  # Workspace-relative on purpose: this reason is written verbatim into a store
  # file, where an absolute path from whichever machine ran it is noise.
  printf 'tier=3\nroute=inbox\nslug=\n'
  printf 'reason=no project exists yet under projects/ — inbox/ is the correct destination, not a fallback\n'
  printf 'candidates=\nprojects_considered=0\nwarnings=0\n'
  exit 0
fi

TITLE_KEYS="$(printf '%s\n%s\n' "$TITLE" "$BRANCH" | "$(dirname "$0")/sb-keys.sh" extract --lax | tr '\n' ',')"

# Paths go in by environment, not -v: -v interprets backslash escapes.
export SB_ITEM_PATHS="$ITEM_PATHS"
printf '%s\n' "$HEADERS" | awk -F'\t' \
  -v item_keys="$J_KEYS" \
  -v item_repos="$REPOS" \
  -v title_keys="$TITLE_KEYS" \
  -v title="$TITLE" \
  -v branch="$BRANCH" \
  -v text="$TEXT" \
  -v people_in="$PEOPLE" \
  -v mentions="$MENTIONS" \
  -v min_score="$MIN_SCORE" \
  -v margin="$MARGIN" '
function trim(s) { gsub(/^[[:space:]]+/, "", s); gsub(/[[:space:]]+$/, "", s); return s }

# Split a claim-pattern value into a prefixed global array and return the count.
# Empties are dropped, which is what makes an empty `keywords:` line match
# nothing instead of matching everything.
function to_list(s, out, sep,   raw, i, n, t, c) {
  n = split(s, raw, sep)
  c = 0
  for (i = 1; i <= n; i++) {
    t = trim(raw[i])
    if (t != "") out[++c] = t
  }
  return c
}
function has(arr, n, needle,   i) {
  for (i = 1; i <= n; i++) if (arr[i] == needle) return 1
  return 0
}
function strip_slashes(p) { sub(/^(\.?\/)+/, "", p); sub(/\/+$/, "", p); return p }

# Parse project d`s repos: into whole[d,repo] and scoped paths sc[d,repo,i].
function parse_repos(d,   n, raw, i, t, c, r, p) {
  n = to_list(v[d, "repos"], raw, "[, ]")
  for (i = 1; i <= n; i++) {
    t = raw[i]; c = index(t, ":")
    if (c == 0) { whole[d, tolower(t)] = 1; continue }
    r = tolower(substr(t, 1, c - 1)); p = strip_slashes(substr(t, c + 1))
    if (p == "") {
      warn[++nwarn] = sprintf("projects/%s/CLAUDE.md repos: entry %s has an empty path — read as the whole repo. Drop the colon, or name a path.", d, t)
      whole[d, r] = 1; continue
    }
    sc[d, r, ++nsc[d, r]] = p
  }
}

# Does project d claim item repo r for this item? Sets pathnote[d] when a scoped
# repo was not claimed for want of a file list.
function repo_claims(d, r,   k, j, p, f) {
  if ((d, r) in whole) return 1
  if (!((d, r) in nsc)) return 0
  if (nip_paths == 0) {
    pathnote[d] = pathnote[d] (pathnote[d] == "" ? "" : "; ") sprintf("projects/%s claims %s only under %s and no --path/--paths-file was supplied, so the repo match alone was not claimed", d, r, scoped_list(d, r))
    return 0
  }
  for (k = 1; k <= nsc[d, r]; k++) {
    p = sc[d, r, k]
    for (j = 1; j <= nip_paths; j++) {
      f = ipaths[j]
      if (f == p || substr(f, 1, length(p) + 1) == p "/") return 1
    }
  }
  pathnote[d] = pathnote[d] (pathnote[d] == "" ? "" : "; ") sprintf("projects/%s claims %s only under %s and none of the %d changed file(s) is under it", d, r, scoped_list(d, r), nip_paths)
  return 0
}
function scoped_list(d, r,   k, out) {
  for (k = 1; k <= nsc[d, r]; k++) out = out (k > 1 ? "," : "") sc[d, r, k] "/"
  return out
}
function path_notes(   i, out) {
  for (i = 1; i <= nlive; i++)
    if (pathnote[live[i]] != "") out = out "; " pathnote[live[i]]
  return out
}

{ if (!($1 in seen)) { seen[$1] = 1; dirs[++ndirs] = $1 } }
$2 == "__missing"     { next }
$2 == "__placeholder" { ph[$1] = ph[$1] " " $3; next }
{ v[$1, $2] = $3 }

END {
  nwarn = 0

  # --- the item, normalised once ---
  nik = to_list(toupper(item_keys), ikeys, ",")
  nir = to_list(tolower(item_repos), irepos, ",")
  ntk = to_list(toupper(title_keys), tkeys, ",")
  nip = to_list(tolower(people_in), ipeople, ",")
  nim = to_list(tolower(mentions), imentions, ",")
  hay = tolower(title " " branch " " text)
  np_raw = split(ENVIRON["SB_ITEM_PATHS"], rawp, "\n")
  for (i = 1; i <= np_raw; i++) {
    t = strip_slashes(trim(rawp[i]))
    if (t != "") ipaths[++nip_paths] = t
  }

  # --- the projects ---
  nlive = 0
  for (i = 1; i <= ndirs; i++) {
    d = dirs[i]
    if (v[d, "slug"] == "") {
      warn[++nwarn] = sprintf("projects/%s/CLAUDE.md has no slug: field — header unparseable, excluded from routing. Fix the header; until then everything that belongs to it lands in inbox/.", d)
      continue
    }
    if (v[d, "slug"] != d) {
      warn[++nwarn] = sprintf("projects/%s/CLAUDE.md declares slug: %s — header and directory disagree. Routing uses the directory; fix one of them.", d, v[d, "slug"])
    }
    if (d in ph) {
      warn[++nwarn] = sprintf("projects/%s/CLAUDE.md left the template placeholder in:%s — scored as empty, which it effectively is.", d, ph[d])
    }
    live[++nlive] = d
    parse_repos(d)
    for (j = 1; j <= nir; j++) rc[d, j] = repo_claims(d, irepos[j])
  }

  if (nlive == 0) {
    emit_warnings()
    printf "tier=3\nroute=inbox\nslug=\n"
    printf "reason=no routable project header exists yet — inbox/ is the correct destination, not a fallback\n"
    printf "candidates=\nprojects_considered=0\nwarnings=%d\n", nwarn
    exit 0
  }

  # --- tier 1: deterministic claim ---
  nhit = 0
  for (i = 1; i <= nlive; i++) {
    d = live[i]
    njk = to_list(toupper(v[d, "jira"]), jkeys, "[, ]")
    nfull = 0; npref = 0
    for (j = 1; j <= njk; j++) {
      if (jkeys[j] ~ /^[A-Z][A-Z]*-[0-9]+$/) full[++nfull] = jkeys[j]
      else if (jkeys[j] ~ /^[A-Z][A-Z]*$/)   pref[++npref] = jkeys[j]
    }

    why = ""
    # A: the key on the item itself is claimed outright.
    for (j = 1; j <= nik && why == ""; j++)
      if (has(full, nfull, ikeys[j])) why = "matched jira:" ikeys[j]
    # C: a full claimed key appears in the title or branch.
    for (j = 1; j <= ntk && why == ""; j++)
      if (has(full, nfull, tkeys[j])) why = "matched jira:" tkeys[j] " carried in the title or branch"
    # B: the repo is claimed, and the title or branch carries a key belonging
    #    to a Jira project this one claims.
    for (j = 1; j <= nir && why == ""; j++) {
      if (!rc[d, j]) continue
      for (k = 1; k <= ntk && why == ""; k++) {
        p = tkeys[k]; sub(/-[0-9]+$/, "", p)
        if (has(pref, npref, p) || has(full, nfull, tkeys[k]))
          why = "matched repos:" irepos[j] " on a title carrying " tkeys[k]
      }
    }
    if (why != "") { hits[++nhit] = d; hitwhy[d] = why }
  }

  if (nhit == 1) {
    emit_warnings()
    d = hits[1]
    printf "tier=1\nroute=projects/%s\nslug=%s\n", d, d
    printf "reason=%s\ncandidates=%s\nprojects_considered=%d\nwarnings=%d\n", hitwhy[d], d, nlive, nwarn
    exit 0
  }
  if (nhit > 1) {
    # §6: "One project matches or none do." More than one is a defect in the
    # store, so it is named rather than scored — scoring here would hide a
    # duplicated claim pattern behind a plausible answer forever.
    cands = ""; detail = ""
    for (i = 1; i <= nhit; i++) {
      cands  = cands  (i > 1 ? "," : "") hits[i]
      detail = detail (i > 1 ? "; " : "") hits[i] " (" hitwhy[hits[i]] ")"
    }
    warn[++nwarn] = "two or more projects make the same deterministic claim: " detail ". Deduplicate their jira:/repos: lines."
    emit_warnings()
    printf "tier=3\nroute=inbox\nslug=\n"
    printf "reason=tier-1 claim conflict between %s — refusing to guess which one owns it\n", cands
    printf "candidates=%s\nprojects_considered=%d\nwarnings=%d\n", cands, nlive, nwarn
    exit 0
  }

  # --- tier 2: weighted score, only now that tier 1 is silent ---
  for (i = 1; i <= nlive; i++) {
    d = live[i]
    s = 0; parts = ""
    njk = to_list(toupper(v[d, "jira"]), jkeys, "[, ]")
    npref = 0
    for (j = 1; j <= njk; j++) if (jkeys[j] ~ /^[A-Z][A-Z]*$/) pref[++npref] = jkeys[j]

    # explicit mention: the captain named it, or its slug or name is in the text
    nm = tolower(v[d, "project"])
    if (has(imentions, nim, tolower(d)) || (nm != "" && has(imentions, nim, nm))) {
      s += 4; parts = parts "mention(+4) "
    } else if (index(hay, tolower(d)) > 0 || (nm != "" && index(hay, nm) > 0)) {
      s += 4; parts = parts "named-in-text(+4) "
    }

    nkw = to_list(tolower(v[d, "keywords"]), kws, ",")
    khit = 0; klist = ""
    for (j = 1; j <= nkw; j++)
      if (index(hay, kws[j]) > 0) { khit++; klist = klist (khit > 1 ? "/" : "") kws[j] }
    if (khit > 0) { s += 2 * khit; parts = parts sprintf("keywords:%s(+%d) ", klist, 2 * khit) }

    for (j = 1; j <= nir; j++)
      if (rc[d, j]) { s += 3; parts = parts "repos:" irepos[j] "(+3) "; break }

    for (j = 1; j <= ntk; j++) {
      p = tkeys[j]; sub(/-[0-9]+$/, "", p)
      if (has(pref, npref, p)) { s += 3; parts = parts "jira-prefix:" p "(+3) "; break }
    }

    npp = to_list(tolower(v[d, "people"]), ppl, ",")
    phit = 0; plist = ""
    for (j = 1; j <= npp; j++)
      if (has(ipeople, nip, ppl[j]) || index(hay, ppl[j]) > 0) { phit++; plist = plist (phit > 1 ? "/" : "") ppl[j] }
    if (phit > 0) { s += phit; parts = parts sprintf("people:%s(+%d) ", plist, phit) }

    score[d] = s; why2[d] = trim(parts)
  }

  # rank; ties broken by directory order so the same input always decides the same
  nrank = 0
  for (i = 1; i <= nlive; i++) if (score[live[i]] > 0) rank[++nrank] = live[i]
  for (i = 1; i <= nrank; i++)
    for (j = i + 1; j <= nrank; j++)
      if (score[rank[j]] > score[rank[i]]) { t = rank[i]; rank[i] = rank[j]; rank[j] = t }

  cands = ""
  for (i = 1; i <= nrank; i++) cands = cands (i > 1 ? "," : "") rank[i] ":" score[rank[i]]

  best = (nrank >= 1) ? score[rank[1]] : 0
  runner = (nrank >= 2) ? score[rank[2]] : 0

  if (best >= min_score && (best - runner) >= margin) {
    emit_warnings()
    d = rank[1]
    printf "tier=2\nroute=projects/%s\nslug=%s\n", d, d
    printf "reason=score %d vs %d runner-up [%s]\n", best, runner, why2[d]
    printf "candidates=%s\nprojects_considered=%d\nwarnings=%d\n", cands, nlive, nwarn
    exit 0
  }

  emit_warnings()
  printf "tier=3\nroute=inbox\nslug=\n"
  if (nrank == 0)
    printf "reason=no project matched any signal — nothing claimed it%s\n", path_notes()
  else if (best < min_score)
    printf "reason=best score %d is below the minimum of %d — %s is a candidate, not a claim%s\n", best, min_score, rank[1], path_notes()
  else
    printf "reason=%s and %s scored %d and %d — margin %d is under the required %d, so neither claims it%s\n", rank[1], rank[2], best, runner, best - runner, margin, path_notes()
  printf "candidates=%s\nprojects_considered=%d\nwarnings=%d\n", cands, nlive, nwarn
  exit 0
}

function emit_warnings(   i) {
  for (i = 1; i <= nwarn; i++) printf "warning=%s\n", warn[i]
}
'
