#!/usr/bin/env bash
#
# sb-append.sh — route one item and append it to the store, with its provenance
# and the reason it was routed there.
#
# This is a script and not prose in SKILL.md because three properties have to
# hold on every single capture, and prose holds none of them reliably:
#
#   1. APPEND, NEVER REWRITE. The original wording survives, which is the
#      mitigation for provenance collapse (docs/design.md §8.6).
#   2. `src:` AND `as-of:` ON EVERY LINE. Unstamped facts become stale
#      confidence (§8.1) and there is no way to tell later which they were.
#   3. THE ROUTE'S REASON ON THE LINE. The route is resolved here by calling
#      scripts/sb-route.sh, and the reason written to the file is the reason the
#      resolver actually gave. A wrong route is then auditable rather than
#      invisible (§8.2) — which is the whole point of the `↳ matched jira:...`
#      line in §5.
#
# Where things land:
#   projects/<slug>  -> projects/<slug>/log.md     append-only fact stream
#   inbox            -> inbox/<YYYY-MM>.md         monthly, reviewable
#   areas/<slug> &c. -> <dest>/log.md
#
# A project's own CLAUDE.md is deliberately NOT the append target. It is loaded
# into context whenever any file under that project is read (§2, nested
# loading), so it carries the header and the curated state and stays lean; an
# unbounded fact stream in it would make every read pay for the whole history.
#
# Usage: sb-append.sh --text TEXT --src SRC [options]
#   --text TEXT               the condensation to file. Also the routing
#                             haystack. A projection, never a replica (§3): a
#                             short condensation plus a src: pointer, not a copy.
#   --kind K                  fact | decision | link | inference  (default fact)
#                             `inference` is the agent's own reading and is
#                             labelled as such forever (§8.6).
#   --as-of DATE              default today
#   --dest D                  skip routing; file it here by hand. Recorded on
#                             the line as a captain override, not as a match.
#   --dest-reason TEXT        what to write on the `↳` line instead of the
#                             captain-override wording. For a caller that
#                             bypassed routing for a stated reason of its own —
#                             sb-sync re-verifying a known project, say. The
#                             reason on the line must be the real one: "captain
#                             override" on a line the captain never saw is the
#                             audit trail lying, which is worse than no trail.
#   --jira/--repo/--person/--mention/--title/--branch
#                             routing signals, passed straight to sb-route.sh
#   --sources-unreachable L   comma list of sources this run could not reach, so
#                             a degraded run is declared rather than silent (§8.8)
#   --allow-duplicate         file it even if the same text and src are present
#   --dry-run                 print the destination and the lines, write nothing
#   --workspace PATH          default $SB_WORKSPACE or ~/Documents/workspace/second-brain
#
# Exit: 0 appended, or skipped as a duplicate (both are successes)
#       1 usage error
#       2 refused — no workspace, or a destination that does not exist

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
ROUTE="$HERE/../../../scripts/sb-route.sh"

usage() {
  cat >&2 <<'USAGE'
usage: sb-append.sh --text TEXT --src SRC [--kind fact|decision|link|inference]
                    [--as-of YYYY-MM-DD] [--dest projects/<slug>|inbox|areas/<slug>]
                    [--jira KEY] [--repo OWNER/NAME] [--person NAME]
                    [--mention SLUG] [--title TEXT] [--branch TEXT]
                    [--dest-reason TEXT] [--sources-unreachable a,b]
                    [--allow-duplicate] [--dry-run]
                    [--workspace PATH]
USAGE
  exit 1
}

WORKSPACE="${SB_WORKSPACE:-$HOME/Documents/workspace/second-brain}"
TEXT=""; SRC=""; KIND="fact"; AS_OF="$(date +%Y-%m-%d)"; DEST=""; DEST_REASON=""
UNREACHABLE=""; ALLOW_DUP=0; DRY=0
SIGNALS=()   # passed through to sb-route.sh verbatim

kv() { printf '%s\n' "$2" | awk -F= -v k="$1" '$1 == k { sub(/^[^=]*=/, ""); print; exit }'; }

while [ "$#" -gt 0 ]; do
  case "$1" in
    --text)    [ "$#" -ge 2 ] || usage; TEXT="$2"; shift 2 ;;
    --src)     [ "$#" -ge 2 ] || usage; SRC="$2"; shift 2 ;;
    --kind)    [ "$#" -ge 2 ] || usage; KIND="$2"; shift 2 ;;
    --as-of)   [ "$#" -ge 2 ] || usage; AS_OF="$2"; shift 2 ;;
    --dest)    [ "$#" -ge 2 ] || usage; DEST="$2"; shift 2 ;;
    --dest-reason) [ "$#" -ge 2 ] || usage; DEST_REASON="$2"; shift 2 ;;
    --sources-unreachable) [ "$#" -ge 2 ] || usage; UNREACHABLE="$2"; shift 2 ;;
    --jira|--repo|--person|--mention|--title|--branch)
               [ "$#" -ge 2 ] || usage; SIGNALS+=("$1" "$2"); shift 2 ;;
    --workspace) [ "$#" -ge 2 ] || usage; WORKSPACE="$2"; shift 2 ;;
    --allow-duplicate) ALLOW_DUP=1; shift ;;
    --dry-run) DRY=1; shift ;;
    *) usage ;;
  esac
done

[ -n "$TEXT" ] || { printf 'sb-append.sh: --text is required\n' >&2; usage; }
[ -n "$SRC" ] || { printf 'sb-append.sh: --src is required — an unstamped fact becomes stale confidence with no way to check it (design §8.1)\n' >&2; exit 1; }
case "$KIND" in
  fact|decision|link|inference) ;;
  *) printf 'sb-append.sh: --kind must be fact, decision, link or inference (got: %s)\n' "$KIND" >&2; exit 1 ;;
esac
case "$AS_OF" in
  [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
  *) printf 'sb-append.sh: --as-of must be YYYY-MM-DD (got: %s)\n' "$AS_OF" >&2; exit 1 ;;
esac
if [ ! -d "$WORKSPACE" ]; then
  printf 'sb-append.sh: no workspace at %s — run scripts/sb-init-workspace.sh first\n' "$WORKSPACE" >&2
  exit 2
fi

# --- resolve the route ------------------------------------------------------
WARNINGS=""
if [ -n "$DEST" ]; then
  ROUTE_REASON="${DEST_REASON:-filed here by hand (captain override, not a pattern match)}"
  TIER="0"
  CANDIDATES=""
else
  decision=$("$ROUTE" resolve --workspace "$WORKSPACE" --text "$TEXT" "${SIGNALS[@]+"${SIGNALS[@]}"}") || {
    printf 'sb-append.sh: the resolver failed — nothing was written\n' >&2
    exit 2
  }
  TIER="$(kv tier "$decision")"
  DEST="$(kv route "$decision")"
  ROUTE_REASON="$(kv reason "$decision")"
  CANDIDATES="$(kv candidates "$decision")"
  WARNINGS="$(printf '%s\n' "$decision" | grep '^warning=' | sed 's/^warning=//')"
fi

case "$DEST" in
  inbox)
    TARGET_DIR="$WORKSPACE/inbox"
    TARGET="$TARGET_DIR/$(printf '%s' "$AS_OF" | cut -c1-7).md"
    HEADING="# Inbox — $(printf '%s' "$AS_OF" | cut -c1-7)"
    BLURB="Items no project confidently claimed. Each line carries the candidates the router considered and why it refused. Re-route by hand, or fix the claim pattern that should have caught it — this file is the system's error rate, made visible."
    mkdir -p "$TARGET_DIR"
    ;;
  */*)
    TARGET_DIR="$WORKSPACE/$DEST"
    TARGET="$TARGET_DIR/log.md"
    HEADING="# ${DEST##*/} — log"
    BLURB="Append-only. Newest entries at the bottom; every line carries src: and as-of:, and every routed line carries the reason it landed here. The header and the curated state live in CLAUDE.md beside this file."
    if [ ! -d "$TARGET_DIR" ]; then
      printf 'sb-append.sh: refusing to file into %s — no such directory in the workspace. Open the project with sb-project first.\n' "$DEST" >&2
      exit 2
    fi
    ;;
  *)
    printf 'sb-append.sh: destination must be `inbox` or a path inside the workspace such as projects/<slug> (got: %s)\n' "$DEST" >&2
    exit 2
    ;;
esac

# --- compose ----------------------------------------------------------------
# The identity of a capture is its kind, its words and its source — not the day
# it was filed. That is what makes the duplicate check below mean something.
BODY="$KIND: $TEXT (src: $SRC"
LINE="- $AS_OF $BODY, as-of: $AS_OF)"
REASON_LINE="  ↳ $ROUTE_REASON"
[ "$TIER" != "3" ] || [ -z "$CANDIDATES" ] || REASON_LINE="$REASON_LINE; candidates considered: $CANDIDATES"
EXTRA=""
[ -z "$UNREACHABLE" ] || EXTRA="  ↳ sources unreachable on this run: $UNREACHABLE — an undeclared partial sweep is the failure, not a partial sweep (design §8.8)"

if [ "$DRY" -eq 1 ]; then
  printf 'would append to: %s\n' "${TARGET#"$WORKSPACE"/}"
  printf 'tier=%s\n' "$TIER"
  printf '%s\n%s\n' "$LINE" "$REASON_LINE"
  [ -z "$EXTRA" ] || printf '%s\n' "$EXTRA"
  printf '%s' "$WARNINGS" | sed '/^$/d; s/^/warning: /'
  exit 0
fi

if [ ! -f "$TARGET" ]; then
  # Bootstrapping fallback: the absence of the target file is normal, not an
  # error — the first capture into a project creates its log.
  {
    printf '%s\n\n' "$HEADING"
    printf '%s\n' "$BLURB" | fold -s -w 78 | sed 's/[[:space:]]*$//'
  } > "$TARGET"
  printf 'created: %s\n' "${TARGET#"$WORKSPACE"/}"
fi

if [ "$ALLOW_DUP" -eq 0 ] && grep -qF "$BODY" "$TARGET"; then
  # Not a rewrite and not a failure: the same words from the same source are
  # already on the record, so there is nothing to add.
  printf 'duplicate: already in %s with the same text and src — nothing appended\n' "${TARGET#"$WORKSPACE"/}" >&2
  printf 'tier=%s\nroute=%s\nappended=false\nreason=%s\n' "$TIER" "$DEST" "$ROUTE_REASON"
  exit 0
fi

{
  printf '\n%s\n%s\n' "$LINE" "$REASON_LINE"
  [ -z "$EXTRA" ] || printf '%s\n' "$EXTRA"
} >> "$TARGET"

[ -z "$WARNINGS" ] || printf '%s\n' "$WARNINGS" | sed 's/^/warning: /' >&2
printf 'tier=%s\nroute=%s\nfile=%s\nappended=true\nreason=%s\n' \
  "$TIER" "$DEST" "${TARGET#"$WORKSPACE"/}" "$ROUTE_REASON"
